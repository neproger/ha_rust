# Аудит стыковки Ziggurat и zigbee2mqtt-rs

> **Исторический документ.** Актуален для `chr4/zigbee2mqtt-rs` (без конвертеров
> на ~3К устройств). Итоговый выбор точки интеграции — в
> `docs/zigbee-integration-audit.md` (база `PriZZZrak/z2m-rs`, стык на уровне
> адаптера zigbee-herdsman).

Дата: 2026-12-19. Цель — оценить, как подружить `zigpy/ziggurat` (Zigbee-стек на хосте)
с `chr4/zigbee2mqtt-rs` (Z2M-мост) в одном процессе, и что для этого нужно.

## Что с чем сравниваем

| Компонент | Источник | Коммит | Лицензия | Роль |
|---|---|---|---|---|
| `chr4/zigbee2mqtt-rs` | `~/zigbee2mqtt-rs` | `5efb489` (2026-12-12) | MIT | MQTT-мост Z2M, устройства/Exposes, ZCL-кодек, HA discovery |
| `zigpy/ziggurat` | `~/ziggurat` | `86662bd` (2026-12-14) | Apache-2.0 | Zigbee-стек: 802.15.4/NWK/APS/TC/ZCL, Spinel RCP |
| `spinline/zhub` (референс) | `~/zhub` | `e523ec3` (2026-12-18) | Apache-2.0 | Рабочий пример Z2M-подобного хаба на Ziggurat (`ziggurat-driver`, `git rev b846c8e`) |

Ограничения окружения: Rust 1.100.1 (Ziggurat требует ≥1.98, edition 2024), это
удовлетворяет. На устройстве сейчас нет Zigbee-радио (`/dev/ttyACM*`, `/dev/ttyUSB*`
отсутствуют). Креитов Ziggurat в crates.io нет — зависимость только через git
(внутри ещё git-зависимость `abstract-bits`, закреплённый rev).

## Главное расхождение: два разных протокола радио

| | zigbee2mqtt-rs сейчас | Ziggurat |
|---|---|---|
| Радио/прошивка | TI ZNP (Z-Stack): CC2531 (Z-Stack 1.2) / CC2652/CC1352 (Z-Stack 3.x) | OpenThread RCP по Spinel: ESP32-C6, EFR32MG24/MG21, nRF52840 |
| Транспорт | последовательный порт, ZNP-фреймы | последовательный порт (+ WebSocket в `ziggurat-server`), HDLC/Spinel |
| Где стек | на микроконтроллере (Z-Stack): NWK, APS, маршрутизация, ZDO, безопасность | на хосте (`ziggurat-driver` + `ziggurat-zigbee`); MCU — только радио и 802.15.4 ACK |
| Инициализация | `SYS_RESET`, `SYS_VERSION`, запись NV, регистрация эндпоинтов, `ZDO_STARTUP_FROM_APP` | `ZigbeeStack::restored(...)` из NVRAM-записей → `start_network()` → `run()` |
| Отправка данных | `AF_DATA_REQUEST` с ZCL-байтами; `AF_DATA_CONFIRM` | `send_aps_unicast/broadcast/groupcast` с ZCL-байтами; `SendHandle::handed_off/delivered` |
| Входящие данные | `AF_INCOMING_MSG` → `CoordinatorEvent::Message` | `ZigbeeNotification::ReceivedApsCommand` |
| ZDO | адаптер сам шлёт ZDO-команды и ловит ZDO-ответы, конвертирует в события | прикладной слой ZDO не предоставляет (только встроенные ответы стека); запросы/ответы надо слать/парсить поверх APS, как это делает `zhub/src/zdo.rs` |

**Следствие:** текущий Z-Stack донгл с Ziggurat не заработает. Нужна плата с
OpenThread RCP (цель проекта — ESP32-C6, прошивка OpenThread RCP / Ziggurat-прошивка
из `ziggurat/firmwares/esp32-c6`), либо Ziggurat-прошивка с Spinel по serial.
`zigbee2mqtt-rs` придётся не «подключить к другому порту», а заменить ему
координатор целиком.

## Точка стыковки в zigbee2mqtt-rs

В мастер-документе упоминается `zigbee2mqtt_rs::adapter::Adapter` и
`src/adapter/ziggurat.rs` — в реальном репозитории такого трейта и модуля нет.
Фактическая граница — `src/coordinator/mod.rs`:

- `CoordinatorEvent` (enum): `DeviceJoined`, `DeviceLeft`, `AddressResolved`,
  `Message`, `ActiveEpRsp`, `SimpleDescRsp`, `TrustCenterJoin`, `BindRsp`.
- `CoordinatorHandle { znp: Arc<ZnpHandle>, events: mpsc::Receiver<CoordinatorEvent>, info: CoordinatorInfo }`.
- `open_coordinator(cfg)` жёстко создаёт `ZnpCoordinator`; `AdapterType::Ezsp` — заглушка.
- `ZnpHandle` (в `bridge/jobs.rs::Ctx` как `Arc<ZnpHandle>`, ~42 упоминания `znp`/`Coordinator` в bridge):
  `send_zcl`, `send_zcl_unconfirmed`, `permit_join`, `request_active_eps`,
  `request_simple_desc`, `request_ieee_addr`, `request_nwk_addr`, `request_bind`,
  `discover_route`, `ping`.
- ZCL-кодек (`src/zigbee/zcl/`) уже свой: `bridge` сам собирает и разбирает ZCL-байты,
  поэтому Ziggurat не обязан ничего знать о кластерах устройств — достаточно возить
  сырой ASDU.

**Вывод:** нужно ввести трейт координатора (или enum backend) вместо конкретного
`ZnpHandle` — около 10 вызовов в `bridge.rs`/`bridge/jobs.rs` + `CoordinatorHandle`.
Это малый рефакторинг, после него ZNP и Ziggurat живут за одной границей.

## Таблица соответствий: события

| `CoordinatorEvent` в z2m-rs | Что даёт Ziggurat | Что делает адаптер |
|---|---|---|
| `Message { src_addr, src_ep, dst_ep, was_broadcast, cluster_id, link_quality, data }` | `ZigbeeNotification::ReceivedApsCommand { source, destination, group, profile_id, cluster_id, src_ep, dst_ep, lqi, rssi, data, .. }` | Пробросить как есть (LQI есть, `data` — сырой ZCL ASDU). `was_broadcast` вычислить по `destination`: `>= 0xFFF8` или `group.is_some()`. ZDO-ответы (profile 0 / cluster `0x8000+`) перехватить до проброса. |
| `DeviceJoined { ieee_addr, nwk_addr }` | `ZigbeeNotification::DeviceJoined { nwk, ieee, parent, device_type, rx_on_when_idle }` | Пробросить; `rx_on_when_idle` сохранить для `sleepy_destination` при отправке. |
| `TrustCenterJoin { ieee_addr, nwk_addr }` | отдельного события нет; `DeviceJoined` при join/rejoin + `LinkKeyUpdate` | Для уже известного устройства (переподключение) эмитить `TrustCenterJoin` (или оба события) — от него зависит переконфигурация в bridge. |
| `DeviceLeft { ieee_addr }` | `DeviceLeft { nwk, ieee: Option<Eui64>, reason }` | Если `ieee` известен — пробросить; иначе попытаться взять из `AddressMap`/`poll_source_eui64` или пропустить. |
| `AddressResolved { ieee_addr, nwk_addr }` | `DeviceJoined`/`AddressMap`, ответы ZDO `NWK_addr_rsp`/`IEEE_addr_rsp` | Эмитить при ответах ZDO и при обучении адреса от стека. |
| `ActiveEpRsp { nwk_addr, endpoints }` | нет готового события | Адаптер шлёт ZDO `Active_EP_req` (cluster `0x0005`, profile 0, ep 0) через `send_aps_unicast`, ждёт ответ `0x8005` и парсит (готовые билдеры/парсеры — `zhub/src/zdo.rs`, Apache-2.0). |
| `SimpleDescRsp { nwk_addr, endpoint, profile_id, device_id, input_clusters, output_clusters }` | нет | То же для `Simple_Desc_req` (`0x0004` → `0x8004`). |
| `BindRsp { nwk_addr, status }` | нет | `Bind_req` (`0x0021` → `0x8021`) поверх APS; ответ транслировать в `BindRsp`. |
| `CoordinatorInfo { ieee_addr, version, transport_rev }` | `phy.hw_address().await` (`Eui64`), версия RCP через Spinel `NcpVersion` | Заполнить IEEE радио; `version`/`transport_rev` — синтетические/из RCP. В `bridge/info` сейчас зашит `"type": "z-Stack"` — стоит заменить на тип координатора. |

## Таблица соответствий: операции

| `ZnpHandle` | Ziggurat |
|---|---|
| `send_zcl(dst, ep, cluster, payload)` | `stack.send_aps_unicast(Nwk(dst), 0x0104, cluster, /*src_ep*/ 1, ep, ApsAck::Request, None, /*radius*/ 30, payload, None, sleepy, TxPriority::UserNormal, RouteDirective::StackDecides)` → `SendHandle::delivered().await` (`DeliveryError` → `DeliveryFailed/Unconfirmed`). Ziggurat сам ретраит/ищет маршрут. |
| `send_zcl_unconfirmed(...)` | То же с `ApsAck::None` (или `delivered()` в фоне; `handed_off()` — аналог подтверждения постановки в очередь). |
| `permit_join(duration)` | `stack.permit_joins(duration as u64, true)` + (как в zhub) broadcast `Mgmt_Permit_Joining_req` (0x0036, profile 0, ep 0) роутерам на `0xFFFC`. |
| `request_active_eps` / `request_simple_desc` | ZDO-запрос поверх `send_aps_unicast` (cluster `0x0005`/`0x0004`, profile 0); учесть retry/таймаут для спящих устройств. |
| `request_ieee_addr` / `request_nwk_addr` | ZDO `IEEE_addr_req` (`0x0001`) / `NWK_addr_req` (`0x0000`); ответы → `AddressResolved`. |
| `request_bind` | ZDO `Bind_req` (`0x0021`); ответ → `BindRsp`. |
| `discover_route` | No-op (у Ziggurat AODV-обнаружение маршрута встроено в отправку и обработку ошибок). |
| `ping` | Проверка живости транспорта/стека (Spinel-канал, `close_when_unresponsive`); аналога SYS_PING нет. |
| ZCL Default Response / ответы на чтение координатора | Оставить в `bridge.rs` как есть; отправлять через адаптер. Учесть, что Ziggurat сам отвечает на ZCL для эндпоинтов из `Application` — использовать `Application::default()` (как zhub) и обрабатывать ZCL на стороне моста, либо не дублировать ответы. |

## Инициализация сети и персистентность

Ziggurat не хранит сеть сам: в `ZigbeeStack::restored(...)` передаётся набор
`Persisted`-записей, обязательные 15 ключей (`Persisted::hold_network`):
`DeviceType(Coordinator)`, `Depth(0)`, `PanId`, `ExtendedPanId`, `NwkAddress(0)`,
`IeeeAddress` (из `phy.hw_address()`), `NetworkKey { key, seq }`, `TcLinkKey`
(`WELL_KNOWN_LINK_KEY`), `TrustCenterAddress(own ieee)`, `Channel`, `UpdateId`,
`TxPower`, `Concentrator`, `ApsFrameCounter`, `NwkFrameCounter`; плюс опционально
`ChannelMask`, `LinkKey`, `Child`, `Address`, `Route`, `SourceRoute`.

- Конфиг z2m уже содержит `pan_id`, `ext_pan_id`, `channel`, `network_key` — их можно
  отобразить в `Persisted`; `IeeeAddress` берётся у радио, `UpdateId`/счётчики
  генерируются/хранятся. Учесть формат ключа: в z2m `[u8; 16]`, в Ziggurat `Key`.
- Персистентность: реализовать `Nvram` (SQLite/JSON рядом с `database.db` или внутри
  общего SQLite `home-automation-rs`). Критичные записи (`FrameCounterUpdate`,
  `ApsFrameCounterUpdate`, `LinkKeyUpdate`, `ChildChanged`, смена канала/ключа/pan_id)
  идут через `commit()` — стек ждёт `PersistHandle::stored()` до продолжения;
  потеря счётчиков кадров после рестарта ломает защиту от повтора, поэтому запись
  должна быть durable (fsync/транзакция) до возврата. `spawn_nvram` + `Persisted`
  — см. `zhub/src/hub/network.rs` как референс маппинга.
- Порядок запуска (как в zhub): открыть радио → `SpinelPhy::new()` + `run_link(...)`
  + `hw_address()` → собрать `Persisted` → `ZigbeeStack::restored(phy, entries,
  Application::default(), Tunables::default(), TokioSpawner::default(), mac_seq, tx_power)`
  → `spawn_notifier(...)` → `spawn_nvram(...)` → `start_network()` (таймаут ~30 с)
  → `spawn_tracked(stack.run())`.
- Радио: `ziggurat-phy-spinel` поверх последовательного порта, пример открытия и
  переподключения — `zhub/src/radio.rs` (пауза 2 с после открытия порта, дренаж
  буфера, `set_close_when_unresponsive(true)`, переоткрытие с backoff).
- `was_broadcast`, `sleepy_destination` (из `DeviceJoined.rx_on_when_idle`), `radius=30`,
  `RouteDirective::StackDecides` — детали, которые ZNP скрывал.

## Что придётся написать / изменить

1. **Абстракция координатора в zigbee2mqtt-rs** (малый рефакторинг):
   трейт `Coordinator` (или enum `Znp | Ziggurat`) вместо `Arc<ZnpHandle>`;
   `CoordinatorHandle` остаётся с `events` и `info`. Около 10 вызовов в
   `bridge.rs`/`bridge/jobs.rs`.
2. **Новый модуль `coordinator/ziggurat/`** (ориентир — `zhub`, код под Apache-2.0,
   совместим с MIT по атрибуции):
   - запуск радио и стека, маппинг конфига z2m → `Persisted`, `Nvram`-хранилище;
   - мост уведомлений `ZigbeeNotification` → `CoordinatorEvent`;
   - ZDO-клиент (Active_EP, Simple_Desc, IEEE/NWK_addr, Bind, permit_join broadcast);
   - реализация операций отправки/подтверждений/`ping`.
   Ориентировочно 600–1000 строк + зависимости:
   `ziggurat-driver`, `ziggurat-phy`, `ziggurat-phy-spinel`, `ziggurat-spinel`,
   `ziggurat-zigbee` (git, закрепить rev вроде `b846c8e`), `tokio-serial`,
   `embedded-io-adapters`, `ziggurat_protocol` не нужен.
3. **Конфиг/CLI**: выбор бэкенда (`adapter: ziggurat`/`znp`), `serial.port`, скорость
   (для ZBT-2/ESP32-C6 RCP — 460800/115200 и при необходимости RTS/CTS), параметры
   сети; убрать/обобщить зашитое `"type": "z-Stack"` в `bridge/info`.
4. **Проверка** на реальном радио: сопряжение, интервью (ActiveEP/SimpleDesc),
   команды вкл/выкл, телеметрия, рестарт с сохранёнными счётчиками/линк-ключами.
   Сейчас доступен только юнит-уровень (`fake`-транспорт ZNP у z2m-rs, тесты
   Ziggurat с in-memory Spinel).

## Риски и развилки

- **Железо:** без OpenThread RCP-платы (ESP32-C6) интеграцию не проверить end-to-end;
  Z-Stack донгл не подходит. Прошивку ESP32-C6 нужно собирать из `ziggurat/firmwares/esp32-c6`
  (или OpenThread RCP) — это отдельный шаг с idf.py/железом.
- **Миграция сети:** перенести существующую Z-Stack сеть без экспорта network key и
  link keys нельзя; проще сформировать новую сеть (устройства переспарить). В
  `database.db` z2m хранит устройства, но не ключи ZNP.
- **Версия/сборка:** Ziggurat — молодой проект (beta), требует Rust ≥1.98 и тянет
  git-зависимости; закрепить rev, иначе сборка может поехать. Сборка на телефоне
  дольше, но без C-зависимостей.
- **Дубли ZCL-ответов:** стек Ziggurat сам отвечает на ZCL/ZDO для своих эндпоинтов;
  при `Application::default()` эндпоинтов нет, но нужно проверить, что ZDO-ответы
  координатора и Default Response не дублируются с обработкой в `bridge.rs`.
- **Спящие устройства:** Ziggurat требует флаг `sleepy_destination`; если его не
  передавать, sleepy-устройства могут терять команды до следующего poll.
- **Альтернатива A:** запустить готовый `ziggurat-server` (WebSocket, бинарный
  протокол `ziggurat-protocol`) и написать WS-клиент в z2m-rs — меньше кода стека,
  но лишний процесс/сокет и противоречит «единому процессу без JSON-RPC/WebSocket».
  Годится как быстрый прототип.
- **Альтернатива B:** взять `zhub` целиком как MQTT-хаб (он уже говорит Z2M-топиками
  и работает на Ziggurat), но тогда `zigbee2mqtt-rs` и его Exposes-слой не нужны —
  это меняет выбранную архитектуру.

## Рекомендуемый порядок работ

1. Абстрагировать координатор в zigbee2mqtt-rs (трейт/бэкенд), прогнать существующие тесты.
2. Добавить git-зависимости Ziggurat (pinned rev) и модуль `coordinator/ziggurat`:
   радио + `Persisted`/`Nvram` + запуск стека + маппинг `ReceivedApsCommand`/`DeviceJoined`.
3. ZDO-клиент поверх APS (ActiveEP/SimpleDesc/IEEE/NWK/Bind/permit broadcast).
4. Проверка без железа: in-memory Spinel/`ziggurat-sim` или unit-тесты адаптера;
   затем — прошить ESP32-C6 OpenThread RCP и прогнать join → interview → set/read →
   MQTT-топики → `home-automation-rs`.
