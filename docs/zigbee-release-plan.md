# План доведения Zigbee-среза до релизного состояния

Статус на 2026-12-19: **MVP подтверждён на железе**. Рабочий срез:
`ESP32-C6 RCP ↔ Ziggurat ↔ адаптер z2m-rs ↔ mqtt-broker (rumqttd) ↔ homectl`.
`home-automation-rs` и его встроенный брокер удалены 2026-12-19 (история в git).
Ниже — что осталось до эксплуатационного состояния.

## Подтверждено на железе

- Координатор ESP32-C6 (COM3, OpenThread RCP, Ziggurat `86662bd`), сеть
  pan `0x1a62` / channel 11, NVRAM `data/zigbee2mqtt/ziggurat-network.json`.
- Спаривание через MQTT/UI (`permit_join` → MQTT → адаптер →
  `ZigguratStack::permit_joins`).
- Интервью/конфигурация и стабильное пребывание в сети:
  - Sonoff SNZB-01P (`0x20a716fffef70d5d`, EndDevice, кнопка);
  - Tuya TS0041 (`0xa4c1383bf9d62a03`, EndDevice, кнопка);
  - ESP32C6-DISPLAY (`0x9888e0fffe6c1554`, Router, свой дисплей; z2m-конвертера
    нет).
- Причина «мистических» Leave устранена: адаптер отвечает на ZDO-запросы
  устройств (`NwkAddr/IeeeAddr/NodeDesc/PowerDesc/SimpleDesc/ActiveEp/MatchDesc`).
  После фикса уходов нет (>3 минут наблюдения).
- Кнопки в homectl появляются как сенсоры с `action`; MQTT-сообщения
  `single`/`double` обновляют `/api/v1/devices`. v2-рутина `report` + условие +
  JS `api.actions.setPower` проверена синтетическим MQTT-publish.

## Принцип интеграции

Только стандартные Z2M-топики (`bridge/devices`, Exposes, `<device>/set`) и
штатный MQTT-профиль homectl (`mode: "zigbee2mqtt"`). Своего HA-слоя и
кастомного адаптера между z2m-rs и ядром нет. Брокер — Rust-крейт `broker/`
на `rumqttd` (`127.0.0.1:1883`, без persistence); ядро/UI — homectl на `127.0.0.1:8080`.

## Критерии релиза Zigbee-среза

1. Стек поднимается и останавливается одной командой; рестарт z2m-rs не требует
   переспаривания и не теряет устройства.
2. Устройства и кнопки видны в UI; действия кнопок доходят до homectl и
   доступны автоматизациям.
3. Свой дисплей ESP32C6-DISPLAY поддержан (телеметрия/конвертер) либо явно
   документирован как устройство без Z2M-определения.
4. Сеть, NVRAM и `database.db` переживают рестарт; есть backup/restore.
5. Воспроизводимые проверки: тесты адаптера z2m-rs + `scripts/smoke-test.ps1`;
   сборка на Windows без ручных правок.
6. Локальные патчи `z2m-rs` и homectl зафиксированы; логи/секреты не попадают
   в git.

## Этапы

### R0. Зафиксировать состояние — готово
- [x] Мастер-документ, devlog, план релиза.

### R1. Запуск и эксплуатация — готово
- [x] `scripts/start-stack.ps1` (`mqtt-broker` → homectl → z2m-rs),
  `stop-stack.ps1`, `status-stack.ps1`, `smoke-test.ps1`.
- [x] Проверены холодный старт и полный рестарт: z2m `Restored`, кнопки
  распознаны, homectl поднимает кэш `bridge/devices` и устройства, переспаривание
  не нужно; брокер больше не зависит от рестарта ядра.
- [x] Исправлен баг рестарта lazy-конвертеров z2m-rs: `prepare_external` не
  считает `external_roots` наличием внешних модулей; `bootstrap.js` сразу
  отдаёт `definition not found` при отсутствии `spec.file`.
- [x] Прод-уровни логов и ротация stdout/err при старте.

### R2. Кнопки и действия — осталась проверка физическим нажатием
- [x] homectl видит обе кнопки (`SNZB-01P`, `TS0041`) и их `action`.
- [x] Триггер v2-рутины `report` по `/action` + условие `/value` + JS-действие
  проверен в release-сборке, запись `dispatched` в `routine-history`.
- [x] Retained `action` не проигрывается при рестарте homectl.
- [ ] Финально проверить физическое нажатие обеих кнопок в homectl (ранее
  проверено на старом бэкенде и синтетическим MQTT-publish).

### R3. Дисплей ESP32C6-DISPLAY — подключён, температура пока в raw
- [x] Кластеры/эндпоинты: EP1 On/Off switch client (BOOT → toggle), EP2 Color
  Dimmable Light (WS2812), EP3 Temperature Measurement (температура чипа).
- [x] Внешний конвертер `zigbee/esp32c6-display.js` (копируется в
  `data/zigbee2mqtt/external_converters/` при старте): light + temperature +
  action (`on/off/toggle`), bind EP2/EP3 при configure.
- [x] Дисплей виден в homectl как светильник, управление state/brightness/color
  работает; `action` приходит отдельным сенсором `<ieee>-action`; температура
  приходит в `raw` (отдельным сенсором в UI пока не выведена).
- [ ] Вывести температуру дисплея отдельным сенсором в homectl (сейчас только raw).
- [ ] Убрать периодические ошибки readback `lightingColorCtrl.read`
  (UNSUPPORTED_ATTRIBUTE) в z2m при polling homectl.

### R4. Сеть и персистентность — в работе
- [x] Адаптер отвечает на self-ZDO `Mgmt_Lqi_Req` (0x0031) и `Mgmt_Rtg_Req`
  (0x0032) из таблиц `neighbors`/`routing` Ziggurat; networkmap z2m строится
  без ошибок.
- [x] Рестарт z2m-rs: `Restored`, устройства/определения кнопок восстановлены.
- [ ] Backup/restore NVRAM (`ziggurat-network.json`) и `database.db`.
- [ ] Проверить, где сейчас смотреть networkmap/топологию после удаления
  старого UI (homectl / встроенный z2m-UI или отдельный инструмент).

### R5. Качество и гигиена — в работе
- [x] Тесты `cargo test -p zigbee-apiarist --lib adapter::ziggurat` (ZDO-ответы);
  Windows-сборка тестов (`#[cfg(all(test, unix))]` для `SerialPort::pair`).
- [x] `scripts/smoke-test.ps1`: homectl ready, процессы, MQTT 1883, UI,
  две кнопки, восстановление сети z2m — 7/7 PASS.
- [x] `docs/z2m-rs-fork-changes.md` и `docs/homectl-local-fixes.md`.
- [ ] Лицензии/upstream-патчи (z2m-rs GPL-3.0-only, homectl; патчи оформить
  при необходимости в форки).
- [ ] Границы безопасности: `mqtt-broker` слушает только `127.0.0.1:1883`;
  homectl по умолчанию на `0.0.0.0:8080` — ограничить localhost/firewall при
  необходимости; при выходе на LAN добавить auth/TLS брокеру.

## Ближайшие шаги

1. R3: разобраться с ESP32C6-DISPLAY (кластеры/атрибуты, конвертер/телеметрия).
2. R2: физическое нажатие кнопок в homectl.
3. R4/R5: backup/restore, топология, патчи/безопасность.
