# Журнал разработки и история

> Хронология работ, решений и результатов. В отличие от мастер-документа (`docs/rust server idea.md`), этот файл только дополняется новыми записями в конец; старые записи не переписываются. Архитектурные изменения вносятся в мастер-документ, а здесь фиксируется факт и причина.

## Правила ведения

- Одна запись — один логический шаг (обычно один день или одна задача).
- В записи указываются: дата, этап, цель, что сделано, команды/результаты, проблемы и решения, следующий шаг.
- Если решение меняет архитектуру — сначала правка мастер-документа, потом ссылка на неё в записи.
- Статусы этапов: `план` → `в работе` → `готово` (или `отложено` / `заблокировано`).

## Этапы

| Этап | Содержание | Статус |
|------|------------|--------|
| 0 | Подготовка окружения: Rust, git, структура проекта | готово |
| 1 | Ядро умного дома: `rumqttd` + `home-automation-rs`, связка через локальный MQTT | готово |
| 2 | Zigbee: `zigbee2mqtt-rs` + `ZigguratAdapter` + ESP32-C6 RCP | в работе (z2m-rs собран и подключён к `rumqttd`; аудит и дизайн адаптера готовы; ждём RCP-радио) |
| 3 | Файловый архив (Lazy RAG, SQLite FTS5 + sqlite-vec) | план |
| 4 | Голосовой контур и Android-приложение | план |
| 5 | ИИ-агент, MCP, P2P-транспорт iroh | план |

---

## 2026-12-19 — Запись 001. Старт: план сборки ядра

**Этап:** 0–1
**Статус:** в работе

**Цель:** собрать локально на ПК основу монолита — ядро умного дома из `rumqttd` (MQTT-брокер) и `home-automation-rs` (ядро автоматизаций), подключить их друг к другу и запустить. Дальше продвигаться по этапам.

**Исходное состояние:**
- в рабочей папке `C:\Users\CNC-01\ha_rust` есть только `docs/` (мастер-документ и этот журнал);
- git-репозиторий не инициализирован;
- Rust-тулчейн не установлен (`rustc`, `cargo` не найдены в PATH, `~/.cargo` и `~/.rustup` отсутствуют).

**План работ:**
1. Установить Rust (rustup + stable toolchain), проверить `rustc --version` и `cargo --version`.
2. Инициализировать git-репозиторий и структуру Cargo-проекта (workspace или отдельный бинарник — решить по ходу).
3. Поднять `rumqttd` локально (порт `1883`), проверить подключение MQTT-клиентом.
4. Подключить `home-automation-rs` к локальному брокеру, проверить чтение состояний и отправку команд по стандартным Z2M-топикам.
5. Зафиксировать результат smoke-теста и следующий шаг.

**Сделано:** создан этот журнал; ссылка на него добавлена в мастер-документ. Код и зависимости ещё не добавлялись.

**Следующий шаг:** установить Rust-тулчейн и инициализировать проект.

---

## 2026-12-19 — Запись 002. Ядро собрано и запущено локально

**Этап:** 0–1
**Статус:** готово

**Цель:** установить окружение, подтянуть актуальные версии `rumqttd` и `home-automation-rs`, встроить брокер в монолит и проверить связку end-to-end.

**Найденные версии:**
- `rumqttd` — **0.20.0** (crates.io, опубликован 2025-09-29; новее нет).
- `home-automation-rs` — не крейт с crates.io, а приложение с GitHub `scaraude/home-automation-rs`, default-ветка `deployment/raspberry-pi`, закреплён коммит `a3e0119d089cbcc454702d603503c771338f3bb0` (2026-07-05). Лицензия MIT. Требует Rust 1.83+.
- `rumqttc` (уже в зависимостях) — 0.25.1.

**Окружение:**
- Установлен Rust `1.100.1` (`stable-x86_64-pc-windows-gnu`) через rustup, профиль minimal.
- Для GNU-тулчейна понадобился MinGW-w64 (`dlltool.exe`): скачан WinLibs GCC 16.2.0 UCRT в `C:\Users\CNC-01\tools\mingw64`.
- В пользовательский `PATH` добавлены `%USERPROFILE%\.cargo\bin` и `C:\Users\CNC-01\tools\mingw64\bin`.
- Инициализирован git-репозиторий в корне, добавлен `.gitignore` (`target/`, `*.db*`, `.env*`).

**Структура:**
- Корневой `Cargo.toml` — workspace, участник `crates/home-automation-rs` (вендор upstream-снимка, профиль `release` перенесён в корень).
- `crates/home-automation-rs/src/broker.rs` — встроенный брокер `rumqttd` (фоновый поток, TCP v4, `127.0.0.1:1883` по умолчанию, адрес переопределяется `MQTT_LISTEN`).
- `crates/home-automation-rs/src/main.rs` — запускает встроенный брокер до подключения MQTT-клиента.
- `crates/home-automation-rs/src/system/storage.rs` — `libc::statvfs` обёрнут в `#[cfg(unix)]`; на не-Unix `/api/system/storage` возвращает ошибку (нужно только для локальной разработки на Windows).
- `crates/home-automation-rs/examples/mqtt_smoke.rs` — утилита `pub`/`sub` для дымовых проверок MQTT.

**Команды (запуск ядра из корня репозитория):**
```powershell
cargo run -p home-automation-rs
# опционально:
# $env:MQTT_LISTEN='127.0.0.1:1883'; $env:MQTT_BROKER='127.0.0.1'; $env:MQTT_PORT='1883'
# $env:HTTP_ADDR='127.0.0.1:8080'; $env:DB_PATH='data\home_automation.db'
```

**Результаты smoke-теста:**
- `/health` → `{"status":"ok"}`; брокер слушает `127.0.0.1:1883`, клиент `home-automation-rs` подключён и подписан на `zigbee2mqtt/#`.
- Публикация `zigbee2mqtt/smoke_sensor` (`temperature/humidity/battery/linkquality`) → устройство создано, `GET /api/sensors` возвращает `temp_humidity` с полями.
- Публикация `zigbee2mqtt/smoke_switch` (`state: OFF`) → `GET /api/devices/switches` показывает выключатель в состоянии `false`.
- Правило автоматизации (температура > 25 → включить `smoke_switch`) создано через `POST /api/automation/rules`; после публикации 26.0 °C подписчик получил `zigbee2mqtt/smoke_switch/set {"state":"ON"}`, в `/api/automation/logs` запись `success: true`, `trigger_count = 1`.

**Проблемы и решения:**
- `cargo check` падал на `dlltool.exe: program not found` → установлен MinGW-w64 (WinLibs).
- Upstream не собирался под Windows из-за `libc::statvfs` → cfg-заглушка для не-Unix.
- PowerShell съедает двойные кавычки в аргументах нативного exe → JSON в `mqtt_smoke` передаётся с экранированием `\"`.
- Тестовые данные (БД, логи) после проверки удалены; сервер остановлен.

**Следующий шаг:** подключить `zigbee2mqtt-rs` или перейти к этапу 2 (Zigbee/ESP32-C6); до этого — зафиксировать текущее состояние в git.

---

## 2026-12-19 — Запись 003. Гитигнор и первичный коммит

**Этап:** 0
**Статус:** готово локально (пуш заблокирован — не настроен remote)

**Цель:** настроить корректный `.gitignore`, чтобы в репозиторий не попадало лишнее, и зафиксировать исходное состояние ядра.

**Сделано:**
- Корневой `.gitignore`: `target/`, `data/`, `*.db*`, `*.log`, `.env*` (с исключениями для `.env.example` и `.env.deploy.example`), `node_modules/`, `.svelte-kit/`, `.vite/`, IDE/ОС-мусор, `deploy/`, `backups/`, `*.tar.gz`.
- Игнорируются метаданные upstream-крейта: `.agents/`, `.codex/`, `.claude/`, `.github/`, `AGENTS.md`, `CLAUDE.md`.
- Проверено через `git check-ignore`: `Cargo.lock`, lock-файлы фронтенда и шаблоны конфигов остаются в индексе; вложенный `.gitignore` upstream-крейта продолжает действовать.
- В первичный коммит попадает 197 файлов (docs, workspace, вендор `home-automation-rs`).

**Проблемы и решения:**
- Remote, `gh` и SSH-ключи на машине не найдены — push выполнить некуда; нужен URL удалённого репозитория и доступ.

**Следующий шаг:** добавить remote (`git remote add origin <url>`), выполнить `git push -u origin master`, затем этап 2 (Zigbee/ESP32-C6).

## 2026-12-19 — Запись 004. Установлен zigbee2mqtt-rs, проверено подключение к rumqttd

**Этап:** 2
**Статус:** в работе (нет Zigbee-адаптера)

**Цель:** собрать `chr4/zigbee2mqtt-rs` и подключить его к встроенному брокеру `home-automation-rs`.

**Сделано:**
- Установлен Rust 1.100.1 через rustup (профиль minimal, `aarch64-unknown-linux-gnu`); PATH добавлен в `~/.bashrc` и `~/.profile`.
- `chr4/zigbee2mqtt-rs` (main, коммит на 2026-12-12) склонирован в `~/zigbee2mqtt-rs`, собран `cargo build --release` → `target/release/zigbee2mqtt-rs` (2.1 МБ).
- Конфиг: `data/zigbee2mqtt/configuration.yaml` (в `.gitignore`) — `mqtt.server: 127.0.0.1:1883`, `base_topic: zigbee2mqtt` (как ждёт `home-automation-rs`), `serial.port: /dev/ttyACM0`, `adapter: auto`, `permit_join: false`, `homeassistant: false`.
- `home-automation-rs` собран в release.

**Команды и результаты:**
- Запуск ядра: `DB_PATH=data/home_automation.db ./target/release/home-automation-rs` (брокер `127.0.0.1:1883`, HTTP `127.0.0.1:8080`), `/health` → `{"status":"ok"}`.
- Запуск z2m: `cd data/zigbee2mqtt && ~/zigbee2mqtt-rs/target/release/zigbee2mqtt-rs -c configuration.yaml`.
- Лог z2m: `MQTT connected`, `MQTT subscribed`, `MQTT connected (base_topic=zigbee2mqtt)`; лог rumqttd: `incoming_connect{client_id="zigbee2mqtt-rs"}`, `subscribe{topic="zigbee2mqtt/#"}` — связка по MQTT работает.
- Далее z2m падает: `Serial port error: No such file or directory` — на устройстве нет `/dev/ttyACM*` и `/dev/ttyUSB*`.

**Проблемы и решения:**
- `apt-get install rustc cargo` недоступен (нет root) → rustup в домашний каталог.
- Расхождение с мастер-документом: актуальный `chr4/zigbee2mqtt-rs` — отдельный бинарник для Z-Stack (znp, CC2531/CC2652), без `ZigguratAdapter` и поддержки ESP32-C6/Ziggurat; интеграция в монолит и адаптер остаются задачей этапа 2.

**Следующий шаг:**
- Подключить Zigbee-координатор (Z-Stack USB-dongle по `/dev/ttyACM0`; при необходимости поправить `serial.port`/`adapter`), затем спарить устройства и проверить появление `zigbee2mqtt/bridge/devices` в `/api/sensors` и `/api/devices/switches`.

## 2026-12-19 — Запись 005. Аудит стыковки Ziggurat и zigbee2mqtt-rs

**Этап:** 2
**Статус:** в работе (исследование)

**Цель:** затянуть Ziggurat, сравнить протоколы и оценить, как срастить его с `zigbee2mqtt-rs`.

**Сделано:**
- Склонированы `zigpy/ziggurat` (`86662bd`) в `~/ziggurat` и референс `spinline/zhub` (`e523ec3`, хаб на Ziggurat с Z2M-топиками) в `~/zhub`.
- Проведён аудит, результат: `docs/ziggurat-adapter-audit.md` — сравнение ZNP/Z-Stack и Spinel/OpenThread RCP, таблица маппинга `CoordinatorEvent`/`ZnpHandle` → `ZigbeeNotification`/`send_aps_*`, требования к NVRAM/персистентности, объём работ и риски.
- Ключевые выводы: фактическая граница в z2m-rs — `src/coordinator/mod.rs` (трейта `Adapter` из мастер-документа нет); ZDO-запросы (ActiveEP/SimpleDesc/IEEE/NWK/Bind) придётся реализовать адаптеру поверх APS (образец — `zhub/src/zdo.rs`); нужна плата с OpenThread RCP (ESP32-C6), Z-Stack донгл не подойдёт; Ziggurat требует Rust ≥1.98 и git-зависимостей.

**Следующий шаг:**
- Реализовать абстракцию координатора в z2m-rs и модуль `coordinator/ziggurat` (radio + Nvram + маппинг событий + ZDO).

## 2026-12-19 — Запись 006. Дизайн-документ адаптера Z2M ↔ Ziggurat

**Этап:** 2
**Статус:** в работе (проектирование)

**Цель:** зафиксировать дизайн адаптера между `zigbee2mqtt-rs` и Ziggurat до начала кода.

**Сделано:**
- Создан `docs/z2m-ziggurat-adapter.md`: границы слоёв, трейт `Coordinator` и замена `ZnpHandle`, конфиг (`adapter: ziggurat`), модули `src/coordinator/ziggurat/*`, жизненный цикл стека и радио, маппинг событий/операций/ZDO, NVRAM-хранилище, надёжность, тестирование, этапы, открытые вопросы.
- В `docs/rust server idea.md` (§3.1) уточнена точка врезки и добавлена ссылка на новый документ.

**Следующий шаг:**
- Этап 1 из дизайна: трейт `Coordinator` + бэкенд ZNP без изменения поведения, затем зависимости Ziggurat и модуль `coordinator/ziggurat`.

## 2026-12-19 — Запись 007. Актуализация документации и первый push

**Этап:** 0–2
**Статус:** готово

**Цель:** привести мастер-документ и devlog в соответствие с фактами (z2m-rs, Ziggurat, аудит, дизайн адаптера) и запушить репозиторий.

**Сделано:**
- Мастер-документ обновлён до v0.8: §3.1 переписан под реальные возможности `zigbee2mqtt-rs` (Z2M-мост с собственным ZCL-кодеком, без JS-конвертеров на ~3000 устройств), Ziggurat на хосте, требования к NVRAM/счётчикам кадров, статус отдельного бинарника на этапе разработки.
- В таблице этапов devlog этап 2 переведён в «в работе».
- Добавлены `docs/ziggurat-adapter-audit.md` и `docs/z2m-ziggurat-adapter.md`.
- Изменения закоммичены и отправлены в `origin` (`git@github.com:neproger/ha_rust.git`).

**Следующий шаг:**
- Этап 1 дизайна адаптера: трейт `Coordinator` + бэкенд ZNP; затем зависимости Ziggurat и `coordinator/ziggurat`.

## 2026-12-19 — Запись 008. Аудит точки интеграции с конвертерами на ~3К устройств

**Этап:** 2
**Статус:** в работе (выбор архитектуры)

**Цель:** найти точку стыковки Ziggurat и Z2M, сохранив каталог конвертеров на ~3–5 тыс. устройств и не эмулируя проприетарные координаторы.

**Сделано:**
- Установлено, что `chr4/zigbee2mqtt-rs` не содержит конвертеров (10 кластеров в Rust, без Exposes-базы) и не закрывает требование «3К устройств».
- Найден `PriZZZrak/z2m-rs` (`3e99c85`): Rust-порт upstream zigbee2mqtt 2.14.4 + herdsman 11.3.0, upstream JS-конвертеры (4739 определений, 5190 ключей) в QuickJS (`quickjs-oxide`), без Node.js; лицензия GPL-3.0-only; из адаптеров реализован только Z-Stack.
- Найден `zhub` с каталогом ~2142 базовых профилей + ограниченный AST-компилятор (Apache-2.0; референс и резервный Zigbee-демон на Ziggurat).
- Аудит записан в `docs/zigbee-integration-audit.md`: сравнение 6 вариантов, рекомендуемая точка — адаптер `zigbee-herdsman` (`ControllerRuntimeAdapter`/`ControllerAdapter`) в `z2m-rs`, маппинг на Ziggurat, оценка работ, риски (GPL, зрелость, формат ZDO Value, RCP-железо).
- Старые дизайны под `chr4` (`docs/z2m-ziggurat-adapter.md`, `docs/ziggurat-adapter-audit.md`) помечены как исторические; мастер-документ §3.1 обновлён.

**Следующий шаг:**
- P0: собрать `z2m-rs` в этом окружении и проверить работу MQTT/конвертеров без радио; затем скелет `adapter/ziggurat` (старт сети, события, ZCL).

## 2026-12-19 — Запись 009. Замена chr4/zigbee2mqtt-rs на PriZZZrak/z2m-rs

**Этап:** 2
**Статус:** в работе (нет Zigbee-радио)

**Цель:** убрать старый `chr4/zigbee2mqtt-rs` без конвертеров и подтянуть Rust-порт upstream Z2M с каталогом устройств.

**Сделано:**
- Удалён `~/zigbee2mqtt-rs` (chr4) и старый бинарник.
- `PriZZZrak/z2m-rs` (`3e99c85`) склонирован в `~/z2m-rs`, собран: `cargo build --release -p z2m-rs` → `~/z2m-rs/target/release/z2m-rs` (сборка ~3 мин 19 с на устройстве).
- Конфиг `data/zigbee2mqtt/configuration.yaml` переписан под схему upstream z2m: `mqtt.server: mqtt://127.0.0.1:1883`, `base_topic: zigbee2mqtt`, `serial.port: /dev/ttyACM0`, `adapter: zstack`, `baudrate: 115200`, `permit_join: false`, `frontend.enabled: false`.
- Подготовлены зависимости конвертеров в `data/` (gitignored):
  - `data/z2m-artifact/` — `manifest.json`, `index.z2idx1`, `graph.json` из Release `converter-vz2hc-26.139.0-zh-11.3.0-abi1-r2` + `dist/` из npm-пакета `zigbee-herdsman-converters@26.139.0` (37 shared-файлов совпали по sha256 с манифестом);
  - `data/z2m-herdsman/` — npm-пакет `zigbee-herdsman@11.3.0`.
- Smoke-запуск с брокером `home-automation-rs`:
  - конфиг проходит валидацию, `Starting Zigbee2MQTT version 0.1.3`, `Starting zigbee-herdsman (11.3.0)`;
  - ленивый рантайм конвертеров инициализирован: `Lazy converter runtime enabled` (0 paired devices);
  - затем ожидаемое `Error while starting zigbee-herdsman: No such file or directory` — нет `/dev/ttyACM0` (радио отсутствует). MQTT-подключение в этом z2m-rs происходит после старта herdsman, поэтому без адаптера не проверялось.

**Команды запуска z2m-rs:**
```bash
cd ~/ha_rust
ZIGBEE2MQTT_DATA="$PWD/data/zigbee2mqtt" \
Z2M_CONVERTER_LAZY=1 Z2M_CONVERTER_TRANSPORT=endpoint \
Z2M_CONVERTER_ARTIFACT_DIR="$PWD/data/z2m-artifact" \
Z2M_CONVERTER_HERDSMAN_DIR="$PWD/data/z2m-herdsman" \
Z2M_CONVERTER_CACHE_DIR="$PWD/data/z2m-state/cache" \
Z2M_CONVERTER_RUNTIME_DIR="$PWD/data/z2m-state/runtime" \
Z2M_CONVERTER_FETCH=file Z2M_CONVERTER_ALLOW_NETWORK=0 \
../z2m-rs/target/release/z2m-rs
```
Для загрузки модулей устройств по требованию — `Z2M_CONVERTER_FETCH=https` и `Z2M_CONVERTER_ALLOW_NETWORK=1` (Release-артефакты).

**Проблемы и решения:**
- В Release нет shared-дерева конвертеров, только плоские модули; shared-файлы (37 шт.) взяты из npm-пакета `zigbee-herdsman-converters@26.139.0` и прошли проверку хешей манифеста.
- Без `database.db` ленивый рантайм конвертеров отключался; создан пустой `data/zigbee2mqtt/database.db` (дальше его ведёт сам мост).
- Статус проекта `z2m-rs`: GPL-3.0-only, из адаптеров только Z-Stack; для Ziggurat нужен `adapter/ziggurat` (см. `docs/zigbee-integration-audit.md`).

**Следующий шаг:**
- Адаптер Ziggurat под `ControllerRuntimeAdapter`/`ControllerAdapter` в `zigbee-apiarist` (P1–P3 из аудита); после появления RCP-радио — интервью и проверка устройств.

## 2026-12-19 — Запись 010. Точка подключения Ziggurat к z2m-rs

**Этап:** 2
**Статус:** в работе (проектирование)

**Цель:** зафиксировать конкретную точку врезки Ziggurat в `PriZZZrak/z2m-rs` на уровне кода и API.

**Сделано:**
- Создан `docs/z2m-rs-ziggurat-seam.md`: точные файлы/трейты (`ControllerRuntimeAdapter`, `ControllerAdapter`, `GreenPowerAdapter`, `TouchlinkAdapter`, события `ControllerAdapterEvent`), маппинг на Ziggurat (`send_aps_unicast`, `ZigbeeNotification`, `Nvram`), правки `zigbee.rs`/`settings.schema.json`/`Cargo.toml`.
- Найдены готовые части, которые не нужно писать заново: `Frame::to_buffer`, `Header::from_buffer`, `BuffaloZdo::build_request`/`try_read_response`, `Waitress`-матчинг, `ZclPayload`.
- Уточнено поведение Ziggurat при `Application::default()`: passthrough ZCL/ZDO, входящие ZDO-ответы и `Device_annce` (0x0013) приходят через `ReceivedApsCommand`; `Device_annce` не превращается в `Notification::DeviceJoined` — адаптер должен эмитить `ZdoResponse`, как ZNP `endDeviceAnnceInd`.
- Проверка ответа на вопрос «подключён ли z2m к home-automation-rs»: нет, без радио z2m-rs падает на старте herdsman до MQTT; конфиг и конвертеры готовы.

**Следующий шаг:**
- Реализовать P1–P3 из `docs/z2m-rs-ziggurat-seam.md` в форке `~/z2m-rs` (`adapter/ziggurat`), затем тесты с fake/in-memory транспортом и железо.

## Шаблон записи

```markdown
## YYYY-MM-DD — Запись NNN. Краткое название

**Этап:** N
**Статус:** план / в работе / готово / отложено / заблокировано

**Цель:**

**Сделано:**
- ...

**Команды и результаты:**
- `команда` — результат

**Проблемы и решения:**
- ...

**Следующий шаг:**
- ...
```
