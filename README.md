<div align="center">

# 🍽️ RestaurantReservation

**Навчальний iOS-застосунок бронювання столиків.**
SwiftUI · тактичний DDD · Swift 6 strict concurrency · нуль сторонніх залежностей.

[![Version](https://img.shields.io/badge/version-0.1-blue)](docs/05-Development-Plan.md)
[![Swift](https://img.shields.io/badge/Swift-6.0-orange?logo=swift&logoColor=white)](https://www.swift.org)
[![iOS](https://img.shields.io/badge/iOS-18.0%2B-lightgrey?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-1575F9)](https://developer.apple.com/xcode/swiftui/)
[![Concurrency](https://img.shields.io/badge/strict%20concurrency-complete-success)](docs/03-Architecture.md#8-concurrency)
[![Tests](https://img.shields.io/badge/Swift%20Testing-332%20тести-green)](docs/04-Testing.md)
[![Dependencies](https://img.shields.io/badge/залежності-0-brightgreen)](#-стек)
[![License](https://img.shields.io/badge/license-MIT-black)](LICENSE)

</div>

---

## ⚠️ Що це таке — і чим воно не є

Це **навчальний проєкт, версія 0.1** — семпл, зразок, приклад коду.
Не продукт, не бібліотека, не готове до App Store рішення.
Він існує, щоб на маленькому й повністю зрозумілому предметі відпрацювати три речі: **тактичний DDD**, **сучасний SwiftUI** і **дисципліну інженерної якості**.

**Чого тут свідомо немає:** бекенду, мережі, авторизації, реєстрації, оплати, push-повідомлень, персистентності між запусками.
Каталог ресторанів читається з бандленого JSON, бронювання живуть у пам'яті й зникають при перезапуску.
Повний перелік — [ТЗ, розділ 6 «Поза скоупом v1»](docs/01-Specification.md#6-поза-скоупом-v1).

### Головна ідея проєкту

> **Обсяг функціональності малий свідомо. Рівень якості коду — ні.**

Це дві різні осі, і скорочення однієї ніколи не є дозволом опустити іншу.
Аргумент «це ж навчальний проєкт», «це ж лише in-memory», «це ж лише 4 екрани» **не є** підставою спростити реалізацію — він є підставою лише скоротити список функцій, і тоді скорочення записується в документацію як свідоме рішення.

Планка сформульована як вимога: **код рівня Senior iOS Engineer у продакшені великого продукту з великою командою** — [ТЗ, розділ 1.1](docs/01-Specification.md#11-рівень-якості-коду--базова-вимога).

**Уся документація й коментарі в коді — українською.** Це навмисно.

---

## 📱 Що вміє застосунок

Чотири екрани у двох вкладках:

| Вкладка | Екран | Що робить |
|---|---|---|
| 🏠 Ресторани | Список ресторанів | Каталог із JSON, стани loading / error / empty |
| 🏠 Ресторани | Деталі ресторану + форма | Робочі години, столики, вибір дати й кількості гостей, перевірка доступності, бронювання |
| 📋 Бронювання | Список бронювань | Активні й минулі, бейдж із кількістю на табі |
| 📋 Бронювання | Деталі бронювання | Повна інформація, скасування з підтвердженням |

Бізнес-правила BR-1…BR-12 (перетини часу, робочі години, overnight-розклад, розмір компанії, вибір столика) — [ТЗ, розділ 4](docs/01-Specification.md#4-бізнес-правила).

---

## 🧱 Стек

| | |
|---|---|
| **Мова** | Swift 6.0, `SWIFT_STRICT_CONCURRENCY = complete` |
| **Платформа** | iOS 18.0+, один Xcode-таргет |
| **UI** | SwiftUI, `@Observable`, `NavigationStack`, `TabView` |
| **Архітектура** | Тактичний DDD + MVVM + Router, immutable `ViewState`, `ViewStateFactory` |
| **DI** | Constructor injection, єдиний Composition Root, без фреймворків |
| **Тести** | Swift Testing (не XCTest), 332 тести в 45 сюїтах + 2 XCUITest-сценарії |
| **Залежності** | **Жодної.** Ні SPM-пакетів, ні CocoaPods, ні Carthage |
| **Заборонено конвенцією** | `Combine`, `DispatchQueue`, `@preconcurrency`, `nonisolated(unsafe)`, `@unchecked Sendable` |

---

## 🏛 Архітектура в одному екрані

П'ять шарів, залежності йдуть тільки всередину:

```
┌─────────────────────────────────────────────────────────┐
│  App            Composition Root, TabBar, AppRouter     │
├──────────────────────────┬──────────────────────────────┤
│  Presentation            │  Infrastructure              │
│  Features/ · DesignSystem│  JSON-каталог · In-memory    │
├──────────────────────────┴──────────────────────────────┤
│  Application    UseCases · ReadModels · Environment     │
├─────────────────────────────────────────────────────────┤
│  Domain         Entities · ValueObjects · Services      │
│                 тільки Foundation, нічого більше        │
└─────────────────────────────────────────────────────────┘
```

Чотири рішення, які визначають усе інше:

1. **Домен чистий і синхронний.** Жодного `Date()`, `UUID()`, `async`, жодного `import` крім `Foundation`.
   Час і ідентифікатори приходять параметрами — тому доменні тести детерміновані й не потребують моків.
2. **Статус бронювання обчислюється, а не зберігається.** Немає поля, яке можна забути оновити.
3. **Правило «бронювання не перетинаються» перетинає межу агрегату**, тому захищається атомарно в репозиторії, а не в сутності — [Доменна модель, розділ 6](docs/02-Domain-Model.md#6-br-7-перетинає-межу-агрегату).
4. **Межі шарів тримає інструмент, а не пам'ять.** Таргет один, тому компілятор межі не стереже — це робить `Scripts/check-layers.sh`, підключений і як build phase, і як хук.

Повна картина — [Архітектура](docs/03-Architecture.md), включно з **50 ADR**.

---

## 🚀 Як запустити

Потрібні Xcode 16+ і симулятор iPhone 17. SwiftLint — опційно, але без нього збірка попередить.

**1. Клонувати й відкрити:**

```bash
git clone https://github.com/<your-account>/claude-code-swiftui-ddd-restaurant-reservation.git
```

```bash
open claude-code-swiftui-ddd-restaurant-reservation/RestaurantReservation.xcodeproj
```

Далі — `Cmd+R`. Проєкт підписується автоматично: Xcode підставить вашу команду розробника, у репозиторії її немає.

**2. Збірка з командного рядка:**

```bash
xcodebuild -project RestaurantReservation.xcodeproj -scheme RestaurantReservation -destination 'platform=iOS Simulator,name=iPhone 17' build
```

**3. Тести — тільки через скрипт:**

```bash
Scripts/test.sh
```

> ⚠️ **Не запускайте `xcodebuild test` напряму.**
> Скрипт фіксує симулятор, вимикає паралельні клони й пише повний вивід у лог, шлях до якого друкує наприкінці.
> Голий `xcodebuild test` лишає вибір симулятора за тим, хто запускав, і дає падіння симулятора, яке легко сплутати з падінням тесту.
> Аргументи проходять наскрізь: `Scripts/test.sh --clean`, `Scripts/test.sh -only-testing:… -test-iterations 100`.

**4. Лінтер** (під `--strict` будь-яке зауваження блокує):

```bash
swiftlint lint --strict --config .swiftlint.yml
```

**5. Вартовий меж шарів** — і його самоперевірка:

```bash
Scripts/check-layers.sh
```

```bash
Scripts/check-layers.sh --self-test
```

Вартовий, який не вміє впіймати навмисне порушення, — це декорація; `--self-test` перевіряє саме це.

---

## 🤖 Claude Code як частина репозиторію

Проєкт писався разом із [Claude Code](https://claude.com/claude-code), і **конфігурація агента лежить у git нарівні з кодом**.
Це головна навчальна цінність репозиторію після самої архітектури: тут видно не лише *що* вийшло, а й *якими правилами* це вироблялося.

Принцип наскрізний: **правило, яке живе лише в тексті, не виконується.**
Тому кожна вимога має виконавця — лінтер, скрипт, хук або субагента.

### Огляд

| Механізм | Файл | Роль |
|---|---|---|
| 📜 **Rules** | [`CLAUDE.md`](CLAUDE.md) | Правила проєкту, які завантажуються в контекст щосесії |
| 🕵️ **Agent** | [`.claude/agents/dod-check.md`](.claude/agents/dod-check.md) | Незалежна перевірка Definition of Done |
| 🧩 **Skills** | [`.claude/skills/`](.claude/skills/) | `decision-log`, `screen` |
| ⌨️ **Command** | [`.claude/commands/next-step.md`](.claude/commands/next-step.md) | `/next-step` — головний робочий цикл |
| 🪝 **Hooks** | [`.claude/hooks/`](.claude/hooks/) | SwiftLint після запису, вартовий меж перед завершенням |
| ⚙️ **Settings** | [`.claude/settings.json`](.claude/settings.json) | Політика дозволів і підключення хуків |
| 🔧 **Tools** | [`Scripts/`](Scripts/), [`.swiftlint.yml`](.swiftlint.yml) | Те, чим правила реально перевіряються |

### 📜 Rules — `CLAUDE.md`

Кореневий `CLAUDE.md` — це не README для людини, а **інструкція, яку агент читає перед кожною сесією**.
У ньому: планка якості, порядок початку сесії (план → перший невідмічений крок → тільки він), п'ять правил роботи, ключові конвенції домену, формат комітів і розділ «чого не робити».

Найважливіше правило звідти:

> **Рішення поза документацією — стоп, а не імпровізація.**
> Якщо крок вимагає архітектурного вибору, якого немає в `docs/`, треба зупинитись і запитати.
> Мовчазний вибір у коді не має сліду, тому його неможливо ані знайти, ані оскаржити через рік.

### 🕵️ Agent — `dod-check`

Субагент із власним контекстом і обмеженим набором інструментів (`Read`, `Grep`, `Glob`, `Bash`).
Отримує номер кроку й діапазон змін, проходить усі 11 пунктів Definition of Done і повертає `pass`/`fail` по кожному. **Нічого не виправляє.**

Сенс саме в ізоляції:

> Він **не бачив** розмови, у якій цей код писався, і це головна причина його існування.
> Автор змін знає, чому кожен рядок такий, і тому схильний зарахувати намір за результат.

Розподіл праці теж заданий: дешеві перевірки (лінтер, вартовий, повний прогін тестів) субагент проганяє сам, дорогі (сотні ітерацій, мутаційні прогони) — **читає з логів**, бо заявлений, але не проведений прогін гірший за непроведений: він створює хибну впевненість.

### 🧩 Skills — `decision-log` і `screen`

**[`decision-log`](.claude/skills/decision-log/SKILL.md)** спрацьовує **до** написання коду, коли в роботі виникла розвилка, якої немає в `docs/`.
Оформлює рішення як ADR (шаблон — [`adr-template.md`](.claude/skills/decision-log/adr-template.md)) або, якщо це свідоме спрощення, як рядок [реєстру технічного боргу](docs/05-Development-Plan.md#реєстр-технічного-боргу) (шаблон — [`tech-debt-row.md`](.claude/skills/decision-log/tech-debt-row.md)).
Борг записується **в момент прийняття**, а не тоді, коли почав заважати. Саме цей скіл виробив 50 ADR у документації.

**[`screen`](.claude/skills/screen/SKILL.md)** — рецепт екрана в цьому проєкті: чотири типи (`View`, `ViewModel`, `ViewState`, `ViewStateFactory`), Router, залежності фічі, локалізація, доступність і супутні тести.
Завдяки йому всі чотири екрани збудовані однаково, а не «схоже».

### ⌨️ Command — `/next-step`

Головний робочий цикл, який виконується строго послідовно:

1. Прочитати план і знайти **перший крок, у якому є хоч один невідмічений чекбокс**.
   Джерело правди про прогрес — чекбокси, **не `git log` і не пам'ять**; якщо вони розходяться — зупинитись і сказати про розбіжність, а не вгадувати.
2. Показати обсяг: мету, список файлів, усі чекбокси дослівно, критерій завершення, типову помилку — і **дочекатись підтвердження**. Мовчання згодою не вважається.
3. Для доменних кроків — **спочатку тести**: тест-кейси вже написані таблицями в [04-Testing.md](docs/04-Testing.md), їх переносять, а не вигадують заново.
   Побачити червоне до реалізації — частина процедури: тест, який жодного разу не був червоним, нічого не доводить.
4. Реалізація → Definition of Done → готова команда коміту.

### 🪝 Hooks — два, і кожен на своїй події

| Хук | Подія | Що робить |
|---|---|---|
| [`swiftlint-changed-file.sh`](.claude/hooks/swiftlint-changed-file.sh) | `PostToolUse` на `Write`/`Edit` | SwiftLint `--strict` по одному щойно записаному файлу |
| [`check-layers-on-stop.sh`](.claude/hooks/check-layers-on-stop.sh) | `Stop` | Вартовий меж шарів по проєкту цілком |

Різниця в події — не деталь, а суть:

- **SwiftLint на `PostToolUse`**, бо правку вже застосовано й лінтеру є що читати з диска.
  Це скорочує час до виявлення порушення з «наступна збірка» до «наступний запис».
- **Вартовий на `Stop`**, бо він дивиться на проєкт цілком, а посеред кроку половини файлів ще не існує: новий тип уже згадується, а його файл ще не записаний.
  На `PostToolUse` це давало б хибні спрацювання на кожній другій правці.
  `Stop` — єдиний момент, коли стан проєкту зобов'язаний бути когерентним.

Вартовий має захист від зациклення: після `BLOCK_LIMIT = 2` невдалих спроб він перестає блокувати й передає справу людині — інакше агент, який не вміє полагодити порушення, крутився б у нескінченному циклі «завершити → заблоковано → спробувати ще раз».

### ⚙️ Settings — політика, а не список зручностей

[`.claude/settings.json`](.claude/settings.json) описує, що агенту дозволено:

| | |
|---|---|
| 🚫 **deny** | `git commit`, `git push`, `git reset --hard`, `git rebase`, `sudo`, `curl`, `wget`, читання `.env`, `~/.ssh`, `~/.aws` |
| ❓ **ask** | `rm`, `xcodebuild`, `git checkout`, `git restore`, `git stash` |
| ✅ **allow** | `Scripts/test.sh`, `Scripts/check-layers.sh`, `swiftlint`, `xcrun simctl`, read-only команди git |

Два наслідки варто прочитати уважно:

- **`git commit` у `deny`**, а `xcodebuild` в `ask` — тому команда коміту завжди **показується користувачу, а не виконується**, а тести йдуть через скрипт, бо голий `xcodebuild` спершу питає.
- **`.claude/settings.local.json` навмисно в `.gitignore`.**
  Спільні правила команди живуть у git; персональні дозволи, збережені кнопкою «Yes, don't ask again», — ні.
  Інакше дозвіл, який один розробник дав собі на своїй машині, мовчки поширився б на всю команду.

### 🔧 Tools — виконавці правил

| Інструмент | Що гарантує |
|---|---|
| [`Scripts/test.sh`](Scripts/test.sh) | Фіксований симулятор, без паралельних клонів, повний лог на диску |
| [`Scripts/check-layers.sh`](Scripts/check-layers.sh) | Межі шарів + `--self-test`, який перевіряє самого вартового |
| [`.swiftlint.yml`](.swiftlint.yml) | Один конфіг на весь проєкт; у хуку немає жодного власного правила |

Вартовий і лінтер підключені **і** як build phase, **і** як хук — тож `xcodebuild build` проганяє їх сам, незалежно від того, хто й чим писав код.

---

## 💻 Приклади запуску Claude

Встановлення — [офіційна документація Claude Code](https://docs.claude.com/en/docs/claude-code/overview).
Усі команди виконуються з кореня репозиторію.

**Інтерактивна сесія:**

```bash
claude
```

**Сесія з початковим промптом** (той самий, що в [плані розробки](docs/05-Development-Plan.md#як-користуватись-у-новій-сесії)):

```bash
claude "Прочитай docs/README.md і docs/05-Development-Plan.md, знайди перший невідмічений крок і виконай тільки його"
```

**Продовжити останню сесію:**

```bash
claude --continue
```

**Обрати сесію зі списку попередніх:**

```bash
claude --resume
```

**Разове питання без інтерактивного режиму** (headless, зручно для скриптів):

```bash
claude -p "Прожени Scripts/check-layers.sh і поясни кожне порушення, яке він знайшов"
```

### Усередині сесії

Виконати наступний крок плану цілком — від підтвердження обсягу до команди коміту:

```
/next-step
```

Записати архітектурне рішення як ADR або як рядок реєстру техборгу:

```
/decision-log
```

Викликати незалежну перевірку Definition of Done — звичайним проханням, субагент підхопиться сам:

```
Перевір крок 20 субагентом dod-check: ось діапазон змін — git show 0a2824f
```

Побудувати новий екран за рецептом проєкту:

```
Додай екран історії бронювань за скілом screen
```

---

## 🗂 Структура репозиторію

```
RestaurantReservation/
├── RestaurantReservation/              # Код застосунку
│   ├── Domain/                         # Ядро: тільки Foundation, синхронне, без побічних ефектів
│   │   ├── Entities/                   #   Restaurant, Reservation, DiningTable
│   │   ├── ValueObjects/               #   TimeSlot, PartySize, Seats, OperatingHours…
│   │   ├── Services/                   #   TableAllocation — політика вибору столика
│   │   ├── Repositories/               #   Протоколи (єдине місце, де дозволений async)
│   │   └── Errors/                     #   Typed throws на кожен скінченний набір помилок
│   ├── Application/                    # Оркестрація
│   │   ├── UseCases/                   #   Команди й запити
│   │   ├── ReadModels/                 #   Плоскі DTO для UI
│   │   └── Environment/                #   DateProvider, ReservationIDGenerator — весь недетермінізм
│   ├── Infrastructure/                 # Реалізації сховищ
│   │   ├── JSON/                       #   Каталог ресторанів із бандлу
│   │   ├── InMemory/                   #   Бронювання (actor, атомарність BR-7)
│   │   └── Resources/                  #   restaurants.json
│   ├── Features/                       # Presentation, по вертикалі на фічу
│   │   ├── RestaurantCatalog/          #   List, Details, Routing
│   │   └── Reservations/               #   List, Details, Routing
│   ├── DesignSystem/                   # Tokens, Components, Modifiers — не знає ані мови, ані домену
│   ├── App/                            # Composition Root, TabBar, AppRouter
│   └── Localizable.xcstrings           # Усі показувані рядки, жодного літерала в коді
├── RestaurantReservationTests/         # Swift Testing: Domain, Application, Presentation, TestSupport
├── RestaurantReservationUITests/       # XCUITest: smoke-запуск і наскрізний флоу бронювання
├── Scripts/                            # test.sh, check-layers.sh
├── docs/                               # Уся документація (див. дерево нижче)
├── .claude/                            # Конфігурація агента: agents, skills, commands, hooks, settings
├── CLAUDE.md                           # Правила проєкту для Claude Code
├── .swiftlint.yml                      # Конфіг лінтера
└── LICENSE                             # MIT
```

---

## 📚 Документація

Уся документація — в [`docs/`](docs/). Починати варто з [індексу](docs/README.md).

<div align="center">

```
docs/
├── README.md ─────────── індекс, планка якості, ключові рішення в одному абзаці
├── 01-Specification.md ─ що будуємо і за якими правилами
├── 02-Domain-Model.md ── агрегати, value objects, інваріанти
├── 03-Architecture.md ── шари, MVVM, DI, concurrency, 50 ADR
├── 04-Testing.md ─────── піраміда й готові таблиці тест-кейсів
└── 05-Development-Plan.md ─ 23 кроки, Definition of Done, реєстр боргу
```

</div>

### 📄 [`docs/README.md`](docs/README.md) — індекс

Точка входу: планка якості, ключові рішення в одному абзаці, таблиця змін щодо початкового ТЗ.

### 📄 [`01-Specification.md`](docs/01-Specification.md) — специфікація

| Розділ | |
|---|---|
| [1. Мета](docs/01-Specification.md#1-мета) | Навіщо проєкт існує |
| [**1.1 Рівень якості коду — базова вимога**](docs/01-Specification.md#11-рівень-якості-коду--базова-вимога) | ⭐ Головний розділ усієї документації |
| [2. Термінологія (ubiquitous language)](docs/01-Specification.md#2-термінологія-ubiquitous-language) | Спільна мова коду й тексту |
| [3. Функціональні вимоги](docs/01-Specification.md#3-функціональні-вимоги) | Екрани й сценарії |
| [4. Бізнес-правила](docs/01-Specification.md#4-бізнес-правила) | BR-1…BR-12 |
| [5. Робочі години й час](docs/01-Specification.md#5-робочі-години-й-час) | Часові пояси, overnight-розклад |
| [6. Поза скоупом v1](docs/01-Specification.md#6-поза-скоупом-v1) | Що свідомо не робимо |
| [7. Персистентність v1](docs/01-Specification.md#7-персистентність-v1) | JSON + пам'ять, і чому |
| [8. Критерій готовності](docs/01-Specification.md#8-критерій-готовності) | Коли v1 вважається завершеною |

### 📄 [`02-Domain-Model.md`](docs/02-Domain-Model.md) — доменна модель

| Розділ | |
|---|---|
| [1. Агрегати](docs/02-Domain-Model.md#1-агрегати) | `Restaurant` і `Reservation`, межі консистентності |
| [2. Value Objects](docs/02-Domain-Model.md#2-value-objects) | Валідний стан як єдиний можливий |
| [3. Сутності](docs/02-Domain-Model.md#3-сутності) | Ідентичність і життєвий цикл |
| [4. Статус як похідна величина](docs/02-Domain-Model.md#4-статус-як-похідна-величина) | Чому статус не зберігається |
| [5. Створення бронювання: фабрика на корені агрегату](docs/02-Domain-Model.md#5-створення-бронювання-фабрика-на-корені-агрегату) | Capability token як доказ пройдених перевірок |
| [6. BR-7 перетинає межу агрегату](docs/02-Domain-Model.md#6-br-7-перетинає-межу-агрегату) | Найцікавіше місце моделі |
| [7. Доменні сервіси](docs/02-Domain-Model.md#7-доменні-сервіси) | `TableAllocation` і детермінований вибір |
| [8. Помилки](docs/02-Domain-Model.md#8-помилки) | Typed throws на кожен набір |
| [9. Протоколи репозиторіїв](docs/02-Domain-Model.md#9-протоколи-репозиторіїв) | Домен оголошує потребу, не знаючи про сховище |
| [10. Concurrency-контракт шару](docs/02-Domain-Model.md#10-concurrency-контракт-шару) | `Sendable` і синхронність |

### 📄 [`03-Architecture.md`](docs/03-Architecture.md) — архітектура

| Розділ | |
|---|---|
| [1. Платформа](docs/03-Architecture.md#1-платформа) | Версії, таргет, налаштування збірки |
| [2. Шари й структура](docs/03-Architecture.md#2-шари-й-структура) | ⭐ Правила залежностей — те, що стереже вартовий |
| [3. Application-шар](docs/03-Architecture.md#3-application-шар) | Use cases, read models, оточення |
| [4. Presentation: MVVM + ViewState](docs/03-Architecture.md#4-presentation-mvvm--viewstate) | Immutable стан і фабрика |
| [5. Навігація: Router](docs/03-Architecture.md#5-навігація-router) | Хто володіє стеком |
| [6. Dependency Injection](docs/03-Architecture.md#6-dependency-injection) | Constructor injection, Composition Root |
| [7. TabBar і трирівнева навігація](docs/03-Architecture.md#7-tabbar-і-трирівнева-навігація) | Вкладки, стеки, модальні екрани |
| [8. Concurrency](docs/03-Architecture.md#8-concurrency) | Swift 6 strict, що заборонено й чому |
| [9. DesignSystem](docs/03-Architecture.md#9-designsystem) | Токени, компоненти, модифікатори |
| [10. Що SwiftUI-специфічного тренує кожен екран](docs/03-Architecture.md#10-що-swiftui-специфічного-тренує-кожен-екран) | Навчальна карта |
| [**11. Стандарти інженерної якості**](docs/03-Architecture.md#11-стандарти-інженерної-якості) | ⭐ Лінтер, логування, локалізація, доступність, рев'ю |
| [**12. Architecture Decision Records**](docs/03-Architecture.md#12-architecture-decision-records) | ⭐ 50 ADR: кожне рішення з контекстом і наслідками |

### 📄 [`04-Testing.md`](docs/04-Testing.md) — тестування

| Розділ | |
|---|---|
| [1. Піраміда](docs/04-Testing.md#1-піраміда) | Розподіл між рівнями |
| [2. `TestSupport`](docs/04-Testing.md#2-testsupport) | Фікстури, стаби, детерміновані провайдери |
| [3. Домен](docs/04-Testing.md#3-домен) | Готові таблиці тест-кейсів |
| [4. Application](docs/04-Testing.md#4-application) | Оркестрація проти справжніх сховищ |
| [5. Контрактні тести репозиторіїв](docs/04-Testing.md#5-контрактні-тести-репозиторіїв) | Один контракт — усі реалізації |
| [6. ViewStateFactory](docs/04-Testing.md#6-viewstatefactory) | Чиста функція, найдешевші тести UI |
| [7. ViewModel](docs/04-Testing.md#7-viewmodel) | Стан після `await` і його свідок |
| [8. UI-тести](docs/04-Testing.md#8-ui-тести) | Smoke і наскрізний флоу |
| [9. Чого не тестуємо](docs/04-Testing.md#9-чого-не-тестуємо) | Свідомі межі |
| [10. Ціль покриття](docs/04-Testing.md#10-ціль-покриття) | Число й що воно означає |

### 📄 [`05-Development-Plan.md`](docs/05-Development-Plan.md) — план розробки

Робочий документ і **єдине джерело правди про прогрес**: чекбокси в ньому, а не git log.

| Розділ | |
|---|---|
| [Як користуватись у новій сесії](docs/05-Development-Plan.md#як-користуватись-у-новій-сесії) | Стартовий промпт і п'ять правил |
| [Планка якості](docs/05-Development-Plan.md#планка-якості) | Діє на кожному кроці без винятків |
| [**Definition of Done**](docs/05-Development-Plan.md#definition-of-done) | ⭐ 11 обов'язкових пунктів |
| [Глобальні конвенції](docs/05-Development-Plan.md#глобальні-конвенції) | Іменування, файли, локалізація, заборони |
| [Реєстр технічного боргу](docs/05-Development-Plan.md#реєстр-технічного-боргу) | Кожне свідоме спрощення з датою й причиною |

<details>
<summary><b>📋 Усі 23 кроки розробки — розгорнути</b></summary>

**Фундамент**

- [Крок 0 — Підготовка проєкту](docs/05-Development-Plan.md#крок-0--підготовка-проєкту)

**Домен** (тести спершу)

- [Крок 1 — Ідентифікатори, `PartySize`, `Seats`](docs/05-Development-Plan.md#крок-1--ідентифікатори-partysize-seats)
- [Крок 2 — `ReservationDuration` і `TimeSlot`](docs/05-Development-Plan.md#крок-2--reservationduration-і-timeslot)
- [Крок 3 — Робочі години](docs/05-Development-Plan.md#крок-3--робочі-години)
- [Крок 4 — `Address`, `DiningTable`, `Restaurant`](docs/05-Development-Plan.md#крок-4--address-diningtable-restaurant)
- [Крок 5 — `Reservation`, статус, скасування](docs/05-Development-Plan.md#крок-5--reservation-статус-скасування)
- [Крок 6 — Політика вибору столика](docs/05-Development-Plan.md#крок-6--політика-вибору-столика)
- [Крок 7 — `checkAvailability` і `reserve`](docs/05-Development-Plan.md#крок-7--checkavailability-і-reserve)
- [Крок 8 — Протоколи репозиторіїв](docs/05-Development-Plan.md#крок-8--протоколи-репозиторіїв)

**Інфраструктура**

- [Крок 9 — JSON-каталог ресторанів](docs/05-Development-Plan.md#крок-9--json-каталог-ресторанів)
- [Крок 10 — In-memory сховище бронювань](docs/05-Development-Plan.md#крок-10--in-memory-сховище-бронювань)

**Application**

- [Крок 11 — Абстракції оточення](docs/05-Development-Plan.md#крок-11--абстракції-оточення)
- [Крок 12 — Use cases: запити](docs/05-Development-Plan.md#крок-12--use-cases-запити)
- [Крок 13 — Use cases: команди та read models](docs/05-Development-Plan.md#крок-13--use-cases-команди-та-read-models)

**Presentation**

- [Крок 14 — DesignSystem](docs/05-Development-Plan.md#крок-14--designsystem)
- [Крок 15 — Каркас застосунку: TabBar і роутери](docs/05-Development-Plan.md#крок-15--каркас-застосунку-tabbar-і-роутери)
- [Крок 16 — Екран списку ресторанів](docs/05-Development-Plan.md#крок-16--екран-списку-ресторанів)
- [Крок 17 — Деталі ресторану й форма бронювання](docs/05-Development-Plan.md#крок-17--деталі-ресторану-й-форма-бронювання)
- [Крок 18 — Список бронювань](docs/05-Development-Plan.md#крок-18--список-бронювань)
- [Крок 19 — Деталі бронювання](docs/05-Development-Plan.md#крок-19--деталі-бронювання)
- [Крок 20 — Поліш і завершення](docs/05-Development-Plan.md#крок-20--поліш-і-завершення)

**Ще не зроблено**

- [Крок 21 — Міграція на SPM](docs/05-Development-Plan.md#крок-21--міграція-на-spm)
- [Крок 22 — CI](docs/05-Development-Plan.md#крок-22--ci)

</details>

---

## 📊 Статус

**Версія 0.1** — виконано кроки 0–20 з 23.

| | |
|---|---|
| ✅ Домен, Application, Infrastructure, усі 4 екрани | Готово |
| ✅ 332 тести в 45 сюїтах, збірка без жодного warning у strict concurrency | Готово |
| ✅ 50 ADR, реєстр технічного боргу | Готово |
| ⬜ [Крок 21 — міграція на SPM](docs/05-Development-Plan.md#крок-21--міграція-на-spm) | Межі шарів стане тримати компілятор, а не скрипт |
| ⬜ [Крок 22 — CI](docs/05-Development-Plan.md#крок-22--ci) | Збірка, тести, лінтер і вартовий на кожен push |

Один крок = один коміт із префіксом `step-NN:`.
Повідомлення пояснює **чому**, а не **що**: `git diff` показує, що змінилось, а коміт має пояснити, якої проблеми це рішення уникає.

---

## 📄 Ліцензія

[MIT](LICENSE) © 2026 Oleksandr Abakumov

Використовуйте як зразок, розбирайте на частини, копіюйте підходи.
Якщо цей репозиторій став вам у пригоді для навчання — ціль досягнута.
