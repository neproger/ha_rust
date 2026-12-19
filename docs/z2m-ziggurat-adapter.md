# Адаптер zigbee2mqtt-rs ↔ Ziggurat

> **Исторический документ (chr4-ветка).** Не даёт каталог конвертеров на ~3К
> устройств. Актуальный аудит точки стыковки: `docs/zigbee-integration-audit.md`
> (`PriZZZrak/z2m-rs` + адаптер на уровне `ControllerRuntimeAdapter`).

Статус: проект (не реализовано).
Связанные документы: `docs/rust server idea.md` (архитектура), `docs/ziggurat-adapter-audit.md` (аудит и сравнение протоколов), `docs/devlog.md`.

## 1. Цель

Заменить в `zigbee2mqtt-rs` нижний слой «ZNP-драйвер → прошивка Z-Stack» на
встроенный в тот же процесс Zigbee-стек `zigpy/ziggurat`. Всё, что выше
координатора — MQTT-топики Z2M, реестр устройств, интервью, ZCL-кодек, reporting,
Exposes и Home Assistant discovery — остаётся в `zigbee2mqtt-rs`.

```
┌──────────────────────────────────────────────────────────────┐
│ home-automation-rs (rumqttd + HTTP + автоматизации)          │
└───────────────▲───────────────────────────────┬──────────────┘
                │ zigbee2mqtt/*                 │ zigbee2mqtt/*/set
┌───────────────┴───────────────────────────────▼──────────────┐
│ zigbee2mqtt-rs: bridge, devices, ZCL, MQTT, HA discovery     │
│   Coordinator (trait)                                        │
│     ├── ZnpBackend      (старый, Z-Stack)                    │
│     └── ZigguratBackend (новый, в процессе)                  │
└───────────────▲───────────────────────────────┬──────────────┘
                │ CoordinatorEvent              │ send_zcl / ZDO / permit_join
┌───────────────┴───────────────────────────────▼──────────────┐
│ coordinator/ziggurat: адаптер                                │
│   события, ZDO-клиент, Nvram, конфиг сети                    │
├──────────────────────────────────────────────────────────────┤
│ ziggurat-driver (ZigbeeStack: NWK/APS/TC/маршруты)           │
│ ziggurat-phy-spinel (Spinel)                                 │
│ ziggurat-zigbee (sans-io кодек/протокол)                     │
└───────────────▲──────────────────────────────────────────────┘
                │ Spinel / serial
        OpenThread RCP (ESP32-C6)
```

Не входит в задачу: замена MQTT-слоя, переписывание ZCL-кодека, поддержка групп
(сейчас `bridge` шлёт только unicast), миграция существующей Z-Stack сети.

## 2. Граница в zigbee2mqtt-rs

Фактическая точка врезки — `src/coordinator/mod.rs`. Трейта `Adapter` в репозитории
нет; сейчас `CoordinatorHandle` содержит конкретный `Arc<ZnpHandle>`.

### 2.1 Трейт координатора

Ввести `trait Coordinator: Send + Sync` с текущими методами `ZnpHandle`:

```rust
#[async_trait]
pub trait Coordinator: Send + Sync {
    async fn send_zcl(&self, dst: u16, dst_ep: u8, cluster: u16, payload: Vec<u8>) -> Result<Delivery>;
    async fn send_zcl_unconfirmed(&self, dst: u16, dst_ep: u8, cluster: u16, payload: Vec<u8>) -> Result<()>;
    async fn permit_join(&self, duration: u8) -> Result<()>;
    async fn request_active_eps(&self, nwk: u16) -> Result<()>;
    async fn request_simple_desc(&self, nwk: u16, endpoint: u8) -> Result<()>;
    async fn request_ieee_addr(&self, nwk: u16) -> Result<()>;
    async fn request_nwk_addr(&self, ieee: [u8; 8]) -> Result<()>;
    async fn request_bind(&self, dst: u16, src_ieee: [u8; 8], src_ep: u8,
                          cluster: u16, dst_ieee: [u8; 8], dst_ep: u8) -> Result<()>;
    async fn discover_route(&self, nwk: u16) -> Result<()>;
    async fn ping(&self) -> Result<()>;
}
```

- `CoordinatorHandle { coordinator: Arc<dyn Coordinator>, events: mpsc::Receiver<CoordinatorEvent>, info: CoordinatorInfo }`.
- `CoordinatorEvent` и `CoordinatorInfo` не меняются (мост уже их понимает).
- `open_coordinator(cfg)` выбирает backend по `cfg.serial.adapter`:
  `znp` → `ZnpCoordinator` (как сейчас), `ziggurat` → `ZigguratBackend`.
- В `bridge.rs`/`bridge/jobs.rs` заменить `Arc<ZnpHandle>` на `Arc<dyn Coordinator>`
  (~10 мест); поведение моста не трогать.
- В `bridge/info` тип координатора брать из backend (сейчас зашито `"type": "z-Stack"`).

### 2.2 Конфигурация

Расширить `SerialConfig`/`AdvancedConfig` (с сохранением текущих имён полей YAML):

```yaml
serial:
  port: /dev/ttyACM0
  baudrate: 115200          # для ZBT-2/ESP32-C6 RCP может быть 460800
  adapter: ziggurat         # новый вариант рядом с znp/ezsp/auto
  flow_control: none        # none | software | hardware (RTS/CTS)
mqtt: ...
advanced:
  pan_id: 0x1a62
  ext_pan_id: [0xDD, 0xDD, 0xDD, 0xDD, 0xDD, 0xDD, 0xDD, 0xDD]
  channel: 11
  network_key: [1, 3, 5, 7, 9, 11, 13, 15, 0, 2, 4, 6, 8, 10, 12, 13]
  tx_power: 8               # для Ziggurat, дБм
```

`permit_join`, `devices`, `homeassistant`, `mqtt` — без изменений.

## 3. Модуль `src/coordinator/ziggurat/`

| Файл | Ответственность |
|---|---|
| `mod.rs` | `ZigguratBackend::open(cfg)`: поднимает радио, NVRAM, стек; отдаёт `CoordinatorHandle`. Реализация `Coordinator`. |
| `radio.rs` | Открытие serial (`SpinelPhy<TokioRuntime>` + `run_link`), `hw_address()`/`NcpVersion`, переоткрытие при обрыве (образец — `zhub/src/radio.rs`). |
| `network.rs` | Загрузка/формирование сети: `Persisted`-записи из конфига или NVRAM; маппинг `[u8;16]` ↔ `Key`, EUI64, PAN ID; флаги `sleepy` по устройствам. |
| `nvram.rs` | Реализация `ziggurat_driver::zigbee_stack::Nvram` с durable-хранилищем (см. §5). |
| `events.rs` | Перевод `ZigbeeNotification` → `CoordinatorEvent`, фильтрация ZDO-ответов, учёт `rx_on_when_idle`. |
| `zdo.rs` | ZDO-клиент поверх APS: кодеки запросов/ответов, таблица ожидающих транзакций, таймауты/повторы. |
| `pending.rs` | Корреляция ZDO-транзакций (transaction seq → ожидающий запрос), фоновый таймаут. |

Зависимости (git, закрепить rev; ориентир — `zhub`):
`ziggurat-driver`, `ziggurat-phy`, `ziggurat-phy-spinel`, `ziggurat-spinel`,
`ziggurat-zigbee`, `tokio-serial`, `embedded-io-adapters`.
`ziggurat-protocol`, `ziggurat-server` и WebSocket **не используются**.

## 4. Жизненный цикл и потоки данных

### 4.1 Старт

1. Открыть serial (пауза на загрузку RCP, дренаж входящих байт), создать
   `SpinelPhy`, запустить `run_link` (задача живёт до конца процесса, переподключает
   порт с backoff; при недоступности дольше 60 с — фатальная ошибка).
2. `phy.hw_address().await` → `IeeeAddress`; `NcpVersion` → `CoordinatorInfo.version`.
   `phy.set_close_when_unresponsive(true)`.
3. Поднять/создать сеть: если NVRAM содержит полный набор обязательных записей —
   восстановить; иначе сформировать из конфига:
   - `DeviceType(Coordinator)`, `Depth(0)`, `PanId`, `ExtendedPanId`,
     `NwkAddress(0)`, `IeeeAddress` радио, `NetworkKey { key, seq }`,
     `TcLinkKey(WELL_KNOWN_LINK_KEY)`, `TrustCenterAddress(свой ieee)`, `Channel`,
     `UpdateId` (1), `TxPower`, `Concentrator(false)`, `ApsFrameCounter(0)`,
     `NwkFrameCounter(0)`.
4. `ZigbeeStack::restored(phy, entries, Application::default(), Tunables::default(),
   TokioSpawner::default(), mac_seq, tx_power)` → `Arc<ZigbeeStack<..>>`.
   `Application::default()` — стек не обслуживает ZCL-эндпоинты, ZCL остаётся в мосте.
5. `stack.spawn_notifier(...)` → канал адаптера; `stack.spawn_nvram(store, |_| {})`.
6. `stack.start_network().await` с таймаутом 30 с; затем
   `stack.spawn_tracked(|s| async move { s.run().await; })`.
7. Если `permit_join: true` — открыть окно: `stack.permit_joins(0, true)` или
   настроенное удержание (см. §4.3).
8. Запустить pump событий: получает уведомления/ответы ZDO, переводит в
   `CoordinatorEvent`, шлёт в `mpsc::Sender` моста. Не блокирующий.

### 4.2 Входящие кадры

`ZigbeeNotification::ReceivedApsCommand`:

- профиль 0 / ZDO-кластеры (`0x0000–0x0036`, ответы `0x8000+`) → в `events`/`zdo`:
  разбор ответа, пробуждение ожидающего запроса → `CoordinatorEvent`.

| Ответ ZDO | `CoordinatorEvent` |
|---|---|
| `Active_EP_rsp` (`0x8005`) | `ActiveEpRsp { nwk_addr, endpoints }` |
| `Simple_Desc_rsp` (`0x8004`) | `SimpleDescRsp { nwk_addr, endpoint, profile_id, device_id, input_clusters, output_clusters }` |
| `Bind_rsp` (`0x8021`) | `BindRsp { nwk_addr, status }` |
| `IEEE_addr_rsp` (`0x8001`), `NWK_addr_rsp` (`0x8000`) | `AddressResolved { ieee_addr, nwk_addr }` |

- остальные ZCL-кадры → `CoordinatorEvent::Message { src_addr: src, src_ep, dst_ep,
  was_broadcast: dest >= 0xFFF8 || group.is_some(), cluster_id, link_quality: lqi,
  data }` — `data` передаётся как есть, ZCL-кодек моста не меняется.
- `DeviceJoined { nwk, ieee, device_type, rx_on_when_idle, .. }` → `DeviceJoined`;
  запомнить `rx_on_when_idle` по ieee/nwk для `sleepy_destination`. Если устройство
  уже известно как interviewed — дополнительно `TrustCenterJoin` (триггер
  переконфигурации в мосте).
- `DeviceLeft { nwk, ieee, .. }` → `DeviceLeft` (если `ieee` нет — взять из
  `AddressMap`/ZDO, иначе попытаться разрешить по NWK).
- `LinkKeyUpdate`/`LinkKeyRemoved`/`ChildChanged`/смена channel/pan/key →
  обрабатываются NVRAM-слоем (`commit`), при необходимости обновляют состояние.

### 4.3 Отправка

`send_zcl(dst, ep, cluster, payload)`:

```rust
stack.send_aps_unicast(
    Nwk(dst), 0x0104, cluster, 1 /* src_ep */, ep,
    ApsAck::Request, None, 30 /* radius */, payload, None,
    sleepy_destination, TxPriority::UserNormal, RouteDirective::StackDecides,
)
```

- `Ok((handle, _))` → дождаться `handle.delivered().await`:
  `Ok(())` → `Delivery::Confirmed`; `Err(RouteDiscoveryTimeout | NwkNoAck | ApsAckTimeout
  | …)` → `Err(Error::DeliveryFailed { nwk: dst, status })` или `Unconfirmed`
  согласно текущей семантике ZNP (неподтверждённый по таймауту кадр — `Unconfirmed`,
  как `AF_DATA_CONFIRM` timeout).
- `Err(EnqueueError)` → `Error::DeliveryFailed`/`Error::Timeout` (нет маршрута/переполнение).
- `send_zcl_unconfirmed`: `ApsAck::None`, не ждать `delivered()`; удерживать
  ограничение параллельных отправок (семафор, как `data_slots` у ZNP), чтобы не
  переполнить очередь.

`permit_join(duration)`:
- `stack.permit_joins(duration as u64, true)`;
- дополнительно broadcast `Mgmt_Permit_Joining_req` (`0x0036`, profile 0, ep 0) на
  `0xFFFC` роутерам (как `zhub`), `send_aps_broadcast(..., TxPriority::UserNormal)`.

`request_*` (ZDO): собрать кадр (transaction seq + payload), отправить
`send_aps_unicast(dst, 0x0000, cluster, 0, 0, ApsAck::Request, ...)`, положить
ожидающий `oneshot` в `pending` по `(dst, seq, cluster)`. Фоновый таймаут (для
спящих — с повтором, ориентир: `INTERVIEW_RETRY_DELAY` моста) удаляет ожидание и
логирует; ответ приходит через `ReceivedApsCommand` (profile 0). Кодеки и форматы
брать по образцу `zhub/src/zdo.rs` (Apache-2.0, атрибуция в NOTICE).

`discover_route` — no-op (`Ok(())`), AODV-обнаружение делает Ziggurat при отправке.
`ping` — проверить, что задача радио/стека жива (канал уведомлений/флаг
`close_when_unresponsive`), без отдельного Spinel-запроса.

## 5. NVRAM и персистентность

Хранить состояние сети в отдельном файле рядом с `database.db`
(`data/ziggurat-network.json`, рядом с конфигом), атомарная запись:
temp-файл → `sync_all` → rename → fsync каталога. Критичные `commit()` не
возвращаются, пока запись не durable.

Маппинг `PersistedKey` → JSON-поля:
- скалярные: `device_type`, `depth`, `pan_id`, `extended_pan_id`, `nwk_address`,
  `ieee_address`, `network_key {key, seq}`, `tc_link_key`, `tclk_seed`,
  `trust_center_address`, `channel`, `update_id`, `tx_power`, `concentrator`,
  `network_manager`, `channel_mask`, `nwk_frame_counter`, `aps_frame_counter`;
- таблицы: `link_keys[ieee] = {key, rx_counter}`, `children[ieee] = {nwk,
  device_type, rx_on_when_idle, timeout_s}`, `addresses[ieee] = nwk`,
  `routes[nwk]`, `source_routes[nwk]`.

Правила:
- `commit()` — durable-запись до возврата (стек ждёт `PersistHandle::stored()`):
  счётчики кадров (`NwkFrameCounter`/`ApsFrameCounter` только монотонно вверх),
  `LinkKey`, `Child`, смена channel/pan/key/update_id. Потеря счётчика кадров =
  отказ в приёме после рестарта (replay window).
- `write()` — некритично (addresses/routes можно терять, восстановятся).
- `erase()`/`erase_network()`/`erase_all()` — удаление записей; `erase_network`
  сохраняет `NwkFrameCounter` (правило Ziggurat).
- При старте `load()` отдаёт полный набор; если `Persisted::hold_network` ложно —
  сеть формируется заново из конфига.
- Совместимость: `database.db` и `state.json` z2m-rs остаются как есть; это только
  сетевое состояние координатора.

## 6. Ошибки, надёжность, завершение

- Обрыв serial/зависание RCP: переоткрытие порта с backoff (1→8 с, лимит 60 с,
  затем фатальный выход — supervisor/systemd поднимет процесс). События стека
  при закрытии канала → адаптер завершается с ошибкой, мост не должен работать
  «в тишине».
- Ошибки отправки: `EnqueueError`/`DeliveryError` логируются и возвращаются в
  мост; повторные попытки — забота моста (как и с ZNP `DeliveryFailed`).
- Shutdown: отменить задачи, `stack.shutdown().await` (с таймаутом), сохранить
  NVRAM, закрыть радио.
- Семафор на in-flight отправки (по аналогии с ZNP `data_slots`), чтобы не
  переполнить очередь при burst-командах.
- Не держать `DashMap`/мьютексы через `.await`; уведомления стека идут через
  канал, обработка — в задаче адаптера.

## 7. Тестирование

1. **Юнит-тесты адаптера** (без радио):
   - `events`: `ReceivedApsCommand` → `Message`/`was_broadcast`; ZDO-ответы →
     `ActiveEpRsp`/`SimpleDescRsp`/`BindRsp`/`AddressResolved`; `DeviceJoined` →
     `DeviceJoined` + `TrustCenterJoin` для известного устройства.
   - `zdo`: round-trip кодирования/разбора запросов и ответов (ActiveEP,
     SimpleDesc, IEEE/NWK addr, Bind, permit broadcast), таймаут/повтор.
   - `network`: конфиг → `Persisted` (все 15 обязательных ключей), round-trip
     JSON NVRAM, монотонность счётчиков, `erase_network`.
   - `send`: маппинг `SendHandle`/`DeliveryError` → `Delivery`/`Error`.
2. **Интеграция без железа**: Ziggurat `ziggurat-sim` / in-memory Spinel
   (см. тесты `ziggurat-driver`) или fake-транспорт; проверить путь
   MQTT → bridge → adapter → APS-кадр и обратно.
3. **Hardware smoke** (после прошивки ESP32-C6 OpenThread RCP / Ziggurat):
   старт сети, `permit_join`, интервью устройства (ActiveEP + SimpleDesc +
   Basic-чтение), `zigbee2mqtt/<name>` в `/api/sensors`, вкл/выкл через `/set`,
   рестарт с сохранёнными счётчиками/ключами, повторное подключение без
   переспаривания.
4. Прогнать `cargo test` z2m-rs (существующие ~330 тестов) — ZNP-путь не должен
   сломаться.

## 8. Этапы реализации

1. Трейт `Coordinator` + `ZnpBackend` (рефакторинг без изменения поведения),
   тесты зелёные.
2. Зависимости Ziggurat (pinned git rev), `radio.rs` + `network.rs` + `nvram.rs`:
   стек стартует, публикуется `bridge/info`, `permit_join` работает.
3. `events.rs`: базовые события (`Message`, `DeviceJoined`, `DeviceLeft`),
   проверка на симуляторе/железе.
4. `zdo.rs`: интервью (ActiveEP/SimpleDesc), затем bind/reporting/адресация,
   полный smoke на устройстве.
5. Документация: обновить `docs/rust server idea.md` (реальный `Coordinator`
   trait вместо `Adapter`), `docs/devlog.md`, инструкция прошивки ESP32-C6.

## 9. Открытые вопросы

- Прошивка ESP32-C6: стандартный OpenThread RCP или Ziggurat-сборка из
  `ziggurat/firmwares/esp32-c6`; скорость/flow control (115200 или 460800, RTS/CTS).
- Нужно ли отвечать на ZDO-запросы к координатору (Node_Desc/Active_EP/Simple_Desc
  для самого хоста) — у Ziggurat есть встроенные ответы для `Application`, у моста
  своя обработка; проверить отсутствие дублей на железе.
- Нужны ли группы/мультикаст (сейчас мост шлёт только unicast).
- Миграция существующей Z-Stack сети: экспорт ключей/параметров vs новая сеть.
- Производительность и потребление RAM на целевом хосте (ZigbeeStack в том же
  процессе, что HTTP/MQTT/SQLite; бюджет ~400–600 МБ).

## 10. Референсы

- `~/zigbee2mqtt-rs/src/coordinator/mod.rs`, `src/coordinator/znp/*`, `src/bridge.rs`,
  `src/bridge/jobs.rs`, `src/bridge/commands.rs`, `src/error.rs`.
- `~/ziggurat/crates/ziggurat-driver/src/zigbee_stack.rs`,
  `zigbee_stack/aps.rs`, `zigbee_stack/parent.rs` (`permit_joins`),
  `zigbee_stack/persist.rs`, `zigbee_stack/nvram.rs`, `zigbee_stack.rs`
  (`ZigbeeNotification`, `send_aps_unicast`), `zigbee_stack.rs::restored`.
- `~/ziggurat/crates/ziggurat-phy-spinel/src/lib.rs`,
  `~/ziggurat/crates/ziggurat-zigbee/src/zcl/application.rs`.
- `~/zhub/src/radio.rs`, `src/hub.rs` (старт стека, `send_aps_unicast`, `permit_join`),
  `src/hub/network.rs` (NVRAM-маппинг), `src/zdo.rs` (ZDO-кодеки).
