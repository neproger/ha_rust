# Аудит точки интеграции Ziggurat и Z2M (с конвертерами на ~3–5 тыс. устройств)

Дата: 2026-12-19. Цель: выбрать, **где именно** соединить Ziggurat с Z2M-мостом,
чтобы сохранить поддержку всего каталога устройств zigbee2mqtt и не эмулировать
проприетарные координаторы (Z-Stack/ZNP, Ember/EZSP и т.п.).

## 1. Главный вывод

1. `chr4/zigbee2mqtt-rs` (который мы собрали первым) **не поддерживает 3К устройств**:
   у него 10 кластерных обработчиков в Rust (`src/zigbee/zcl/clusters/`), нет базы
   конвертеров `manufacturer/model → Exposes`, нет Rhai и нет ~3000 моделей. Он
   годится только как маленький кластерный мост.
2. Поэтому «з2м ради 3К устройств» — это либо upstream **Node.js Zigbee2MQTT**
   (конвертеры `zigbee-herdsman-converters`), либо его Rust-порт
   **`PriZZZrak/z2m-rs`**, где те же upstream JS-конвертеры крутятся в
   встроенном QuickJS (`quickjs-oxide`), без Node.js в рантайме.
3. **Оптимальная точка интеграции** — слой адаптера `zigbee-herdsman` внутри
   `PriZZZrak/z2m-rs`: трейты `ControllerRuntimeAdapter` / `ControllerAdapter` в
   крейте `zigbee-apiarist`. На этом уровне Ziggurat заменяет только транспорт
   сырых Zigbee-кадров и управление сетью; весь herdsman-контроллер (интервью,
   ZDO/ZCL, device DB, reporting/bindings), конвертеры, Exposes, MQTT и HA
   discovery остаются штатными.
4. Это **не эмуляция ZNP/проприетарного хоста**: адаптер принимает/отдаёт
   `ZigbeeNotification` и вызывает `send_aps_unicast` Ziggurat напрямую.

## 2. Проверка исходной посылки: где живут конвертеры

| Проект | Коммит | Конвертеры | Стек/радио | Лицензия |
|---|---|---|---|---|
| `chr4/zigbee2mqtt-rs` | `5efb489` | нет; 10 кластеров в Rust | Z-Stack/ZNP | MIT |
| `PriZZZrak/z2m-rs` (форк chr4, переписан) | `3e99c85` | **upstream `zigbee-herdsman-converters` 26.139.0 в QuickJS**; генератор: 4739 определений, 5190 ключей поиска, оракул 12 006 профилей, host API 41/41 | только Z-Stack/ZNP (остальные `AdapterKind` — заглушки) | **GPL-3.0-only** |
| `spinline/zhub` | `e523ec3` | скомпилированный каталог ~2142 базовых профиля + AST-компилятор ограниченного подмножества TS (без произвольного JS) | Ziggurat нативно | Apache-2.0 |
| Node.js `Koenkk/zigbee2mqtt` | 2.14.x | эталонные JS-конвертеры (весь каталог) | herdsman + ZNP/Ember/…; Ziggurat не поддерживается (issue #1808 открыт) | MIT/GPL-3.0 (Windfront) |

`z2m-rs` — это не «ещё один маленький мост»: ~70 тыс. строк Rust-порта
zigbee-herdsman + zigbee2mqtt, чистый Rust без C-зависимостей, конвертеры
исполняются в `converter-runtime` (`quickjs-oxide 0.5.0`), артефакты конвертеров
публикуются отдельным GitHub Release
`converter-vz2hc-26.139.0-zh-11.3.0-abi1-r2`. По собственному STATUS проекта:
host API конвертеров покрыт фактически на 100%, ядро моста ~85%, но из семейств
адаптеров реализован только Z-Stack.

Вывод: **берите `PriZZZrak/z2m-rs` как верхний слой** (если приемлема
GPL-3.0-only), а Ziggurat подключайте на уровне herdsman-адаптера. Старая
разработка «адаптер к `chr4/zigbee2mqtt-rs`» (`docs/z2m-ziggurat-adapter.md`)
решала не ту задачу: она не даёт каталог устройств.

## 3. Сравнение вариантов точки стыковки

| # | Вариант | Конвертеры 3К | Эмуляция ZNP | Объём работы | Итог |
|---|---|---|---|---|---|
| A | chr4 + адаптер координатора (наш прошлый дизайн) | нет (10 кластеров) | частично (CoordinatorEvent/ZnpHandle) | ~300–1000 строк | не подходит под требование |
| B | chr4 + свои конвертеры/Rhai/порт JS | надо писать заново | нет | месяцы, вечная погоня за upstream | отклонить |
| C | `zhub` как готовый Zigbee-демон (MQTT → rumqttd) | ~2142 базовых + частичный AST-компилятор | нет | почти 0 своего кода | быстрый прототип/резерв, но не полные 3К и отдельный хаб со своим UI |
| D | **`z2m-rs` + Ziggurat за трейтом `ControllerRuntimeAdapter`** | **да, upstream JS-конвертеры в QuickJS** | **нет** | адаптер ~1–2 тыс. строк + тесты | **рекомендуется** |
| E | upstream Node.js z2m + JS-адаптер к Ziggurat | да (эталон) | нет | JS-адаптер + Node.js-рантайм (sidecar/контейнер) | резерв, если GPL/незрелость z2m-rs критичны; противоречит «без Node.js»; готового адаптера нет (issue #1808, черновик не опубликован) |
| F | `ziggurat-server` (WebSocket-протокол) + клиент в z2m-rs | да, если брать z2m-rs | нет | + протокол/процесс | хуже D: лишний процесс и сокет без выигрыша |

## 3.1 План Б: `zhub` как готовый Zigbee-демон (находка 2026-12-19)

`spinline/zhub` (Apache-2.0, 5★, beta) — отдельный шлюз на том же Ziggurat, а не
форк Ziggurat и не «Z2M + Ziggurat»: один Rust-бинарник с собственным web UI,
MQTT-слоем в стиле Z2M (`zigbee2mqtt/<name>`, `…/set`, `bridge/*`, HA discovery)
и опциональным Matter-bridge. Определения устройств не запускает из JS, а
заранее компилирует AST-компилятором в свои профили (~2142 базовых на снимке
аудита против ~4739 определений / 5190 ключей в upstream
`zigbee-herdsman-converters`), каталог импортируется отдельно; покрытие —
ограниченное подмножество Z2M, релизы только под Linux (MIPS/ARM64/AMD64),
Matter с тестовым vendor ID.

- **Что совпадает с нашим планом:** Ziggurat на хосте + Spinel к нашему OpenThread
  RCP (ESP32-C6) + Z2M-совместимые топики; `home-automation-rs` может читать их
  через `rumqttd` без изменений.
- **Чем не заменяет план A (`z2m-rs` + Ziggurat):** нет полного каталога upstream
  JS-конвертеров (QuickJS) и штатного interview/Exposes/OTA/reporting `z2m-rs`;
  свой каталог и свой UI, качество профилей проверено только симуляциями;
  лицензия Apache-2.0 (плюс к отказу от GPL-3.0-only), но продукт моложе.
- **Когда переключаться на план Б:** если адаптер `z2m-rs` ↔ Ziggurat окажется
  нестабильным/долгим или станет важен Apache-2.0 вместо GPL-3.0-only. Также
  годится как временный Zigbee-демон для отладки `home-automation-rs` и C6, пока
  адаптер пишется (топики совместимы).
- **Как проверить:** взять Linux-релиз (`zhub-linux-arm64/amd64`), проверить
  совместимость радио с ESP32-C6 (OpenThread RCP), направить MQTT на
  `rumqttd` (`127.0.0.1:1883`, `zigbee2mqtt`), импортировать каталог, сделать
  permit join и посмотреть топики в `home-automation-rs`. На Windows не
  проверяется — нужен целевой Linux/телефон.
- **Риски:** ~2,1 тыс. профилей вместо ~4,7 тыс. определений (экзотика вроде
  Tuya может отсутствовать), beta-интерфейсы, Linux-only, свои бэкапы/формат
  хранения и отсутствие готовой интеграции в наш UI.

## 4. Почему слой herdsman-адаптера — самая чистая граница

В `z2m-rs` верхние слои уже разделены так же, как в upstream:

```
Zigbee (crates/z2m-rs/src/zigbee.rs)
  └─ Controller (crates/zigbee-apiarist/src/controller/controller.rs)
       ├─ device model / interview / ZDO / ZCL / device DB / groups / OTA
       ├─ ControllerRuntimeAdapter + ControllerAdapter  ◄── ГРАНИЦА АДАПТЕРА
       │      └─ ZStackAdapter (сейчас)
       │      └─ ZigguratAdapter (добавить)
       ├─ Extensions z2m: receive/publish/homeassistant/configure/bind/...
       └─ ConverterDispatcher → QuickJS → upstream JS converters → Exposes/MQTT
```

Контроллер (`zigbee-apiarist/controller/`) — это порт `zigbee-herdsman`:
он сам ведёт интервью устройств, ZDO-запросы, ZCL-фреймы, bindings, reporting,
`database.db`, группы, OTA. Адаптеру остаётся ровно то, что умеет Ziggurat:

- поднять/остановить стек и радио, отдать параметры сети и версию координатора;
- `permitJoin`;
- принять от Ziggurat `ReceivedApsCommand`/`DeviceJoined`/`DeviceLeft` и
  превратить в события контроллера (`ZclPayload`, `DeviceJoined`, `ZdoResponse`,
  `DeviceLeave`, `Disconnected`);
- отправить ZCL-фрейм (`send_aps_unicast`) и ZDO-запрос (через APS на endpoint 0)
  и вернуть/сматчить ответ;
- хранить сеть/счётчики/линк-ключи в NVRAM.

Это та же идея «радио + сырые кадры», что и в Ziggurat, без `ZnpHandle`,
`AF_DATA_REQUEST`, `SYS_*`, NV-таблиц TI и прочей эмуляции Z-Stack.

## 5. Точный интерфейс, который нужно реализовать в z2m-rs

### 5.1 Трейты

`crates/zigbee-apiarist/src/controller/controller.rs`:

```rust
pub trait ControllerRuntimeAdapter: ControllerAdapter + GreenPowerAdapter + TouchlinkAdapter {
    fn start(&self) -> ControllerFuture<'_, StartResult>;          // Resumed|Reset|Restored
    fn stop(&self) -> ControllerFuture<'_, ()>;
    fn subscribe(&self) -> mpsc::UnboundedReceiver<ControllerAdapterEvent>;
    fn permit_join(&self, time: u8, network_address: Option<u16>) -> ControllerFuture<'_, ()>;
    fn get_network_parameters_full(&self) -> ControllerFuture<'_, ControllerNetworkParameters>;
    fn get_coordinator_version(&self) -> ControllerFuture<'_, ControllerCoordinatorVersion>;
    fn supports_backup(&self) -> ControllerFuture<'_, bool>;
    fn backup(&self, ieee_addresses: &[String]) -> ControllerFuture<'_, Backup>;
    fn reset(&self, r#type: &str) -> ControllerFuture<'_, ()>;
    fn add_install_code(&self, ieee_address: &str, key: &[u8], hashed: bool) -> ControllerFuture<'_, ()>;
    fn manufacturer_id(&self) -> Option<u16>;
}
```

`crates/zigbee-apiarist/src/controller/model/entity.rs` (`ControllerAdapter`):

```rust
fn has_zdo_message_overhead(&self) -> bool;                        // false для Ziggurat
fn send_zdo(&self, ieee, nwk, cluster_id, payload, disable_response) -> Value;
fn send_zcl_frame_to_endpoint(&self, ieee, nwk, endpoint, &Frame, timeout,
                              disable_response, disable_recovery,
                              source_endpoint, profile_id) -> Option<ZclPayload>;
fn send_zcl_frame_to_group(&self, group_id, &Frame, source_endpoint, profile_id);
fn send_zcl_frame_to_all(&self, endpoint, &Frame, source_endpoint, destination, profile_id);
fn wait_for_zcl(...) -> (waiter_id, oneshot::Receiver<Result<ZclPayload, String>>);   // OTA
fn cancel_wait(&self, waiter_id);
```

Плюс `GreenPowerAdapter` (минимум: `get_coordinator_ieee`,
`get_network_parameters`; остальное — явный `Err("unsupported")`) и
`TouchlinkAdapter` (заглушки с явной ошибкой; Touchlink в Ziggurat пока не
нужен). `ControllerAdapterEvent` — `Disconnected`, `DeviceJoined`, `ZclPayload`,
`ZdoResponse { cluster_id, response }`, `DeviceLeave` (см.
`adapter/events.rs`).

### 5.2 Маппинг на Ziggurat

| Адаптер z2m-rs | Ziggurat |
|---|---|
| `start` | Открыть serial (Spinel RCP) → `SpinelPhy::run_link`, `hw_address()`, `NcpVersion`; собрать/загрузить `Persisted` (15 обязательных ключей) из `NetworkOptions` (pan_id, extended_pan_id, channel, network_key) или NVRAM; `ZigbeeStack::restored(...)` → `spawn_notifier` → `spawn_nvram` → `start_network()` → `spawn_tracked(stack.run())`. Вернуть `Restored`/`Resumed`/`Reset` по наличию сохранённой сети. |
| `stop` | `stack.shutdown().await`, сохранить NVRAM, закрыть радио. |
| `subscribe` | Канал, куда задача-транслятор шлёт `ControllerAdapterEvent`. |
| `permit_join` | `stack.permit_joins(time, true)` + broadcast `Mgmt_Permit_Joining_req` (0x0036, profile 0, ep 0) на `0xFFFC` роутерам. |
| `get_network_parameters_full` | Из `Persisted`/стека: `pan_id`, `extended_pan_id`, `channel`, `nwk_update_id`. |
| `get_coordinator_version` | RCP `NcpVersion` / метаданные Ziggurat (`type: "ziggurat"`). |
| `send_zcl_frame_to_endpoint` | `frame.to_buffer()` ([`crates/zigbee-apiarist/src/zspec/zcl/zcl_frame.rs`]) → `stack.send_aps_unicast(Nwk(nwk), profile_id.unwrap_or(0x0104), cluster, src_ep.unwrap_or(1), endpoint, ApsAck::Request, None, 30, bytes, None, sleepy, TxPriority::UserNormal, RouteDirective::StackDecides)` → `SendHandle::delivered()`. Если `disable_response == false` — ждать входящий `ZclPayload` с тем же TSN/cluster/endpoint (таймаут из аргумента) и вернуть его. |
| `send_zcl_frame_to_group` | `send_aps_groupcast(group_id, 0x0104, cluster, src_ep, radius, bytes, priority)`. |
| `send_zcl_frame_to_all` | `send_aps_broadcast(destination, profile_id, cluster, src_ep, endpoint, radius, bytes, priority)`. |
| `send_zdo` | Собрать `BuffaloZdo::build_request` (уже приходит `payload: &[u8]`) → отправить `send_aps_unicast(nwk, 0x0000, cluster_id, 0, 0, ...)`; входящий ZDO-ответ (profile 0, cluster `0x8000 | req`) сопоставить по `(nwk, cluster/tsn)` и вернуть `Value` в форме, которую ждёт контроллер (аналог `BuffaloZdo`-объектов Z-Stack: `activeEndpoints`, `simpleDescriptor`, `eui64`, `status`, таблицы LQI/RTG/bind и т.д.). Это основной объём «переводчика» — ~10–15 ZDO-кластеров, готовые кодеки есть в `zhub/src/zdo.rs`. |
| `wait_for_zcl` / `cancel_wait` | Таблица ожидающих `(nwk, ep, cluster, cmd, tsn)` по входящим `ReceivedApsCommand`/`ZclPayload`, как в `ZStackAdapter::wait_for`. |
| события | `ReceivedApsCommand` → `ZclPayload` (сырой ZCL ASDU, `src_ep`, `dst_ep`, `cluster_id`, `lqi`, `rssi`, `profile_id`; ZDO-ответы перехватываются и идут в `ZdoResponse`); `DeviceJoined { nwk, ieee, rx_on_when_idle, .. }` → `DeviceJoined` (+ запомнить `sleepy`); `DeviceLeft` → `DeviceLeave`; закрытие канала → `Disconnected`. |
| `supports_backup` / `backup` / `reset` | `false` на первом этапе + собственная персистентность `ziggurat-network.json`; позже — экспорт NVRAM в формат backup z2m-rs. `reset` — стереть сеть/пересоздать из конфига. |
| `add_install_code` | Либо реализовать через `stack.trust_center`/TC API Ziggurat, либо явный `Err` до востребования. |
| `manufacturer_id` | Для Ziggurat — `0x0000` (или `None`); проверить, что контроллер не ждёт код TI. |

### 5.3 Что менять в репозитории z2m-rs

- Новый модуль `crates/zigbee-apiarist/src/adapter/ziggurat/`:
  `mod.rs`, `radio.rs`, `stack.rs` (старт/NVRAM), `events.rs`, `zdo.rs`,
  `runtime_adapter.rs` (реализация трейтов).
- `crates/zigbee-apiarist/src/adapter/mod.rs` — экспорт модуля.
- `crates/zigbee-apiarist/src/adapter/adapter.rs` — при желании добавить
  `AdapterKind::Ziggurat` и распознавание `serial.adapter: ziggurat`, либо не
  трогать фабрику и выбирать backend в `zigbee.rs`.
- `crates/z2m-rs/src/zigbee.rs` (строки ~540–600, сейчас жёстко
  `ZStackAdapter::new` + `ZStackRuntimeAdapter`) — ветвление по
  `settings.serial.adapter`: `ziggurat` → `ZigguratRuntimeAdapter`.
- Зависимости в `crates/zigbee-apiarist/Cargo.toml` (или отдельный крейт
  `zigbee-ziggurat`): `ziggurat-driver`, `ziggurat-phy`, `ziggurat-phy-spinel`,
  `ziggurat-spinel`, `ziggurat-zigbee` (git, pinned rev, например `b846c8e`
  из `zhub`), `tokio-serial`/`serial2-tokio`, `embedded-io-adapters`.
- Настройки: `serial.adapter: ziggurat`, `serial.port`, скорость/flow control,
  `advanced.transmit_power`; `network` (pan_id/ext_pan_id/channel/network_key)
  уже есть в настройках z2m и маппится в `Persisted`.

## 6. Персистентность и сеть

- `Nvram` Ziggurat (обязательные 15 записей + LinkKey/Child/Address/Route):
  хранить в `data/ziggurat-network.json` (атомарная запись, fsync).
  Критичные `commit` (счётчики кадров только вверх, LinkKey, Child, смена
  channel/pan/key) — durable до возврата; `write` — можно терять.
- Существующий `database.db` z2m-rs (устройства) и `state.json` не трогаются.
- `coordinator_backup.json` z2m-rs: либо оставить несовместимым с Ziggurat
  (`supports_backup=false`), либо позже экспортировать/импортировать NVRAM
  Ziggurat в этот формат. Для переноса старой Z-Stack сети всё равно нужен
  экспорт ключей с координатора TI.
- `StartResult`: `Reset` — сеть сформирована заново из конфига; `Restored` —
  поднята из NVRAM; `Resumed` — если стек уже работал.

## 7. Риски и ограничения

- **Лицензия.** `PriZZZrak/z2m-rs` — **GPL-3.0-only** (хотя форк chr4/MIT).
  Итоговый бинарник с `home-automation-rs` (MIT) и Ziggurat (Apache-2.0)
  распространяется как GPLv3-совместимая работа; при публикации бинарника нужен
  исходник. Если проект должен остаться MIT/закрытым — этот путь не подходит,
  тогда резерв: `zhub` (Apache-2.0) или Node.js-вариант (MIT-части + GPL Windfront).
- **Зрелость z2m-rs.** По собственному STATUS: продукт ~60–65% от upstream,
  family адаптеров один (Z-Stack), HIL только на Routerich AX3000 + Dongle-P;
  наш адаптер Ziggurat будет первым не-Z-Stack и без готовых тестов.
- **Формат ZDO-ответов.** Контроллер ждёт `Value` в форме Z-Stack `BuffaloZdo`
  (не сырые байты). Нужно аккуратно повторить форму для всех используемых ZDO
  (active endpoints, simple descriptor, node descriptor, IEEE/NWK address,
  bind/unbind, permit join, LQI/RTG/bind tables, leave). Ошибки здесь ломают
  интервью/реконфигурацию, даже если радио работает.
- **Железо.** По-прежнему нужна плата с OpenThread RCP (ESP32-C6/EFR32/nRF);
  сейчас радио нет, проверить можно только на симуляторе/в unit-тестах.
- **Сборка/ресурсы.** z2m-rs тянет QuickJS (`quickjs-oxide`, pure Rust),
  `converter-artifact`, большой workspace; на целевом телефоне проверить сборку
  и RSS (в upstream на роутере ~56–72 MiB RSS, JS heap 32 MiB).
- **Артефакты конвертеров.** Нужен доступ к Release
  `converter-vz2hc-...` (или собранный офлайн-артефакт): без него каталог
  устройств пуст. Для офлайн-хоста предусмотреть предзагрузку/кэш.
- **Альтернативный быстрый старт.** `zhub` уже умеет Ziggurat + Z2M-топики;
  его можно поднять как временный Zigbee-демон, пока пишется адаптер z2m-rs,
  но его каталог (~2142 + частичная автоконверсия) не равен полному каталогу
  upstream.

## 8. План работ

1. **P0. Проверка базы:** собрать `PriZZZrak/z2m-rs` (aarch64 Linux/Android
   userland), запустить с `converter-artifact` в mock/без радио, убедиться, что
   MQTT/конвертеры работают; зафиксировать rev и лицензию.
2. **P1. Скелет адаптера:** `adapter/ziggurat/{radio,stack,nvram,events,runtime_adapter}`,
   старт сети Ziggurat из `NetworkOptions`, `get_network_parameters`,
   `get_coordinator_version`, `permit_join`, события `DeviceJoined`/`DeviceLeft`.
3. **P2. ZCL-путь:** `send_zcl_frame_to_endpoint/group/all`, маппинг
   `ReceivedApsCommand` → `ZclPayload` (сырой ZCL, контроллер парсит сам),
   TSN-матчинг ответов, `wait_for_zcl` для OTA.
4. **P3. ZDO-путь:** `send_zdo` + разбор ответов в `Value`-форме BuffaloZdo
   (порядок: node desc → active EP → simple desc → basic/IAS интервью →
   bind/unbind → permit join broadcast → LQI/RTG/bind tables), тесты на
   фикстурах из upstream/zhub.
5. **P4. NVRAM/backup/reset:** durable-хранилище, сохранение счётчиков/ключей,
   `supports_backup=false` или экспорт; graceful shutdown.
6. **P5. Железо:** ESP32-C6 OpenThread RCP → спаривание, интервью, set/get,
   HA discovery, рестарт без переспаривания; проверить 3–5 разных устройств
   из каталога (датчик, лампа, розетка, пульт, Tuya).

## 9. Источники

- `~/z2m-rs` (`3e99c85`): `README.md`, `docs/STATUS.md`,
  `docs/converter-artifact-generator.md`, `docs/dependency-map.md`,
  `crates/zigbee-apiarist/src/controller/controller.rs` (трейт
  `ControllerRuntimeAdapter`, `send_raw`), `controller/model/entity.rs`
  (`ControllerAdapter`), `adapter/z_stack/runtime_adapter.rs`,
  `adapter/z_stack/adapter/z_stack_adapter.rs`, `crates/z2m-rs/src/zigbee.rs`.
- `~/zhub` (`e523ec3`): `src/radio.rs`, `src/hub.rs`, `src/hub/network.rs`,
  `src/zdo.rs`, `docs/catalog-architecture.md`, `docs/comparison.md`,
  `docs/catalog-blocker-audit.md`.
- `~/ziggurat` (`86662bd`): `crates/ziggurat-driver/src/zigbee_stack.rs`,
  `zigbee_stack/aps.rs`, `parent.rs`, `persist.rs`, `nvram.rs`.
- `Koenkk/zigbee-herdsman` issue #1808 «Support `ziggurat` over WebSocket»,
  issue #1984 «Add support for external adapters».
