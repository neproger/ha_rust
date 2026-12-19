# homectl: установка, локальные правки и запуск

`homectl` — основное ядро умного дома и UI (`http://127.0.0.1:8080/`). Исходники лежат в `third_party/homectl` (gitignored): форк `FruitieX/homectl` на коммите `be3e052`, v0.9.5. На Windows без локальных правок сервер и JS-воркер падают.

## Установка с нуля

```powershell
git clone https://github.com/FruitieX/homectl third_party/homectl
git -C third_party/homectl checkout be3e052
# применить три правки ниже, затем собрать:
cargo build --release --manifest-path third_party/homectl/server/Cargo.toml `
  --bin homectl-server --bin script-worker
Push-Location third_party/homectl/ui
npm install --no-audit --no-fund
npm run build
Pop-Location
```

Брокер: **Mosquitto 2.1.4** (`winget install --id EclipseFoundation.Mosquitto -e`), бинарник `C:\Program Files\mosquitto\mosquitto.exe`. Скрипт `scripts/start-stack.ps1` запускает локальный процесс с `scripts/mosquitto.conf` на `127.0.0.1:1883` (только localhost, `persistence false`). Windows-служба Mosquitto может занимать `[::1]:1883`; локальный процесс слушает IPv4, это не конфликтует, а `stop-stack.ps1` останавливает только IPv4-процесс.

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
.\scripts\start-stack.ps1   # Mosquitto -> homectl (8080) -> z2m-rs
.\scripts\status-stack.ps1
.\scripts\smoke-test.ps1
.\scripts\stop-stack.ps1
```

Переменные homectl, которые выставляет `start-stack.ps1`:

```powershell
HOMECTL_UI_DIST_DIR = <repo>\third_party\homectl\ui\dist
PORT                = 8080
DATABASE_URL        = sqlite://C:/Users/ASUS/ha_rust/data/homectl/homectl.db?mode=rwc
```

UI: `http://127.0.0.1:8080/`; API: `/api/v1/devices`, `/api/v1/config/integrations`, `/api/v1/config/routines`, `/api/v1/config/routine-history`.

В debug-сборке первый вызов JS-воркера может превысить 200 мс бюджета (воркер убивается и заменяется); в release-сборке холодный JS-вызов проходит сразу. Для ручной проверки MQTT под Windows PowerShell не передавайте JSON в `mosquitto_pub -m '...'` (кавычки срезаются); используйте `-l` со stdin или Python-клиент.
