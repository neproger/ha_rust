# Точка подключения Ziggurat к `PriZZZrak/z2m-rs`

Дата: 2026-12-19. Продолжение `docs/zigbee-integration-audit.md` — разбор
конкретной точки врезки в коде `z2m-rs` (`3e99c85`).

## 1. Где именно врезаться

Единственный правильный шов — **слой адаптера `zigbee-herdsman`** в крейте
`zigbee-apiarist`:

```
crates/z2m-rs/src/zigbee.rs            Zigbee::start()  ← выбрать backend по serial.adapter
  └─ Controller (zigbee-apiarist/controller/controller.rs)
       ├─ интервью, ZDO/ZCL, Device DB, groups, OTA, reporting  ← НЕ ТРОГАЕМ
       ├─ ControllerRuntimeAdapter + ControllerAdapter            ← РЕАЛИЗУЕМ
       │    ├─ ZStackRuntimeAdapter (сейчас, Z-Stack/ZNP)
       │    └─ ZigguratRuntimeAdapter (новый)
       ├─ Extensions z2m + ConverterDispatcher (QuickJS)          ← НЕ ТРОГАЕМ
       └─ MQTT/HA                                                  ← НЕ ТРОГАЕМ
```

Контроллер уже сам делает всё, что делал `chr4`-мост и больше: ZDO-интервью,
ZCL-фреймы, `database.db`, bindings/reporting, группы, OTA. Адаптеру не нужно
эмулировать ZNP: он только возит кадры и управляет сетью/радио Ziggurat.

## 2. Что нужно изменить/добавить в z2m-rs

| Файл | Что сделать |
|---|---|
| `crates/zigbee-apiarist/src/adapter/ziggurat/` (новый) | `mod.rs`, `radio.rs`, `stack.rs`, `nvram.rs`, `events.rs`, `runtime_adapter.rs` |
| `crates/zigbee-apiarist/src/adapter/mod.rs` | `pub mod ziggurat;` |
| `crates/zigbee-apiarist/src/adapter/adapter.rs` | при желании `AdapterKind::Ziggurat` + распознавание в фабрике/`kind_from_name` (сейчас фабрика знает только zstack/ember/deconz/zigate/zboss/zoh/ezsp) |
| `crates/z2m-rs/src/util/settings.schema.json` | в `serial.adapter.enum` добавить `"ziggurat"` (иначе валидация конфига не пропустит) |
| `crates/z2m-rs/src/zigbee.rs` (~398–600) | убрать запрет `adapter_name != "zstack"`; ветвление: `serial.adapter == "ziggurat"` → создать `ZigguratRuntimeAdapter` вместо `ZStackAdapter`; `ZStack` оставить |
| `crates/zigbee-apiarist/Cargo.toml` | зависимости Ziggurat: `ziggurat-driver`, `ziggurat-phy`, `ziggurat-phy-spinel`, `ziggurat-spinel`, `ziggurat-zigbee` (git, pinned rev `b846c8e` как в `zhub`), `embedded-io-adapters`, при необходимости `tokio-serial` (или уже есть `serial2-tokio` — можно на нём, но `SpinelPhy::run_link` принимает `embedded_io_async`; с `embedded-io-adapters` проще) |

`zigbee.rs` сейчас жёстко создаёт `ZStackAdapter`:

```rust
let zstack = ZStackAdapter::new(transport, ConfigNetworkOptions { ... }, ...);
let runtime = Arc::new(ZStackRuntimeAdapter::new(Arc::new(Mutex::new(zstack))).await)
    as Arc<dyn ControllerRuntimeAdapter>;
controller.start_with_abort(runtime, abort.wait()).await
```

Именно сюда добавляется выбор `runtime` по `serial.adapter`; `NetworkOptions`
(`pan_id`, `extended_pan_id`, `channel_list`, `network_key`) уже вычисляются
выше в `Zigbee::start()` из `advanced.*` (включая `"GENERATE"`).

## 3. Какой интерфейс реализовать

### 3.1 `ControllerRuntimeAdapter` (`controller/controller.rs:129`)

```rust
fn start(&self) -> ControllerFuture<'_, StartResult>;          // Resumed | Reset | Restored
fn stop(&self) -> ControllerFuture<'_, ()>;
fn subscribe(&self) -> mpsc::UnboundedReceiver<ControllerAdapterEvent>;
fn permit_join(&self, time: u8, network_address: Option<u16>) -> ControllerFuture<'_, ()>;
fn get_network_parameters_full(&self) -> ControllerFuture<'_, ControllerNetworkParameters>;
fn get_coordinator_version(&self) -> ControllerFuture<'_, ControllerCoordinatorVersion>;
fn supports_backup(&self) -> ControllerFuture<'_, bool>;
fn backup(&self, ieee_addresses: &[String]) -> ControllerFuture<'_, Backup>;
fn reset(&self, r#type: &str) -> ControllerFuture<'_, ()>;
fn add_install_code(&self, ieee: &str, key: &[u8], hashed: bool) -> ControllerFuture<'_, ()>;
fn manufacturer_id(&self) -> Option<u16>;
```

### 3.2 `ControllerAdapter` (`controller/model/entity.rs:24`)

```rust
fn has_zdo_message_overhead(&self) -> bool;                    // false
fn send_zdo(&self, ieee, nwk, cluster_id, payload, disable_response) -> Value;
fn send_zcl_frame_to_endpoint(&self, ieee, nwk, endpoint, &Frame, timeout,
                              disable_response, disable_recovery,
                              source_endpoint, profile_id) -> Option<ZclPayload>;
fn send_zcl_frame_to_group(&self, group_id, &Frame, source_endpoint, profile_id);
fn send_zcl_frame_to_all(&self, endpoint, &Frame, source_endpoint, destination, profile_id);
fn wait_for_zcl(&self, nwk, endpoint, cluster_id, command_id,
                default_rsp_command_id, timeout) -> (u64, oneshot::Receiver<Result<ZclPayload, String>>);
fn cancel_wait(&self, waiter_id: u64);
```

Плюс `GreenPowerAdapter` (`controller/green_power.rs:110`) и `TouchlinkAdapter`
(`controller/touchlink.rs:75`). Для Ziggurat на первом этапе:
`get_coordinator_ieee` и `get_network_parameters` из Ziggurat-состояния,
остальные методы GP — явный `Err("unsupported")`; Touchlink (inter-PAN) — явный
`Err("unsupported")`. Контроллер сам не упадёт, если фича не вызывается.

### 3.3 События (`adapter/events.rs`, `controller.rs:115`)

```rust
pub enum ControllerAdapterEvent {
    Disconnected,
    DeviceJoined(DeviceJoinedPayload { network_address: u16, ieee_addr: String }),
    ZclPayload(ZclPayload {
        cluster_id, data, header: Option<Header>, address: Value,
        endpoint: u8, linkquality: u8, group_id: u16,
        was_broadcast: bool, destination_endpoint: u8,
    }),
    ZdoResponse { cluster_id: u16, response: Value },
    DeviceLeave(DeviceLeavePayload { network_address: Option<u16>, ieee_addr: Option<String> }),
}
```

## 4. Готовые куски в z2m-rs, которые не нужно писать заново

- **ZCL-байты:** `Frame::to_buffer()` (`zspec/zcl/zcl_frame.rs:282`) — готовый
  фрейм для `send_aps_unicast`; `Header::from_buffer(&data)` (`zcl_header.rs:71`)
  — для входящего `ZclPayload`.
- **ZDO-байты запроса:** контроллер сам вызывает `BuffaloZdo::build_request(...)`
  и передаёт в `send_zdo` уже готовый `payload: &[u8]` — адаптеру не нужны
  кодеки запросов.
- **ZDO-ответ → `Value` для контроллера:**
  `BuffaloZdo::try_read_response(false, response_cluster_id, &payload)`
  (`zspec/zdo/buffalo_zdo.rs:306`) даёт ровно ту форму, которую ждёт контроллер
  (`response[0] = status`, `response[1] = { ... }`);
  `BuffaloZdo::check_status`, `get_response_cluster_id` (в `zspec/zdo/utils.rs`).
  То есть «переводчик ZDO» из плана для chr4 здесь почти не нужен.
- **Ожидание ответов ZCL:** `utils/waitress.rs` (`Waitress`,
  `ClusterWaitressMatcher`) — та же схема, что в `ZStackAdapter::wait_for`;
  матчинг по `(address, endpoint, cluster_id, frame_type, command_id, tsn)`.
- **Входящие события:** `ZclPayload` ожидается с `address: json!(nwk_source)`
  (u16), `endpoint = src_ep`, `destination_endpoint = dst_ep`,
  `linkquality = lqi`, `group_id = group.unwrap_or(0)`,
  `was_broadcast = destination >= 0xFFF8 || group.is_some()`,
  `cluster_id`, `data = asdu`, `header = Header::from_buffer(&asdu)`.
- **ZDO-ответы, не привязанные к `send_zdo`:** в ZNP adapter они всегда
  отправляются в `AdapterEvent::ZdoResponse { cluster_id, response }` (контроллер
  ловит `NwkAddrRsp`, `IeeeAddrRsp`, `EndDeviceAnnce` и др. в
  `on_zdo_response`). Адаптер Ziggurat должен делать то же для входящих
  ZDO-кадров (profile 0, cluster `0x8000+` или `0x0013`), а также резолвить
  ожидающий `send_zdo` future по `(src nwk, cluster, tsn)`.

## 5. Маппинг на Ziggurat

### 5.1 Жизненный цикл

| Метод | Действие |
|---|---|
| `start` | Открыть serial (Spinel RCP), `SpinelPhy::run_link` + `hw_address()` + `NcpVersion`; загрузить `Persisted` из NVRAM или собрать из `ControllerOptions.network`/`NetworkOptions` (обязательные 15 записей: `DeviceType(Coordinator)`, `Depth(0)`, `PanId`, `ExtendedPanId`, `NwkAddress(0)`, `IeeeAddress` радио, `NetworkKey { key, seq }`, `TcLinkKey(WELL_KNOWN_LINK_KEY)`, `TrustCenterAddress(own ieee)`, `Channel`, `UpdateId`, `TxPower`, `Concentrator`, `ApsFrameCounter`, `NwkFrameCounter`); `Application::default()` (см. §6 — passthrough ZCL/ZDO); `ZigbeeStack::restored(phy, entries, Application::default(), Tunables::default(), TokioSpawner::default(), mac_seq, tx_power)`; `spawn_notifier`; `spawn_nvram`; `start_network()`; `spawn_tracked(stack.run())`; вернуть `Restored`/`Reset`/`Resumed`. |
| `stop` | `stack.shutdown().await`, сохранить NVRAM, закрыть радио. |
| `subscribe` | `mpsc::UnboundedReceiver<ControllerAdapterEvent>` (создаётся один раз, как в `ZStackRuntimeAdapter`). |
| `permit_join` | `stack.permit_joins(time as u64, true)` + broadcast `Mgmt_Permit_Joining_req` (0x0036, profile 0, ep 0) на `0xFFFC`; если задан `network_address` — unicast ему. |
| `get_network_parameters_full` | из `Persisted`/стека: pan_id, extended_pan_id (hex-строка, как ждёт `ControllerNetworkParameters`), channel, nwk_update_id. |
| `get_coordinator_version` | `ControllerCoordinatorVersion { type: "ziggurat", meta: {"version": NcpVersion, ...} }`. |
| `supports_backup` / `backup` | на первом этапе `false` + `Err` (или позже экспорт NVRAM в `models::backup::Backup`); `reset` — пересоздать сеть из конфига/NVRAM. |
| `add_install_code` | `Err("unsupported")` до реализации TC API Ziggurat. |
| `manufacturer_id` | `Some(0x0000)` (проверить, что не ломает формирование кадров; Z-Stack возвращает код TI). |
| `has_zdo_message_overhead` | `false` (у ZNP-адаптера тоже `false` по умолчанию смотреть `ZStackAdapter::new`). |

### 5.2 Исходящие

| Метод | Ziggurat |
|---|---|
| `send_zcl_frame_to_endpoint` | `frame.to_buffer()` → `stack.send_aps_unicast(Nwk(nwk), profile_id.unwrap_or(0x0104), cluster, src_ep.unwrap_or(1), endpoint, ApsAck::Request, None, 30, bytes, None, sleepy, TxPriority::UserNormal, RouteDirective::StackDecides)` → `SendHandle::delivered()`. Если `!disable_response`: заранее зарегистрировать waiter (как в `ZStackAdapter`: для cluster-specific — `command.response.unwrap()`, для global с `!disable_default_response` — default response `0x0b` с `default_rsp_command_id = command.ID`, tsn из `frame.header.transaction_sequence_number`, endpoint, cluster, timeout) и после отправки вернуть результат waiter. `disable_recovery` — Ziggurat сам ретраит/ищет маршрут. |
| `send_zcl_frame_to_group` | `frame.to_buffer()` → `stack.send_aps_groupcast(group_id, profile_id.unwrap_or(0x0104), cluster, src_ep, 30, bytes, TxPriority::UserNormal)` → `handed_off()`. |
| `send_zcl_frame_to_all` | `frame.to_buffer()` → `stack.send_aps_broadcast(destination, profile_id, cluster, src_ep, endpoint, 30, bytes, TxPriority::UserNormal)`. |
| `send_zdo` | Отправить `payload` через `send_aps_unicast(Nwk(nwk), 0x0000, cluster_id, 0, 0, ApsAck::Request, None, 30, payload.to_vec(), None, sleepy, TxPriority::UserNormal, RouteDirective::StackDecides)`; `disable_response` → не ждать. Ответ: входящий ZDO-кадр (profile 0, cluster `get_response_cluster_id(cluster_id)`), tsn первого байта payload запроса (ZDO TSN), разбор `BuffaloZdo::try_read_response(false, response_cluster_id, &response_payload)` → вернуть `Value`. Таймаут ожидания (как у ZNP) + очистка при ошибке/таймауте. |
| `wait_for_zcl` / `cancel_wait` | зарегистрировать/удалить waiter в `Waitress`-таблице; резолвить на каждом входящем `ZclPayload` с подходящим header/полями. |

### 5.3 Входящие (`ZigbeeNotification` → события)

| Уведомление Ziggurat | Действие |
|---|---|
| `ReceivedApsCommand { source, destination, group, profile_id, cluster_id, src_ep, dst_ep, lqi, data, .. }` | Если `profile_id == 0 && dst_ep == 0` и (`cluster_id & 0x8000 != 0` или `cluster_id == 0x0013`): разобрать `BuffaloZdo::try_read_response(false, cluster_id, &data)` → `ControllerAdapterEvent::ZdoResponse { cluster_id, response }`; если это ответ на ожидающий `send_zdo` — также разрешить его future. Если `profile_id == 0x0000 && cluster_id == 0x0013` дополнительно можно не дублировать `DeviceJoined` (контроллер сам обработает `EndDeviceAnnce`). Иначе — `ZclPayload` с `Header::from_buffer(&data)`, `address: json!(source.0)`, `endpoint: src_ep`, `destination_endpoint: dst_ep`, `linkquality: lqi`, `group_id: group.unwrap_or(0)`, `was_broadcast: destination.0 >= 0xFFF8 || group.is_some()`; при `header.is_some()` резолвить waitress и слать событие (как в ZNP adapter). |
| `DeviceJoined { nwk, ieee, rx_on_when_idle, .. }` | `ControllerAdapterEvent::DeviceJoined { network_address: nwk.0, ieee_addr: "0x…" }`; запомнить `sleepy` для `send_aps_unicast`; при желании эмитить `ZdoResponse` не нужно — контроллер обработает `on_device_joined`. |
| `DeviceLeft { nwk, ieee, reason, .. }` | `ControllerAdapterEvent::DeviceLeave { network_address: Some(nwk.0), ieee_addr: Option<String> }` (как `leaveInd` с `rejoin=false`). |
| `ReceivedGpdf` | пока игнорировать (GP-адаптер заглушка); Ziggurat поддерживает GP-приём через `ReceivedGpdf`, это отдельный future-work. |
| `LinkKeyUpdate` / `LinkKeyRemoved` / `ChildChanged` / `FrameCounterUpdate` / `ApsFrameCounterUpdate` / смена channel/pan/key | уходят в `Nvram::commit/write` — сохранять durable; при смене параметров сети обновлять кэш `get_network_parameters_full`. |
| закрытие канала уведомлений/ошибка радио | `ControllerAdapterEvent::Disconnected`. |

### 5.4 NVRAM

Реализовать `ziggurat_driver::zigbee_stack::Nvram` поверх файла
`data/ziggurat-network.json` (атомарная запись: temp → fsync → rename → fsync
каталога). `commit` — durable до возврата (счётчики `NwkFrameCounter`/
`ApsFrameCounter` только монотонно вверх, `LinkKey`, `Child`, смена
channel/pan/key/update_id); `write` — некритичные `Address`/`Route`/
`SourceRoute`. `load` отдаёт записи на старте; если `Persisted::hold_network`
ложно — сеть создаётся из `NetworkOptions`. Это заменяет
`coordinator_backup.json` для Ziggurat (пока `supports_backup=false`).

## 6. Важные нюансы Ziggurat

- **Passthrough ZCL/ZDO.** При `Application::default()` (нет эндпоинтов)
  `passthrough_zcl_zdo = true`: Ziggurat не обрабатывает ZCL сам, но всё равно
  *отвечает* на ZDP-запросы к координатору (Node/ActiveEP/SimpleDesc/MatchDesc,
  Mgmt_Bind «пустая таблица» и т.п.) и *сам* обрабатывает `Device_annce`/
  `Parent_annce`/LQI/RTG-запросы. При этом все входящие APS-кадры всё равно
  приходят в `ReceivedApsCommand` — адаптеру нужно фильтровать ZDO-ответы и
  `Device_annce` (0x0013) в `ZdoResponse`, а остальное в `ZclPayload`.
- **Device_annce ≠ DeviceJoined notification.** `handle_device_annce` в
  Ziggurat только обновляет `address_map`; отдельного `DeviceJoined` на
  announce нет. Контроллер ждёт `ZdoResponse` с cluster `0x0013`, как от ZNP
  (`endDeviceAnnceInd`). Для trust-center join (`tcDeviceInd`) есть
  `ZigbeeNotification::DeviceJoined`.
- **ZDO TSN.** Контроллер формирует `BuffaloZdo::build_request` с первым байтом
  TSN; ответ содержит тот же TSN. Сопоставление ожидающих `send_zdo` —
  по `(src nwk, response_cluster_id, tsn)`; учесть `network_address` broadcast
  (`0xFFFC`/`0xFFFF`) и `disable_response`.
- **Sleepy-устройства.** `send_aps_unicast(..., sleepy_destination, ...)`;
  флаг брать из `DeviceJoined.rx_on_when_idle` или из device DB/типа устройства;
  иначе команды спящим устройствам могут теряться до следующего poll.
- **Backup/reset/install code/GP/Touchlink** — явно `unsupported` на первом
  этапе; контроллер вызывает их только по командам/фичам.
- **Конфиг.** `serial.adapter: ziggurat`; `serial.port`, `baudrate`, `rtscts`
  уже есть в схеме; для EFR32/ZBT-2 может понадобиться flow control; добавить
  при необходимости `advanced.ziggurat_tx_power` (или маппить существующий
  `advanced.transmit_power`).
- **Старт и MQTT.** `zigbee.rs` стартует herdsman (адаптер) до MQTT; без радио
  z2m-rs не подключается к брокеру. Для проверки MQTT без железа нужен
  fake-адаптер (в `zigbee-apiarist` уже есть `FakeRuntimeAdapter` и
  `inject_test_adapter`) или in-memory Spinel.

## 7. Объём и план

Оценка: **~700–1200 строк** нового кода (из них ~400 — boilerplate
`runtime_adapter.rs` по образцу `adapter/z_stack/runtime_adapter.rs`, ~200 —
старт радио/стека/NVRAM, ~200 — ZCL/ZDO-транспорт и события) + правки
`zigbee.rs`, `settings.schema.json`, `Cargo.toml`.

1. **P1. Скелет:** модуль `adapter/ziggurat`, `radio.rs` (по образцу
   `zhub/src/radio.rs`), `stack.rs`/`nvram.rs`, `start/stop/get_*`,
   `permit_join`; выбор backend в `zigbee.rs`; `settings.schema.json`.
2. **P2. ZCL:** `send_zcl_frame_to_endpoint/group/all`, `ZclPayload` из
   `ReceivedApsCommand`, waiter-таблица (`wait_for_zcl`/`cancel_wait`),
   матчинг ответов/Default Response.
3. **P3. ZDO:** `send_zdo` + ожидание ответа, `ZdoResponse` для входящих
   ZDO/`Device_annce`, разбор через `BuffaloZdo::try_read_response`;
   `DeviceJoined`/`DeviceLeave`; тесты на фикстурах ZDO.
4. **P4. NVRAM/надёжность:** durable `commit`, monotonic counters, reconnect
   радио, `supports_backup=false`, graceful stop.
5. **P5. Железо:** ESP32-C6 OpenThread RCP, спаривание, интервью
   (`NODE_DESC` → `ACTIVE_EP` → `SIMPLE_DESC` → Basic/IAS/Power reads),
   `set`/`get` по MQTT, HA discovery, рестарт без переспаривания, проверка
   датчика/лампы/розетки/пульта/Tuya.

## 8. Риски

- **Лицензия:** `z2m-rs` — GPL-3.0-only; форк/модификация распространяется под
  GPLv3 (Ziggurat Apache-2.0 и `home-automation-rs` MIT совместимы как исходники,
  но бинарник — GPL).
- **Нестабильность/неполнота z2m-rs:** по STATUS ~60–65% продукта, один
  Z-Stack-адаптер, HIL только на одном роутере; наш адаптер — первый не-ZNP.
- **ZDO-совместимость:** `BuffaloZdo::try_read_response` покрывает кластеры,
  которые использует herdsman, но нужно проверить побайтовую совместимость
  `Value`-структур на реальных ответах (node/simple/active descriptors, LQI/RTG/
  bind tables, leave/permit join) и `zdo_message_overhead=false`.
- **Безопасность ZDO-ответов:** не паниковать на `read_response` (использовать
  `try_read_response`) — кадры приходят из сети.
- **Железо/прошивка:** нужна OpenThread RCP-плата (ESP32-C6/EFR32/nRF); сейчас
  на устройстве радио нет, end-to-end не проверить.
- **Конвертер-артефакты:** для реальных устройств нужны модули из Release
  `converter-vz2hc-...` (fetch https с allow_network или предзагрузка в кэш).
