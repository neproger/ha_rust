# Локальные изменения форка `C:\Users\ASUS\z2m-rs`

База: `PriZZZrak/z2m-rs` (`3e99c85`), Ziggurat `86662bd`. Изменения не
отправлены в upstream; при обновлении базы переносить по списку ниже.

## Адаптер Ziggurat и тесты
- `crates/zigbee-apiarist/src/adapter/ziggurat/` — новый адаптер
  (`runtime_adapter.rs`, `nvram.rs`, `mod.rs`): сеть/NVRAM, ZCL/ZDO,
  ответы на ZDO-запросы устройств, self-ZDO координатора (включая
  `Mgmt_Lqi_Req`/`Mgmt_Rtg_Req`), события join/leave.
- `crates/zigbee-apiarist/src/adapter/mod.rs` — подключение модуля адаптера.
- `crates/zigbee-apiarist/examples/ziggurat_smoke.rs` — smoke на железе.
- `crates/zigbee-apiarist/Cargo.toml`, `Cargo.lock` — зависимости Ziggurat/Spinel.
- `crates/zigbee-apiarist/src/adapter/{transport.rs,z_stack/...}` — тесты,
  требующие unix `SerialPort::pair`, помечены `#[cfg(all(test, unix))]`, чтобы
  `cargo test` собирался на Windows.

## Windows-совместимость
- `crates/converter-artifact/src/{cache.rs,lazy.rs}` — no-op для fsync
  директорий на Windows.
- `crates/converter-runtime/src/lib.rs` — нормализация `\\?\C:\...` путей для
  JS-загрузчика.
- `crates/converter-runtime/assets/bootstrap.js` — диагностика загрузки,
  подстановка реального IEEE координатора в configure, проверка отсутствующего
  `spec.file` (`definition not found` вместо чтения каталога).

## Lazy-конвертеры и диагностика
- `crates/z2m-rs/src/converter/dispatcher.rs` — не считать `external_roots`
  наличием внешних конвертеров при `prepare_external` (иначе рестарт с
  устройствами в БД ломал `rebuild_registry`).
- `crates/z2m-rs/src/main.rs`, `crates/z2m-rs/Cargo.toml` — опциональный
  `tracing_subscriber` (`RUST_LOG`) для внутренних логов Ziggurat.
- `crates/z2m-rs/src/zigbee.rs`, `src/util/settings.schema.json` — правки
  текущей ревизии под Ziggurat/локальный запуск.

## Автоименование устройств
- `crates/z2m-rs/src/util/settings.rs` — `auto_name_device`: если у устройства
  ещё дефолтный `friendly_name == ieee`, ставит имя из `vendor model`
  (например, `SONOFF SNZB-01P`), при коллизии добавляет ` 2`, ` 3`, …;
  ручные переименования не трогает.
- `crates/z2m-rs/src/model/device.rs` — `resolve_definition` вызывает
  автоименование после определения конвертера (fallback — `manufacturerName
  modelId`).
- `crates/z2m-rs/tests/model.rs` — тест автоимени и уникальности.

## Локальный патч Ziggurat

- `Cargo.toml` (workspace): `[patch."https://github.com/zigpy/ziggurat.git"]` указывает
  `ziggurat-driver`, `ziggurat-phy`, `ziggurat-phy-spinel` на локальный клон
  `../ha_rust/esp32/ziggurat/crates/...` (клон `ziggy/ziggurat` `86662bd`, gitignored).
  Изменения в клоне:
  - `ziggurat-zigbee/src/nwk/neighbors.rs` — `note_router_sender` (сосед из
    аутентифицированного route request по LQI), `restore_neighbor` (восстановление
    роутера-соседа из NVRAM).
  - `ziggurat-zigbee/src/nwk/routing.rs` — `active_route`; `invalidate_via`
    возвращает затронутые destinations.
  - `ziggurat-driver/src/zigbee_stack/{route.rs,nwk.rs,neighbor.rs,indirect.rs}` —
    ответ на route request от ещё не известного роутера; персистентность `Route`
    и `Neighbor` (mark_dirty при изменениях/инвалидации).
  - `ziggurat-driver/src/zigbee_stack/persist.rs`, `nvram.rs`, `virtual_nvram.rs` —
    `Persisted::Neighbor`, `PersistedKey::Neighbor`, `PersistedKey::Route`.
  - `ziggurat-driver/src/zigbee_stack.rs` — стартовый link status отправляется
    непустым, если соседи восстановлены из NVRAM.
- `crates/zigbee-apiarist/src/adapter/ziggurat/{runtime_adapter.rs,nvram.rs}` —
  координатор создаётся/переводится в `Concentrator: true`; JSON-сериализация
  `Persisted::Neighbor`.

## Данные/конфиг (gitignored)
- `C:\Users\ASUS\ha_rust\data\zigbee2mqtt\configuration.yaml` — `adapter: ziggurat`,
  COM3, сеть pan 6754/channel 11.
- `data\zigbee2mqtt\ziggurat-network.json` — NVRAM сети Ziggurat.
