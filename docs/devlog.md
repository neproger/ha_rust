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
| 2 | Zigbee: `zigbee2mqtt-rs` + `ZigguratAdapter` + ESP32-C6 RCP | в работе (MVP подтверждён на железе: спаривание, интервью, кнопки, дисплей-роутер, рестарт; идёт доводка до релиза по `docs/zigbee-release-plan.md`) |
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

## 2026-12-19 — Запись 011. Прошивка ESP32-C6 (Ziggurat RCP) собрана и залита

**Этап:** 2
**Статус:** в работе (радио прошито, адаптера в z2m-rs ещё нет)

**Цель:** подготовить всё для прошивки ESP32-C6 и залить RCP-прошивку.

**Сделано:**
- Выяснено: готового бинарника для ESP32-C6 у Ziggurat нет (Releases пусты, CI собирает только EFR32MG24). Прошивка собирается из `zigpy/ziggurat` (`86662bd`) → `firmwares/esp32-c6` (OpenThread RCP + встроенный Rust-стек `ziggurat-ot`, vendor-Spinel `0x3D5A`, пропатчен вывод в USB-Serial-JTAG).
- Клонирован `ziggurat` в `esp32/ziggurat` (в `.gitignore`), создан `esp32/build.ps1` — PowerShell-порт `build.sh`: сборка `ziggurat-ot` под `riscv32imac-unknown-none-elf`, сборка локального компонента `openthread` из установленного ESP-IDF v6.1 с патчами, `idf.py build`, опционально `-Port` для прошивки.
- Сборка прошла, бинарник `esp32/ziggurat/firmwares/esp32-c6/build/ziggurat_rcp.bin` (751 936 Б, 64% factory-раздела свободно).
- Прошито на COM3: ESP32-C6FH4 (rev v0.2), USB-Serial/JTAG, MAC `98:88:e0:71:b0:b8`; bootloader, partition table и приложение записаны, хеши проверены.

**Следующий шаг:**
- Проверить Spinel-канал с хоста и подключить `ZigguratAdapter` в `z2m-rs` (P1–P3 из `docs/z2m-rs-ziggurat-seam.md`).

## 2026-12-19 — Запись 012. Проверка Ziggurat на C6 и обзор форков/альтернатив

**Этап:** 2
**Статус:** в работе

**Цель:** убедиться, что прошитый ESP32-C6 работает с Ziggurat на хосте, и проверить, нет ли более зрелых форков/альтернатив.

**Сделано:**
- Собран `ziggurat-server` из `esp32/ziggurat` (локально в игнорируемом клоне добавлен `#[cfg(unix)]` для `UnixListener`, иначе не собирается под Windows).
- Запуск `ziggurat.exe --device COM3 --flow-control none --listen 127.0.0.1:9999`: Spinel-рукопожатие прошло (сервер дождался `phy.hw_eui64()` от RCP и поднял WebSocket-сервер на 127.0.0.1:9999). Сеть не создавалась, устройства не спаривались — радио и базовый Spinel проверены только до handshake.
- Обзор: у `zigpy/ziggurat` 7 форков, все 0 звёзд и личные (yara-blue, Leo2442926161, tube0013, danielstena, zigpy-review-bot, KiwiHC16, t3hk0d3; у t3hk0d3 — спайки Zigbee border router), upstream активен (81★, коммиты 07–14.12.2026, входит в ZHA с HA 2026.7). У `PriZZZrak/z2m-rs` форков 0 (4★, GPL-3.0, активен до 18.12.2026).
- Альтернативы: `spinline/zhub` (на Ziggurat, один Rust-бинарник: web UI, Z2M-совместимый MQTT, Matter bridge, ~2,1К профилей через AST-компилятор, Linux-релизы, beta, 5★); `Nerivec/zigbee-on-host` (TypeScript-стек на хосте, 71★, интеграция в upstream Z2M через адаптер `zoh`). Вывод: форки Ziggurat не дают преимуществ; upstream — основной, а zhub/zigbee-on-host — варианты другого класса (готовый шлюз / JS-стек), тогда как z2m-rs остаётся единственным Rust-мостом с полным каталогом JS-конвертеров (~4,7К устройств).

**Следующий шаг:**
- Подключить `ZigguratAdapter` в `z2m-rs` (P1–P3), затем спарить устройство и проверить интервью/чтение/управление.

## 2026-12-19 — Запись 013. `zhub` зафиксирован как план Б

**Этап:** 2
**Статус:** в работе

**Цель:** зафиксировать находку `spinline/zhub` как резервный путь и не потерять её.

**Сделано:**
- В `docs/zigbee-integration-audit.md` добавлен §3.1 «План Б: zhub как готовый Zigbee-демон»: что это (отдельный Apache-2.0 шлюз на Ziggurat, свой UI, Z2M-совместимый MQTT, Matter bridge, ~2142 скомпилированных AST-профиля, Linux, beta), чем отличается от плана A (`z2m-rs` + QuickJS-конвертеры), когда переключаться, как проверить на C6/rumqttd и риски.
- В мастер-док §3.1 добавлена короткая отсылка к плану Б.
- План A без изменений: следующий шаг — P1 (скелет адаптера `adapter/ziggurat` в `z2m-rs`).

**Следующий шаг:**
- Собрать/подготовить `z2m-rs` в этом окружении и приступить к P1–P3 из `docs/z2m-rs-ziggurat-seam.md`.

## 2026-12-19 — Запись 014. P1–P3: адаптер Ziggurat в z2m-rs и проверка на C6

**Этап:** 2
**Статус:** в работе (адаптер стартует на железе, устройства не спаривались)

**Цель:** начать план A — реализовать шов `docs/z2m-rs-ziggurat-seam.md` в локальном форке `z2m-rs`.

**Где:** `C:\Users\ASUS\z2m-rs` (клон `PriZZZrak/z2m-rs` `3e99c85`, изменения пока локальные, не закоммичены; в репозитории `ha_rust` не отслеживаются).

**Сделано:**
- `crates/zigbee-apiarist/src/adapter/ziggurat/`:
  - `nvram.rs` — `FileNvram`: JSON-файл `ziggurat-network.json`, атомарная запись (tmp → fsync → rename), сериализация/парсинг всех `Persisted`, durable `commit`/`erase`, уведомления стекà (ChannelChanged/UpdateIdChanged/PanIdChanged и т.п.);
  - `runtime_adapter.rs` — `ZigguratRuntimeAdapter`/`ZigguratConfig`: открытие serial через `tokio-serial`, `SpinelPhy::run_link`, `phy.hw_eui64()`, `Ziggurat::new` + `FileNvram`, автосоздание сети из `NetworkOptions` (15 обязательных записей `Persisted`), `start()` → `Reset`/`Restored`/`Resumed`, `stop()`, `permit_join` (`open_network` / unicast ZDO), кэш параметров сети, `FileNvram` в `data/ziggurat-network.json`;
  - P2/P3: `send_zcl_frame_to_endpoint/group/all`, `wait_for_zcl`/`cancel_wait` на `Waitress` с той же таблицей матчинга, что у Z-Stack; `send_zdo` (добавление ZDO TSN к payload, ожидание ответа по `(response_cluster, tsn)`, таймаут 10 с), приём `ReceivedApsCommand` → `ZclPayload`/`ZdoResponse` (срез TSN, `BuffaloZdo::try_read_response`), `DeviceJoined`/`DeviceLeave` (rejoin=true игнорируется), `sleepy`-кэш; self-ZDO `ACTIVE_ENDPOINTS_REQUEST` к координатору (nwk 0) отвечает локально пустым списком; backup/reset/install code/GP/Touchlink — явный `Err("unsupported")`.
- Зависимости: `ziggurat-driver/phy/phy-spinel` (git rev `86662bd`), `tokio-serial 5.5`, `embedded-io-adapters 0.7`.
- `zigbee.rs`: `serial.adapter: ziggurat` проходит проверку и создаёт `ZigguratRuntimeAdapter`; ветка Z-Stack не тронута. В `settings.schema.json` добавлен `"ziggurat"` в `serial.adapter.enum`.
- Сборка: `cargo check -p zigbee-apiarist` и `-p z2m-rs` проходят.
- Smoke на железе (C6, COM3, прошивка из записи 011), пример `crates/zigbee-apiarist/examples/ziggurat_smoke.rs`:
  - первый старт: `Reset`, сеть pan 6754 / ext pan `0xdddddddddddddddd` / канал 11, IEEE координатора `0x9888e0fffe71b0b8`;
  - повторный старт: `Restored` из `ziggurat-network.json`;
  - `Controller::start()` из z2m-rs: `Restored`, координатор создан в `database.db` (nwk=0, endpoints=0), `permit_join(0)` и `controller.stop()` — без ошибок.

**Проблемы и решения:**
- `AdapterFuture`/`GreenPowerFuture` — приватные алиасы, в реализациях использован публичный `ControllerFuture`.
- `frame.cluster.ID` в этой ревизии `u32` — приведение к `u16`.
- ZDO в Ziggurat приходит/уходит с TSN в ASDU: адаптер добавляет TSN к payload запроса и срезает перед `BuffaloZdo::try_read_response`.
- Координаторский `updateActiveEndpoints` шлёт ZDO на свой nwk 0, а Ziggurat игнорирует собственные пакеты — self-запрос обработан локально.

**Следующий шаг:**
- Спаривание реального устройства на C6 (permit_join 254), интервью, read/write по ZCL, проверить ZDO-ответы на фикстурах; затем P4 (reconnect/durable counters) и P5 (набор датчик/лампа/розетка/пульт/Tuya).

## 2026-12-19 — Запись 015. Полный стек запущен: home-automation-rs + z2m-rs (Ziggurat) + C6, готово к спариванию

**Этап:** 2
**Статус:** в работе (ждём физическое устройство для спаривания)

**Цель:** довести стенд до состояния, когда устройство можно спарить из дашборда `home-automation-rs`.

**Сделано:**
- Собран фронтенд `home-automation-rs` (`npm install && npm run build` → `crates/home-automation-rs/static/`), бэкенд запущен из `crates/home-automation-rs` (чтобы `static/` резолвился) на `0.0.0.0:8080`, БД `data/home_automation.db`, встроенный `rumqttd` на `127.0.0.1:1883`.
- Собраны артефакты конвертеров в `data/` (gitignored):
  - `data/z2m-artifact/` — `manifest.json`, `index.z2idx1`, `index.json`, `graph.json` из Release `converter-vz2hc-26.139.0-zh-11.3.0-abi1-r2` + shared `dist/` из npm `zigbee-herdsman-converters@26.139.0` (42 файла);
  - `data/z2m-herdsman/` — `dist/` и `package.json` из npm `zigbee-herdsman@11.3.0`.
- `z2m-rs` (debug, `C:\Users\ASUS\z2m-rs\target\debug\z2m-rs.exe`) запущен с `data/zigbee2mqtt/configuration.yaml` (`serial.adapter: ziggurat`, `port: COM3`, `baudrate: 460800`, `rtscts: false`, pan 6754, канал 11), `Z2M_CONVERTER_LAZY=1`, `TRANSPORT=endpoint`, `FETCH=https`, `ALLOW_NETWORK=1`, `Z2M_ONBOARD_NO_SERVER=1`.
- Фиксы под Windows в локальном форке `z2m-rs`:
  - `converter-artifact/src/{cache,lazy}.rs` — `sync_dir`/`sync_directory` на Windows no-op (нельзя fsync директорию);
  - `converter-runtime/src/lib.rs` — пути `__root`/`__herdsmanRoot` для JS-loader нормализуются в `C:/...` без `\\?\` (иначе `\\?\C:\.../dist/...` не резолвится Windows);
  - `converter-runtime/assets/bootstrap.js` — диагностический `__log` при ошибке загрузки `dist/index.js`.
- Лог `z2m-rs`: `Lazy converter runtime enabled`, `zigbee-herdsman started (restored)`, координатор `type: ziggurat`, `Zigbee2MQTT started!`.
- Проверка кнопки дашборда: `POST /api/zigbee/permit_join {"value":true,"time":180}` → `home-automation-rs` опубликовал `zigbee2mqtt/bridge/request/permit_join` → `z2m-rs` ответил `Zigbee: allowing new devices to join.` (вызван `adapter.permit_join` → `stack.open_network`).

**Следующий шаг:**
- Спарить реальное Zigbee-устройство, проверить join/interview/топики в дашборде и ZCL read/write.

## 2026-12-19 — Запись 016. Устройства больше не уходят из сети; кнопки и дисплей видны в UI

**Этап:** 2
**Статус:** готово (базовое спаривание)

**Цель:** найти причину автоматического Leave/redjoin и сделать спаренные устройства видимыми в дашборде.

**Сделано:**
- Трассировка Ziggurat (`RUST_LOG=ziggurat_driver::zigbee_stack::mac=trace`) показала: Туя, Sonoff и C6-дисплей сами шлют NWK Leave (`rejoin: false`) через 5–22 с после join. Перед этим они раз в 5 с шлют ZDO `NodeDescReq` (0x0002), а Sonoff ещё `MatchDescReq` (0x0006), и не получают ответа.
- Причина: Ziggurat при пустом `Application` работает в `passthrough_zcl_zdo` и передаёт ZDO-запросы клиенту, а адаптер их игнорировал. В `z2m-rs/crates/zigbee-apiarist/src/adapter/ziggurat/runtime_adapter.rs` добавлены ответы координатора на `NodeDescReq`, `PowerDescReq`, `SimpleDescReq`, `ActiveEpReq`, `MatchDescReq`, `NwkAddrReq`, `IeeeAddrReq` (отправка через `stack.send_aps_unicast`, для sleepy — через indirect queue).
- После фикса все три устройства (SNZB-01P, TS0041, ESP32C6-DISPLAY) остаются в сети без уходов (проверено >3 мин).
- `home-automation-rs`: разбор retained `zigbee2mqtt/bridge/devices` (создание/обновление записей в SQLite: Router → `router`, EndDevice с expose `action` → `commander/switch`, сенсоры по exposes); сообщение с `action` теперь тоже определяет capability. В `/api/network/topology` и `/api/devices/switches` появились все 4 устройства (координатор, дисплей, две кнопки).
- Перезапущены `z2m-rs` (PID 2792) и `home-automation-rs` (PID 23384); MQTT после рестарта бэкенда переподключился.

**Проблемы и решения:**
- Кнопки отображались как Commander/Switch (временное решение) — после нажатий в UI z2m логировал `No converter available for 'state'`. Исправлено: добавлен `CommanderType::Button`, кнопки определяются по expose `action`, `/api/devices/buttons` отдаёт кнопки отдельно, `/api/devices/switches` — только реальные переключатели; во фронтенде добавлена `ButtonCard.svelte` (без toggle, с live-обновлением `last_seen`/батареи через `device_state`), action логируется в бэкенде (`Received button action`).
- Дисплей не поддержан конвертером z2m (`ESP32C6-DISPLAY`), поэтому его данные не публикуются, но запись устройства и нода в топологии есть.
- `cargo test -p zigbee-apiarist --lib` на Windows не собирается из-за unix-only `SerialPort::pair` в чужих тестах; добавленный юнит-тест ZDO-ответов компилируется в составе бинарника, но не запускался.

**Следующий шаг:**
- Поддержка button/action в `home-automation-rs` (события нажатий, автоматизации) и внешний конвертер для ESP32C6-DISPLAY при необходимости.

## 2026-12-19 — Запись 017. Zigbee-срез подтверждён на железе; план до релиза

**Этап:** 2
**Статус:** MVP готов, идёт доводка до релиза

**Цель:** зафиксировать работоспособность стека и определить путь до релизного состояния.

**Сделано:**
- Успешно спарены и стабильно работают в одной сети: Sonoff SNZB-01P, Tuya TS0041, ESP32C6-DISPLAY (Router). Устройства не уходят из сети после фикса ZDO-ответов адаптера.
- Нажатия кнопок доходят до z2m и `home-automation-rs`, обновляют `last_seen`/батарею/LQI в UI.
- Кнопки вынесены в отдельный тип `button`: `/api/devices/buttons`, карточки в Commander без переключателя; z2m больше не получает бессмысленный `state` от UI.
- Создан `docs/zigbee-release-plan.md`: критерии релиза и этапы R0–R5 (эксплуатация/скрипты, кнопки и события действий, дисплей, топология/персистентность, тесты/гигиена).
- Мастер-документ `docs/rust server idea.md` обновлён: зафиксированы ZDO-ответчик адаптера, модель устройств из `bridge/devices`, проверенные устройства и ссылка на план релиза.

**Проблемы и решения:**
- `bridge/devices` — retained-топик; бэкенд теперь обрабатывает его при старте и при изменениях, поэтому дисплей и кнопки появляются в UI даже без собственных MQTT-сообщений.
- Рестарт `home-automation-rs` роняет встроенный `rumqttd`; `z2m-rs` переподключается сам, но с задержкой (backoff). Нужно учесть в скриптах запуска/рестарта (сначала backend, потом z2m-rs).
- Удаление старых прошитых/непрошитых артефактов и Windows-тесты `z2m-rs` остаются в R5.

**Следующий шаг:**
- R1: скрипты запуска/остановки/статуса стека, проверка рестарта без переспаривания; затем R2 (последнее действие кнопки + WebSocket).

## 2026-12-19 — Запись 018. R1: скрипты запуска и рестарт стека без переспаривания

**Этап:** 2
**Статус:** R1 частично готов; найден и исправлен баг рестарта z2m-rs

**Цель:** научиться поднимать/останавливать стек одной командой и проверить рестарт без потери спаренных устройств.

**Сделано:**
- Добавлены `scripts/start-stack.ps1`, `scripts/stop-stack.ps1`, `scripts/status-stack.ps1`:
  backend поднимается первым и ждётся `/health`, затем z2m-rs; логи предыдущего запуска ротируются в `*.prev.log`; env-переменные z2m выставляются в скрипте (`RUST_LOG=ziggurat_driver=info`).
- Полный тест `stop-stack.ps1` → `start-stack.ps1`: `home-automation-rs` PID 9148, `z2m-rs` PID 9300, `/health` 200, в SQLite 4 устройства (координатор, дисплей, две кнопки). После рестарта z2m: `zigbee-herdsman started (restored)`, `Prepared 2 converter runtime definition(s)`, `Currently 3 devices are joined`, кнопки распознаны как SNZB-01P и TS0041 — переспаривание не требуется.
- Найден и исправлен баг холодного/тёплого рестарта z2m-rs (проявлялся, только когда устройства уже в БД):
  - `converter/dispatcher.rs`: `prepare_external()` пропускал внешние конвертеры только если пусты и `external_paths`, и `external_roots`, и `external_path`; но `external_roots` всегда содержит `data/zigbee2mqtt/external_converters`, из-за чего JS-загрузчик пытался прочитать пустой путь (`read : path is outside the converter sandbox`) и `rebuild_registry` падал → все устройства оставались `Not supported`. Теперь проверяются только фактические внешние модули (`external_paths`/`external_path`).
  - `converter-runtime/assets/bootstrap.js`: при отсутствии `spec.file` для неизвестной модели пытался прочитать каталог (`dist/devices` → access denied); теперь сразу бросает `definition not found`.
  - После фикса при рестарте кнопки получают свои определения, дисплей корректно `Not supported`.
- В `scripts/*` health/API проверки используют `127.0.0.1` (в PowerShell `localhost` уходит в IPv6 `::1`, backend слушает IPv4 `0.0.0.0`).

**Проблемы и решения:**
- `POST /api/network/refresh` публикует networkmap-запрос, но z2m падает на `Failed to execute LQI for 'Coordinator'`: адаптер не отвечает на self-ZDO `Mgmt_Lqi_Req`/`Mgmt_Rtg_Req` (Ziggurat игнорирует looped-back кадры). Нужно синтезировать ответ из таблицы соседей Ziggurat либо не запрашивать LQI координатора — вынесено в R4.
- Рестарт только backend по-прежнему перезапускает встроенный брокер и z2m переподключается с backoff; в R1 остаётся уменьшить это окно.

**Следующий шаг:**
- R4: networkmap/LQI координатора и топология; R2: последнее действие кнопки.

## 2026-12-19 — Запись 019. R4: networkmap/LQI координатора и рёбра топологии

**Этап:** 2
**Статус:** R4 в работе (топология строится)

**Цель:** починить сетевую карту в существующем UI (`/api/network/refresh`) без параллельного API.

**Сделано:**
- В адаптере Ziggurat (`runtime_adapter.rs`) self-ZDO запросы к координатору теперь отвечают на:
  - `LQI_TABLE_REQUEST` (0x0031) — таблица соседей из `stack.state.core.nib.neighbors` (eui64, nwk, deviceType, rxOnWhenIdle, relationship, depth, lqi);
  - `ROUTING_TABLE_REQUEST` (0x0032) — из `nib.routing`.
  Раньше оба возвращали `not supported`, из-за чего network scan падал на `Failed to execute LQI for 'Coordinator'`.
- Проверено: `POST /api/network/refresh` → `Network scan finished`; `LQI succeeded` и `Routing table succeeded` для дисплея и координатора; backend обработал retained networkmap, оба кнопки получили `parent_device_id` координатора, в `/api/network/topology` 2 ребра. После рестарта z2m-rs топология сохраняется в SQLite backend.
- Отладочный `log_namespaced_levels` из `configuration.yaml` убран обратно.

**Проблемы и решения:**
- Дисплей-роутер в networkmap без parent (`parent_device_id: null`): его LQI-ответ не даёт связи с координатором. Для current UI это не блокирует отображение, вынесено в R4.
- Осталось в R4: backup/restore NVRAM/БД, удаление/переименование/цвет устройств.

**Следующий шаг:**
- R2: последнее действие кнопки (single/double/hold) в API/UI и событие для автоматизаций; либо R5: тесты.

## 2026-12-19 — Запись 020. R2: последнее действие кнопки в существующем UI и событиях

**Этап:** 2
**Статус:** R2 почти готов (нужна проверка физическим нажатием)

**Сделано (в существующем `home-automation-rs`, без параллельного HA):**
- SQLite: таблица `button_actions (device_id PK, action, timestamp)` в `db/schema.rs`; методы `record_button_action`/`get_button_action` в `db/queries/button.rs`.
- `handle_device_message` записывает `action` и публикует новое событие шины `SystemEvent::ButtonAction` (`button_action`), WSS его транслирует клиентам.
- `/api/devices/buttons` теперь возвращает `last_action` и `last_action_at`.
- Фронтенд: `ButtonDevice` + `fetchButtons` парсят новые поля; `buttonActionsMemory` обновляется из `button_action`; `ButtonCard.svelte` показывает `Last action: <action> <time ago>` и обновляется без перезагрузки.
- Бэкенд и фронтенд пересобраны, стек перезапущен: backend PID 17728, z2m-rs PID 10296, health OK, топология (2 ребра) сохранилась.

**Проблемы и решения:**
- Проверка через тестовый MQTT-publish из Python не удалась (брокер закрывает соединение с самописным клиентом) — проверяем физическим нажатием кнопки.
- Триггер автоматизации по `action` пока не добавлен (существующие автоматизации опираются на sensor/switch); при необходимости — отдельный шаг.

**Следующий шаг:**
- Проверить нажатие кнопки → `Last action` в UI; затем R5 (тесты, патчи форка) и оставшиеся пункты R4.

## 2026-12-19 — Запись 021. R5: тесты, Windows-сборка тестов z2m-rs, smoke и фиксация форка

**Этап:** 2
**Статус:** R5 в работе

**Сделано:**
- `cargo test -p home-automation-rs`: 153 passed (добавлен тест `button_actions`).
- В `z2m-rs` модули тестов, использующие unix-only `serial2_tokio::SerialPort::pair` (`adapter/transport.rs`, `z_stack/adapter/{manager,z_stack_adapter}.rs`, `z_stack/znp/znp.rs`), помечены `#[cfg(all(test, unix))]`; после этого `cargo test -p zigbee-apiarist --lib adapter::ziggurat` собирается и проходит на Windows — тест ZDO-ответов `answers_coordinator_descriptor_requests` ok.
- Добавлен `scripts/smoke-test.ps1`: health, процессы, 4 устройства, координатор, `/api/devices/buttons` и `/api/devices/switches`, восстановление сети z2m. Прогон: 8/8 PASS.
- Создан `docs/z2m-rs-fork-changes.md` — перечень локальных изменений форка `z2m-rs` (адаптер Ziggurat, Windows-фиксы, lazy-конвертеры, тесты).

**Проблемы и решения:**
- Внешний Python-клиент MQTT не подходит для проверки (брокер рвёт соединение с самописным CONNECT); для smoke используются HTTP API и логи.
- Остаётся в R5: границы безопасности (backend 0.0.0.0:8080 и MQTT 127.0.0.1:1883 без auth), при необходимости — upstream-патч/лицензии.

**Следующий шаг:**
- R4: backup/restore NVRAM и SQLite, удаление/переименование/цвет; затем R3 (дисплей) и опционально R2 (автоматизации по action).

## 2026-12-19 — Запись 022. Оценка FruitieX/homectl поверх MQTT-моста z2m-rs

**Этап:** 3 (выбор ядра умного дома)
**Статус:** homectl проверен на живом стеке; `home-automation-rs` заморожен как fallback/брокер

**Цель:** проверить, подходит ли `homectl` (Rust, Zigbee2MQTT-профиль, встроенный JS) как замена тонкому UI/автоматизациям `home-automation-rs`, не ломая рабочий Zigbee-срез.

**Сделано:**
- `FruitieX/homectl` (`be3e052`, v0.9.5) склонирован в `third_party/homectl` (каталог в `.gitignore`). Собраны `homectl-server`, `script-worker` и UI (`npm run build` в `third_party/homectl/ui`; предупреждение Node 20 против `>=22.12` сборке не помешало).
- Windows-фиксы (локально в `third_party/homectl`, см. `docs/homectl-local-fixes.md`):
  - `server/src/main.rs`: SIGTERM-обработчик `tokio::signal::unix` обёрнут в `#[cfg(unix)]`;
  - `server/src/main.rs`: запуск сервера вынесен в поток со стеком 8 МиБ (Boa-парсер рекурсивный, на Windows главный поток 1 МиБ — stack overflow при загрузке v2-рутины);
  - `server/src/bin/script-worker.rs`: воркер тоже запускается в потоке со стеком 8 МиБ (иначе stack overflow при первом же JS-вызове).
- homectl запущен из `data/homectl` на порту `45289` с `DATABASE_URL=sqlite://C:/Users/ASUS/ha_rust/data/homectl/homectl.db?mode=rwc`, `HOMECTL_UI_DIST_DIR=third_party/homectl/ui/dist`; `/health/ready` — 200, UI отдаётся.
- MQTT-интеграция создана через API:
  `plugin: "mqtt"`, `mode: "zigbee2mqtt"`, `host: "127.0.0.1"`, `port: 1883`, `zigbee2mqtt_base_topic: "zigbee2mqtt"`, **`sensor_value_fields: ["/action"]`, `sensor_value_mode: "first"`**.
  Без `sensor_value_fields` события `action` от кнопок молча отбрасываются (`decode` требует `state` ON/OFF или явное sensor-поле) — это обязательный шаг настройки.
- Проверено: `bridge/devices` кэшируется (2 кнопки; координатор и дисплей без Z2M-определения отфильтрованы), после рестарта устройства и кэш поднимаются из SQLite, `bridge_devices: "live"`. MQTT-сообщения `zigbee2mqtt/<ieee>` с `action: "single"/"double"` дают устройства `Sensor {value: "single"/"double"}` в `/api/v1/devices`.
- Проверена v2-рутина: trigger `report` по `field: "/action"` + условие `/value eq "single"` + JS-шаг `run_script` с `api.actions.setPower` на тестовое dummy-устройство. После `single` в `/api/v1/config/routine-history` появляется `v2_run` с `dispatched` шагом `a1/0`, dummy-лампа переключается в `power: true`. Retained `action` при рестарте не проигрывается (история рутин не растёт).
- `home-automation-rs` не менялся и продолжает работать на `8080` (брокер `127.0.0.1:1883`, z2m-rs, 4 устройства, топология 2 ребра).

**Проблемы и решения:**
- В debug-сборке первый JS-вызов может не уложиться в 200 мс бюджета воркера (холодный старт Boa/процесса) — воркер убивается и заменяется. Собрана release-сборка (`cargo build --release --bin homectl-server --bin script-worker`, 7m35s); на ней холодный JS-вызов в той же рутине сразу прошёл в бюджет и вернул `dispatched`. homectl сейчас запущен из `target/release`.
- Брокер всё ещё встроен в замороженный `home-automation-rs`; для вывода homectl в основной UI нужно вынести `rumqttd` в отдельный процесс/сервис.
- Физическое нажатие кнопки проверено ранее на старом бэкенде; в homectl пока проверен эквивалентный MQTT-publish. Нужна финальная проверка физическим нажатием.
- Тестовые артефакты оценки (рутина `button_single_test`, dummy-интеграция `Test Lamp`) после проверки удалены; в homectl остались только MQTT-интеграция и две кнопки.

**Следующий шаг:**
- Решить, делаем ли homectl основным UI/автоматизацией; при да — вынести брокер, закрепить локальные Windows-фиксы (патч/форк), перенести рабочие сценарии и проверить физическими нажатиями.

## 2026-12-19 — Запись 023. homectl — основное ядро; удалён home-automation-rs, брокер вынесен в Mosquitto

**Этап:** 3 (завершение выбора ядра и чистка)
**Статус:** готово; стек `Mosquitto → homectl → z2m-rs` работает

**Цель:** убрать старый `home-automation-rs` вместе со встроенным `rumqttd`, перевести homectl на стандартный брокер и чистый порт `8080`, почистить проект и документацию.

**Сделано:**
- Установлен **Mosquitto 2.1.4** (`winget install --id EclipseFoundation.Mosquitto -e`). Windows-служба Mosquitto слушает только `[::1]:1883`, поэтому `scripts/start-stack.ps1` поднимает отдельный локальный процесс с `scripts/mosquitto.conf` на `127.0.0.1:1883` (`listener 1883 127.0.0.1`, `allow_anonymous true`, `persistence false`, лог в stdout); служба и локальный процесс не конфликтуют. `stop-stack.ps1` останавливает только IPv4-процесс брокера.
- Скрипты переписаны под новый стек: `start-stack.ps1` запускает `Mosquitto → homectl (release, PORT=8080) → z2m-rs`; `stop-stack.ps1` останавливает в обратном порядке; `status-stack.ps1` показывает MQTT-порт, процессы, `/health/ready`, устройства homectl и восстановление сети z2m; `smoke-test.ps1` — 7 проверок (homectl ready, процессы homectl/z2m, MQTT 1883, UI, 2 кнопки, z2m Restored) — 7/7 PASS.
- Проверен полный `stop-stack.ps1 → start-stack.ps1`: homectl поднял кэш `bridge/devices` и устройства, z2m `zigbee-herdsman started (restored)`, `bridge_devices: "live"`, обе кнопки на месте. Синтетический `action: "double"` через MQTT обновил устройство в homectl.
  - Заметка: в Windows PowerShell `mosquitto_pub -m '{"action":"double"}'` срезает двойные кавычки и шлёт невалидный JSON; использовать `-l` со stdin или Python-клиент.
- Удалены из рабочей копии: `crates/home-automation-rs`, корневые `Cargo.toml`/`Cargo.lock`, `target/`, старые `data/home_automation.db` и логи backend. Исходники старого стека остаются в истории git (`44d94da`).
- Обновлены `docs/rust server idea.md` (ядро homectl, Mosquitto, без home-automation-rs), `docs/homectl-local-fixes.md` (установка с нуля, сборка release, брокер, порт 8080), `docs/zigbee-release-plan.md` (новый стек и оставшиеся пункты R2–R5), `.gitignore`.

**Проблемы и решения:**
- Служба Mosquitto после winget заняла только IPv6-loopback `[::1]:1883`; homectl и z2m-rs с `127.0.0.1` получали отказ. Решено локальным процессом на IPv4 `127.0.0.1:1883`; останавливать службу без прав администратора не требуется.
- `stop-stack.ps1` сначала падал на уже завершившемся `script-worker` и на службе mosquitto — теперь процесс ищется заново, ошибки остановки не прерывают скрипт, служба не трогается.

**Следующий шаг:**
- R3: поддержка ESP32-C6 display (кластеры/атрибуты, внешний конвертер z2m, отображение в homectl).

## 2026-12-19 — Запись 024. Возврат к Rust-брокеру: отдельный `mqtt-broker` на rumqttd, Mosquitto удалён

**Этап:** 3 (уточнение выбора брокера)
**Статус:** готово; стек `mqtt-broker (rumqttd) → homectl → z2m-rs`

**Цель:** убрать внешний C-брокер Mosquitto и вернуться к Rust-брокеру, но не восстанавливать старый `home-automation-rs`.

**Сделано:**
- Добавлен минимальный отдельный крейт `broker/` (`mqtt-broker.exe`, ~3,8 МБ, release): `rumqttd = { version = "0.20.0", default-features = false }`, конфиг как у прежнего встроенного брокера (TCP v4, `127.0.0.1:1883`, `MQTT_LISTEN` для переопределения, max payload 1 МиБ, без TLS/auth/persistence).
- `scripts/start-stack.ps1` теперь запускает `broker/target/release/mqtt-broker.exe` вместо Mosquitto; `stop-stack.ps1` останавливает локальный IPv4-процесс на `1883`; `scripts/mosquitto.conf` удалён.
- Mosquitto удалён из системы (`winget uninstall --id EclipseFoundation.Mosquitto -e --silent`), служба и `[::1]:1883` больше не висят.
- Проверены полный `stop-stack.ps1 → start-stack.ps1`, `smoke-test.ps1` (7/7 PASS), `bridge_devices: "live"`, обе кнопки; синтетический `action: "single"` через Python-MQTT-клиент обновил устройство в homectl.
- Доки обновлены: `rust server idea.md`, `homectl-local-fixes.md`, `zigbee-release-plan.md`.

**Замечание по выбору брокера:**
- rumqttd — Rust, memory-safe, компактный и быстрый; для домашнего масштаба разница в производительности с Mosquitto незаметна.
- Mosquitto (C) зрелее и богаче по security-фичам (ACL, TLS, bridges, плагины), но для локального `127.0.0.1:1883` без внешнего доступа его преимущества не критичны.
- Текущая безопасность `mqtt-broker`: только loopback, без внешних подключений. При выходе на LAN (панель ESP32-P4, датчики) нужно добавить auth/TLS или оставить брокер за localhost-прокси.

**Следующий шаг:**
- R3: поддержка ESP32-C6 display.

## 2026-12-19 — Запись 025. ESP32C6-DISPLAY подключён; friendly_name и action-кнопка

**Этап:** 2 (Zigbee-срез)
**Статус:** дисплей работает как светильник + кнопка; температура пока в raw

**Сделано:**
- Найден и добавлен внешний конвертер `zigbee/esp32c6-display.js` (при старте копируется в `data/zigbee2mqtt/external_converters/`): EP2 — Color Dimmable Light (brightness, hs/xy, color_temp 100–500 mired), EP3 — температура, EP1 — `command_on/off/toggle` → `action {on,off,toggle}`; bind EP2/EP3 в `configure`. В `configuration.yaml` включён `advanced.enable_external_js: true`.
- Устройство подключено после открытия permit join (`Ziggurat join` router), z2m `Successfully configured`; homectl видит светильник, состояние/brightness/цвета работают, физическое нажатие BOOT создаёт `action: toggle`.
- В homectl локально поправлен `zigbee2mqtt.rs`: смешанное устройство (root-light + action) больше не превращается в сенсор; action публикуется отдельным сенсорным устройством `<ieee>-action` с именем `<friendly_name> action`.
- Имена устройств: z2m-rs корректно передаёт `friendly_name`, но в `data/zigbee2mqtt/configuration.yaml` там были IEEE-адреса. Через MQTT `bridge/request/device/rename` переименованы: `Кнопка Sonoff`, `Кнопка Tuya`, `Дисплей ESP32-C6`; `configuration.yaml` и `bridge/devices` обновлены. В homectl имена существующих записей в `data/homectl/homectl.db` также обновлены (homectl не переименовывает уже созданный controllable-девайс при смене friendly_name).
- Проверено: `/api/v1/devices` отдаёт корректные UTF-8 имена и action-устройство; smoke 7/7 PASS.

**Замечания:**
- `homectl` при polling периодически получает ошибки `UNSUPPORTED_ATTRIBUTE` на `lightingColorCtrl.read` для дисплея — на управление не влияет, стоит убрать отдельно.
- Температура дисплея приходит в `raw` (`temperature`), но в UI отдельным сенсором пока не выводится.

**Следующий шаг:**
- Температура отдельным сенсором в homectl, чистка polling-ошибок, затем ESP32-P4/дисплейные сценарии.

## 2026-12-19 — Запись 026. Автоименование новых устройств в z2m-rs

**Этап:** 2 (Zigbee-срез)
**Статус:** готово

**Цель:** новые устройства не должны называться IEEE-адресом в UI.

**Сделано:**
- В форке `z2m-rs`:
  - `util/settings.rs`: `auto_name_device` — если `friendly_name` ещё равен IEEE, ставит `vendor model` из конвертера (fallback `manufacturerName modelId`), чистит `+/#/`, ограничивает 64 символами, добавляет ` 2`/` 3` при дубликатах; уже переименованные вручную устройства не трогает.
  - `model/device.rs`: `resolve_definition` вызывает автоименование после успешного определения; работает и для lazy-конвертеров, и для внешних.
  - `tests/model.rs`: тест автоимени, суффикса при коллизии и сохранения ручного имени — проходит.
- Собран `z2m-rs`, стек перезапущен; существующие русские имена в `configuration.yaml` сохранены.
- Зафиксировано в `docs/z2m-rs-fork-changes.md`.

**Замечание:**
- Автоимя становится MQTT-топиком (`zigbee2mqtt/<friendly_name>`); homectl отправляет команды на IEEE-топик, `z2m-rs` резолвит по ID, поэтому связка работает. Внешним подписчикам на IEEE-топики пришлось бы учитывать переименование.

**Следующий шаг:**
- Температура дисплея отдельным сенсором в homectl, чистка polling-ошибок.

## 2026-12-20 — Запись 027. Правила upstream для homectl и план перевода UI

**Этап:** 3 (подготовка к upstream-правкам и локализации)
**Статус:** зафиксировано, перевод отложен в отдельную задачу

**Сделано:**
- Изучены README.md, AGENTS.md, `.github/workflows/*` и `.editorconfig` homectl.
- Создан `docs/homectl-contribution.md`: правила веток/тестов/CI, conventional commits, лицензия MIT, отсутствие CONTRIBUTING/CLA; состав наших локальных правок; план отправки отдельными PR; намерение перевести UI на русский без браузерного автоперевода.

**Замечания:**
- Локальный клон homectl мелкий (видна только вершина `be3e052`), поэтому история коммитов не показательна — опираемся на CI и документацию.
- `ui/package-lock.json` от локального `npm install` не коммитить; для upstream использовать pnpm.

**Следующий шаг:**
- После стабилизации стека — upstream-патчи homectl отдельными PR; перевод UI отдельной задачей.

## 2026-12-20 — Запись 028. Порядок перевода UI homectl: локально → PR → фиксация в планах

**Этап:** 3 (локализация)
**Статус:** решено, перевод ещё не начат

**Решение:**
- Перевод UI на русский делаем сначала локально в форке/ветке `third_party/homectl` (от `be3e052`, отдельно от Windows/Z2M-патчей).
- Проверяем `pnpm lint`, `pnpm tsc`, `pnpm test`, `pnpm build`, `pnpm test:browser`.
- Затем открываем upstream PR в `FruitieX/homectl`.
- Если PR примут — фиксируем это в наших планах/документации и обновляем локальную базу; если нет — оставляем локальный патч и описываем в `docs/homectl-local-fixes.md`.
- Правила и порядок зафиксированы в `docs/homectl-contribution.md` и мастер-документе.

**Следующий шаг:**
- Начать локальную ветку перевода UI (i18n-основа + русский locale), не смешивая с другими локальными патчами.

## 2026-12-20 — Запись 029. Подход к переводу UI: английский словарь → русский → переключатель языков

**Этап:** 3 (локализация)
**Статус:** план уточнён, перевод ещё не начат

**Решение:**
- Сначала делаем канонический английский i18n-словарь (ключи по доменам), затем русский перевод по смыслу с теми же ключами и fallback на английский.
- Добавляем `t(key, params)`, подстановки, плюрализацию (`Intl.PluralRules`), форматирование дат/чисел через `Intl`.
- Переключатель языка в UI: english по умолчанию, русский; позже другие языки; хранить как UI-настройку.
- Миграция постепенная: каркас + навигация/дашборд/настройки, затем остальные разделы; английский остаётся дефолтом, тесты/браузерный smoke не ломаем.
- Объём заметный (~700 TS/TSX-файлов в `ui/`), но разбивается на этапы.

**Следующий шаг:**
- Локальная ветка `third_party/homectl`: i18n-каркас + английский словарь для первой волны экранов.

## 2026-12-20 — Запись 030. i18n-каркас homectl и первый переведённый экран

**Этап:** 3 (локализация)
**Статус:** каркас готов, пилот переведён

**Сделано (ветка `feat/ui-i18n` в `third_party/homectl`, локальный коммит `dd4d9ee1`):**
- `ui/lib/i18n/en.ts` — английский словарь; `ui/lib/i18n/ru.ts` — русский с проверкой полноты ключей (`satisfies Record<keyof typeof en, string>`); `ui/lib/i18n/index.ts` — `translate`, fallback, интерполяция `{param}`, `localeOptions`.
- `ui/hooks/i18n.ts` — `localeAtom` в localStorage (`homectl-locale`), `useI18n`, `useApplyLocale` (выставляет `html lang`).
- `app/providers.tsx` — подключён `useApplyLocale`.
- `app/config/settings/AppearanceSection.tsx` — переключатель языка English/Русский и перевод секции Appearance/Display as первый пилот.
- Проверки: `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `npm test` локально не идёт из-за Node 20.19 (нет `--experimental-strip-types`, в CI Node 26); `pnpm` локально отсутствует.
- UI `dist` пересобран; изменения UI — только в локальной ветке homectl, серверные Windows/Z2M-патчи оставлены неиндексированными.

**Следующий шаг:**
- Идти по файлам по одному: добавлять ключи в en/ru и заменять хардкод на `t(...)`; затем при необходимости параллелить агентов по 5–10 файлов.

## 2026-12-20 — Запись 031. Перевод UI: первая волна файлов настроек

**Этап:** 3 (локализация)
**Статус:** 4 файла переведены, проверки зелёные

**Сделано (ветка `feat/ui-i18n`, коммит `4547baf2`):**
- `ui/app/config/settings/page.tsx` — заголовок, табы Appearance/Behavior/Assistant/About, блок About.
- `ui/ui/settings/PreferencesSection.tsx` — общие настройки, загрузка/ошибка, подсказка advanced.
- `ui/ui/settings/EntitySaveBar.tsx` — вся панель сохранения, конфликты, диалог Review changes.
- `ui/app/config/settings/BehaviorSection.tsx` — запуск/переходы, валидация, подсказки.
- Ключи добавлены одновременно в `ui/lib/i18n/en.ts` и `ru.ts`; `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран.

**Следующий шаг:**
- Следующие файлы настроек/навигации; при стабильном темпе — параллельные агенты по 5–10 файлов.

## 2026-12-20 — Запись 032. Перевод UI: вторая волна — assistant и навигация

**Этап:** 3 (локализация)
**Статус:** 4 файла переведены, проверки зелёные

**Сделано (ветка `feat/ui-i18n`, коммит `edd16498`):**
- `ui/app/config/settings/AssistantSection.tsx` — провайдер/опции/валидация/подсказки API-ключа.
- `ui/Navbar.tsx` — заголовки, хлебные крошки, полноэкранный режим, действия дашборда, Ask AI.
- `ui/AppNavigation.tsx` — основная навигация, панель настроек, категории/статусы соединения; `primaryNavigationItems` переведены на `labelKey`.
- `ui/BottomNavigation.tsx` — подписи нижней навигации и поиск/обновление.
- Ключи добавлены одновременно в `en.ts` и `ru.ts`; `npm run lint`, `npm run tsc`, `npm run build` — успешно; `dist` пересобран.

**Следующий шаг:**
- Каталог `app/config/sections.ts` (названия/описания разделов) и дальше по страницам настроек/устройств.

## 2026-12-20 — Запись 033. Перевод UI: волна 3 — Routines (список и policy)

**Этап:** 3 (локализация)
**Статус:** 5 файлов переведены, проверки зелёные

**Сделано (ветка `feat/ui-i18n`):**
- `ui/app/config/routines/page.tsx` — заголовок, поиск/фильтры, статусы, счётчики, типы триггеров, дублирование/показать ещё.
- `ui/app/config/routines/assistant-draft-panel.tsx` — подсказки и кнопки ИИ-черновика.
- `ui/ui/RoutineExecutionPolicyEditor.tsx` — режимы выполнения, лимиты действий, интервал.
- `ui/ui/ConfigListSearchBar.tsx` и `ui/ui/ConfigTabs.tsx` — общие строки поиска/счётчиков и подпись вкладок.
- Ключи одновременно в `en.ts`/`ru.ts`; `npm run lint` (старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран.

**Следующий шаг:**
- Крупные файлы Routines (`editor.tsx`, `TriggerBuilder`, `ConditionBuilder`, `ProgramBuilder`, `routine-runtime`, `v2-routine-summary`) — можно параллелить агентов.

## 2026-12-20 — Запись 034. Перевод UI: волна 4 — редактор рутины

**Этап:** 3 (локализация)
**Статус:** `routines/editor.tsx` переведён; проверки зелёные

**Сделано:**
- `ui/app/config/routines/editor.tsx` переведён на `t(...)`: заголовок/статус, меню (скачать/дублировать/удалить), ошибки каталогов, Details, поток When/Only if/Then, Execution limits, конвертация legacy, Draft preview, Recent activity, Stored definition, Create routine.
- Ключи одновременно в `en.ts`/`ru.ts`; `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран; локальный коммит в ветке `feat/ui-i18n`.

**Следующий шаг:**
- `TriggerBuilder`, `ConditionBuilder`, `ProgramBuilder`, `routine-runtime`, `v2-routine-summary`.

## 2026-12-20 — Запись 035. Перевод UI: волна 5 — runtime и What-if предпросмотр

**Этап:** 3 (локализация)
**Статус:** 3 файла переведены, вызовы обновлены, проверки зелёные

**Сделано:**
- `ui/routine-runtime.tsx`: статусы/бейджи триггеров, `triggerLabel` (описание триггера), трассировка условий, именованные таймеры, `routineStatusSummary`; функции принимают `t`, чтобы не зависеть от хуков.
- `ui/RoutineWhatIfPreview.tsx`: форма допущений, ошибки, результаты «Would run / Would not run», дисклеймер.
- `ui/AutomationPreviewResult.tsx`: результаты условий, дерево трассировки, предпросмотр значений, список действий/пропусков, JSON.
- Обновлены вызовы `triggerBadge`/`routineStatusSummary`/`triggerLabel` в `TriggerBuilder.tsx`, `v2-routine-summary.tsx`, `routines/editor.tsx`.
- Ключи одновременно в `en.ts`/`ru.ts`; `lint` (старое warning), `tsc`, `build` — успешно; `dist` пересобран.

**Следующий шаг:**
- `TriggerBuilder`, `ConditionBuilder`, `ProgramBuilder`, `v2-routine-summary` (остальные строки), `lib/routineNarrative`, `lib/routineRuntimeText`.

## 2026-12-20 — Запись 036. Перевод UI: волна 6 — параллельные агенты по билдерам рутин

**Этап:** 3 (локализация)
**Статус:** 4 крупных файла Routines переведены параллельно, проверки зелёные

**Сделано:**
- Словарь разделён на части `ui/lib/i18n/parts/{trigger,condition,program,summary}.ts`, чтобы 4 агента могли добавлять ключи без конфликтов в общем `en.ts`/`ru.ts`; `index.ts` собирает всё.
- Агенты перевели:
  - `ui/ui/TriggerBuilder.tsx` + `ui/ui/builder-fields.tsx` (`parts/trigger.ts`, `routines.triggerEditor.*`, `common.duration.*`);
  - `ui/ui/ConditionBuilder.tsx` (`parts/condition.ts`, `routines.conditionEditor.*`);
  - `ui/ui/ProgramBuilder.tsx` (`parts/program.ts`, `routines.programBuilder.*`);
  - `ui/ui/v2-routine-summary.tsx` (`parts/summary.ts`, `routines.summary.*`).
- Экспортируемые функции оставлены совместимыми (опциональный `t` с английским fallback).
- После слияния: `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран; локальный коммит в `feat/ui-i18n`.

**Осталось:**
- `lib/routineNarrative.ts`, `lib/routineRuntimeText.ts` (нарративные предложения), `BlockCallEditor`, `RoutineScriptEditor`, `RoutineScriptDeclarations`, каталог разделов `app/config/sections.ts`.

## 2026-12-20 — Запись 037. Перевод UI: волна 7 — блоки, скрипты и narrative

**Этап:** 3 (локализация)
**Статус:** 3 агента отработали, Routines почти полностью переведён

**Сделано:**
- `ui/BlockCallEditor.tsx` + `ui/settings/FlowBlock.tsx` — `parts/blocks.ts` (`routines.blocks.*`).
- `ui/RoutineScriptEditor.tsx` + `ui/RoutineScriptDeclarations.tsx` — `parts/scripts.ts` (`routines.scripts.*`); Monaco-примеры, типы, идентификаторы не тронуты.
- `ui/lib/routineNarrative.ts` + `ui/lib/routineRuntimeText.ts` — `parts/narrative.ts`; функции получили опциональный `t`, английский вывод по умолчанию сохранён; вызовы обновлены в `routine-runtime`, `AutomationPreviewResult`, `TriggerBuilder`, `v2-routine-summary`, `ValuePathPicker`.
- После слияния: `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран.

**Осталось:**
- Каталог разделов `app/config/sections.ts`, страницы устройств/интеграций/сцен и остальные разделы; `ReorderButtons` и прочие общие мелкие компоненты.

## 2026-12-20 — Запись 038. Перевод UI: волна 8 — Routines завершён

**Этап:** 3 (локализация)
**Статус:** Routines полностью переведён, перевод UI приостановлен

**Сделано:**
- `app/config/routine-history/page.tsx` + `references.tsx` (`routines.history.*`, `parts/history.ts`): заголовок, фильтры, счётчики, пустые состояния, записи, трассировка условий/триггеров, кнопки; канонические английские значения фильтров не менялись.
- `lib/routineActivity.ts` (`describeUnknownReason`, `explainEntry`, `outcome`, `summary`) получил опциональный `t` с английским fallback; вызовы обновлены в истории и `routines/editor.tsx`.
- `lib/routineDraft.ts` (`stringifyConfig`, `validateRoutineDraft`) → `parts/draft.ts` (`routines.draft.*`), опциональный `t`; вызов в редакторе обновлён.
- `lib/routineJourney.ts` + `lib/routinePolicy.ts` → `parts/journey.ts` (`routines.journey.*`, `routines.policyText.*`), опциональный `t` сохраняет английский вывод тестов.
- `npm run lint` (только старое warning), `npm run tsc`, `npm run build` — успешно; `dist` пересобран; коммит `9a8f2827` в `feat/ui-i18n`.
- Дальнейший перевод UI (каталог разделов, устройства, интеграции, сцены) отложен по просьбе пользователя.

**Следующий шаг:**
- Поддержка температурного датчика ESP32-C6 в homectl.

## 2026-12-20 — Запись 039. Температурный датчик ESP32-C6 в homectl

**Этап:** 2 (Zigbee/homectl)
**Статус:** готово, проверено на живом стеке

**Цель:** вывести температуру с EP3 дисплея ESP32-C6 отдельным сенсором homectl, а не только в `raw`.

**Сделано:**
- В `server/src/integrations/mqtt/zigbee2mqtt.rs` для устройств с root-light добавлено поле `Metadata.sensor_fields`: read-only exposes вне light, кроме `category: diagnostic`.
- При получении payload рядом со светильником создаётся отдельное сенсорное устройство `<ieee>-<property>` с именем `<friendly_name> <property>` и `SensorDevice::Readings` (для дисплея — `0x9888e0fffe6c1554-temperature`, `Дисплей ESP32-C6 temperature`, `{"readings":{"temperature":54.6}}`).
- `sensor_ids()` включает такие дочерние сенсоры; диагностические `action`/`linkquality` по-прежнему не попадают в сенсоры (action обрабатывается отдельно).
- Добавлен unit-тест `mixed_light_exposes_read_only_temperature_as_sensor_child` — проходит.
- Пересобран release `homectl-server`; стек перезапущен, `smoke-test.ps1` 7/7 PASS, `/api/v1/devices` показывает 5 устройств, включая температурный сенсор с `54.6` (UI форматирует как `54.6 °C`, в автоматизациях доступен `/temperature`).

**Проблемы и решения:**
- Release-сборка не могла перезаписать `homectl-server.exe`, пока процесс запущен: сначала `stop-stack.ps1`, затем сборка и `start-stack.ps1`.
- `cargo test --bin homectl-server` не запускает модульные тесты библиотеки; нужен `--lib` (например, `cargo test --manifest-path third_party/homectl/server/Cargo.toml --lib mixed_light_exposes_read_only_temperature_as_sensor_child`).

**Следующий шаг:**
- Проверить температурный сенсор в UI/автоматизациях; при желании переименовать отображаемое имя сенсора.

## 2026-12-20 — Запись 040. Фикс петли команд на ESP32-C6 (температурный сенсор + report-рутина)

**Этап:** 2 (Zigbee/homectl)
**Статус:** готово, проверено на живом стеке

**Проблема:**
- После добавления температурного сенсора на дисплей пошёл шквал set-команд (`set_power`/`brightness`/`color`/`transition`), z2m сыпал `converter runtime backpressure`, в `routine_history` — сотни записей за секунды.

**Причина:**
- В UI была создана рутина `002`: `report`-триггер на `/temperature` сенсора `0x9888e0fffe6c1554-temperature`, условие `/readings/temperature > 50` (die temp ESP32-C6 ~52–56 °C, всегда true), действие `set_power true` на дисплей.
- Наш дочерний сенсор эмитил обновление на каждом payload дисплея, даже если `temperature` не менялась. Команда рутины вызывала state-отчёт дисплея с тем же `temperature` → новый sensor report → рутина снова → петля.

**Решение:**
- В `Discovery` добавлен кэш `sensor_values` по `(ieee, field)`; дочерний сенсор отдаётся только при изменении значения поля (для `action`-кнопок поведение не менялось — live action по-прежнему эмитится всегда).
- Unit-тест `mixed_light_exposes_read_only_temperature_as_sensor_child` дополнен проверкой: повтор того же `temperature` не создаёт sensor-событие, изменившееся — создаёт. Все 12 тестов `zigbee2mqtt` проходят.
- Шквал остановлен немедленно отключением рутины `002` через API (`enabled: false`); release пересобран, стек перезапущен, `smoke-test.ps1` 7/7 PASS.
- Проверено 13+ секунд: `temperature` сенсора обновилась `51.6 → 52.6`, новых записей в `routine_history` и ошибок z2m нет.

**Примечание:**
- Температура EP3 — это нагрев кристалла ESP32-C6 (~52–56 °C), а не комнатная температура; рутину `002` с порогом 50 включать не стоит (можно удалить/поднять порог или использовать `predicate_transition`).

**Следующий шаг:**
- Решить, удалить/переписать рутину `002`; при желании переименовать сенсор.

## 2026-12-20 — Запись 041. Дедупликация измерений перенесена из z2m в state store

**Этап:** 2 (Zigbee/homectl)
**Статус:** готово, проверки проходят

**Причина рефакторинга:**
- Кэш `Discovery.sensor_values` в `zigbee2mqtt.rs` решал проблему не на своём слое: интеграция должна быть stateless и декодировать каждый payload.

**Сделано:**
- Из `server/src/integrations/mqtt/zigbee2mqtt.rs` удалён `sensor_values`; `receive` снова возвращает дочерний сенсор на каждый отчёт.
- В `core/devices.rs` (`Devices::set_state_with_origin`) добавлена проверка `unchanged_measurement`: для непрерывных измерений (`SensorDevice::Number` и `SensorDevice::Readings`) при совпадении имени и значения нет новой мутации, события и записи состояния (raw тоже не меняется). Event-сенсоры `Text`/`Boolean` сохраняют pulse-семантику: повторные отчёты — отдельные события (нажатия кнопок).
- Тесты: `zigbee2mqtt` (12) — интеграция stateless; добавлены `repeated_continuous_measurement_is_not_a_new_event` и `repeated_text_sensor_report_stays_a_pulse_event`; прошли `devices::tests` (30), `core::automation::evaluate::tests` (27), `simulated_button_reports_trigger_v2_routines_on_repeated_presses`, `e06`.
- Release пересобран, стек перезапущен, `smoke-test.ps1` 7/7 PASS, сенсор температуры продолжает обновляться.

**Проверка после рестарта:**
- Рутина `002` была снова включена в 21:01 (не нами); до фикса она сработала 7 раз за ~7 минут на реальных изменениях температуры, без шквала команд и без ошибок z2m. После пересборки со state-layer дедупликацией за 12+ секунд новых записей и ошибок нет; сенсор показывает `53.6`.
- Условие рутины `> 50` для die temp всё ещё истинно, поэтому она будет срабатывать на каждое изменение температуры; удалить/переписать по желанию.

**Следующий шаг:**
- Решить судьбу рутины `002`.

## 2026-12-20 — Запись 042. Остановка стека и очистка временных артефактов

**Этап:** эксплуатация/очистка
**Статус:** стек остановлен, временные загрузки и сборочный мусор удалены

**Сделано:**
- `stop-stack.ps1`: остановлены `z2m-rs`, `homectl-server`, `mqtt-broker`; порты 1883/8080 свободны, процессов не осталось.
- Удалены сборочные артефакты и зависимости: `broker/target`, `third_party/homectl/target`, `third_party/homectl/ui/{node_modules,dist,package-lock.json,tsconfig.tsbuildinfo}`, `esp32/ziggurat/target`, `esp32/ziggurat/crates/ziggurat-ot/target`, `esp32/ziggurat/firmwares/esp32-c6/{build,components,sdkconfig}`, `C:\Users\ASUS\z2m-rs\target`.
- Удалён локальный чекаут `C:\Users\ASUS\z2m-rs` (форк `PriZZZrak/z2m-rs`, качали по ходу работы; правки описаны в `docs/z2m-rs-fork-changes.md`).
- Удалены скачанные кэши z2m и временные архивы: `data/{z2m-artifact,z2m-herdsman,z2m-state}`, `data/zigbee2mqtt/log`, `C:\Users\ASUS\AppData\Local\Temp\opencode\z2m-pack`.
- Удалены runtime-логи (`data/*.log`, `*.prev.log`, в т.ч. старые `mosquitto*.log`) и пустой `database.db.backup`.
- Освобождено ~43+ ГБ; репозиторий `ha_rust` без `.git` занимает ~15 МБ.
- Сохранены рабочие данные и локальные исходники: `data/homectl/homectl.db`, `data/zigbee2mqtt/{configuration.yaml,database.db,state.json,ziggurat-network.json,external_converters}`, а также чекауты с локальными правками `third_party/homectl` (ветка `feat/ui-i18n` + server-патчи) и `esp32/ziggurat` (патчи RCP).

**Следующий шаг:**
- При необходимости удалить и оставшиеся локальные чекауты сторонних репозиториев (`third_party/homectl`, `esp32/ziggurat`, ~15 МБ); для запуска стека потребуется заново скачать зависимости и пересобрать бинарники.

## 2026-12-20 — Запись 043. Удалены оставшиеся локальные чекауты

**Этап:** эксплуатация/очистка
**Статус:** готово

**Сделано:**
- Удалены `third_party/` (`third_party/homectl`) и `esp32/ziggurat` — локальные клоны сторонних репозиториев, не входящие в git.
- В проекте остались только отслеживаемые файлы (`broker/`, `docs/`, `scripts/`, `esp32/{README.md,build.ps1}`, `zigbee/esp32c6-display.js`, `.gitignore`) и локальные runtime-данные `data/` (БД homectl + конфиг/сеть Zigbee2MQTT).
- Для повторного запуска стека потребуется заново склонировать `homectl`/`ziggurat`, скачать зависимости и собрать бинарники по инструкциям в `docs/homectl-local-fixes.md` и `esp32/README.md`.

## 2026-12-20 — Запись 044. Каноничная лампа ESP32-C6, кнопка single/double, фикс route discovery

**Этап:** 2 (Zigbee/ESP32-C6)
**Статус:** готово, прошито и проверено на живом стеке

**Сделано:**
- Прошивка `esp32-c6_display_device` переработана:
  - EP2 (Color Dimmable Light): добавлены `CurrentHue`, `CurrentSaturation`, `EnhancedCurrentHue`, `ColorTemperatureMireds`; обрабатываются `MoveToColor`, `MoveToColorTemperature`, `MoveToHue`, `MoveToSaturation`, `MoveToHueAndSaturation`, enhanced-команды; ColorMode/EnhancedColorMode обновляются вместе; reporting OnOff/Level переведён с `max=1` (спам раз в секунду) на `max=3600`.
  - Кнопка: различает single/double click (окно 300 мс); single → `genOnOff Toggle`, double → `On`, как SONOFF/eWeLink; long press 5 с остаётся factory reset.
  - Прошивка собрана (`idf.py build`) и прошита на COM4 через OpenOCD/встроенный USB-JTAG (esptool не смог подключиться по COM4).
- Внешний конвертер `zigbee/esp32c6-display.js`: endpoint `temp` переименован в `temperature` (устранён конфликт суффикса с `color_temp`); добавлен `meta.supportsHueAndSaturation: true`; `action` = `single`/`double`.
- Исправлен route discovery timeout после рестарта z2m-rs: координатор терял таблицу соседей/маршрутов, роутер (eZbee) не отвечал на route request без известного cost. В локальном Ziggurat (патч в `z2m-rs/Cargo.toml`, детали в `docs/z2m-rs-fork-changes.md`):
  - изучение роутера-соседа из аутентифицированного route request (LQI + source EUI64) и ответ на него;
  - персистентность `Route` и `Neighbor` в NVRAM (`ziggurat-network.json`);
  - начальный link status отправляется с восстановленными соседями;
  - координатор работает как concentrator (`Concentrator: true`).
- Проверено на живом стеке: после рестарта z2m-rs команды на дисплей идут сразу, без `route discovery timed out`; readback цвета читает все атрибуты без `UNSUPPORTED_ATTRIBUTE`; `color_temp`, XY, HS, brightness, on/off применяются. `smoke-test.ps1` 7/7 PASS.
- Причина «виджет температуры не подхватывается»: в homectl `indoor_climate`/`sensors` берут данные из `/api/influxdb/temp-sensors`, который возвращает `{"error":"InfluxDB URL or token not configured"}`. Сенсор в `/api/v1/devices` есть (`readings.temperature`), это не прошивка/адаптер.

**Следующий шаг:**
- Проверить физические нажатия BOOT (single/double) в homectl; при необходимости настроить источник истории для виджета температуры.

## 2026-12-20 — Запись 045. Штатный источник истории homectl: InfluxDB + Telegraf

**Этап:** 2 (эксплуатация/наблюдаемость)
**Статус:** готово, виджет температуры обеспечен данными

**Сделано:**
- Установлены через winget: `InfluxData.InfluxDB.OSS` 2.7.12, `InfluxData.InfluxDB.CLI` 2.7.5, `InfluxData.Telegraf` 1.36.3.
- InfluxDB запускается локально (`127.0.0.1:8086`), данные в `data/influxdb/`, при первом старте создаются org `influxdata`, bucket `home` и токен (хранится в `data/influxdb/token.txt`).
- `scripts/telegraf.conf`: MQTT `zigbee2mqtt/+` → Starlark-маппинг friendly_name в homectl `device_id` (`0x9888e0fffe6c1554-temperature`), поля `temperature`/`humidity` → `tempc`/`hum`, теги `device_id`/`integration_id`, запись в InfluxDB bucket `home` measurement `mqtt_consumer`.
- `scripts/start-stack.ps1` поднимает `mqtt-broker → influxdb → telegraf → homectl (INFLUX_URL/INFLUX_TOKEN) → z2m-rs`; `stop-stack.ps1` и `status-stack.ps1` дополнены; `smoke-test.ps1` проверяет порт 8086 и процесс telegraf.
- В homectl заведён `sensor_catalog`: датчик `0x9888e0fffe6c1554-temperature` с именем «Дисплей ESP32-C6 temperature», группа `indoor`.
- Проверено: `/api/influxdb/temp-sensors` возвращает точки `tempc` по дисплею (`51.6`, `52.6`); `/api/v1/config/widget-sources` показывает `influxdb` из env; `smoke-test.ps1` проходит.

**Следующий шаг:**
- Добавить/проверить виджет Indoor climate в UI и выбрать датчик. При добавлении новых датчиков температуры/влажности дописать тему в `TOPICS` в `scripts/telegraf.conf` и запись в `sensor_catalog`.

## 2026-12-20 — Запись 046. Виджет температуры: текущее значение вместо среднего

**Этап:** 2 (UI/история)
**Статус:** готово, проверено на API

**Проблема:**
- Виджет `sensors` показывал среднее по окну (`~51.97 °C`) вместо текущего значения (`52.6 °C`): Flux-запрос в `temp_sensors.rs` использовал `aggregateWindow(every: window, fn: mean, ...)`, а виджет берёт последнюю точку как `latest_temp`. Штатной настройки функции агрегации у виджета нет — только range/window.

**Сделано:**
- В локальном homectl (`server/src/api/widgets/temp_sensors.rs`) `aggregateWindow` переключён на `fn: last`, `yield(name: "last")`.
- Пересобран release `homectl-server`, стек перезапущен.
- Проверено: `/api/influxdb/temp-sensors?device_ids=0x9888e0fffe6c1554-temperature&range=-24h&window=10m` отдаёт последние реальные значения (`51.6`, `53.6`) вместо средних; `smoke-test.ps1` — 9/9 PASS.

**Следующий шаг:**
- При желании разделить график (среднее) и текущее значение (live state/`last`) в UI.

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
