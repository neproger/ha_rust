# homectl: правила репозитория, upstream изменений и перевод UI

Краткая выжимка по `FruitieX/homectl` (локальный клон `third_party/homectl`, база `be3e052`, v0.9.5). Используется как памятка перед отправкой наших правок и отдельной задачей перевода интерфейса.

## Правила репозитория

- Лицензия: **MIT** (`LICENSE`), отдельного `CONTRIBUTING.md`, PR-шаблона, DCO/CLA в клоне не найдено.
- Структура: `server/` — Rust (edition 2021, warp, tokio, SeaORM/SQLite/PostgreSQL, rumqttc, ts-rs); `ui/` — Vite + React Router, TypeScript, TailwindCSS 4, jotai, daisyui; пакетный менеджер UI — **pnpm**.
- Ветка: по README — feature branch, затем PR. Основная ветка `main`.
- `README.md` → Contributing:
  1. создать feature branch;
  2. `cargo test` в `server/`;
  3. при изменениях PostgreSQL persistence/reconnect — `cargo test -p homectl-server --test postgres_runtime -- --test-threads=1` из `server/`;
  4. UI должен собираться (`pnpm build` / `npm run build`);
  5. **conventional commit messages**.
- CI (`server-ci.yml` + `ui-ci.yml`) реально проверяет:
  - conventional commits на PR (`webiny/action-conventional-commits`);
  - server: `cargo check`, `cargo test --all --locked -- --test-threads=1` (Ubuntu, hurl-сценарии, Postgres testcontainers), `cargo fmt --all -- --check`, `cargo clippy -- -D warnings`;
  - UI: `pnpm install --frozen-lockfile`, `pnpm lint` (oxlint), `pnpm tsc --pretty false`, `pnpm test`, `pnpm build`, `pnpm test:browser` (desktop + phone Chromium smoke; в CI Node 26 и pnpm 12.29.0);
  - auth e2e при изменениях аутентификации.
- `AGENTS.md` (важные ограничения для правок):
  - conventional commits; Rust — rustfmt + clippy; UI — Prettier + линтер; единый `.editorconfig`;
  - runtime-конфигурация хранится в БД, новые пользовательские настройки не добавлять в `Settings.toml`;
  - состояние меняется через state actor (`StateHandle`), чтение — через `SnapshotHandle`;
  - при изменении Rust-типов обновлять ts-rs bindings в `ui/bindings/`;
  - для изменений живых автоматизаций предусмотрен `homectl config test --server` (к нашему UI-переводу не относится).
- Локальный клон мелкий: видимая история содержит только `be3e052 fix(deps): update dependency @hookform/resolvers to v7.0.21 (#1183)`, поэтому стиль коммитов подтверждается README/AGENTS/CI и примером Renovate (`fix(deps): ...`).

## Наши локальные правки в homectl (пока не upstream)

В `third_party/homectl` (gitignored) сейчас изменены 3 файла:

1. `server/src/main.rs` — `#[cfg(unix)]` для SIGTERM; запуск сервера в потоке со стеком 8 МиБ (Windows + рекурсивный Boa-парсер).
2. `server/src/bin/script-worker.rs` — воркер в потоке со стеком 8 МиБ (иначе stack overflow на Windows).
3. `server/src/integrations/mqtt/zigbee2mqtt.rs` — смешанные устройства (свет + action): `sensor_value_fields` не перебивает controllable-состояние, live `action` создаёт отдельный сенсор `<ieee>-action`.

Незакоммиченный `ui/package-lock.json` появился от локального `npm install`; для upstream использовать `pnpm` и не включать его в PR.

Чтобы отправить правки в upstream, нужен отдельный форк/ветка от `be3e052` (не тащить весь `third_party`), каждый логический блок отдельным PR:
- Windows-фиксы (SIGTERM + стеки) — с проверкой `cargo fmt/clippy/test`;
- разделение mixed light+action в Zigbee2MQTT — с unit-тестом;
- перевод UI — отдельным PR после согласования подхода (см. ниже).

## Перевод UI на русский — намерение и порядок работы

- Сейчас встроенной локализации нет: строки интерфейса захардкожены по-английски в `ui/` (сотни TS/TSX-файлов), i18n-библиотека/словари отсутствуют.
- Автоперевод браузера ломает React-страницу (меняет DOM под приложением) — не используем.
- Планируется отдельная задача: добавить аккуратную локализацию (английский по умолчанию + русский locale), переводить в первую очередь настройки/формы/подсказки, не ломая React и существующие тесты/браузерные smoke-сценарии; форматирование дат/чисел через `Intl`.
- **Порядок (решение 2026-12-20):** сначала делаем перевод **локально у нас** (форк/ветка `third_party/homectl` от `be3e052`, отдельно от Windows/Z2M-патчей), проверяем `pnpm lint`, `pnpm tsc`, `pnpm test`, `pnpm build`, `pnpm test:browser`; затем предлагаем upstream **pull request** в `FruitieX/homectl`. Если PR примут — фиксируем это в наших планах/документации и обновляем локальную ветку до upstream. Если не примут — держим локальный патч и документируем в `docs/homectl-local-fixes.md`.
- **Архитектура перевода (решение 2026-12-20):**
  - один канонический английский словарь (`ui/i18n/en.*`, ключи по доменам: `nav.*`, `common.*`, `settings.*`, `devices.*`, `routines.*`, …);
  - русский словарь как перевод по смыслу (`ui/i18n/ru.*`) с теми же ключами; при отсутствии ключа fallback на английский;
  - функция/хук `t(key, params)` с подстановками `{name}`, плюрализацией (`Intl.PluralRules`) и форматированием дат/чисел через `Intl`;
  - переключатель языка в UI (английский по умолчанию, русский; позже другие языки), выбор хранить как клиентскую/UI-настройку и не ломать существующие API/конфиг;
  - миграция постепенная: сначала каркас + навигация/дашборд/настройки (больше всего непонятных форм), затем остальные разделы; английский остаётся дефолтом, поэтому существующие тесты и browser smoke не ломаются;
  - перевод строк ошибок backend — по возможности через ключи/fallback, без переписывания API-контрактов.
- Объём: заметная работа (в `ui/` ~700 TS/TSX-файлов, много строк в формах/диалогах/подсказках), но с единым словарём и инкрементальной обвязкой разбивается на управляемые этапы; начинаем с i18n-каркаса и английского словаря, затем переводим на русский.

### Ключи и переиспользование (решение 2026-12-20)

- Ключ = смысл/сообщение, а не место на странице: одинаковые по смыслу надписи переиспользуются между страницами.
- Общие термины и действия — в `common.*` (`common.retry`, `common.enabled`, `common.disabled`), общие элементы настроек — в `settings.saveBar.*`, `settings.tabs.*`, навигация — `nav.*`, поиск списков — `listSearch.*`.
- Предметные строки — с префиксом домена/фичи (`routines.*`, `devices.*`, ...); внутри домена переиспользуем ключ между компонентами (например, `routines.duplicate`, `routines.title`), если смысл совпадает.
- Новый ключ заводим, только если строка действительно отличается по смыслу/контексту; перед добавлением ищем существующий английский текст в `en.ts`. Динамические части — через `{param}`-подстановки; русский и английский варианты добавляются в одном изменении.
- Пока перевод не начинаем; сначала фиксируем правила и готовим upstream-совместимые патчи.

### Статус i18n (ветка `feat/ui-i18n`, локальный коммит `dd4d9ee1`)

- Создан каркас: `ui/lib/i18n/{en,ru,index}.ts` (`t(key, params)`, fallback на английский, проверка locale), `ui/hooks/i18n.ts` (`useI18n`, `localeAtom` в localStorage, `useApplyLocale` ставит `html lang`).
- В `Layout` подключён `useApplyLocale`; в `AppearanceSection` добавлен переключатель языка (English/Русский, сохраняется вместе с browser appearance) и переведены строки секции Appearance как первый пилот.
- Локальные проверки: `npm run lint` — ок (только старое warning), `npm run tsc` — ок, `npm run build` — ок. `npm test` локально не запускается: Node 20.19 не поддерживает `--experimental-strip-types` (в CI Node 26); `pnpm` локально не установлен.
- Дальше: переводить файлы по одному, заменяя хардкод на `t(...)`; после набора — распараллелить агентов на 5–10 файлов.

### Волна 1 (коммит `4547baf2`)

- Переведены `app/config/settings/page.tsx` (заголовок/табы/About),
  `ui/settings/PreferencesSection.tsx`, `ui/settings/EntitySaveBar.tsx`,
  `app/config/settings/BehaviorSection.tsx`.
- Ключи добавлены одновременно в `en.ts` и `ru.ts`; `npm run lint`,
  `npm run tsc`, `npm run build` проходят. UI `dist` пересобран.

### Волна 2 (коммит `edd16498`)

- Переведены `app/config/settings/AssistantSection.tsx`, `ui/Navbar.tsx`,
  `ui/AppNavigation.tsx`, `ui/BottomNavigation.tsx` (навигация, статусы,
  подсказки, Assistant provider/options/validation).
- `primaryNavigationItems` теперь хранит ключи (`labelKey`), а не готовые
  английские строки.
- Проверки `npm run lint` / `tsc` / `build` проходят; `dist` пересобран.
- Осталось на потом: каталог `app/config/sections.ts` (названия/описания
  разделов настроек), страницы комнат/устройств, интеграции, сцены/рутины,
  ассистентская панель и т.д.

### Волна 3 — Routines (коммит `1560a73d`)

- Переведены `app/config/routines/page.tsx` (список рутин, фильтры, пустые
  состояния, типы триггеров), `app/config/routines/assistant-draft-panel.tsx`,
  `ui/RoutineExecutionPolicyEditor.tsx`, `ui/ConfigListSearchBar.tsx`,
  `ui/ConfigTabs.tsx`.
- Проверки `lint` / `tsc` / `build` проходят; `dist` пересобран.
- Дальше по Routines: `routines/editor.tsx`, `TriggerBuilder`,
  `ConditionBuilder`, `ProgramBuilder`, `routine-runtime`, `v2-routine-summary` —
  крупные файлы, удобный кандидат для параллельных агентов.

### Волна 4 — редактор рутины (коммит `1dbc0c38`)

- Переведён `app/config/routines/editor.tsx`: заголовки/статусы, вкладки
  потока When/Only if/Then, конвертация legacy-рутин, предпросмотр, активность,
  удаление/дублирование/скачивание, ошибки каталогов.
- Ключи в `en.ts`/`ru.ts`; `lint`/`tsc`/`build` проходят (lint только старое
  warning про import-export cleanup), `dist` пересобран.

### Волна 5 — runtime и What-if предпросмотр рутин (коммит `260e7c69`)

- Переведены `ui/routine-runtime.tsx` (статусы триггеров/условий, трассировка,
  именованные таймеры, `triggerLabel`/`triggerBadge`/`routineStatusSummary`
  принимают `t`), `ui/RoutineWhatIfPreview.tsx`, `ui/AutomationPreviewResult.tsx`.
- Обновлены вызовы в `TriggerBuilder.tsx`, `v2-routine-summary.tsx`,
  `routines/editor.tsx`; ключи в `en.ts`/`ru.ts`; `lint`/`tsc`/`build` ок.

### Волна 6 — параллельные агенты: Trigger/Condition/Program/summary (коммит `5b5395fc`)

- Словарь разделён на `ui/lib/i18n/parts/{trigger,condition,program,summary}.ts`;
  `index.ts` собирает базовые `en.ts`/`ru.ts` и партиальные словари.
- `TriggerBuilder.tsx` + `builder-fields.tsx` → `parts/trigger.ts`
  (`routines.triggerEditor.*`, `common.duration.*`).
- `ConditionBuilder.tsx` → `parts/condition.ts` (`routines.conditionEditor.*`).
- `ProgramBuilder.tsx` → `parts/program.ts` (`routines.programBuilder.*`).
- `v2-routine-summary.tsx` → `parts/summary.ts` (`routines.summary.*`).
- Агенты работали параллельно в непересекающихся файлах; после слияния
  `npm run lint` (старое warning), `npm run tsc`, `npm run build` — успешно,
  `dist` пересобран.
- Осталось в Routines: narrative-предложения из `lib/routineNarrative.ts` и
  `lib/routineRuntimeText.ts`, `BlockCallEditor`, `RoutineScriptEditor`,
  `RoutineScriptDeclarations`, `RoutineExecutionPolicyEditor` (готов), а также
  каталог разделов `app/config/sections.ts`.

### Волна 7 — параллельные агенты: блоки, скрипты, narrative (коммит `842961e4`)

- `BlockCallEditor.tsx` + `settings/FlowBlock.tsx` → `parts/blocks.ts`
  (`routines.blocks.*`).
- `RoutineScriptEditor.tsx` + `RoutineScriptDeclarations.tsx` →
  `parts/scripts.ts` (`routines.scripts.*`); код-примеры/типы/идентификаторы
  оставлены как есть.
- `lib/routineNarrative.ts` + `lib/routineRuntimeText.ts` → `parts/narrative.ts`
  (`routines.narrative.*`, `routines.runtimeText.*`); функции получили
  опциональный `t` с английским fallback, вызовы обновлены в
  `routine-runtime`, `AutomationPreviewResult`, `TriggerBuilder`,
  `v2-routine-summary`, `ValuePathPicker`.
- После слияния `lint` / `tsc` / `build` проходят, `dist` пересобран.

### Волна 8 — история, валидация и journey/policy (коммит `9a8f2827`)

- `app/config/routine-history/page.tsx` + `references.tsx` + `lib/routineActivity.ts`
  → `parts/history.ts` (`routines.history.*`); канонические английские значения
  фильтров сохранены, отображаемые подписи переводятся.
- `lib/routineDraft.ts` → `parts/draft.ts` (`routines.draft.*`); ошибки
  `stringifyConfig`/`validateRoutineDraft` принимают опциональный `t` с
  английским fallback, вызов обновлён в `routines/editor.tsx` вместе с
  `outcome`/`summary`.
- `lib/routineJourney.ts` + `lib/routinePolicy.ts` → `parts/journey.ts`
  (`routines.journey.*`, `routines.policyText.*`), опциональный `t` сохраняет
  английский вывод для тестов.
- После слияния `lint` (старое warning) / `tsc` / `build` проходят, `dist`
  пересобран. Routines полностью переведены; перевод UI на этом остановлен.
