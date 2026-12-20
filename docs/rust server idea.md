# Мастер-документ: Домашний ИИ-хаб и Умный дом (v0.8)

> Единый источник правды по архитектуре. Новые детали вносятся в профильный раздел, устаревшие формулировки заменяются на месте — без дописывания в конец документа.
> Хронология работ, статусы этапов и история решений — в `docs/devlog.md`.

## 1. Идея и принципы

- **Единый локальный сервер 24/7:** один компактный хост вместо парка устройств и облачных зависимостей.
- **Монолит на Rust:** серверная логика (умный дом, Zigbee-стек, MQTT-брокер, файловый архив, ИИ-агент, P2P-сеть) собирается в один бинарник без Python, Node.js и Docker.
- **Безопасный доступ извне без белого IP:** прямое P2P-соединение через iroh (пробитие NAT + E2E-шифрование) без ручного VPN и проброса портов.
- **Lazy RAG:** тяжёлые файлы (чертежи `.dxf`, PDF, книги, фото) не индексируются целиком. Хранится лёгкая карточка-описание, глубокий парсинг и векторизация — только по запросу пользователя.
- **Микроконтроллеры — только для I/O и UI:** вся логика, маршрутизация и база живут на хосте; ESP32 выступают радиомодемом и настенным экраном.
- **Переиспользование существующего:** голосовой контур и клиентская часть опираются на уже готовое Android-приложение (`android/`: microWakeWord, sherpa-onnx, Android TTS, LocalBrain, MCP-мост, accessibility).

## 2. Аппаратная платформа

### 2.1 Центральный сервер 24/7 — Xiaomi Mi 8

- Snapdragon 845, 6 ГБ LPDDR4X, 64 ГБ UFS 2.1.
- Лёгкая AOSP-прошивка (LineageOS / crDroid) без оболочки MIUI.

### 2.2 Питание

- **Battery Bypass:** литиевая банка аккумулятора демонтируется; родная плата BMS и её обвязка сохраняются.
- На контакты B+ / B- подаются стабильные 4.1 В / 4 А через понижающий DC-DC преобразователь с буферным конденсатором 1000 мкФ.
- Общее питание — от 12 В ИБП умного дома.
- USB-хаб имеет отдельное питание через диоды, чтобы периферия не просаживала линию телефона.

### 2.3 Охлаждение

- Снятие задней крышки, алюминиевый радиатор и тихий 5 В кулер на металлическом экране SoC Snapdragon 845.

### 2.4 Периферия и интерфейсы

- **USB-OTG (чистый USB Host):** освобождённый разъём Type-C работает как хост и подключается к простому пассивному USB-хабу (без PD-зарядки):
  - проводной USB-UART до платы ESP32-C6 (Zigbee-радиомодем);
  - опциональная USB-флешка / внешний SSD для расширения хранилища книг и чертежей.
- **Встроенный экран 6.2":** стационарный дашборд с тёмной темой и авто-гашением по датчику приближения/движения (защита от выгорания AMOLED).
- **Микрофоны и динамик:** используются для голосового контура.

### 2.5 Внешние клиенты

- **Настенная панель ESP32-P4 (7"):** подключение по Wi-Fi к локальному MQTT (`mqtt-broker`) / WebSocket.
- **Личный смартфон / ТВ:** подключение из любой точки мира через P2P-туннель iroh.

## 3. Программная архитектура (единый монолит на Rust)

### 3.1 Радиослой и Zigbee

- **Радиомодем:** ESP32-C6 с прошивкой OpenThread RCP (также поддерживаются EFR32MG24/MG21 и nRF52840). Подключение к хосту строго проводное по USB-UART: протокол Spinel чувствителен к задержкам, Wi-Fi-связь с радиомодулем даёт таймауты и сбросы RCP. Радио выполняет только 802.15.4 (TX/RX, ACK, CSMA).
- **Zigbee-стек на хосте:** `zigpy/ziggurat` в том же процессе через нативный Rust API (`ziggurat-driver` + `ziggurat-phy-spinel`) поверх Spinel. На хосте — NWK-маршрутизация, APS, trust center, шифрование AES-128, joining и ZCL-стек; состояние сети (ключи, счётчики кадров, дети, адреса) хранится в NVRAM-хранилище на диске.
- **Мост и оркестрация Z2M:** базой берётся Rust-порт upstream Zigbee2MQTT — `PriZZZrak/z2m-rs` (форк `chr4/zigbee2mqtt-rs`): порт `zigbee-herdsman` + `zigbee2mqtt` с конвертерами устройств. Upstream JS-конвертеры (`zigbee-herdsman-converters`, ~4,7 тыс. определений, каталог ~3–5 тыс. устройств) исполняются во встроенном QuickJS (`quickjs-oxide`, без Node.js в рантайме). Мост ведёт `database.db`, ZDO/ZCL-интервью, bind/reporting, Exposes, MQTT-топики (`zigbee2mqtt/bridge/devices`, `zigbee2mqtt/<friendly_name>`, команды `.../set`) и Home Assistant discovery. Лицензия базы — GPL-3.0-only. Голый `chr4/zigbee2mqtt-rs` поддерживает только ~10 кластеров без конвертеров и для требования «3К устройств» не подходит.
- **Адаптер `ZigguratAdapter`:** аудит выбора точки стыковки — `docs/zigbee-integration-audit.md`, разбор конкретного шва в коде `z2m-rs` — `docs/z2m-rs-ziggurat-seam.md` (старые дизайны под `chr4` — `docs/z2m-ziggurat-adapter.md` и `docs/ziggurat-adapter-audit.md` — исторические). Точка врезки — слой адаптера `zigbee-herdsman` в `z2m-rs` (`crates/zigbee-apiarist/src/adapter/`): трейты `ControllerRuntimeAdapter` / `ControllerAdapter` вместо `ZnpHandle`/ZNP. Ziggurat подключается нативно (`ziggurat-driver` + `ziggurat-phy-spinel`) в едином процессе, без эмуляции Z-Stack и без JSON-RPC/WebSocket; контроллер herdsman, конвертеры, Exposes и MQTT остаются штатными.
  - Инициализация сети: `pan_id`, `extended_pan_id`, `channel`, `network_key`, `tx_power` из настроек z2m; восстановление сети из NVRAM (15 обязательных записей `Persisted`: `DeviceType`, `Depth`, `PanId`, `ExtendedPanId`, `NwkAddress`, `IeeeAddress`, `NetworkKey`, `TcLinkKey`, `TrustCenterAddress`, `Channel`, `UpdateId`, `TxPower`, `Concentrator`, `ApsFrameCounter`, `NwkFrameCounter`).
  - Исходящие кадры: `send_aps_unicast` (NWK-адрес, endpoint, `profile_id`, `cluster_id`, сырые байты ZCL/ZDO, `ApsAck`, `sleepy_destination`, `RouteDirective::StackDecides`) с подтверждением через `SendHandle::delivered()`; `send_aps_broadcast`/`send_aps_groupcast` для broadcast/групп.
  - Управление сопряжением: `permit_join` → `ZigbeeStack::permit_joins(duration, true)` + broadcast `Mgmt_Permit_Joining_req` роутерам.
  - Входящий поток: `ZigbeeNotification::ReceivedApsCommand` → `ZclPayload` контроллера (сырой ZCL, LQI/RSSI/endpoint'ы, без изменений); `DeviceJoined`/`DeviceLeft` → события адаптера; ZDO-ответы сопоставляются ожидающим `send_zdo` и возвращаются в форме, которую ждёт контроллер (кодеки — образец `zhub/src/zdo.rs`).
  - Входящие ZDO-запросы от устройств: Ziggurat без зарегистрированных endpoint'ов работает в passthrough-режиме и отдаёт их клиенту, поэтому адаптер сам отвечает координатором на `NwkAddrReq`, `IeeeAddrReq`, `NodeDescReq`, `PowerDescReq`, `SimpleDescReq`, `ActiveEpReq`, `MatchDescReq` (через `send_aps_unicast`, для sleepy-устройств — indirect queue). Это обязательно: без ответа на `NodeDescReq` устройства уходят из сети через 5–22 с после join.
  - Проверено на железе 2026-12-19: спаривание из UI, interview/configure, стабильное пребывание в сети Sonoff SNZB-01P, Tuya TS0041 и ESP32C6-DISPLAY; нажатия кнопок доходят до бэкенда. Дисплей без z2m-конвертера виден в топологии без телеметрии. План доведения до релиза — `docs/zigbee-release-plan.md`.
  - Исходящие команды: движок автоматизаций → MQTT → расширения `z2m-rs` → конвертер (QuickJS) → ZCL-фрейм → `Controller` → `ZigguratAdapter::send_zcl_frame_to_endpoint` → `send_aps_unicast` → Ziggurat → Spinel → RCP.
  - **План Б:** `spinline/zhub` — готовый шлюз на Ziggurat (один Rust-бинарник: свой UI, Z2M-совместимый MQTT, Matter bridge, ~2,1К скомпилированных профилей, Apache-2.0, Linux, beta). Подключается к `rumqttd` как Zigbee-демон; не заменяет полный каталог Z2M-конвертеров, поэтому используется как резерв/временный демон. Детали — `docs/zigbee-integration-audit.md` §3.1.
- **Инварианты стыковки:**
  - все IEEE-адреса внутри системы строго в нижнем регистре (`0xec1bbdfffeaa66db`);
  - список эндпоинтов устройства при регистрации всегда отсортирован по возрастанию: команды идут на первый эндпоинт с нужным кластером;
  - счётчики кадров NVRAM (`NwkFrameCounter`, `ApsFrameCounter`) только монотонно растут и сохраняются durable до возврата `Nvram::commit`, иначе после рестарта стек отвергает кадры.
- **MQTT-брокер `mqtt-broker` (Rust, `rumqttd` 0.20.0) — локальная шина (127.0.0.1:1883):** отдельный минимальный крейт `broker/`, запускается из `scripts/start-stack.ps1` (только localhost, без persistence; адрес переопределяется `MQTT_LISTEN`). К нему подключены:
  - `z2m-rs` (публикует Z2M-топики);
  - `homectl` (читает топики и отправляет команды по стандартному Z2M-профилю);
  - панель ESP32-P4 и Wi-Fi датчики по локальному Wi-Fi;
  - внешние отладчики (например, MQTT Explorer) при разработке.
- **Прошивка ESP32-C6:** собирается в `esp32/` (`esp32/build.ps1`) из `zigpy/ziggurat` (`86662bd`, `firmwares/esp32-c6`) + ESP-IDF v6.1: OpenThread RCP со встроенным Rust-стеком Ziggurat, связь с хостом по USB-Serial-JTAG. Прошито на ESP32-C6FH4 (COM3).
- **Компоненты рантайма:** три Rust-бинарника — `mqtt-broker` (`rumqttd`), `homectl` (ядро/UI), `z2m-rs` (Zigbee-мост); Node.js, Python, Docker и внешние брокеры не используются. Старый `home-automation-rs` удалён из рабочей копии; его исходники остаются в истории git (коммит `44d94da`) как пример.

### 3.2 Ядро умного дома — homectl

- **Статус:** `FruitieX/homectl` v0.9.5 (`be3e052`) выбран основным ядром и UI; работает на `http://127.0.0.1:8080/`. Исходники в `third_party/homectl` (gitignored), release-бинарники `homectl-server` + `script-worker`, UI собран в `ui/dist`, данные в `data/homectl/homectl.db`. Локальные Windows-фиксы, сборка и настройка — `docs/homectl-local-fixes.md`.
- **Интеграция через MQTT:** стандартные Z2M-топики (`zigbee2mqtt/bridge/devices`, `zigbee2mqtt/<ieee>`, `zigbee2mqtt/<ieee>/set`), `mode: "zigbee2mqtt"`, брокер `127.0.0.1:1883`. Для кнопок обязательны `sensor_value_fields: ["/action"]`, `sensor_value_mode: "first"`, иначе `action` не декодируется.
- **История виджетов:** штатный контур homectl — `zigbee2mqtt/+` → Telegraf (`scripts/telegraf.conf`) → InfluxDB OSS (`127.0.0.1:8086`, org `influxdata`, bucket `home`, measurement `mqtt_consumer` с тегами `device_id`/`integration_id` и полями `tempc`/`hum`). homectl получает `INFLUX_URL`/`INFLUX_TOKEN` из `scripts/start-stack.ps1`; датчики в UI — через `sensor_catalog`. Альтернатива upstream — `TSDB_URL` на TimescaleDB.
- **Проверено:** кнопки Sonoff/Tuya как сенсоры с `action`; v2-рутины (`report` + условие + JS `api.actions.setPower` через Boa-воркер) с записью `dispatched` в `routine-history`; сохранение устройств/истории и отсутствие повторного срабатывания retained `action` после рестарта; холодный JS-вызов проходит в 200 мс бюджета в release-сборке. ESP32-C6 отдаёт свет (EP2), действие кнопки (`<ieee>-action`) и температуру (`<ieee>-temperature`, `SensorDevice::Readings`, в UI `54.6 °C`); диагностические поля `action`/`linkquality` в сенсоры не попадают.
- **Запуск и эксплуатация:** `scripts/start-stack.ps1` поднимает `mqtt-broker` → homectl → z2m-rs, `stop-stack.ps1` останавливает в обратном порядке, `status-stack.ps1` и `smoke-test.ps1` проверяют здоровье, процессы, MQTT-порт, UI и устройства.
- **Старый стек:** `home-automation-rs` и его встроенный брокер удалены из рабочей копии по решению от 2026-12-19 (см. запись 023 в `docs/devlog.md`); исходники остаются в истории git как пример.
- **Локализация UI:** русский перевод homectl делается локально в ветке `feat/ui-i18n` от `be3e052`, затем предлагается upstream-PR. Готовы каркас i18n, навигация/настройки и полностью раздел Routines (волны 1–8, последний коммит `9a8f2827`); перевод остальных разделов приостановлен по просьбе пользователя. Правила репо и журнал волн — `docs/homectl-contribution.md`.
- **Модель устройств из `bridge/devices`:** при старте и изменениях бэкенд разбирает retained-список Z2M и заводит/обновляет устройства в SQLite (`Router` → router, EndDevice с expose `action` → `commander/button`, сенсоры по exposes); сообщения с `action` дополнительно определяют capability кнопки. Кнопки отдаются через `/api/devices/buttons` и показываются отдельными карточками с live-обновлением `last_seen`/батареи/LQI; переключатели — через `/api/devices/switches`.
- **Шина событий:** типизированный `tokio::sync::broadcast`, объединяющий события от Zigbee/MQTT, таймеров и ИИ-агента.
- **Цифровой двойник (State Store):** кэш актуальных состояний и схем Exposes в RAM + регулярный сброс снимков и истории телеметрии в SQLite.
- **Автоматизации:** нативные v2-рутины homectl (триггеры `report`/`state_change`/расписание, трёхзначные условия, действия/сцены/таймеры) + ограниченный синхронный JavaScript в отдельных воркерах (Boa), без сети/ФС/БД.

### 3.3 Умный файловый архив (Lazy File Storage)

- **Хранение:** оригиналы файлов (`.md`, `.pdf`, `.dxf`, `.jpg`, `.epub`) в папке на диске + единая база SQLite.
- **Двухуровневый поиск:**
  1. **Быстрый индекс всех файлов:** метаданные + краткое описание + полнотекстовый поиск SQLite FTS5 (номера заказов, артикулы, названия) + вектор карточки через sqlite-vec.
  2. **Глубокая индексация по требованию (Lazy RAG):** парсинг содержимого (для `.dxf` — слои и текстовые выноски, для PDF/книг — нарезка на чанки) и сохранение векторов в sqlite-vec только при вызове файла в диалог.

### 3.4 Голосовой контур

- **Нативное Android-приложение** (`android/`) на телефоне-сервере: wake-word (microWakeWord), STT (sherpa-onnx), TTS (Android TTS), HUD.
- Бюджет RAM ~400–600 МБ под 6 ГБ ОЗУ.
- Тяжёлые модели запускаются только по срабатыванию wake-word; серверная часть отвечает за маршрутизацию запросов к агенту и озвучку ответов.

### 3.5 ИИ-агент, MCP и транспорт

- **Мозг агента:** событийный оркестратор на Rust с поддержкой субагентов (дешёвая облачная LLM для команд умного дома, мощная — для разбора документов), планировщиком (cron) и матрицей прав allow / ask / deny.
- **Инструменты (MCP):** официальный Rust SDK rmcp: сервер для внутренних инструментов дома/файлов и клиент для управления внешними устройствами вроде ТВ.
- **P2P-сеть:** iroh (QUIC поверх UDP с пробитием NAT и E2E-шифрованием) для связи с личным смартфоном без белого IP.
