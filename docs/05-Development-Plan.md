# Покроковий план розробки

Робочий документ.
Кроки виконуються послідовно, кожен завершується збіркою й зеленими тестами.
Чекбокси відмічаються по ходу — документ є єдиним джерелом правди про прогрес між сесіями.

---

## Як користуватись у новій сесії

Стартовий промпт:

```text
Проєкт: /Users/developer/Documents/Projects/SwiftUI/RestaurantReservation
Прочитай docs/README.md і docs/05-Development-Plan.md.
Знайди перший невідмічений крок і виконай тільки його.
Після завершення онови чекбокси в плані.
```

Правила роботи:

1. **Один крок за раз.** Не забігати вперед, навіть якщо наступний крок здається тривіальним.
2. **Тести в тому ж кроці, що й код.** Крок без зелених тестів не вважається завершеним.
3. Для доменних кроків — **спочатку тести**, потім реалізація. Таблиці тест-кейсів уже готові в [04-Testing.md](04-Testing.md).
4. Після кожного кроку — збірка без warning-ів у Swift 6 strict concurrency.
5. Якщо крок вимагає рішення, якого немає в документації, — рішення записується як новий ADR в [03-Architecture.md](03-Architecture.md), а не залишається в чаті.

---

## Планка якості

Діє на кожному кроці без винятків: **код рівня Senior iOS Engineer у продакшені великого продукту з великою командою**.
Формулювання й наслідки — [ТЗ, розділ 1.1](01-Specification.md#11-рівень-якості-коду--базова-вимога), конкретні стандарти — [Архітектура, розділ 11](03-Architecture.md#11-стандарти-інженерної-якості).

Аргумент «це ж навчальний проєкт» не є підставою спростити реалізацію.
Він є підставою лише скоротити обсяг функцій — і тоді скорочення записується в [розділ 6 ТЗ](01-Specification.md#6-поза-скоупом-v1).

## Definition of Done

Крок вважається завершеним лише коли виконано **всі** пункти.
Це не церемонія: кожен пункт відповідає одному класу проблем, які інакше накопичуються непомітно.

- [ ] Функціональність кроку реалізована повністю, без заглушок і закоментованого коду.
- [ ] Тести кроку написані й зелені; кожне нове правило має тест, що падає при видаленні правила.
- [ ] Збірка без жодного попередження в Swift 6 strict concurrency.
- [ ] SwiftLint `--strict` без зауважень.
- [ ] Скрипт-вартовий меж шарів проходить.
- [ ] Немає `print`, `TODO`, `FIXME`, force unwrap, force try, force cast.
- [ ] Усі показувані користувачу рядки — у String Catalog, не в коді.
- [ ] Докстрінги на всьому, де контракт неочевидний: інваріанти, семантика, межі консистентності, значущий порядок перевірок.
- [ ] Нові архітектурні рішення записані як ADR **до** реалізації.
- [ ] Будь-яке свідоме спрощення записане в [реєстр технічного боргу](#реєстр-технічного-боргу).
- [ ] Один коміт із префіксом `step-NN:`, повідомлення пояснює **чому**, а не **що**.

## Глобальні конвенції

Щоб не повторювати в кожному кроці.

**Файли.** Один основний тип на файл, ім'я файлу = ім'я типу.
Розширення (`extension Restaurant { ... }`) — у файлі свого типу, доки не розростеться.

**Access control.** `public` не пишемо ніде — таргет один ([ADR-12](03-Architecture.md#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21)).
`private` і `fileprivate` — там, де вони реально щось захищають.
Решта — дефолтний `internal`.

**Домен.** Жодного `Date()`, `UUID()`, `async`, `import` крім `Foundation`.
Час і ідентифікатори — тільки параметрами.

**Тести.** Swift Testing.
Іменування suite = ім'я типу, що тестується: `@Suite("TimeSlot")`.
Іменування тесту — речення, що описує правило: `@Test("суміжні слоти не перетинаються")`.
Стаби/спаї/фейки — у `RestaurantReservationTests/TestSupport/`, ніколи в основному таргеті.

**Помилки.** Typed throws (`throws(ReservationError)`) скрізь, де набір помилок скінченний і відомий.

**Commit.** Один крок = один коміт із префіксом `step-NN:`.

---

## Крок 0 — Підготовка проєкту

**Мета:** чистий проєкт із правильними налаштуваннями й структурою папок.

- [x] Видалити `RestaurantReservation/Item.swift` і `RestaurantReservation/ContentView.swift`.
- [x] У `RestaurantReservationApp.swift` прибрати `import SwiftData`, `sharedModelContainer`, `.modelContainer(...)`; залишити порожній `WindowGroup { Text("…") }`.
- [x] Build Settings: `IPHONEOS_DEPLOYMENT_TARGET = 18.0`.
- [x] Build Settings: `SWIFT_VERSION = 6.0`.
- [x] Build Settings: `SWIFT_STRICT_CONCURRENCY = complete`.
- [x] Створити структуру папок із [Архітектури, розділ 2](03-Architecture.md#2-шари-й-структура) — синхронізовані групи підхоплять їх автоматично.
- [x] Створити дзеркальну структуру в `RestaurantReservationTests/` + папку `TestSupport/`.
- [x] Перевірити, що тестовий таргет використовує Swift Testing (`import Testing` компілюється).

Інфраструктура якості — робиться зараз, а не «потім», бо доганяти її на готовій кодовій базі коштує кратно дорожче:

- [x] SwiftLint: конфіг у корені репозиторію, build phase, `force_unwrapping` / `force_try` / `force_cast` / `implicitly_unwrapped_optional` / `todo` як **помилки**.
- [x] Build-phase скрипт-вартовий меж шарів (обов'язковий): падає, якщо файл у `Domain/` містить `import SwiftUI`, `URLSession`, `UserDefaults`, `Date()`, `UUID()`, або якщо файл у `Features/` згадує типи з `Infrastructure/`.
- [x] String Catalog `Localizable.xcstrings` створений, навіть поки порожній.
- [x] `AppLogger` поки не потрібен, але `print` уже заборонений лінтером.

Зроблено понад список — рішення, яких вимагала реальність проєкту:

- [x] **ADR-14**: `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated`. Шаблон Xcode 26 ставить `MainActor`, і за цієї настройки домен став би неявно ізольованим до головного актора, що ламає атомарність BR-7.
- [x] Мовні настройки Swift винесені на рівень **проєкту**, таргетні перевизначення видалені: одна настройка — одне місце оголошення.
- [x] `Scripts/check-layers.sh --self-test` — вартовий підкладає собі завідомі порушення й вимагає, щоб вони впали. На порожньому проєкті «скрипт пройшов» інакше нічого не доводить.
- [x] `BuildConfigurationTests` — тест, що читає `MinimumOSVersion` зі зібраного бандла. Рішення ADR-01 не має представлення в коді, тож інакше регресія при оновленні Xcode помітна лише на пристрої користувача.
- [x] Шаблонні `RestaurantReservationUITests` видалені, замість них `LaunchSmokeTests` — прямий тест критерію кроку «запускається з порожнім екраном». Порожній UI-таргет не лінкується, тому файл там потрібен уже зараз.
- [x] `EXCLUDED_SOURCE_FILE_NAMES = .gitkeep` — синхронізовані групи інакше копіюють плейсхолдери порожніх папок у бандл як ресурси.
- [x] Вартовий і лінтер відкалібровані під мету проєкту: інструменти обслуговують практику DDD і SwiftUI, а не змагаються з нею. Лінтер ловить класи помилок, не форматування; вартовий не рахує порушенням ані згадку в коментарі, ані власний тип фічі з іменем, що збігається з інфраструктурним. Наслідки — рядок 6 реєстру технічного боргу.

CI налаштовується наприкінці, [кроком 22](#крок-22--ci), після міграції на SPM — інакше конфіг довелося б переписувати під новий граф таргетів.
До того всі перевірки Definition of Done виконуються локально.

**Критерій:** проєкт збирається й запускається з порожнім екраном; 0 warning-ів; лінтер і вартовий проходять локально.

**Довідка:** [ADR-01](03-Architecture.md#adr-01--мінімальна-версія-ios-180), [ADR-10](03-Architecture.md#adr-10--swiftdata-не-використовується-у-v1), [ADR-12](03-Architecture.md#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21), [ADR-13](03-Architecture.md#adr-13--планка-якості-продакшен-великого-продукту), [стандарти якості](03-Architecture.md#11-стандарти-інженерної-якості).

---

## Крок 1 — Ідентифікатори, `PartySize`, `Seats`

**Мета:** перші value objects і звичка «валідний стан — єдиний можливий».

**Файли:** `Domain/ValueObjects/` — `RestaurantID.swift`, `DiningTableID.swift`, `ReservationID.swift`, `PartySize.swift`, `Seats.swift`.
`Domain/Errors/PartySizeError.swift`, `Domain/Errors/SeatsError.swift`.

- [ ] Три ID-типи: обгортка над `UUID`, `Hashable`, `Sendable`. Окремі типи, не `typealias`.
- [ ] `PartySize`: інваріант `>= 1`, `throws(PartySizeError)`. Верхньої межі **немає** — це політика ресторану.
- [ ] `Seats`: інваріант `>= 1`. Окремий тип від `PartySize`, попри однакове представлення.
- [ ] Тести з [04-Testing, Value Objects](04-Testing.md#value-objects).

**Критерій:** неможливо створити `PartySize(0)`; `PartySize(50)` створюється.

**Типова помилка:** зашити `<= 10` у `PartySize`.
Це вимога BR-2, і вона належить `Restaurant`, а не VO — див. [02-Domain-Model, PartySize](02-Domain-Model.md#partysize).

---

## Крок 2 — `ReservationDuration` і `TimeSlot`

**Мета:** найважливіший VO у проєкті.
Тут живе BR-7.

**Файли:** `Domain/ValueObjects/ReservationDuration.swift`, `TimeSlot.swift`, `Domain/Errors/DurationError.swift`.

- [ ] `ReservationDuration`: `30...240` хвилин, кратність 15, три різні помилки.
- [ ] `TimeSlot`: `start: Date`, `duration`, обчислюваний `end`.
- [ ] `overlaps(_:)` із семантикою напіввідкритого інтервалу `[start, end)`.
- [ ] Докстрінг на `overlaps` із явною згадкою, що дотик кінцями перетином не є.
- [ ] Параметризований тест на **усі вісім** рядків таблиці з [04-Testing](04-Testing.md#timeslotoverlaps--критичний-набір), включно з перевіркою симетричності.

**Критерій:** 18:00–20:00 і 20:00–22:00 не перетинаються; тест на симетричність зелений.

**Типова помилка:** `start <= other.end && other.start <= end`.
Одне зайве `=` — і застосунок відмовляє в бронюванні одразу після попереднього.

---

## Крок 3 — Робочі години

**Мета:** найскладніша обчислювальна частина домену.

**Файли:** `Domain/ValueObjects/TimeOfDay.swift`, `DayHours.swift`, `OperatingHours.swift`, `Weekday.swift`.

- [ ] `TimeOfDay`: година `0...23`, хвилина `0...59`.
- [ ] `DayHours`: `open`, `close`; `isOvernight` = `close <= open`.
- [ ] `OperatingHours`: `[Weekday: DayHours?]`, `nil` = вихідний.
- [ ] `covers(_ slot:in timeZone:calendar:) -> Bool` — перевіряє день початку слота **і попередній день**, щоб накрити overnight-інтервали.
- [ ] `isOpen(at:in:calendar:)` для бейджа «відчинено зараз».
- [ ] Тести з [04-Testing, OperatingHours](04-Testing.md#operatinghourscovers) — усі дев'ять рядків.

**Критерій:** слот 00:30–01:30 при розкладі 18:00–02:00 валідний; слот 01:30–03:00 — ні.

**Порада:** цей крок робити строго TDD.
Написати всі дев'ять тестів, побачити червоне, потім реалізовувати.
Логіка з переходом через північ практично не пишеться правильно з першого разу без тестів.

---

## Крок 4 — `Address`, `DiningTable`, `Restaurant`

**Мета:** агрегат `Restaurant` без логіки бронювання.

**Файли:** `Domain/ValueObjects/Address.swift`, `Domain/Entities/DiningTable.swift`, `Restaurant.swift`.

- [ ] `Address`: `street`, `city`.
- [ ] `DiningTable`: `id`, `label`, `seats`, метод `canSeat(_ party: PartySize) -> Bool`.
- [ ] `Restaurant`: `id`, `name`, `address`, `timeZone`, `operatingHours`, `tables`, `maxPartySize`.
- [ ] Інваріанти агрегату при створенні: непорожній `tables`, унікальні `label`.
- [ ] `table(with:)`, `isOpen(at:calendar:)`.
- [ ] Тести інваріантів агрегату.

**Критерій:** неможливо створити ресторан без столиків або з дублікатами міток.

---

## Крок 5 — `Reservation`, статус, скасування

**Мета:** другий агрегат і похідний статус.

**Файли:** `Domain/Entities/Reservation.swift`, `Domain/ValueObjects/ReservationStatus.swift`, `Domain/Errors/CancellationError.swift`.
`TableGrant` — у `Restaurant.swift` (див. нижче).

- [ ] `Reservation`: `id`, `restaurantID`, `tableID`, `partySize`, `slot`, `cancelledAt: Date?`.
- [ ] Посилання на інший агрегат **тільки за ID**, ніколи об'єктом.
- [ ] `status(at now: Date) -> ReservationStatus` — обчислюваний, порядок: `cancelled` → `completed` → `active`.
- [ ] `cancel(at now: Date) throws(CancellationError) -> Reservation` — повертає нове значення, не мутує.
- [ ] `TableGrant` у `Restaurant.swift` із `fileprivate init`; ініціалізатор `Reservation` вимагає грант.
- [ ] Тести з [04-Testing, Reservation](04-Testing.md#reservationcancel-і-status), включно з `now == slot.end` і пріоритетом `.cancelled` над `.completed`.

**Критерій:** `Reservation` неможливо створити поза `Restaurant.swift`; скасоване бронювання з минулим часом має статус `.cancelled`, не `.completed`.

**Довідка:** [02-Domain-Model, розділ 4](02-Domain-Model.md#4-статус-як-похідна-величина).

---

## Крок 6 — Політика вибору столика

**Мета:** єдиний доменний сервіс у моделі.

**Файли:** `Domain/Services/TableAllocation.swift`, `SmallestSufficientTableAllocation.swift`.

- [ ] Протокол `TableAllocation` із `allocate(party:slot:among:blockedBy:) -> DiningTableID?`.
- [ ] Реалізація: фільтр за місткістю → фільтр за перетином → мінімальні `seats` → tie-break за `label`.
- [ ] Тести з [04-Testing, allocation](04-Testing.md#smallestsufficienttableallocation) — усі вісім рядків.

**Критерій:** результат не залежить від порядку елементів у вхідному масиві.

**Типова помилка:** `tables.filter { ... }.min(by: { $0.seats < $1.seats })` без tie-break.
При двох столиках однакової місткості результат стане залежним від порядку, і тест буде флакі.

---

## Крок 7 — `checkAvailability` і `reserve`

**Мета:** фабричний метод на корені агрегату; тут сходяться всі правила.

**Файли:** `Domain/Entities/Restaurant.swift` (розширення), `Domain/Errors/ReservationError.swift`.

- [ ] `ReservationError`: `slotInThePast`, `partyTooLarge(max:)`, `restaurantClosed`, `noTableAvailable`.
- [ ] `checkAvailability(...) throws(ReservationError) -> DiningTable` із **фіксованим** порядком перевірок BR-3 → BR-2 → BR-5 → алокація.
- [ ] `reserve(...) throws(ReservationError) -> Reservation` реалізований **через** `checkAvailability`, без дублювання правил.
- [ ] Тести з [04-Testing](04-Testing.md#restaurantreserve--checkavailability), включно з тестом на пріоритет помилок.

**Критерій:** `checkAvailability` і `reserve` обирають той самий столик для того самого запиту; порядок помилок зафіксований тестом.

**Довідка:** [02-Domain-Model, розділ 5](02-Domain-Model.md#5-створення-бронювання-фабрика-на-корені-агрегату).

---

## Крок 8 — Протоколи репозиторіїв

**Мета:** dependency inversion; домен оголошує потребу.

**Файли:** `Domain/Repositories/RestaurantRepository.swift`, `ReservationRepository.swift`, `Domain/Errors/ReservationRepositoryError.swift`.

- [ ] Обидва протоколи `Sendable`, з сигнатурами з [02-Domain-Model, розділ 9](02-Domain-Model.md#9-протоколи-репозиторіїв).
- [ ] Докстрінг на `add`: атомарна перевірка BR-7, кидає `.tableAlreadyBooked`.
- [ ] Докстрінг на `blockingReservations`: скасовані не повертаються.
- [ ] Реалізацій поки немає — тільки контракти.

**Критерій:** домен повністю завершений і компілюється; усі доменні тести зелені; жодного `async` у самому домені поза цими протоколами.

Це природна точка для коміту й паузи — половину DDD-частини зроблено.

---

## Крок 9 — JSON-каталог ресторанів

**Мета:** перша інфраструктура; демонстрація того, що формат сховища не диктує форму домену.

**Файли:** `Infrastructure/JSON/RestaurantDTO.swift`, `JSONRestaurantRepository.swift`, `Infrastructure/Resources/restaurants.json`.

- [ ] DTO — **окремі** `Codable`-типи. Доменні типи `Codable` не отримують.
- [ ] Мапінг DTO → домен із валідацією; невалідний JSON = помилка, а не силувано створений агрегат.
- [ ] Сід: 3–4 ресторани, серед них один з overnight-розкладом і один із вихідним днем; 4–6 столиків різної місткості на ресторан.
- [ ] `JSONRestaurantRepository` як `actor`, декодує один раз і кешує.
- [ ] Тести: коректний JSON декодується; невалідний (0 столиків, дублікат мітки, місткість 0) кидає.

**Критерій:** усі ресторани з файлу перетворюються на валідні агрегати.

---

## Крок 10 — In-memory сховище бронювань

**Мета:** межа консистентності BR-7; найважливіший крок в інфраструктурі.

**Файли:** `Infrastructure/InMemory/InMemoryReservationRepository.swift`.
Тести: `RestaurantReservationTests/Infrastructure/ReservationRepositoryContract.swift`.

- [ ] `actor` зі словником `[ReservationID: Reservation]`.
- [ ] `add` перевіряє перетин **усередині актора** перед вставкою й кидає `.tableAlreadyBooked`.
- [ ] `blockingReservations` фільтрує за ресторанами, перетином і `cancelledAt == nil`.
- [ ] Контрактний набір тестів із [04-Testing, розділ 5](04-Testing.md#5-контрактні-тести-репозиторіїв) — усі десять рядків.
- [ ] Оформити контракт як параметризовану suite, що приймає фабрику репозиторію.
- [ ] Конкурентний тест: N одночасних `add` того самого слота через `withTaskGroup` → рівно один успіх.

**Критерій:** конкурентний тест стабільний на 100 прогонах.

**Довідка:** [02-Domain-Model, розділ 6](02-Domain-Model.md#6-br-7-перетинає-межу-агрегату).

---

## Крок 11 — Абстракції оточення

**Мета:** прибрати `Date()` і `UUID()` з усього коду, крім однієї точки.

**Файли:** `Application/Environment/DateProvider.swift`, `ReservationIDGenerator.swift` + реалізації.
Тестові реалізації — у `TestSupport/`.

- [ ] `DateProvider` + `SystemDateProvider`. Назва саме `DateProvider`, не `Clock` — колізія зі стандартною бібліотекою.
- [ ] `ReservationIDGenerator` + `UUIDReservationIDGenerator`.
- [ ] `FixedDateProvider` і `SequentialReservationIDGenerator` у `TestSupport`.
- [ ] Перевірити пошуком: `Date()` і `UUID()` більше не зустрічаються ніде, крім `System…`-реалізацій.

**Критерій:** `grep -rn 'Date()' RestaurantReservation/` дає рівно одне влучання.

---

## Крок 12 — Use cases: запити

**Файли:** `Application/UseCases/GetRestaurantsUseCase.swift`, `GetRestaurantAvailabilityUseCase.swift`, `Application/ReadModels/AvailabilityResult.swift`.

- [ ] Протокол + `Default…` реалізація для кожного.
- [ ] `GetRestaurantAvailabilityUseCase` викликає `restaurant.checkAvailability` і перетворює кинуту помилку на `.unavailable(error)`.
- [ ] Тести оркестрації зі стабів репозиторіїв.

**Критерій:** у реалізаціях немає жодного бізнес-`if` — усі рішення делеговані домену.

---

## Крок 13 — Use cases: команди та read models

**Файли:** `Application/UseCases/BookTableUseCase.swift`, `CancelReservationUseCase.swift`, `GetReservationsUseCase.swift`, `GetReservationDetailsUseCase.swift`.
`Application/ReadModels/ReservationSummary.swift`, `ReservationDetails.swift`.

- [ ] `BookTableCommand` як окремий тип, не набір параметрів.
- [ ] `DefaultBookTableUseCase` за анатомією з [03-Architecture, розділ 3](03-Architecture.md#анатомія-defaultbooktableusecase).
- [ ] `ReservationSummary` — join `Reservation` + назва ресторану + мітка столика + `TimeZone` ресторану.
- [ ] Сортування: активні за зростанням часу, історія за спаданням.
- [ ] Тести з [04-Testing, розділ 4](04-Testing.md#4-application), включно зі Spy-перевірками джерела часу й ID.

**Критерій:** Spy підтверджує, що в домен передано `dateProvider.now` та `idGenerator.next()`, а не прямі виклики.

Тут завершується вся не-UI частина застосунку.

---

## Крок 14 — DesignSystem

**Мета:** пісочниця для SwiftUI без бізнес-логіки.
Крок незалежний — його можна робити раніше, якщо захочеться перепочити від домену.

**Файли:** `DesignSystem/Tokens/`, `Components/`, `Modifiers/`.

- [ ] Токени `Spacing`, `Typography`, `Palette`, `CornerRadius` через `@Entry` в `EnvironmentValues`.
- [ ] Компоненти: `Card`, `StatusChip(title:tone:)`, `PrimaryButtonStyle`, `LoadingView`, `EmptyStateView`, `ErrorStateView(message:retry:)`.
- [ ] Жодних доменних типів у сигнатурах — `StatusChip` приймає `tone`, а не `ReservationStatus`.
- [ ] `#Preview` для кожного компонента: light, dark, збільшений Dynamic Type.

**Критерій:** усі превʼю рендеряться; `grep` по `DesignSystem/` не знаходить доменних типів.

**SwiftUI-теми:** `@Entry`, `ViewModifier`, `ButtonStyle`, `LabelStyle`, `#Preview` з трейтами.

---

## Крок 15 — Каркас застосунку: TabBar і роутери

**Мета:** застосунок уперше запускається з реальною навігацією.

**Файли:** `App/AppTab.swift`, `AppRouter.swift`, `RootTabView.swift`, `CompositionRoot.swift`, `RestaurantReservationApp.swift`.
`Features/RestaurantCatalog/Routing/CatalogRouter.swift`, `Features/Reservations/Routing/ReservationsRouter.swift`.

- [ ] `AppTab` — enum із двох кейсів.
- [ ] `CatalogRouter` і `ReservationsRouter`: типізований `[Route]`, `show`/`pop`/`popToRoot`, опційний `sheet`.
- [ ] Маршрути містять **тільки ідентифікатори**.
- [ ] `AppRouter`: `selectedTab`, обидва дочірні роутери, `showReservation(_:)`, `popToRoot(_:)`.
- [ ] `RootTabView` з `TabView(selection:)` та типізованим `Tab` (iOS 18).
- [ ] `NavigationStack` **усередині** кожної вкладки, не навколо `TabView`.
- [ ] Проксі-`Binding` для pop-to-root по повторному тапу активної вкладки.
- [ ] `CompositionRoot`: збирає репозиторії → use cases → залежності фіч → фабрики. Єдине місце з `InMemoryReservationRepository`.
- [ ] Тимчасові заглушки вмісту вкладок.
- [ ] Тести `AppRouter`: `showReservation` перемикає вкладку **і** ставить правильний path; повторний тап очищає стек.

**Критерій:** застосунок запускається, перемикається між вкладками, стек кожної вкладки зберігається при перемиканні.

**Довідка:** [03-Architecture, розділ 7](03-Architecture.md#7-tabbar-і-трирівнева-навігація).

**SwiftUI-теми:** `TabView` з `Tab`, `@Bindable`, `Binding` як звичайна структура, `NavigationStack(path:)`.

---

## Крок 16 — Екран списку ресторанів

**Мета:** перша повна вертикаль.
Патерн, закріплений тут, далі просто повторюється — варто витратити час на якість.

**Файли:** `Features/RestaurantCatalog/List/` — `RestaurantListView.swift`, `RestaurantListViewModel.swift`, `RestaurantListViewState.swift`, `RestaurantListViewStateFactory.swift`.
`Features/RestaurantCatalog/RestaurantCatalogDependencies.swift`, `RestaurantCatalogFactory.swift`.

- [ ] `ViewState` як **enum**: `.loading`, `.empty`, `.loaded([Row])`, `.failed(message:retryTitle:)`.
- [ ] `Row` містить лише готові рядки — жодних `Date` і жодних доменних типів.
- [ ] `ViewStateFactory` із ін'єктованими `Locale` і `Calendar`, чиста функція, `now` параметром.
- [ ] ViewModel: `@MainActor @Observable`, `state` як `private(set)`, порожній `init`, робота в `onAppear()`.
- [ ] Перевірка `Task.isCancelled` після кожного `await` перед записом у `state`.
- [ ] View: вичерпний `switch` по стану, `.task`, `.refreshable`, компоненти з `DesignSystem`.
- [ ] `RestaurantCatalogDependencies` + `RestaurantCatalogFactory`, підключені в `CompositionRoot`.
- [ ] `navigationDestination(for: CatalogRoute.self)` у кореневій View фічі.
- [ ] Тести ViewStateFactory і ViewModel із [04-Testing, розділи 6–7](04-Testing.md#6-viewstatefactory).
- [ ] `#Preview` для кожного стану через стаби use case-ів.

**Критерій:** список показує дані з JSON; тап відкриває заглушку деталей; усі чотири стани мають превʼю.

**Типова помилка:** обчислювати «відчинено зараз» у `body`.
Це має прийти вже готовим у `ViewState`.

---

## Крок 17 — Деталі ресторану й форма бронювання

**Мета:** найскладніший екран; основна маса SwiftUI-практики.

**Файли:** `Features/RestaurantCatalog/Details/` — View, ViewModel, ViewState, ViewStateFactory.

- [ ] Поля форми: дата, час, тривалість, кількість гостей — у ViewModel, біндинг через `@Bindable`.
- [ ] Перерахунок доступності при зміні будь-якого параметра.
- [ ] Debounce через `AsyncStream`, **без Combine**.
- [ ] Показ виділеного столика при `.available`.
- [ ] Інлайнові повідомлення для кожного `ReservationError` біля відповідного поля.
- [ ] Кнопка бронювання активна лише при `.available`.
- [ ] Успіх → виклик `onReservationCreated`, підставленого Composition Root із `appRouter.showReservation`.
- [ ] Тести: кожен `ReservationError` → правильне повідомлення; кнопка неактивна при `.unavailable`; замикання викликано з правильним ID.

**Критерій:** неможливо натиснути «Забронювати» при невалідному запиті; після бронювання відкривається друга вкладка з деталями.

**SwiftUI-теми:** `@Bindable`, `DatePicker`, `Stepper`, `Picker`, `.onChange(of:initial:)`, `.animation(value:)`, `AsyncStream`, focus management.

---

## Крок 18 — Список бронювань

**Файли:** `Features/Reservations/List/` — View, ViewModel, ViewState, ViewStateFactory.
`Features/Reservations/ReservationsDependencies.swift`, `ReservationsFactory.swift`.

- [ ] Секції «Активні» / «Історія».
- [ ] `.swipeActions` для скасування, `.confirmationDialog` для підтвердження.
- [ ] Оновлення при поверненні на вкладку.
- [ ] `.badge` на вкладці з кількістю активних.
- [ ] Час показується в часовому поясі ресторану з позначкою, якщо він відрізняється від пояса пристрою.
- [ ] Тести: розкладка по секціях, форматування, скасування, скасування з помилкою.

**Критерій:** скасоване бронювання анімовано переходить в історію; повторне бронювання того самого слота після скасування проходить.

---

## Крок 19 — Деталі бронювання

**Файли:** `Features/Reservations/Details/` — View, ViewModel, ViewState, ViewStateFactory.

- [ ] Повна інформація + адреса ресторану.
- [ ] Кнопка скасування у `.toolbar` **відсутня** для завершених і скасованих, а не задизейблена.
- [ ] `.alert` при помилці скасування.
- [ ] `.sensoryFeedback` на успішне скасування.
- [ ] Після скасування — оновлення екрана, без автоматичного `pop`.
- [ ] Тести: наявність дії скасування залежно від статусу.

**Критерій:** усі чотири екрани працюють, повний сценарій із [ТЗ, розділ 8](01-Specification.md#8-критерій-готовності) проходить вручну.

---

## Крок 20 — Поліш і завершення

- [ ] Launch-аргумент `-uiTesting`: `CompositionRoot` підставляє `FixedDateProvider` і детермінований набір даних.
- [ ] UI smoke-тест (XCTest): ресторан → бронювання → друга вкладка → скасування → історія.
- [ ] Dynamic Type до `accessibility3`, VoiceOver-мітки, dark mode.
- [ ] Порожні стани й тексти помилок вичитані.
- [ ] Прохід по чеклісту з [ТЗ, розділ 8](01-Specification.md#8-критерій-готовності).
- [ ] Мутаційна перевірка з [04-Testing, розділ 10](04-Testing.md#10-ціль-покриття): зламати `<` на `<=` в `overlaps`, прибрати перевірку `now`, зламати tie-break — переконатися, що тести червоніють.
- [ ] Фінальна збірка: 0 warning-ів у Swift 6 strict concurrency.

**Критерій:** усі правила BR-1…BR-12 мають тест, що падає при видаленні правила з коду.

---

## Крок 21 — Міграція на SPM

**Мета:** погасити єдиний свідомо взятий технічний борг і довести межі шарів до компіляторної гарантії.

Крок **обов'язковий**, а не опційний.
Вимога «продакшен великого продукту й великої команди» без модуляризації не виконується: модулі — це і є механізм, яким кодова база масштабується на команду.
До цього кроку межі тримала дисципліна, після нього — компілятор.

**Файли:** `Packages/ReservationKit/Package.swift` + перенесення папок у таргети.

- [ ] Створити пакет із сімома таргетами: `ReservationDomain`, `ReservationApplication`, `ReservationInfrastructure`, `DesignSystem`, `RestaurantCatalogFeature`, `ReservationFeature`, `TestSupport`.
- [ ] Граф залежностей — точно за таблицею з [Архітектури, розділ 2](03-Architecture.md#правила-залежностей).
- [ ] Перенести папки в таргети без зміни їхньої внутрішньої структури.
- [ ] Додати `import`-и; **зафіксувати кожну помилку компіляції** — це і є місця, де дисципліна давала збій.
- [ ] Розставити `public` там, де тип реально перетинає межу модуля, і тільки там.
- [ ] `TableGrant` можна спростити до `internal`-ініціалізатора: тепер межу тримає модуль. Рішення записати як ADR.
- [ ] Перенести тести у відповідні тестові таргети.
- [ ] Оновити скрипт-вартовий: більшість його правил стають надлишковими, залишити лише ті, що модулі не покривають.
- [ ] Оновити [ADR-12](03-Architecture.md#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21) і закрити рядок у реєстрі технічного боргу.

**Критерій:** проєкт зібрано з модулями; жодна фіча не бачить `Infrastructure`; жодна фіча не бачить іншу фічу; кількість помилок компіляції під час міграції зафіксована в ADR як метрика того, наскільки чисто трималися межі.

**Це найцінніший крок плану для самоперевірки.**
Нуль помилок означає, що межі трималися бездоганно.
Двадцять — що дисципліна без компілятора не працює, і це саме той висновок, заради якого варто пройти обидва етапи.

---

## Крок 22 — CI

**Мета:** перевести перевірки Definition of Done із «виконую локально й пам'ятаю» в автоматичний блокувальний контроль.

Крок стоїть останнім свідомо: до [кроку 21](#крок-21--міграція-на-spm) граф таргетів ще змінюється, і конфіг, написаний раніше, довелося б переписувати.

**Файли:** `.github/workflows/ci.yml` (або конфігурація Xcode Cloud), `Scripts/check-layers.sh`.

- [ ] Тригер: кожен push і кожен PR.
- [ ] Збірка на iOS 18 (мінімальна) і на актуальній iOS.
- [ ] Усі тести, включно з конкурентним тестом репозиторію.
- [ ] SwiftLint `--strict`.
- [ ] `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`.
- [ ] Скрипт-вартовий меж шарів як окремий job.
- [ ] Кешування SPM-залежностей і DerivedData.
- [ ] Публікація `.xcresult` як артефакту для розбору падінь.
- [ ] Захист гілки `main`: злиття лише при зеленому CI.

**Критерій:** PR із порушенням будь-якого пункту Definition of Done не зливається; зелений CI означає, що крок справді завершений.

**Довідка:** [Архітектура, розділ 11 → CI](03-Architecture.md#ci).

Після цього кроку ручна дисципліна замінена машинною — саме те, чим продакшен великої команди відрізняється від особистого проєкту.

---

## Реєстр технічного боргу

Ведеться письмово протягом усієї роботи.
Формат обов'язковий: **що спрощено — що зламається — коли стане проблемою — як гаситься**.
Незаписаний борг вважається забутим.

| # | Що спрощено | Що зламається | Коли стане проблемою | Погашення | Статус |
|---|---|---|---|---|---|
| 1 | Один таргет замість модулів | Компілятор не забороняє звернення через шар; `internal` не захищає інваріанти | Другий інженер або п'ята фіча | Крок 21 | відкрито |
| 2 | Бронювання лише в пам'яті | Дані зникають при перезапуску | Перший реальний користувач | Файловий репозиторій, один рядок у `CompositionRoot` | відкрито, поза скоупом v1 |
| 3 | Немає моделі гостя | Неможливо зв'язати бронювання з людиною | Поява авторизації | Новий VO + поле в `Reservation` | відкрито, поза скоупом v1 |
| 4 | Немає CI на кроках 0–21 | Перевірки Definition of Done тримаються на пам'яті автора; регресія лінтера чи меж шарів помічається не одразу | Перший пропущений локальний прогін | Крок 22 | відкрито |
| 5 | `ENABLE_USER_SCRIPT_SANDBOXING = NO` | Build-phase скрипти виконуються без пісочниці й мають повний доступ до файлової системи під час збірки | Поява стороннього інструменту в build phase або другого автора скриптів | Оголосити `inputPaths`/`outputPaths` точно й повернути `YES`, або перенести обидві перевірки в CI на кроці 22 | відкрито |
| 6 | Вартовий і лінтер свідомо звужені під мету проєкту | Вартовий не побачить згадки інфраструктурного типу, якщо фіча оголошує власний тип з таким самим іменем; лінтер не ловить стилістичних відхилень, лише класи помилок | Не стане проблемою в межах v1: обидва класи закриє компілятор на кроці 21 | Крок 21 замінює текстові евристики модульними межами | прийнято свідомо |

Нові рядки додаються в момент прийняття спрощення, а не в момент, коли воно почало заважати.

---

## Після завершення

Опційні напрямки.
Кожен перевіряє якість архітектури: якщо зміна виходить за межі очікуваного шару — абстракція неправильна.

| Напрямок | Що перевіряє | Очікуваний обсяг |
|---|---|---|
| Персистентність бронювань у файл | ізольованість інфраструктури | новий `actor` + 1 рядок у `CompositionRoot` |
| Альтернативна політика алокації | винесення політики за протокол | новий тип, що реалізує `TableAllocation` |
| Ім'я й телефон гостя | розширюваність агрегату | новий VO + поле в `Reservation` + поле форми |
| Заміна на реальний API | сенс протоколів репозиторіїв | новий код лише в `Infrastructure/` і `CompositionRoot` |
| Друга мова | якість інфраструктури локалізації | лише заповнення String Catalog, нуль правок у коді |

Останній рядок — найшвидша перевірка: якщо для другої мови довелося торкнутись хоч одного `.swift`-файлу, локалізацію зроблено неправильно.

---

## Орієнтовний обсяг

| Кроки | Тема | Час |
|---|---|---|
| 0 | Підготовка, лінтер, вартовий меж | ~1.5 год |
| 1–8 | Домен | ~8 год |
| 9–10 | Інфраструктура | ~3 год |
| 11–13 | Application | ~3 год |
| 14 | DesignSystem | ~2 год |
| 15 | Каркас і роутери | ~2 год |
| 16–19 | Екрани | ~11 год |
| 20 | Поліш | ~3 год |
| 21 | Міграція на SPM | ~3 год |
| 22 | CI | ~2 год |

Разом ≈ 38.5 годин.
Це навчальний проєкт, тому час на обдумування кожного рішення — не накладні витрати, а власне мета.
