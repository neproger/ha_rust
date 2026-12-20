# homectl: установка, локальные правки и запуск

`homectl` — основное ядро умного дома и UI (`http://127.0.0.1:8080/`). Исходники лежат в `third_party/homectl` (gitignored): форк `FruitieX/homectl` на коммите `be3e052`, v0.9.5. На Windows без локальных правок сервер и JS-воркер падают.

## Установка с нуля

```powershell
git clone https://github.com/FruitieX/homectl third_party/homectl
git -C third_party/homectl checkout be3e052
# применить правки ниже, затем собрать:
cargo build --release --manifest-path third_party/homectl/server/Cargo.toml `
  --bin homectl-server --bin script-worker
Push-Location third_party/homectl/ui
npm install --no-audit --no-fund
npm run build
Pop-Location
```

Брокер: собственный минимальный Rust-крейт `broker/` поверх `rumqttd` 0.20.0 (`default-features = false`), release-бинарник `broker/target/release/mqtt-broker.exe` (~3,8 МБ). Слушает только `127.0.0.1:1883` (переопределяется `MQTT_LISTEN`), без persistence и внешних зависимостей. Сборка: `cargo build --release --manifest-path broker/Cargo.toml`. Внешний Mosquitto не используется и был удалён из системы.

## Правки в `third_party/homectl` для Windows

1. `server/src/main.rs` — SIGTERM-обработчик:
   - `tokio::signal::unix::signal(...)` и `select!` с ним обёрнуты в `#[cfg(unix)]`;
   - для `#[cfg(not(unix))]` оставлен `select!` с `run_server` и `ctrl_c`.

2. `server/src/main.rs` — стек главного потока:
   - `main()` запускает `run_main()` в `std::thread::Builder::new().stack_size(8 * 1024 * 1024)`;
   - `run_main()` создаёт tokio runtime и вызывает `run()`.
   - Причина: Boa-парсер рекурсивный, на Windows главный поток имеет ~1 МиБ и падает с `has overflowed its stack` при загрузке v2-рутины со скриптом.

3. `server/src/bin/script-worker.rs` — стек воркера:
   - в `main()` тело воркера вынесено в `run_worker()` и запускается в потоке со стеком 8 МиБ;
   - без этого `script-worker.exe` падает с stack overflow при первом же выполнении JS-скрипта.

4. `server/src/integrations/mqtt/zigbee2mqtt.rs` — смешанные устройства (свет + кнопка/сенсор, как ESP32C6-DISPLAY):
   - для устройств с root-light `sensor_value_fields` больше не перебивает controllable-состояние;
   - live-сообщение с `action` создаёт отдельное сенсорное устройство `<ieee>-action` с именем `<friendly_name> action`, не заменяя светильник;
   - read-only sensor-exposes вне light (кроме `category: diagnostic`) создают отдельные сенсорные устройства `<ieee>-<property>` с именем `<friendly_name> <property>` и `SensorDevice::Readings` (например, `<ieee>-temperature`; UI показывает `54.6 °C`, в автоматизациях доступен путь `/temperature`). Для ESP32-C6 это температура с EP3, уже приходящая в payload z2m как `temperature`; `sensor_value_fields` менять не нужно;
   - дедупликация одинаковых показаний — в слое состояния устройств (`core/devices.rs`): для непрерывных измерений (`SensorDevice::Number`/`Readings`) повтор того же значения не создаёт мутацию/событие и не меняет состояние; event-сенсоры (`Text`/`Boolean`, например повторные нажатия кнопок) по-прежнему эмитят каждое событие. `zigbee2mqtt.rs` остаётся stateless и только декодирует payload.

   Примечание: homectl не обновляет имя уже существующего controllable-устройства при смене `friendly_name` в z2m; после переименования в z2m нужно обновить имя в `data/homectl/homectl.db` (таблица `devices`) или пересоздать устройство.

5. `server/src/api/widgets/temp_sensors.rs` — виджеты истории показывают текущее значение, а не среднее по окну: в Flux-запросе `aggregateWindow` использует `fn: last` (yield `last`) вместо `fn: mean`; последняя точка окна — последнее реальное измерение. Штатной настройки функции агрегации у виджета нет (есть только range/window).

## История виджетов: InfluxDB + Telegraf

Штатный контур homectl для дашборд-виджетов истории (`sensors`, `indoor_climate`, `weather`):

```text
MQTT zigbee2mqtt/+ -> Telegraf (scripts/telegraf.conf) -> InfluxDB OSS (127.0.0.1:8086, org influxdata, bucket home) -> homectl /api/influxdb/temp-sensors
```

- Установка (Windows, winget): `winget install InfluxData.InfluxDB.OSS InfluxData.InfluxDB.CLI InfluxData.Telegraf` (версии 2.7.12 / 2.7.5 / 1.36.3).
- `scripts/start-stack.ps1` сам находит `influxd.exe`, `influx.exe`, `telegraf.exe` (PATH или `%LOCALAPPDATA%\Microsoft\WinGet\Packages`), запускает InfluxDB с данными в `data/influxdb/` (bolt, engine, token в `data/influxdb/token.txt`), при первом старте создаёт org `influxdata` / bucket `home` / токен, запускает Telegraf с `scripts/telegraf.conf` и передаёт `INFLUX_URL`/`INFLUX_TOKEN` в homectl.
- `scripts/telegraf.conf`: `inputs.mqtt_consumer` на `zigbee2mqtt/+` + `processors.starlark`, который маппит friendly_name темы в homectl `device_id` и переименовывает `temperature`/`humidity` в `tempc`/`hum` для `outputs.influxdb_v2`. При добавлении новых датчиков температуры/влажности дописать тему в `TOPICS` и `sensor_catalog` homectl (UI → Sensors, или `PUT /api/v1/config/sensors/catalog`).
- Альтернатива upstream — TimescaleDB (`TSDB_URL` на PostgreSQL с таблицами Telegraf `mqtt_consumer`/`nordpool_price`); в этом стеке не используется.

## Обязательная настройка MQTT-интеграции

При создании интеграции `plugin: "mqtt"` в `config` кроме `mode: "zigbee2mqtt"`, `host`, `port`, `zigbee2mqtt_base_topic` нужно указать:

```json
{
  "sensor_value_fields": ["/action"],
  "sensor_value_mode": "first"
}
```

Без явного `/action` в `sensor_value_fields` сообщения кнопок с `action` не декодируются: `decode` требует `state` `ON`/`OFF` либо непустое значение одного из `sensor_value_fields`, поэтому устройство-кнопка вообще не появляется.

## Запуск

```powershell
.\scripts\start-stack.ps1   # mqtt-broker -> influxdb -> telegraf -> homectl (8080) -> z2m-rs
.\scripts\status-stack.ps1
.\scripts\smoke-test.ps1
.\scripts\stop-stack.ps1
```

Переменные homectl, которые выставляет `start-stack.ps1`:

```powershell
HOMECTL_UI_DIST_DIR = <repo>\third_party\homectl\ui\dist
PORT                = 8080
DATABASE_URL        = sqlite://C:/Users/ASUS/ha_rust/data/homectl/homectl.db?mode=rwc
INFLUX_URL          = http://127.0.0.1:8086
INFLUX_TOKEN        = <токен из data/influxdb/token.txt>
```

UI: `http://127.0.0.1:8080/`; API: `/api/v1/devices`, `/api/v1/config/integrations`, `/api/v1/config/routines`, `/api/v1/config/routine-history`.

В debug-сборке первый вызов JS-воркера может превысить 200 мс бюджета (воркер убивается и заменяется); в release-сборке холодный JS-вызов проходит сразу. Для ручной проверки MQTT под Windows PowerShell не передавайте JSON в native CLI через `-m '...'` (кавычки срезаются); используйте stdin или Python-клиент.
