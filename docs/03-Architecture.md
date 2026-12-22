# Технічна архітектура

## 1. Платформа

| Параметр | Значення |
|---|---|
| Мінімальна версія iOS | **18.0** |
| SDK / Xcode | iOS 26 SDK, Xcode 26 |
| Swift language mode | **6** (`SWIFT_VERSION = 6.0`) |
| Strict concurrency | `complete`, збірка без warning-ів |
| UI | SwiftUI, `Observation` |
| Combine | **не використовується** взагалі |
| Тести | Swift Testing (`import Testing`) |
| Залежності | жодних сторонніх |

Обґрунтування версії — [ADR-01](#adr-01--мінімальна-версія-ios-180).

---

## 2. Шари й структура

**Один Xcode-таргет, без SPM** — див. [ADR-12](#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21).
Шари виражені структурою папок і дисципліною, а не графом залежностей компілятора.

Проєкт створений на `objectVersion = 77` із synchronized folder groups: папка на диску автоматично стає групою в Xcode.
Достатньо створити структуру в терміналі — редагувати `project.pbxproj` не потрібно.

```
RestaurantReservation/
├── App/                       ← Composition Root, AppRouter, RootTabView
├── Domain/
│   ├── ValueObjects/
│   ├── Entities/
│   ├── Services/              ← TableAllocation
│   ├── Repositories/          ← лише протоколи
│   └── Errors/
├── Application/
│   ├── UseCases/
│   ├── ReadModels/            ← ReservationSummary, AvailabilityResult
│   └── Environment/           ← DateProvider, ReservationIDGenerator, FormattingContext
├── Infrastructure/
│   ├── InMemory/
│   ├── JSON/                  ← DTO + декодування
│   └── Resources/             ← restaurants.json
├── Features/
│   ├── RestaurantCatalog/
│   │   ├── List/
│   │   ├── Details/
│   │   └── Routing/
│   └── Reservations/
│       ├── List/
│       ├── Details/
│       └── Routing/
└── DesignSystem/
    ├── Tokens/
    ├── Components/
    └── Modifiers/

RestaurantReservationTests/
├── Domain/
├── Application/
├── Infrastructure/
├── Presentation/
└── TestSupport/               ← білдери, стаби, фікстури
```

### Правила залежностей

Ті самі, що були б при модулях, але тепер їх тримає дисципліна, а не компілятор.

| Шар | Може посилатися на | Категорично не може |
|---|---|---|
| `Domain` | `Foundation` | будь-який інший шар |
| `Application` | `Domain` | `Infrastructure`, `SwiftUI`, `Features` |
| `Infrastructure` | `Domain` | `Application`, `SwiftUI`, `Features` |
| `DesignSystem` | `SwiftUI` | `Domain`, `Application` |
| `Features` | `Application`, `DesignSystem` | `Infrastructure`, інші `Features` |
| `App` | усе | — |

Два правила, які без модулів найлегше порушити, тому фіксуємо явно:

**Фіча не інстанціює репозиторій.**
Єдиний файл, де взагалі згадується `InMemoryReservationRepository`, — `App/CompositionRoot.swift`.

**Фіча не звертається до іншої фічі й не тримає `AppRouter`.**
Перехід «після бронювання показати бронювання» реалізований замиканням у залежностях фічі, розділ 7.

### Ціна відмови від модулів і чим її компенсувати

Втрачаються дві речі.

**1. Компілятор більше не забороняє порушення шарів.**
Компенсація — три механізми:

- Структура папок 1:1 із шарами: файл у `Domain/`, що згадує `URLSession`, видно очима миттєво.
- **Обов'язковий** build-phase скрипт-вартовий, що падає збіркою: `grep` по `Domain/` на заборонені токени (`SwiftUI`, `URLSession`, `UserDefaults`, `Date()`, `UUID()`, назви типів з `Infrastructure/`), і по `Features/` на згадки `Infrastructure`. Двадцять рядків shell, ловить 90% регресій. У CI — блокує злиття.
  Перелік правил із часом зростає — актуальний він у самому `Scripts/check-layers.sh`, а не тут: із кроку 11 вартовий також забороняє `Date()` і `UUID()` **по всьому таргету** поза `Application/Environment/`.
- Правило код-рев'ю самому собі: перед комітом подивитись `git diff --name-only` і спитати, чи файл лежить у правильному шарі.

Скрипт названо обов'язковим свідомо: без модулів це єдиний автоматичний захист меж, тож «опційний» тут дорівнює «відсутній».

**2. `internal` перестає бути межею.**
У межах одного таргету `internal` — це «весь проєкт», тож `Reservation.init` більше не захищений від виклику в обхід `Restaurant.reserve`.

Компенсація — **capability token**, і це радше плюс, ніж мінус, бо техніка сама по собі варта вивчення:

```
// Restaurant.swift — і тільки цей файл може створити грант
struct TableGrant {
    let restaurantID: RestaurantID
    let tableID: DiningTableID
    fileprivate init(restaurantID: RestaurantID, tableID: DiningTableID) { ... }
}

// Reservation.swift
init(id: ReservationID, grant: TableGrant, party: PartySize, slot: TimeSlot)
```

`TableGrant` можна створити лише всередині `Restaurant.swift`, бо його ініціалізатор `fileprivate`.
Отже, `Reservation` неможливо сконструювати, не пройшовши через `Restaurant.reserve`, — інваріант захищений компілятором навіть без модулів.

### Міграція на SPM — обов'язковий крок, а не опція

Один таргет — рішення на час етапу навчання, не постійне.
Вимога «продакшен великого продукту й великої команди» без модуляризації не виконується, тому міграція запланована як [крок 21](05-Development-Plan.md#крок-21--міграція-на-spm), одразу після того, як застосунок запрацює.

Оскільки структура папок дотримана дослівно, перехід механічний: кожна папка стає таргетом, додаються `import`-и, і компілятор одразу показує всі місця, де дисципліна давала збій.
Це заодно найчесніша перевірка того, наскільки чисто вийшли межі — об'єктивна, а не «на око».

Обґрунтування час-обмеженості рішення — [ADR-12](#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21).

---

## 3. Application-шар

### Use cases: розділення команд і запитів

| Тип | Use case | Повертає |
|---|---|---|
| Query | `GetRestaurantsUseCase` | `[Restaurant]` |
| Query | `GetRestaurantAvailabilityUseCase` | `AvailabilityResult` |
| Query | `GetReservationsUseCase` | `[ReservationSummary]` |
| Query | `GetReservationDetailsUseCase` | `ReservationDetails` |
| Command | `BookTableUseCase` | `Reservation` |
| Command | `CancelReservationUseCase` | `Reservation` |

Назви команд — доменний намір (`BookTable`, `CancelReservation`), а не CRUD (`CreateReservation`).
Назви запитів — `Get`, а не `Load`: `Load` описує механіку доступу до даних, а не те, що потрібно викликачу.

Кожен use case — протокол + одна реалізація:

```
protocol BookTableUseCase: Sendable {
    func execute(_ command: BookTableCommand) async throws -> Reservation
}

struct DefaultBookTableUseCase: BookTableUseCase { ... }
```

Протокол потрібен не «щоб мокати», а щоб фіча залежала від контракту, оголошеного в Application, і компілювалася без реалізації.

### Read models

`Reservation` містить `restaurantID`, але екран списку показує **назву** ресторану.
Об'єднання даних із двох агрегатів — робота Application-шару, не Presentation і не домену.

```
struct ReservationSummary: Sendable, Identifiable {
    let reservation: Reservation
    let restaurantName: String
    let tableLabel: String
    let restaurantTimeZone: TimeZone
}
```

Presentation отримує готову модель читання й ніколи не робить join сам.

### `AvailabilityResult`

Екран деталей ресторану має показати, який столик буде виділено, **до** створення бронювання.

```
enum AvailabilityResult: Sendable {
    case available(DiningTable)
    case unavailable(ReservationError)
}
```

Реалізація не дублює правила: домен виставляє `Restaurant.checkAvailability(...)`, а `Restaurant.reserve(...)` = `checkAvailability` + побудова `Reservation`.
Одні правила, дві точки входу.

### Абстракції оточення

Живуть в Application, бо це не доменні поняття, а межа з зовнішнім світом.

```
protocol DateProvider: Sendable {
    var now: Date { get }
}

protocol ReservationIDGenerator: Sendable {
    func next() -> ReservationID
}
```

Тип називається `DateProvider`, а не `Clock`, свідомо: `Clock` — це протокол зі стандартної бібліотеки Swift, і збіг імен призводив би до постійних `Foundation.Clock` / `MyModule.Clock` у сигнатурах.

Реалізації: `SystemDateProvider` / `FixedDateProvider`, `UUIDReservationIDGenerator` / `SequentialReservationIDGenerator`.

### Анатомія `DefaultBookTableUseCase`

```
1. restaurant   = try await restaurantRepository.restaurant(with: command.restaurantID)
2. blocking     = try await reservationRepository.blockingReservations(
                      for: command.restaurantID, overlapping: command.slot)
3. reservation  = try restaurant.reserve(
                      id: idGenerator.next(),
                      party: command.partySize,
                      slot: command.slot,
                      blockedBy: blocking,
                      using: allocation,
                      now: dateProvider.now,
                      calendar: calendar)
4. try await reservationRepository.add(reservation)   // атомарна перевірка BR-7
5. return reservation
```

Use case **оркеструє**, але не вирішує.
Жодного `if` з бізнес-правилом у ньому немає — усі рішення на кроці 3, усередині домену.
Це головний маркер того, що шар не протік: якщо в use case з'явилася бізнес-умова, вона має жити в агрегаті.

---

## 4. Presentation: MVVM + ViewState

Чотири типи на екран.
Розподіл обов'язків жорсткий.

| Тип | Відповідальність | Ізоляція | Тестується |
|---|---|---|---|
| `…View` | Тільки рендер `state` і відправка інтентів | `@MainActor` | Previews, зрідка UI-тести |
| `…ViewModel` | Стан, життєвий цикл, виклики use case-ів, навігація | `@MainActor`, `@Observable` | Unit, з fake use cases |
| `…ViewState` | Immutable дані для рендеру, уже відформатовані | `Sendable` | — |
| `…ViewStateFactory` | Чиста функція `Domain -> ViewState`, форматування, локалізація | `Sendable`, без стану | Unit, найдешевші тести |

### View

View не має логіки, крім layout.
Жодного `if reservation.slot.end < Date()` у `body` — статус приходить уже обчисленим у `ViewState`.

```
struct ReservationListView: View {
    @State private var viewModel: ReservationListViewModel

    init(viewModel: @autoclosure @escaping () -> ReservationListViewModel) {
        _viewModel = State(wrappedValue: viewModel())
    }

    var body: some View {
        content
            .task { await viewModel.onAppear() }
    }
}
```

`@autoclosure` тут не прикраса: `State(wrappedValue:)` бере значення лише при першому створенні View, але звичайний параметр обчислювався б при кожній переоцінці `body` батька й одразу викидався.
Автоклоужер робить створення ViewModel лінивим.

### ViewModel

```
@MainActor
@Observable
final class ReservationListViewModel {
    private(set) var state: ReservationListViewState = .loading

    private let getReservations: any GetReservationsUseCase
    private let cancelReservation: any CancelReservationUseCase
    private let stateFactory: ReservationListViewStateFactory
    private let dateProvider: any DateProvider
    private let router: ReservationRouter

    init(...)   // тільки ін'єкція, жодної роботи

    func onAppear() async { ... }
    func didSelectReservation(_ id: ReservationID) { ... }
    func refresh() async { ... }
}
```

Правила:

- `state` — `private(set)`; View не може його змінити;
- ViewModel не імпортує `SwiftUI` (лише `Observation`) — це унеможливлює просочування View-типів;
- ViewModel не форматує рядки самостійно — тільки через `ViewStateFactory`;
- у `init` немає жодної роботи, тільки присвоєння; завантаження — в `onAppear()` через `.task`, щоб SwiftUI скасував його при зникненні екрана;
- намір із View приходить іменованим методом, а не єдиним `didTap(_ intent: Intent)` — [ADR-37](#adr-37--інтенти-view--viewmodel--іменовані-методи-а-не-один-didtap_-intent-intent).

### ViewState

```
enum ReservationListViewState: Sendable, Equatable {
    case loading
    case empty(EmptyState)
    case loaded(active: [Row], history: [Row])
    case failed(message: String, retryTitle: String)
}
```

Стан — enum, а не структура з `isLoading: Bool` + `items` + `error`.
Enum робить неможливими комбінації на кшталт «loading і одночасно error», і `switch` у View стає вичерпним.

`Row` містить готові рядки: `"18:00 – 20:00"`, `"4 гостей"`, `"Столик T3"`.
Жодних `Date` і жодних доменних типів у `ViewState` — це гарантує, що форматування не розповзеться по View.
Єдиний виняток — `Row.id`: ідентичність рядка списку тримається на доменному ідентифікаторі, і з нього нічого не форматується — [ADR-39](#adr-39--viewstate-не-містить-доменних-типів-окрім-ідентифікатора-рядка).
Побічний ефект: `ViewState` стає `Equatable`, і тест ViewModel-а — це одне порівняння очікуваного значення.

### ViewStateFactory

```
struct ReservationListViewStateFactory: Sendable {
    let formatting: FormattingContext

    func makeState(
        from summaries: [ReservationSummary],
        now: Date
    ) -> ReservationListViewState
}
```

`now` передається параметром, бо статус бронювання похідний від часу (BR-12).
`FormattingContext` несе ін'єктовані `locale` і `calendar` ([ADR-35](#adr-35--formattingcontext--носій-locale-і-calendar-для-presentation-живе-в-applicationenvironment)), тому тест форматування детермінований і не залежить від налаштувань машини.
Це найдешевший і найшвидший рівень тестів у проєкті — чисті функції без async.

---

## 5. Навігація: Router

`Coordinator` з UIKit не переноситься.
У SwiftUI навігація — це стан, тому роутер лише володіє цим станом.

```
@MainActor
@Observable
final class CatalogRouter {
    var path: [CatalogRoute] = []
    var sheet: CatalogSheet?

    func show(_ route: CatalogRoute) { path.append(route) }
    func pop() { _ = path.popLast() }
    func popToRoot() { path.removeAll() }
}

enum CatalogRoute: Hashable, Sendable {
    case restaurantDetails(RestaurantID)
}
```

Правила:

- **Route містить лише ідентифікатори**, ніколи доменні об'єкти. Інакше екран показуватиме застарілий знімок даних і зламається deep linking.
- Використовується **типізований масив** `[CatalogRoute]`, а не `NavigationPath`. Масив можна порівняти в тесті: `#expect(router.path == [.restaurantDetails(id)])`.
- Навігацію ініціює ViewModel, не View. View відправляє інтент, ViewModel вирішує.
- Модальні екрани — теж стан роутера (`sheet`), а не `@State` у View.

Прив'язка виконується один раз у кореневій View фічі:

```
NavigationStack(path: $router.path) {
    root
        .navigationDestination(for: CatalogRoute.self) { route in
            switch route {
            case .restaurantDetails(let id):
                factory.makeRestaurantDetailsView(restaurantID: id)
            }
        }
}
```

`$router.path` працює завдяки `@Bindable` / прямому біндингу до `@Observable`-класу — Combine тут не потрібен.

---

## 6. Dependency Injection

Підхід: **constructor injection на кожному рівні, єдиний Composition Root, нуль сторонніх фреймворків**.

Свідомо відхилено: Swinject, Factory, Resolver, `@Environment` для сервісів, синглтони.
Причина одна — усі вони переносять помилку конфігурації з часу компіляції в рантайм.
При ін'єкції через ініціалізатор незібраний граф залежностей просто не скомпілюється.

### Ланцюг ін'єкції

```
App (Composition Root)
  └─ будує Infrastructure         actor-репозиторії, JSON-сід
      └─ будує Application        use cases  ← репозиторії, DateProvider, IDGenerator
          └─ будує Feature        ViewFactory ← use cases, Router, FormattingContext
              └─ будує ViewModel  ← use cases, ViewStateFactory, Router
                  └─ будує ViewState  через ViewStateFactory
```

Жоден рівень не тягне залежність сам і не знає, звідки вона взялася.

### Feature-scoped залежності (Interface Segregation)

Фіча оголошує **власний** контейнер із тим, що потрібно саме їй.
Загального «god-контейнера» на весь застосунок немає.

```
// Features/RestaurantCatalog/Routing
struct RestaurantCatalogDependencies: Sendable {
    let getRestaurants: any GetRestaurantsUseCase
    let getRestaurant: any GetRestaurantUseCase
    let getAvailability: any GetRestaurantAvailabilityUseCase
    let bookTable: any BookTableUseCase
    let dateProvider: any DateProvider
    let formatting: FormattingContext
    let onReservationCreated: @MainActor (ReservationID) -> Void
}
```

`ReservationFeature` має власний, з іншим набором.
Читаючи цей тип, одразу видно повний контракт фічі із зовнішнім світом.

### Фабрика екранів

Кожна фіча експонує одну публічну точку входу:

```
@MainActor
struct RestaurantCatalogFactory {
    private let dependencies: RestaurantCatalogDependencies
    private let router: CatalogRouter

    init(dependencies: RestaurantCatalogDependencies, router: CatalogRouter)

    func makeRootView() -> some View
    func makeRestaurantDetailsView(restaurantID: RestaurantID) -> some View
}
```

`makeRootView()` — єдина точка входу, якою користується Composition Root.
`makeRestaurantDetailsView` викликається лише з `navigationDestination` усередині самої фічі.
У межах одного таргету компілятор цього не забезпечить, тому це домовленість — але при міграції на SPM вона перетвориться на `public` / `internal` без жодних правок логіки.

### Composition Root

```
@main
struct RestaurantReservationApp: App {
    @State private var root = CompositionRoot()

    var body: some Scene {
        WindowGroup { root.makeAppView() }
    }
}
```

`CompositionRoot` — єдиний тип у проєкті, що імпортує `ReservationInfrastructure`, і єдине місце, де існує `InMemoryReservationRepository()`.
Заміна сховища на API — це зміна кількох рядків тут і нічого більше.

### `@Environment` — де дозволено

Тільки для наскрізних, справді ambient-речей:

- токени `DesignSystem` (тема, spacing, типографіка).

`AppRouter` у цьому переліку **не** значиться: він доступний лише коду в `App/`, і фіча його не бачить — див. [ADR-34](#adr-34--approuter-не-роздається-через-environment-фіча-отримує-замикання) і правило вартового «фіча не знає про рівень застосунку».

Use cases, репозиторії й ViewModel-и через `@Environment` не передаються **ніколи**.
`@Environment` — це нетипізований service locator із падінням у рантаймі при відсутньому ключі; для бізнес-залежностей це неприйнятно.

---

## 7. TabBar і трирівнева навігація

Застосунок має дві вкладки.
Перша несе основний сценарій, друга існує в тому числі щоб показати, як роутер працює при кількох незалежних стеках.

| Вкладка | Вміст | Стек |
|---|---|---|
| **Ресторани** | список → деталі + форма бронювання | `CatalogRouter` |
| **Бронювання** | список → деталі бронювання | `ReservationsRouter` |

### Ієрархія роутерів

Роутер розділений на три рівні, і це не над-інженерія: кожна вкладка має **власний незалежний стек**, який має переживати перемикання вкладок.

```
AppRouter                       ← app-рівень: вибір вкладки, міжфічні переходи
├── CatalogRouter               ← стек вкладки «Ресторани»
└── ReservationsRouter          ← стек вкладки «Бронювання»
```

```
enum AppTab: Hashable, CaseIterable {
    case catalog
    case reservations
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .catalog

    let catalog = CatalogRouter()
    let reservations = ReservationsRouter()

    /// Єдина точка міжфічного переходу.
    func showReservation(_ id: ReservationID) {
        reservations.path = [.details(id)]
        selectedTab = .reservations
    }

    func popToRoot(_ tab: AppTab) {
        switch tab {
        case .catalog:      catalog.popToRoot()
        case .reservations: reservations.popToRoot()
        }
    }
}
```

Дочірні роутери — з розділу 5, кожен зі своїм типізованим `path` і власним enum маршрутів.
`ReservationsRoute.details(ReservationID)`, `CatalogRoute.restaurantDetails(RestaurantID)` — знову ж таки лише ідентифікатори.

### Кореневий View

iOS 18 дає типізований `Tab`, тому `selection` зв'язується напряму з enum, без магічних `tag`.

```
struct RootTabView: View {
    @Bindable var router: AppRouter
    let catalogFactory: RestaurantCatalogFactory
    let reservationsFactory: ReservationsFactory

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Ресторани", systemImage: "fork.knife", value: AppTab.catalog) {
                catalogFactory.makeRootView()
            }
            Tab("Бронювання", systemImage: "calendar", value: AppTab.reservations) {
                reservationsFactory.makeRootView()
            }
            .badge(activeReservationsCount)
        }
    }
}
```

`NavigationStack` живе **всередині** кожної вкладки, а не навколо `TabView`.
Це принципово: інакше стек буде спільним і навігація однієї вкладки калічитиме іншу.

### Повторний тап по активній вкладці → pop to root

Стандартна поведінка iOS, якої `TabView` сам не дає.
Реалізується проксі-біндингом, що ловить присвоєння того самого значення:

```
private var tabSelection: Binding<AppTab> {
    Binding(
        get: { router.selectedTab },
        set: { newTab in
            if newTab == router.selectedTab {
                router.popToRoot(newTab)
            }
            router.selectedTab = newTab
        }
    )
}
```

Це хороша ілюстрація того, що `Binding` — звичайна структура з двома замиканнями, а не магія компілятора.

### Міжфічний перехід без зв'язку між фічами

Сценарій: після успішного бронювання відкрити його деталі на другій вкладці.

`Features/RestaurantCatalog` не має права знати ні про `Features/Reservations`, ні про `AppRouter`.
Тому фіча отримує **вузьке замикання** у складі своїх залежностей:

```
struct RestaurantCatalogDependencies: Sendable {
    // ...use cases...
    let onReservationCreated: @MainActor (ReservationID) -> Void
}
```

Composition Root підставляє в нього `appRouter.showReservation`.

Що це дає:

- каталог не знає, що відбувається далі — можливо, перехід на вкладку, можливо, просто тост;
- у тесті ViewModel-а замикання — це Spy: `#expect(capturedID == expected)`, без жодного роутера;
- у Preview туди підставляється `{ _ in }`.

Альтернатива через протокол-делегат теж робоча, але для однієї операції замикання коротше й не тягне питання власності об'єкта.

### Стан вкладок і життєвий цикл

- Обидва роутери створюються один раз в `AppRouter` і живуть весь час роботи застосунку, тому стек кожної вкладки зберігається при перемиканні.
- SwiftUI не будує вміст неактивної вкладки, доки її не відкрили вперше, — `.task` спрацює при першому показі, а не на старті.
- Список бронювань має оновлюватись після повернення на вкладку: `onAppear` перезавантажує дані. Для in-memory сховища цього достатньо; за наявності реального бекенду тут з'явилася б інвалідація кешу.

### Чому не `NavigationPath`

`NavigationPath` стирає типи й не порівнюється.
Типізований `[CatalogRoute]` дозволяє написати `#expect(router.path == [.restaurantDetails(id)])` — навігація стає тестованою як звичайний стан.
Втрата гетерогенності стеку тут не має значення: маршрутів кілька, і всі відомі наперед.

---

## 8. Concurrency

| Компонент | Ізоляція |
|---|---|
| Domain | value types, `Sendable`, синхронний |
| Use cases | `Sendable` структури, `nonisolated`, `async` |
| Репозиторії | `actor` |
| ViewModel | `@MainActor` |
| ViewStateFactory | `Sendable`, чистий, `nonisolated` |
| Router | `@MainActor`, `@Observable` |

Правила:

- Завантаження — виключно через `.task { }`, щоб SwiftUI скасовував задачу при зникненні View. `Task { }` у `onAppear` не використовується: він переживає екран.
- Після кожного `await` у ViewModel перевіряється `Task.isCancelled` перед записом у `state`.
- Жодного `DispatchQueue`, `@preconcurrency`, `nonisolated(unsafe)` і `@unchecked Sendable`. Якщо щось із цього знадобилось — модель конкурентності неправильна, і треба виправляти її, а не глушити компілятор.

---

## 9. DesignSystem

Не над-інженерія навіть на чотирьох екранах: це та частина проєкту, де найзручніше вивчати SwiftUI поза бізнес-логікою.

Склад:

- **Токени**: `Spacing`, `Typography`, `Palette`, `CornerRadius` — через `@Entry` в `EnvironmentValues`.
- **Компоненти**: `Card`, `StatusChip`, `PrimaryButtonStyle`, `EmptyStateView`, `LoadingView`, `ErrorStateView`.
- **Модифікатори**: власні `ViewModifier` замість копіювання ланцюжків `.padding().background()`.

`DesignSystem` не залежить від домену: `StatusChip` приймає `title` і `tone`, а не `ReservationStatus`.
Мапінг доменного статусу в `tone` — робота `ViewStateFactory`.

---

## 10. Що SwiftUI-специфічного тренує кожен екран

| Екран | Теми |
|---|---|
| Список ресторанів | `NavigationStack(path:)`, `.task`, `List`, стани loading/empty/error, `.refreshable` |
| Деталі + форма | `@Bindable`, `DatePicker`, `Stepper`, `Picker`, валідація в реальному часі, `.animation(value:)` |
| Список бронювань | секції, `.swipeActions`, `.confirmationDialog`, анімовані переходи між секціями |
| Деталі бронювання | `.alert`, `.sensoryFeedback`, повноширинна destructive-кнопка у формі, зникнення дії за станом |
| Наскрізне | `@Observable` + `@State`, `@Entry`, `ViewModifier`, `ButtonStyle`, `#Preview` з fake use cases, Dynamic Type, dark mode |

---

## 11. Стандарти інженерної якості

Випливають із базової вимоги [ТЗ, розділ 1.1](01-Specification.md#11-рівень-якості-коду--базова-вимога): код рівня продакшену великого продукту й великої команди.
Обсяг функціональності малий, планка якості — ні.

### Статичний аналіз і стиль

- **SwiftLint** із конфігом у репозиторії, підключений як build phase, `--strict` у CI.
- Правила, що є **помилкою**, а не попередженням: `force_unwrapping`, `force_try`, `force_cast`, `implicitly_unwrapped_optional`, `todo`.
- Виняток із force unwrap припустимий лише для статичних ресурсів, яких не може не бути (`Bundle.main.url(forResource:)` для власного JSON), і супроводжується коментарем із поясненням, чому падіння тут коректніше за мовчазну помилку.
- `print` заборонений скрізь; діагностика йде через логер, розділ нижче.
- `TODO` і `FIXME` у коді заборонені: невиконана робота або робиться зараз, або йде в issue-трекер, або записується як технічний борг у [план розробки](05-Development-Plan.md).

### Попередження

`SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` у конфігурації CI.
Локально попередження допустимі під час роботи, але крок плану не вважається завершеним, доки вони є.

Причина жорсткості: у великій команді попередження накопичуються експоненційно, і за пів року їх стає стільки, що нове справжнє попередження ніхто не помічає.
Нуль — єдиний поріг, який утримується.

### CI

[`.github/workflows/ci.yml`](../.github/workflows/ci.yml) запускається на push у `main`, кожен pull request і вручну.
Єдиний job `Gate` встановлює SwiftLint 0.59.1 із перевіркою SHA-256, виконує `Scripts/test-hooks.sh`, обидва прогони `Scripts/check-layers.sh`, запускає `swiftlint lint --strict` і `Scripts/test.sh` із `SWIFT_TREAT_WARNINGS_AS_ERRORS=YES`, а лог тестів завантажує артефактом.
Ручний запуск може вибрати `macos-15` (Xcode 16.4, `TEST_DEVICE=iPhone 16`); стандартний `macos-latest` бере `iPhone 17`.
Workflow додано до [міграції на SPM](05-Development-Plan.md#крок-21--міграція-на-spm): краще переписати один конфіг після появи модулів, ніж лишатися без автоматичного гейта; відкриті пункти кроку 22 — збірка на iOS 18, кеш DerivedData, `.xcresult` і захист `main`.

Повний CI-гейт після увімкнення обов'язкової перевірки `Gate` має покривати:

1. збірка на iOS 18 і на актуальній iOS;
2. усі тести, включно з конкурентним тестом репозиторію;
3. SwiftLint `--strict`;
4. відсутність попереджень компілятора;
5. перевірка дисципліни шарів — скрипт-вартовий із [розділу 2](#ціна-відмови-від-модулів-і-чим-її-компенсувати).

П'ятий пункт особливо важливий саме тут: без модулів це єдиний автоматичний захист меж.

### Логування й спостережуваність

Абстракція оголошується в Application, реалізація живе в Infrastructure:

```
protocol AppLogger: Sendable {
    func debug(_ message: @autoclosure () -> String, category: LogCategory)
    func error(_ error: Error, category: LogCategory)
}
```

- Реалізація на `os.Logger` з окремим subsystem і категорією на шар.
- `@autoclosure` — щоб рядок не будувався, коли рівень логування вимкнено.
- Персональні дані логуються тільки з `privacy: .private`; у цьому проєкті таких даних немає, але правило діє одразу, бо додати його заднім числом у великій кодовій базі коштує дорого.
- Домен не логує **нічого**: він чистий і не має побічних ефектів. Логування помилок домену — робота Application-шару.

### Обробка помилок

- Typed throws скрізь, де набір помилок скінченний.
- `try?` заборонений без коментаря, що пояснює, чому втрата помилки тут коректна.
- Жодна помилка не зникає мовчки: вона або показана користувачу, або залогована, або явно проброшена вище.
- Користувач ніколи не бачить технічного тексту помилки — тільки формулювання з `ViewStateFactory`.

### Локалізація

- Усі рядки, що бачить користувач, — у String Catalog (`.xcstrings`).
- У коді немає жодного показуваного літерала, включно з текстами помилок і порожніх станів.
- Множина — через плюралізацію каталогу, ніколи через `if count == 1`.
- Дати й числа — тільки через `FormatStyle` з явним `Locale`, ніколи через ручну конкатенацію.

Перекладу на другу мову в скоупі немає, але інфраструктура має бути такою, щоб він зводився до заповнення каталогу.

### Доступність

Не «поліш наприкінці», а частина визначення готовності екрана:

- усі інтерактивні елементи мають VoiceOver-мітку, що описує дію, а не вигляд;
- Dynamic Type до `accessibility3` без обрізання й накладання;
- контраст перевірений у light і dark;
- `accessibilityIdentifier` на елементах, потрібних UI-тестам, і тільки на них.

### Продуктивність

- У `body` немає обчислень: усе готове у `ViewState`.
- `ViewState` — `Equatable`, щоб SwiftUI міг пропускати перемальовування.
- Ідентичність рядків списку стабільна (`Identifiable` за доменним ID, ніколи за індексом).
- Форматери не створюються в циклі рендеру — вони живуть у `ViewStateFactory`.

### Документація коду

Докстрінг `///` обов'язковий там, де контракт неочевидний:

- інваріанти value objects («створення неможливе при …»);
- семантика, яку легко зрозуміти неправильно (`TimeSlot.overlaps` і напіввідкритий інтервал);
- межі консистентності (`ReservationRepository.add` і його атомарність);
- порядок перевірок, від якого залежить поведінка (`Restaurant.checkAvailability`).

Гетери, тривіальні ініціалізатори й самоочевидні методи докстрінгів не потребують.
Коментар, що переказує код, — гірше за його відсутність.

### Конвенції командної роботи

Проєкт виконується однією людиною, але конвенції дотримуються так, ніби людей п'ятнадцять — саме в цьому сенс вправи:

- одна логічна зміна — один коміт; повідомлення пояснює **чому**, а не **що**;
- один крок плану — один PR-розміру набір змін, який можна відрев'ювати за 20 хвилин;
- архітектурне рішення фіксується як ADR **до** реалізації, а не після;
- зміна публічної поведінки типу супроводжується тестом у тому самому коміті;
- якщо для розуміння зміни потрібен усний контекст — контекст іде в документацію.

### Технічний борг

Ведеться письмово, у [плані розробки](05-Development-Plan.md), у форматі: що спрощено, чому, що саме зламається, коли це стане проблемою.
Борг, не записаний у момент його створення, вважається забутим — і саме так він і працює у великих командах.

---

## 12. Architecture Decision Records

### ADR-01 — Мінімальна версія iOS 18.0

`@Observable` (фреймворк `Observation`) вимагає **iOS 17.0** — це абсолютний нижній поріг для відмови від Combine.

Обрано **18.0**, бо 17.0 не дає нічого, чого немає у 18.0, натомість 18.0 додає речі, які прямо стосуються цієї архітектури:

| Можливість | Версія | Навіщо тут |
|---|---|---|
| `@Observable`, `@Bindable` | 17.0 | ядро MVVM без Combine |
| `NavigationStack(path:)` | 16.0 | Router |
| `@Entry` для `EnvironmentValues` | 18.0 | токени DesignSystem без boilerplate `EnvironmentKey` |
| `@Previewable` | 18.0 (Xcode 16) | превʼю зі стейтом в один рядок |
| Оновлений `TabView` з `Tab` | 18.0 | типізовані вкладки для `AppRouter` |
| `.onChange(of:initial:)` | 17.0 | реакція форми на зміну параметрів |

Станом на липень 2026 iOS 18 — це два релізи назад, покриття пристроїв практично повне, тож продуктових причин тягнути 17.0 немає.

Проєкт **компілюється** iOS 26 SDK, тому на пристроях з iOS 26 застосунок автоматично отримує актуальний системний вигляд, залишаючись сумісним із 18.0.

Чого свідомо **не** беремо, попри доступність в iOS 26: `Observations` як `AsyncSequence`, нові glass-матеріали й `@Animatable`.
Прив'язка до 26.0 звузила б аудиторію без жодної користі для навчальних цілей.

Виставлено на кроці 0: `IPHONEOS_DEPLOYMENT_TARGET = 18.0` на рівні проєкту.
Значення захищене тестом `BuildConfigurationTests.minimumOSVersion`, бо шаблон Xcode підставляє поточну версію SDK і регресія ймовірна при кожному оновленні інструментів.

### ADR-02 — Presentation: `@Observable` ViewModel, а не MVP

Відхилено `Presenter` + `ViewController` + `Coordinator`.
Presenter, що імперативно штовхає стан у пасивну View, дублює механізм, який SwiftUI уже виконує декларативно.
Coordinator конфліктує з `NavigationStack(path:)`, бо навігація в SwiftUI — це стан, і зовнішній координатор або дублює його, або з ним бореться.

Збережено з початкового ТЗ: immutable `ViewState` і `ViewStateFactory`.
Ці дві ідеї ортогональні до MVP і в SwiftUI працюють відмінно.

### ADR-03 — Ubiquitous language: Reservation

`Booking` вилучено з усіх назв, включно з іменами модулів.
Два слова на одне поняття — прямий провал головного принципу DDD.

### ADR-04 — Два агрегати, BR-7 захищається репозиторієм

Див. [Доменна модель, розділ 6](02-Domain-Model.md#6-br-7-перетинає-межу-агрегату).

### ADR-05 — `ReservationStatus` обчислюваний

Збережений статус потребує планувальника, якого в застосунку немає, і неминуче застаріває.
Див. [Доменна модель, розділ 4](02-Domain-Model.md#4-статус-як-похідна-величина).

### ADR-06 — `ReservationStateMachine` видалено

Переходи станів — інваріант агрегату `Reservation`, а не окремого сервісу.
Винесення їх назовні дає анемічну модель.

### ADR-07 — `DateProvider`, а не `Clock`

Уникнення колізії імен зі стандартною бібліотекою Swift.

### ADR-08 — Application як окремий шар

Use case-и — це Application Services, окремий шар над доменом, а не частина домену.
У v1 межа виражена папкою `Application/`, а не таргетом.
Практичне правило замість компілятора: жоден файл із `Domain/` не згадує тип, оголошений в `Application/`.

### ADR-12 — Один таргет на кроках 0–19, обов'язкова міграція на SPM на кроці 21

Це єдине рішення в документі, що **суперечить** базовій вимозі з [ТЗ, розділ 1.1](01-Specification.md#11-рівень-якості-коду--базова-вимога), і тому потребує окремого чесного обґрунтування.

**У чому суперечність.**
Модуляризація — це і є основний механізм масштабування кодової бази на велику команду.
Вона дає компіляторну гарантію меж, паралельну збірку, ізольовані тести фіч, чіткі зони відповідальності команд і можливість рев'ювати фічу, не тримаючи в голові весь проєкт.
Продакшен великого продукту без модулів через два роки перетворюється на код, де будь-що звертається до будь-чого.
Стверджувати, що один таргет — це продакшен-рівень для великої команди, було б неправдою.

**Чому все одно починаємо з одного таргету.**
Причина навчальна, а не інженерна.
Тертя SPM (`public` на кожному типі, `Package.swift`, перескладання графа при кожному переносі файлу) на етапі, коли форма домену ще уточнюється, забирає увагу від власне DDD і SwiftUI.

**Тому рішення час-обмежене, а не постійне.**
Міграція на SPM — не опційне «можна колись», а обов'язковий [крок 21](05-Development-Plan.md#крок-21--міграція-на-spm) плану.
До того моменту структура папок **дослівно** повторює майбутній граф модулів, тому міграція зводиться до створення таргетів і додавання `import`-ів.

**Компенсація на час дії рішення** — [розділ 2](#ціна-відмови-від-модулів-і-чим-її-компенсувати):
папкова структура 1:1 із шарами, **обов'язковий** (не опційний) скрипт-вартовий у CI і capability token замість `internal`.

**Записано як технічний борг:**

| Що спрощено | Що саме зламається | Коли стане проблемою | Погашення |
|---|---|---|---|
| Немає модулів | Компілятор не забороняє звернення через шар; `internal` не захищає інваріанти агрегатів | При появі другого інженера або п'ятої фічі | Крок 21 |

Наслідок для коду на час дії: `public` не пишемо ніде.
`private` і `fileprivate` — там, де вони справді щось захищають, дефолтний `internal` — в усьому іншому.

### ADR-13 — Планка якості: продакшен великого продукту

Обсяг функціональності малий свідомо; рівень інженерної якості — ні.
Формулювання й наслідки — [ТЗ, розділ 1.1](01-Specification.md#11-рівень-якості-коду--базова-вимога), конкретні стандарти — [розділ 11](#11-стандарти-інженерної-якості).

Найважливіший практичний наслідок: аргумент «це ж лише навчальний проєкт / це ж лише in-memory / це ж лише 4 екрани» **не є** підставою для спрощення реалізації.
Він є підставою лише для скорочення обсягу функцій, і тоді скорочення записується в [розділ 6 ТЗ](01-Specification.md#6-поза-скоупом-v1).

Друге за важливістю: будь-яке відхилення від планки фіксується письмово як технічний борг у форматі таблиці з ADR-12 — що спрощено, що зламається, коли, як гаситься.
Незаписаний борг вважається забутим.

### ADR-09 — DI без фреймворків

Constructor injection + Composition Root.
Помилка конфігурації графа має бути помилкою компіляції.

### ADR-10 — SwiftData не використовується у v1

SwiftData вимагає `@Model`-класів із reference semantics і власним життєвим циклом.
Або доменні сутності стають SwiftData-класами — і домен залежить від фреймворку персистентності, що руйнує весь сенс шарів, — або з'являється окремий шар persistence-моделей із мапінгом, що для v1 надлишково.

`Item.swift` і шаблонний `ContentView.swift` видаляються, `ModelContainer` із `RestaurantReservationApp` прибирається.

Шлях назад відкритий: SwiftData-репозиторій із мапінгом у доменні типи реалізує ті самі протоколи й підключається зміною одного рядка в `CompositionRoot`.

### ADR-11 — Swift Testing замість XCTest

`@Test`, `#expect`, параметризовані тести, паралельне виконання за замовчуванням, `#expect(throws: ReservationError.slotInThePast)` для typed throws.
XCTest залишається лише для UI-тестів, бо Swift Testing їх не покриває.

### ADR-15 — Сутності порівнюються за ідентифікатором, value objects — за вмістом

`DiningTable`, `Restaurant` і `Reservation` реалізують `Equatable` й `Hashable` **лише за `id`**, ігноруючи решту полів.
Value objects — навпаки, за повним вмістом, як синтезує компілятор.

Це не оптимізація, а визначення різниці між двома видами типів.
Столик, якому змінили мітку з «T1» на «Тераса 3», залишається тим самим столиком — інакше поняття «змінити столик» не існувало б взагалі, була б лише заміна одного об'єкта іншим.
`Seats(4)` і `Seats(4)` — навпаки, нерозрізненні: у числа місць немає тотожності, тільки значення.

**Наслідок, про який треба пам'ятати.** `table == changed` буде `true` для двох столиків з однаковим `id` і різною місткістю.
Тому тест, що перевіряє результат зміни полів, має порівнювати саме поля, а не значення цілком — інакше він зелений завжди.
Тести кроку 4 написані з урахуванням цього.

Альтернатива — порівняння за всіма полями — відкинута: вона робить `Set<DiningTable>` і `tables.contains(_:)` пасткою, бо той самий столик у двох станах опинявся б у множині двічі.

### ADR-14 — Ізоляція за замовчуванням: `nonisolated`

Шаблон Xcode 26 створює новий проєкт із `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (SE-0466, Swift 6.2).
За цієї настройки кожне оголошення без явної анотації неявно стає `@MainActor`.
Для застосунку без шарів це вдалий дефолт: він повертає звичну однопотокову модель UIKit і прибирає анотації там, де конкурентності насправді немає.

**Тут він неприйнятний, і причина не стилістична.**

Домен викликається з інфраструктури, а інфраструктура — це актори.
Якщо `TimeSlot.overlaps` неявно ізольований до головного актора, то виклик із `InMemoryReservationRepository` перестає бути синхронним і вимагає `await`.
А кожен `await` усередині методу актора — точка призупинення, на якій актор реентрантний: між перевіркою перетину і вставкою вклинюється інший `add`, обидва бачать вільний слот, обидва зберігаються.

Отже, неявна ізоляція домену ламає межу консистентності BR-7 — рівно ту, заради атомарності якої репозиторій зроблено актором ([Доменна модель, розділ 6](02-Domain-Model.md#6-br-7-перетинає-межу-агрегату)).
Вимога «домен чистий і синхронний» тому не естетична: синхронність означає відсутність точок призупинення в критичній секції.

**Рішення:** `SWIFT_DEFAULT_ACTOR_ISOLATION = nonisolated` на всьому проєкті.

Наслідки:

| Шар | Ізоляція | Звідки |
|---|---|---|
| `Domain`, `Application` | `nonisolated` | дефолт, анотацій не потрібно |
| `Infrastructure` | до екземпляра актора | `actor` |
| ViewModels | `@MainActor` | **пишеться явно** |
| `View`, `App` | `@MainActor` | самі протоколи позначені `@MainActor` |

Ціна — одна анотація на ViewModel, і [крок 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) її вже вимагає.

**Заборона на потаргетний дефолт після міграції на SPM.**
Настройка діє на модуль, тож після [кроку 21](05-Development-Plan.md#крок-21--міграція-на-spm) технічно можливо дати таргетам фіч `.defaultIsolation(MainActor.self)` і прибрати анотації з presentation-шару.
Так робити **не** будемо: правило читання коду стало б «залежить від того, в якому таргеті лежить файл», а це та сама неявність, від якої ми відмовляємось тут.
`@MainActor` видно грепом по всьому проєкту — це і є критерій.

**Супутнє рішення: `SWIFT_APPROACHABLE_CONCURRENCY = YES` залишається увімкненим.**
Шаблон ставить його за замовчуванням, і він змінює семантику `nonisolated async`-функцій: вони виконуються на ізоляції викликача, а не на глобальному пулі (`NonisolatedNonsendingByDefault`).
Для протоколів репозиторіїв із [кроку 8](05-Development-Plan.md#крок-8--протоколи-репозиторіїв) це радше плюс — виклик не робить зайвого перемикання виконавця, — але рішення фіксується явно, бо мовчазне успадкування семантики від шаблону суперечило б самому принципу цього ADR.

### ADR-16 — Помилки формату відокремлені від доменних; мапінг доменні не перепаковує

Кожна реалізація репозиторію має власний тип помилок формату (`RestaurantCatalogError` для JSON), який описує невідповідність **представлення**: відсутній ресурс, нерозбірний ідентифікатор, невідомий часовий пояс, невідома назва дня тижня.
Порушення доменних інваріантів кидають самі доменні ініціалізатори, і ці помилки проходять крізь мапінг **без перепакування**.

Причина в тому, що клас помилки має відповідати на питання «хто винен», а не «де це сталося».
«0 столиків» є порушенням інваріанта агрегату однаково, чи прийшли дані з JSON, з API, чи з бази — і код, що це обробляє, має реагувати на суть, а не на джерело.
Якби мапінг перепаковував доменні помилки, кожна нова реалізація сховища заводила б власний синонім для тієї самої помилки, і `Application` довелося б знати їх усі.

**Наслідок, який визначає межу.**
Межа проходить не по шару, а по природі перевірки: чи можна відповісти на питання, **не знаючи доменних правил**.
`"не-uuid"` не є ідентифікатором за формою — це знає парсер, і помилка його.
`"25:00"` за формою бездоганне: два числа через двокрапку. Що такої години не існує — знає лише `TimeOfDay`, і помилка доменна.

Тому `"10"` і `"abc"` дають `RestaurantCatalogError.invalidTimeOfDay`, а `"25:00"` і `"10:70"` — `TimeOfDayError`.
Різниця не косметична: перше означає «файл зіпсований», друге — «файл справний, але заклад так працювати не може».

Альтернатива — перепаковувати всі доменні помилки в тип шару, додаючи сире значення заради діагностики — відкинута: сирого значення однаково не несуть ані `SeatsError`, ані `PartySizeError`, тож послідовне застосування цього аргументу вимагало б переписати кожну доменну помилку під потреби логування. Діагностика — робота логера в Application, а не привід розмити класифікацію помилок.

Рішення діяло в коді з [кроку 9](05-Development-Plan.md#крок-9--json-каталог-ресторанів), але записане не було, і саме тому один випадок (`TimeOfDay`) розійшовся з ним непоміченим.

### ADR-17 — `add` відмовляє на вже відомому ідентифікаторі

`ReservationRepository.add` кидає `ReservationRepositoryError.duplicateIdentifier`, якщо бронювання з таким `ReservationID` уже збережене, — незалежно від того, чи є конфлікт BR-7.

**Причина в тому, що інакше різниця між `add` і `update` існує лише на папері.**
[Доменна модель, розділ 9](02-Domain-Model.md#9-протоколи-репозиторіїв) відмовилась від єдиного `save` саме тому, що `add` несе перевірку перетину, а `update` — ні, і один метод приховав би цю різницю.
Але без цієї перевірки `add` для **скасованого** бронювання поводиться рівно як `update`: конфлікту немає (BR-8), запис мовчки перетирається, і найважливіша асиметрія двох методів тримається лише на тому, що генератор ID нікому не видасть той самий `UUID` двічі.
`update` уже кидає `.notFound` на невідомому ідентифікаторі; відмова `add` на відомому — та сама перевірка з іншого боку, і разом вони роблять «нове» й «наявне» перевіреними станами, а не домовленістю.

**Ця помилка не показується користувачу.**
Вона означає дефект коду — повторне збереження вже збереженого значення або зламаний генератор ідентифікаторів, — а не ситуацію предметної області, на яку людина могла б відреагувати.
Тому в `ReservationRepositoryError` вона стоїть поруч із двома випадками, розрахованими на UI, але призначення має інше: доносити причину до логів і тестів замість того, щоб зникнути в мовчазному перезаписі.

Альтернатива — `precondition` — відкинута: проєкт не завершує процес на помилці сховища ([крок 9](05-Development-Plan.md#крок-9--json-каталог-ресторанів), відсутній ресурс), а крах на записі приховав би причину за стеком і зробив би правило неперевірним тестом.
Перевикористати `.tableAlreadyBooked` теж не можна: помилка збрехала б про причину, і UI показав би «столик щойно зайняли» там, де насправді зламався генератор ідентифікаторів.

### ADR-18 — Контракт репозиторію параметризується фабрикою через `@Test(arguments:)`

[Стратегія тестування, розділ 5](04-Testing.md#5-контрактні-тести-репозиторіїв) приписувала оформити контрактний набір як **generic-suite**, параметризовану фабрикою репозиторію.
Swift Testing цього не дозволяє: тип, позначений `@Suite`, не може бути generic, тож приписаний механізм не існує.
Замінник — `enum ReservationRepositoryImplementation` у `TestSupport` із методом-фабрикою, і кожен тест контракту параметризований `@Test(arguments: ReservationRepositoryImplementation.allCases)`.

**Мета першоджерела при цьому збережена повністю, і саме вона визначала вибір.**
Контракт лишається одним набором, який проганяється проти кожної реалізації; додавання другого сховища — це один кейс enum, після якого **всі** перевірки застосовуються до нього автоматично.

Альтернатива — struct із фабрикою в `init` і десятьма `async`-методами, до яких кожна реалізація пише власну suite з делегатів — відкинута рівно за цим критерієм.
Вона ближча до букви, але вимагає повторити перелік перевірок на кожну реалізацію вручну, а забутий делегат нічим не помітний: набір лишається зеленим, просто одне правило проти нового сховища ніхто не перевірив.
Контракт, який можна частково не викликати, не є контрактом.

Розташування самої suite (`RestaurantReservationTests/Infrastructure/`, а не `TestSupport/`) наслідком цього рішення не є — його прямо задає [крок 10](05-Development-Plan.md#крок-10--in-memory-сховище-бронювань) плану.
У `TestSupport` лежить те, що там і має лежати: перелік реалізацій, спільний для всіх, хто захоче прогнати контракт.

Записано ADR, а не рядком у плані, з тієї ж причини, що й [ADR-16](#adr-16--помилки-формату-відокремлені-від-доменних-мапінг-доменні-не-перепаковує): рішення розходиться з написаним у `docs/`, і поки розходження живе лише в докстрінгу тестового файлу, воно нічим не зобов'язує наступну реалізацію сховища.

### ADR-19 — Абстракції оточення лишаються синхронними; мутований стан у `Sendable`-типі тримає `Mutex`

Протоколи `DateProvider` і `ReservationIDGenerator` лишаються синхронними рівно в тому вигляді, як їх задає розділ [«Абстракції оточення»](#абстракції-оточення).
Наслідок для реалізацій: `Sendable`-тип, якому потрібен мутований стан, синхронізує його `Mutex` із фреймворку `Synchronization`, а не блокуванням під `@unchecked Sendable` і не актором.

Питання постає лише через тестові дублі.
Обидві продакшн-реалізації стану не мають узагалі: `SystemDateProvider` читає годинник, `UUIDReservationIDGenerator` викликає `UUID()`, і обидві є `struct` без жодного поля.
Стан з'являється в `SequentialReservationIDGenerator`, якому потрібен лічильник, щоб послідовні виклики давали різні ідентифікатори.

**Чому не `actor`.**
Ізольований член актора ззовні асинхронний, тому актор не може задовольнити синхронну вимогу протоколу — conformance не компілюється.
`nonisolated`-метод компілюється, але доступу до стану актора не має, тобто лічильник лишається без синхронізації, а сам актор перестає щось означати.
Тобто вибір насправді стоїть не між `Mutex` і актором, а між синхронним протоколом і асинхронним.

**Чому не асинхронний протокол.**
`await` довелося б увести в контракт, який бачить увесь застосунок, заради стану, що існує тільки в тестовому дублі.
Найдорожче він коштував би `ViewStateFactory`: за [розділом 8](#8-concurrency) це чиста синхронна `nonisolated`-функція, яка отримує `now` значенням — асинхронного провайдера вона викликати не змогла б у принципі, і межа «фабрика чиста» довелася б переглядати.

**Наслідок, про який треба пам'ятати в тестах.**
Дубль із лічильником є **посилальним** типом (`final class`), на відміну від решти фікстур проєкту.
Один екземпляр, переданий у два use case-и, продовжує ту саму послідовність, а не починає її заново, тому тест, який очікує конкретні ідентифікатори, створює власний генератор і не приймає його параметром ззовні.
Це не деталь реалізації, а частина контракту дубля: без спільного лічильника він не був би відтворюваним, а без відтворюваності — не мав би сенсу.

Альтернатива — `Atomic<Int>` із того ж фреймворку — відкинута не за поведінкою, а за узагальнюваністю: для лічильника вона рівноцінна, але правило проєкту має покривати й стан із кількох полів, який атомарною операцією не описується.
Альтернатива `@unchecked Sendable` над `NSLock` заборонена [розділом 8](#8-concurrency) і саме тому не розглядалась: потреба в ній означала б, що модель конкурентності неправильна, а не що компілятор заважає.

### ADR-20 — Кожен протокол сховища має власний тип помилок; спільного `notFound` немає

`RestaurantRepository` кидає `RestaurantRepositoryError`, `ReservationRepository` — `ReservationRepositoryError`.
Тип помилки називається за сховищем, якому належить протокол, і не використовується жодним іншим сховищем, навіть коли випадок формулюється тими самими словами.

Без цього правила помилка бреше про причину.
`JSONRestaurantRepository.restaurant(with:)` із [кроку 9](05-Development-Plan.md#крок-9--json-каталог-ресторанів) кидав `ReservationRepositoryError.notFound` — помилку сховища **бронювань** — на відсутній **заклад**.
Той, хто ловить її в Application, не може відрізнити «каталог не містить такого закладу» від «бронювання зникло зі сховища», хоча це різні збої з різними наслідками для екрана.
Це прямий контрприклад до [ADR-17](#adr-17--add-відмовляє-на-вже-відомому-ідентифікаторі), який відмовився перевикористати `.tableAlreadyBooked` рівно з тієї ж причини: клас помилки має відповідати на питання «хто винен», а поділ типів за сховищами — це і є механізм, який змушує відповідати на нього при кожному кидку.

**Наслідок, про який треба пам'ятати.**
Два майже однакові `.notFound` у проєкті існують навмисно, і дублювання тут не є приводом їх злити.
Практично це означає, що `catch` в Application і в тестах називає тип явно (`RestaurantRepositoryError.notFound`), а не покладається на виведення з контексту, і що поява другої реалізації `RestaurantRepository` не заводить третього синоніма — вона кидає той самий тип, оголошений поруч із протоколом.

Альтернатива — спільний `RepositoryError.notFound` на обидва сховища — відкинута: `ReservationRepository` почав би кидати два різні типи з різних методів (`.tableAlreadyBooked` і `.duplicateIdentifier` з `add`, `RepositoryError.notFound` з `update`), і кожне місце виклику мусило б перелічувати обидва.
Економія одного кейса не варта того, щоб контракт одного протоколу розповзся по двох типах.

Альтернатива — кейс у `RestaurantCatalogError` — відкинута за межею з [ADR-16](#adr-16--помилки-формату-відокремлені-від-доменних-мапінг-доменні-не-перепаковує): той тип описує невідповідність **представлення**, а «закладу з таким ідентифікатором немає» не є проблемою представлення — файл справний і розібраний.
До того ж це помилка, оголошена в Infrastructure, тож Application довелося б знати тип конкретної реалізації, і абстракція протоколу зникла б.

Рішення гасить рядок 9 [реєстру технічного боргу](05-Development-Plan.md#реєстр-технічного-боргу).

### ADR-21 — Запит приймає прямі параметри, команда — окремий тип

Use case-и запитів (`GetRestaurants`, `GetRestaurantAvailability`, `GetReservations`, `GetReservationDetails`) приймають аргументи напряму.
Тип-обгортку отримують лише команди — `BookTableCommand` із [кроку 13](05-Development-Plan.md#крок-13--use-cases-команди-та-read-models).

Асиметрія навмисна, бо різне живуть ці дві речі.
Команда — намір, який існує окремо від виклику: він збирається з полів форми, передається, логується, повторюється після помилки, і саме тому має бути значенням із іменем.
Запит — це сам виклик і нічого більше; поза ним він не існує, тож тип-обгортка додала б ім'я, яке треба знати, не додавши жодної перевірки.

**Наслідок, про який треба пам'ятати.**
`GetRestaurantAvailability` — місце, де правило найспокусливіше порушити: у нього три параметри, і [крок 17](05-Development-Plan.md#крок-17--деталі-ресторану-й-форма-бронювання) перераховує доступність при зміні кожного з них.
Якщо для debounce знадобиться порівняння «той самий запит», порівнюються поля форми у ViewModel, а не тип, заведений заради цього в Application: інакше Application отримав би тип, що існує задля потреби presentation, і межа шару розмилася б у місці, де її найважче помітити.

Альтернатива — `AvailabilityQuery` симетрично до `BookTableCommand` — відкинута: правило «кожен use case має тип-аргумент» довелося б застосувати й до `GetReservationDetails`, чий запит складається з одного `ReservationID`, а обгортка навколо єдиного ідентифікатора не має змісту, крім симетрії заради симетрії.

### ADR-22 — `ReservationDetails` будується композицією з `ReservationSummary`, а не власним набором полів

Read model екрана деталей містить `summary: ReservationSummary` і `address: Address`.
Він не перелічує заново назву закладу, мітку столика й часовий пояс, хоча показує їх усі.

Без цього правила join двох агрегатів існує у двох екземплярах — один для списку, другий для деталей, — і розходяться вони мовчки.
Достатньо, щоб один із них почав брати мітку столика з іншого місця (наприклад, після появи другого столика в бронюванні або перейменування поля), і користувач побачив би в списку «Столик T3», а на екрані деталей — «Столик T4», причому обидва екрани лишились би зеленими у своїх тестах.
Композиція робить таке розходження неможливим за побудовою: `ReservationSummary` збирається рівно в одному місці, і деталі отримують уже зібране значення, додаючи до нього єдине поле, якого списку не треба.

**Наслідок, про який треба пам'ятати.**
`ReservationDetailsViewStateFactory` [кроку 19](05-Development-Plan.md#крок-19--деталі-бронювання) звертається до полів через `details.summary.restaurantName`, а не `details.restaurantName`.
Спокуса «розгорнути» вкладеність обчислюваними властивостями-переадресаціями (`var restaurantName: String { summary.restaurantName }`) відхиляється: така переадресація повертає рівно ту дублікацію імен, заради усунення якої зроблено композицію, лишаючи від неї тільки форму.

Альтернатива — плоска структура з усіма п'ятьма полями — відкинута саме через два незалежні join-и, які можна змінити по одному.
Альтернатива — віддати presentation пару `Reservation` + `Restaurant` і дати їй зібрати потрібне самій — відкинута як пряме порушення [розділу 3](#read-models): об'єднання даних із двох агрегатів є роботою Application, а доменний агрегат у сигнатурі read model означає, що екран знову вміє ходити по домену.

### ADR-23 — Неузгоджений join read model кидає помилку Application-шару, а не пропускає рядок

Якщо бронювання посилається на заклад, якого немає в каталозі, або на столик, якого немає в цьому закладі, побудова `ReservationSummary` кидає `ReadModelError` — власний тип Application-шару з випадками `.unknownRestaurant` і `.unknownTable`.
Рядок не пропускається й не добудовується плейсхолдером.

Причина та сама, з якої `RestaurantRepository.restaurant(with:)` кидає замість повернення `Optional` ([Доменна модель, розділ 9](02-Domain-Model.md#9-протоколи-репозиторіїв)): у v1 обидва сховища локальні, а бронювання неможливо створити інакше, ніж через `Restaurant.reserve`, тож посилання на невідомий заклад чи столик не є станом даних — це дефект коду.
Мовчазний пропуск перетворив би дефект на зниклий рядок екрана: користувач не побачив би свого бронювання, не отримавши жодного сигналу, і жоден тест не почервонів би, бо порожній список — валідний результат.
Помилка ж робить дефект видимим у першому ж прогоні.

**Наслідок, про який треба пам'ятати.**
Один зіпсований запис валить увесь екран списку, а не лише свій рядок.
Це прийнято свідомо і є правильним обміном рівно доти, доки джерело даних локальне: коли бронювання почнуть приходити від API — тобто разом із рядком 2 [реєстру технічного боргу](05-Development-Plan.md#реєстр-технічного-боргу) — рішення переглядається, бо тоді неузгодженість стає властивістю чужих даних, а не власним дефектом, і ціною за один битий запис не може бути порожній екран.

Альтернатива — позичити `RestaurantRepositoryError.notFound` — відкинута за [ADR-20](#adr-20--кожен-протокол-сховища-має-власний-тип-помилок-спільного-notfound-немає): помилка бреше про причину, бо жодне сховище її не кидало, а для відсутнього столика сховища не існує взагалі — столики живуть усередині агрегату закладу.
Альтернатива — деградований рядок із плейсхолдером замість назви — відкинута: показати користувачу «Невідомий заклад» означає повідомити його про дефект нашого коду мовою, якою він не може скористатися, і водночас лишити список зеленим у тестах.

### ADR-24 — `Palette` мапить семантичні ролі на системні кольори; власних значень кольору у v1 немає

`Palette` перелічує ролі — `screenBackground`, `surface`, `primaryText`, `secondaryText`, `separator`, `accent`, `onAccent` і по одному стилю на кожен `Tone` — а значеннями для них беруться системні динамічні кольори (`Color(.systemGroupedBackground)`, `.primary`, `Color(.systemGreen)` тощо).
Власних color set-ів у `Assets.xcassets` проєкт не заводить.

Причина не в економії: вимога [розділу 11](#доступність) каже «контраст перевірений у light і dark», і власна палітра зробила б цю вимогу непідтверджуваною.
Дизайнера в проєкті немає, тож будь-яка своя пара HEX-значень була б здогадкою, яку нічим не перевірити, окрім погляду на екран, — а системні кольори вже несуть гарантії контрасту, і разом із ними безкоштовно приходять реакція на dark mode, на Increase Contrast і на Reduce Transparency.
Роль-індирекція при цьому лишається: коли значення знадобляться свої, змінюється рівно `Palette.standard`, і жоден компонент не чіпається — саме заради цього токен існує як тип, а не як набір розкиданих по компонентах звернень до `Color`.

**Наслідок, про який треба пам'ятати.**
`onAccent` навмисно **не** адаптивний — це `.white` у обох схемах.
Заливка кнопки темна і в light, і в dark, тому «семантично правильний» `Color(.systemBackground)` дав би чорний текст на синьому в темній схемі, тобто адаптивність зіпсувала б саме те, заради чого існує.
Це єдине місце, де від правила «лише системні семантичні кольори» зроблено відступ, і він живе в `Palette`, а не в компоненті, щоб залишався одним.

Альтернатива — власні color set-и з варіантами Any/Dark — відкинута: вона додає файли, які нічого не гарантують, і водночас забирає адаптацію до системних налаштувань доступності, бо color set реагує лише на схему й на high contrast, а не на решту.
Альтернатива — брати `Color` просто в компонентах, без токена — відкинута тим самим аргументом, що й `Typography`: кольор, згаданий у восьми файлах, змінюється у восьми файлах, і сьомий забувають.

### ADR-25 — Компоненти `DesignSystem` не володіють жодним показуваним рядком

Кожен рядок, який компонент показує, приходить параметром: `EmptyStateView(title:message:)`, `LoadingView(label:)`, `ErrorStateView(message:retryTitle:retry:)`, `StatusChip(title:tone:)`.
`DesignSystem` не звертається до `Localizable.xcstrings` і не містить жодного `LocalizedStringKey`; усі рядки виводяться через `Text(verbatim:)`.

Без цього правила локалізація має два господарі.
Таблиця [розділу 4](#4-presentation-mvvm--viewstate) віддає форматування й локалізацію `ViewStateFactory` — єдиному типу, який знає `Locale`, — а `ViewState` [кроку 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) уже несе `.failed(message:retryTitle:)`.
Якби заголовок кнопки повтору жив у компоненті, той самий текст мав би два джерела: одне в каталозі `DesignSystem`, друге у фабриці — і екран, який хоче сказати «Оновити» замість «Спробувати ще», не мав би способу це зробити, крім додавання другого компонента.

`Text(verbatim:)` тут не дрібниця, а замок: `Text("...")` зі строкового літерала трактує аргумент як ключ локалізації, тож рядок, уже перекладений фабрикою, пішов би в каталог другим проходом і повернувся б собою ж лише випадково — доки в ньому не трапиться символ, схожий на ключ.
`verbatim` робить цей шлях неможливим за побудовою.

**Наслідок, про який треба пам'ятати.**
`Localizable.xcstrings` лишається порожнім аж до [кроку 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) — першої фабрики зі справжніми текстами.
Порожній каталог на цьому кроці не є невиконаним пунктом Definition of Done: у `DesignSystem` показуваних рядків немає взагалі, і саме це є виконанням правила, а не обходом його.
Наслідок для доступності: VoiceOver-мітку теж неможливо задати всередині компонента, тому вона або збігається з переданим заголовком, або приходить окремим параметром — придумати її компонент не може, бо не знає мови.

Альтернатива — дослівний підпис `ErrorStateView(message:retry:)` з кроку 14 плану — відкинута як розбіжність у документації: вона суперечить `retryTitle` у `ViewState` кроку 16, і одне з двох місць однаково мусило змінитися.
Змінено те, де ціна нижча: підпис компонента, який ще не має жодного споживача, замість форми `ViewState`, від якої залежать тести фабрики.

### ADR-26 — `Tone` — закритий словник семантичних тонів; тон ніколи не передається лише кольором

`Tone` — enum із чотирьох випадків: `.positive`, `.neutral`, `.attention`, `.critical`.
Він не дзеркалить доменні стани: `ReservationStatus` і результат перевірки доступності мапляться в тон у `ViewStateFactory`, і `DesignSystem` про існування обох не знає.
Кожному тону `Palette` видає `ToneStyle` — пару «відтінок + ім'я SF Symbol», — тому тон завжди має два незалежні носії: колір і форму.

Причина першої половини правила — межа шару: випадок із іменем `.cancelled` зробив би `DesignSystem` залежним від домену без жодного `import`, і вартовий такої залежності не побачив би, бо ловить імена типів, а не значення слів.
Далі це відгукнулося б формою: тонів стало б рівно стільько, скільки станів бронювання, і перший же інший ужиток — недоступний слот на [кроці 17](05-Development-Plan.md#крок-17--деталі-ресторану-й-форма-бронювання) — або отримав би чужий за змістом `.cancelled`, або додав би п'ятий випадок, дублюючий четвертий за виглядом.

Причина другої половини — WCAG 1.4.1: колір не може бути єдиним носієм інформації.
Користувач із дальтонізмом, знімок екрана у відтінках сірого й режим Increase Contrast — три різні способи втратити рівно той канал, на який покладається чип, і форма символа лишається в усіх трьох.

**Наслідок, про який треба пам'ятати.**
Пара «відтінок + символ» мусить бути різною для **кожної** пари тонів, і це перевіряється тестом, а не оком: два тони з однаковим символом візуально нерозрізненні для того, хто не бачить кольору, хоч би якими різними були відтінки.
Символ у чипі при цьому декоративний і схований від VoiceOver: зміст уже несе заголовок, і озвучувати його двічі — «галочка, активне» — гірше, ніж не озвучувати символ узагалі.

Альтернатива — `StatusChip(title:color:)` — відкинута: вона переносить рішення про вигляд у фічу, тобто повертає ту саму розсіяність кольорів по файлах, яку [ADR-24](#adr-24--palette-мапить-семантичні-ролі-на-системні-кольори-власних-значень-кольору-у-v1-немає) прибирає токеном, і робить порушення WCAG 1.4.1 справою дисципліни кожного виклику.
Альтернатива — два-три тони замість чотирьох — відкинута тому, що [крок 18](05-Development-Plan.md#крок-18--список-бронювань) і [крок 17](05-Development-Plan.md#крок-17--деталі-ресторану-й-форма-бронювання) разом дають чотири різні за змістом ситуації: активне, завершене, скасоване, недоступне.

### ADR-27 — `DesignSystem` тестується на межі токенів і тонів; layout лишається за превʼю

Юніт-тести `DesignSystem` перевіряють дві речі: що кожен токен дістається з `EnvironmentValues` і перевизначається незалежно від решти, і що жодна пара тонів не збігається ані відтінком, ані символом — у light і в dark окремо.
`body` компонентів тестами не покривається; його перевіряють превʼю, як і приписує [стратегія тестування, розділ 9](04-Testing.md#9-чого-не-тестуємо).

Рішення потрібне тому, що два наявні правила дають протилежні відповіді на питання «чи має крок 14 тести».
Пункт 2 [Definition of Done](05-Development-Plan.md#definition-of-done) вимагає тест на кожне нове правило; розділ 9 стратегії тестування називає тести на layout крихкими й нічого не вартими.
Суперечність знімається розрізненням: у `DesignSystem` є не лише layout, і саме не-layout частина містить два класи дефектів, які не видно на екрані.
Перший — токен, що перестав бути перевизначуваним: `@Entry var spacing = Spacing.standard`, замінене на обчислювану властивість `var spacing: Spacing { .standard }`, компілюється, дає ті самі превʼю й мовчки ігнорує кожне перевизначення в застосунку — тобто забирає єдину причину, з якої токени взагалі живуть в `EnvironmentValues`.
Другий — копіпаста в `ToneStyle`: два тони з однаковим символом виглядають правильно на кольоровому екрані й зливаються там, де кольору немає, тобто рівно там, куди ніхто не дивиться.
До другого класу належить і помилка в імені SF Symbol: рядок, якого не існує, не ловить ані компілятор, ані вартовий, а `Image(systemName:)` малює на його місці порожнє місце.

**Наслідок, про який треба пам'ятати.**
`Typography` свідомо **не** перевіряється на попарну відмінність шрифтів, хоча для `Tone` така перевірка є.
Різниця в тому, що два тони з однаковим виглядом — це втрачена інформація, а дві ролі типографіки з однаковим шрифтом — законний випадок: `caption` і `chip` можуть збігтися розміром і різнитися лише вагою, і тест на відмінність змушував би вигадувати різницю там, де вона не потрібна.

Альтернатива — не писати юніт-тестів зовсім, оскільки крок 14 не має таблиці тест-кейсів у [04-Testing](04-Testing.md) — відкинута: обидва названі класи дефектів безшумні, а «перевірено превʼю» означає «перевірено, доки хтось дивився».
Альтернатива — снапшот-тести компонентів — відкинута: вони ловили б обидва класи, але ціною набору, який червоніє від кожної зміни відступу, тобто найдорожчим із доступних способів дізнатися те саме.

### ADR-28 — Показувані рядки в `#Preview` задаються літералами й у String Catalog не йдуть

Взірці для превʼю пишуть текст літералами: `Text(verbatim: "Osteria Verde")`, `EmptyStateView(title: "Бронювань поки немає", …)`.
Правило [розділу 11](#локалізація) «у коді немає жодного показуваного літерала» на них не поширюється, і весь код превʼю живе під `#if DEBUG`.

Рішення потрібне тому, що буквальне прочитання правила дає безглуздий результат: тексти взірців пішли б у `Localizable.xcstrings` нарівні зі справжніми, перекладач отримав би «Osteria Verde» і «вул. Городоцька, 12» як рядки застосунку, а каталог перестав би відповідати на питання, заради якого існує, — які тексти користувач насправді бачить.
Правило захищає перекладність продукту, а превʼю не є продуктом: воно не потрапляє до користувача й існує рівно для того, щоб інженер побачив компонент у трьох середовищах.

Межа проходить по `#if DEBUG`, а не по слову «превʼю»: усе, що компілюється в Release, підпорядковане правилу без винятків.

**Наслідок, про який треба пам'ятати.**
Взірець мусить бути **реалістичним**, а не «Lorem ipsum» чи «Test».
Превʼю тут заміняє собою тести на layout ([ADR-27](#adr-27--designsystem-тестується-на-межі-токенів-і-тонів-layout-лишається-за-превʼю)), і довгий рядок при `accessibility3` — головне, що воно має показати: назва з двох слів ніколи не переповнить картку, тому взірець із неї нічого не доводить.
Другий наслідок стосується кроків 15–19: взірці екранів будуть значно більшими за ці, і їхнє місце — так само під `#if DEBUG`, а не в `TestSupport`, який лінкується лише тестовим таргетом і головному недоступний.

Альтернатива — завести окремий каталог рядків для превʼю — відкинута: вона зберігає форму правила, втративши його зміст, і додає файл, який доведеться підтримувати заради текстів, що нікуди не поїдуть.
Альтернатива — брати взірці зі справжнього каталогу — відкинута: превʼю тоді залежало б від наповнення каталогу, і компонент, показаний у порожньому проєкті, рендерився б порожніми рядками — тобто саме тоді, коли на нього дивляться вперше.

### ADR-29 — Правило повторного тапу по активній вкладці живе в `AppRouter`, а не в `Binding` кореневої View

`AppRouter` має метод `select(_ tab: AppTab)`, який сам вирішує, що означає присвоєння вкладки: якщо обрана вкладка вже активна — очистити її стек, інакше просто перемкнути.
Проксі-`Binding` у `RootTabView` лишається, але його `set` складається з одного виклику `router.select(newTab)`.

Без цього рішення правило живе в замиканні всередині `body`, а `body` за [ADR-27](#adr-27--designsystem-тестується-на-межі-токенів-і-тонів-layout-лишається-за-превʼю) тестами не покривається взагалі.
Тоді чекбокс [кроку 15](05-Development-Plan.md#крок-15--каркас-застосунку-tabbar-і-роутери) «повторний тап очищає стек» виконувався б тестом на `popToRoot(_:)` — тобто перевірялася б дія, яку викликають, і не перевірялася б умова `newTab == selectedTab`, яка вирішує, чи викликати її взагалі.
Помилка в умові безшумна в обидві сторони: перевернутий знак чистить стек при кожному перемиканні вкладок, а прибрана умова не чистить ніколи, і жоден тест на `popToRoot` різниці не побачить.

**Наслідок, про який треба пам'ятати.**
`selectedTab` лишається `var` із сетером, бо `TabView(selection:)` вимагає біндингу на запис, і пряме присвоєння `router.selectedTab = .catalog` в обхід `select(_:)` компілюється.
Захисту від цього немає: `private(set)` зробив би біндинг неможливим, а окремий тип-обгортка коштував би більше, ніж класи помилок, яких він уникає.
Тому інваріант тримає одне місце виклику — `RootTabView`, — і будь-який другий споживач `selectedTab` на запис має йти через `select(_:)`.

Альтернатива — лишити логіку інлайново, дослівно за [розділом 7](#7-tabbar-і-трирівнева-навігація) — відкинута саме тому, що вона переносить єдине нетривіальне правило навігації в те місце проєкту, яке свідомо не тестується.
Альтернатива — власний тип `TabSelection` із валідацією замість `var` — відкинута: він захистив би від прямого присвоєння, але ціною типу, який існує заради одного поля й однієї View.

### ADR-30 — Модальний стан заводиться лише під наявний модальний екран; у v1 він один

`ReservationsRouter` має `sheet: ReservationsSheet?` з єдиним випадком `cancellationConfirmation(ReservationID)`.
`CatalogRouter` властивості `sheet` **не має**: у каталозі немає жодного модального екрана — деталі закладу з формою бронювання ([крок 17](05-Development-Plan.md#крок-17--деталі-ресторану-й-форма-бронювання)) відкриваються пушем у стек.

Без цього рішення «опційний `sheet`» із чекбокса [кроку 15](05-Development-Plan.md#крок-15--каркас-застосунку-tabbar-і-роутери) читається як «завести обидва», і тоді в проєкті з'являються два `enum` без жодного випадку — типи, які неможливо сконструювати, і властивості, які назавжди `nil`.
Пункт 1 [Definition of Done](05-Development-Plan.md#definition-of-done) забороняє заглушки прямо, а порожній `enum` є заглушкою в найчистішому вигляді: він не має ані поведінки, ані тесту, який міг би впасти.

**Наслідок, про який треба пам'ятати.**
[Крок 18](05-Development-Plan.md#крок-18--список-бронювань) показує цей стан через `.confirmationDialog`, а не через `.sheet`, і це не суперечність із іменем властивості.
`.confirmationDialog` замінив собою `ActionSheet` і на компактній ширині рендериться саме як лист дій знизу; роутер тут володіє **модальним представленням**, а який із трьох механізмів SwiftUI його показує — вибір View, а не роутера.
Друга половина наслідку важливіша: підтвердження скасування є станом роутера, а не `@State` у View, тому [крок 18](05-Development-Plan.md#крок-18--список-бронювань) не має права заводити для нього локальний прапорець — інакше правило [розділу 5](#5-навігація-router) «модальні екрани — теж стан роутера» лишиться написаним і не виконаним.

Альтернатива — порожні `enum`-заготовки в обох роутерах, дослівно за чекбоксом — відкинута вище.
Альтернатива — не заводити модального стану взагалі до [кроку 18](05-Development-Plan.md#крок-18--список-бронювань) — відкинута: механізм модального представлення є частиною контракту роутера, і фіча, що дійде до нього на кроці 18, знайшла б роутер без цієї можливості й завела б `@State` у View, бо це коротший шлях.

### ADR-31 — `App`-шар локалізує напряму через `LocalizedStringKey`; `ViewStateFactory` існує для екранів, а не для хрому застосунку

Заголовки вкладок у `RootTabView` беруться з `Localizable.xcstrings` напряму — `Tab("tab.catalog", systemImage:)`, — без жодної фабрики стану.
[ADR-25](#adr-25--компоненти-designsystem-не-володіють-жодним-показуваним-рядком) віддає локалізацію `ViewStateFactory` і забороняє показувані рядки в `DesignSystem`; на `App/` це правило не поширюється.

Причина в тому, від чого захищає ADR-25: він захищає **перевикористовуваність** компонента.
`ErrorStateView` не має права володіти заголовком кнопки, бо той самий компонент показують різні екрани з різними текстами, і рядок усередині забрав би в них цю можливість.
Вкладка існує в застосунку в одному екземплярі, її заголовок не залежить від жодних даних і не змінюється в часі, тому фабрика стану для нього не мала б ані входу, ані варіантів виходу — вона була б функцією без аргументів, що повертає константу.

**Наслідок, про який треба пам'ятати.**
`Localizable.xcstrings` перестає бути порожнім **раніше** за [крок 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів), усупереч передбаченню в наслідку [ADR-25](#adr-25--компоненти-designsystem-не-володіють-жодним-показуваним-рядком).
Перші його ключі — не тексти фабрики, а хром застосунку, і межа між ними проходить не по каталогу, а по тому, чи залежить рядок від даних.
Друге: правило вартового, що ловить показувані літерали, лишається чинним **тільки** для `DesignSystem/` — розширити його на `App/` неможливо, бо саме тут літерал `"tab.catalog"` є ключем каталогу, а не текстом, і текстово ці два випадки не розрізняються.

Альтернатива — `RootTabViewStateFactory` заради двох заголовків — відкинута: вона дає тип, ін'єкцію й тест на функцію, що повертає константу, тобто повний обряд навколо рішення, якого немає.
Альтернатива — `Text(verbatim:)` з українським літералом просто у `RootTabView` — відкинута: заголовки вкладок користувач читає, і рядок «Друга мова» з [таблиці напрямків](05-Development-Plan.md#після-завершення) перестав би виконуватись на першому ж екрані застосунку.

### ADR-32 — Оточення пристрою читається лише в Composition Root; правило тримає вартовий

`Calendar.autoupdatingCurrent` і `Locale.autoupdatingCurrent` дозволені рівно в одному файлі — `App/CompositionRoot.swift`.
Решта коду отримує `Calendar` і `Locale` параметрами, як `DateProvider` і `ReservationIDGenerator` із [ADR-19](#adr-19--абстракції-оточення-лишаються-синхронними-мутований-стан-у-sendable-типі-тримає-mutex).

Календар — таке саме джерело недетермінізму, як системний час: він несе часовий пояс і перший день тижня з налаштувань пристрою, і `OperatingHours.covers(_:in:calendar:)` дає на різних календарях різну відповідь для того самого слота.
[Крок 11](05-Development-Plan.md#крок-11--абстракції-оточення) прибрав `Date()` і `UUID()` із таргету саме тому, що разова перевірка пошуком не переживає наступного кроку; `Calendar.current` лишався б рівно тією ж дірою, і перший же `ViewStateFactory` [кроку 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) міг би взяти календар зсередини, лишивши тести форматування зеленими на машині автора й червоними в іншому поясі.
Помилка на кроках 4 і 13 траплялась двічі саме в цьому місці, обидва рази знайдена мутаційною перевіркою, — тому правило йде у `Scripts/check-layers.sh`, а не в домовленість.

**Наслідок, про який треба пам'ятати.**
Обрано `autoupdatingCurrent`, а не `current`: користувач може змінити часовий пояс або календар, не перезапускаючи застосунок, і знімок, зроблений на старті, показував би час у поясі, якого вже немає.
Ціна в тому, що значення `Calendar` перестає бути незмінним у часі — але воно й так живе рівно один рядок Composition Root, а всі, кому воно передається, отримують його копію на момент виклику.
Тести цим не зачеплені: вони й далі передають власний календар, і саме тому лишаються детермінованими.

Альтернатива — протокол `CalendarProvider` за зразком `DateProvider` — відкинута: `Calendar` уже є значенням, яке передається параметром, тож абстракція над ним дала б рівень непрямості без жодної нової можливості, тоді як `DateProvider` існує тому, що `Date()` — виклик, а не значення.
Альтернатива — лишити `Calendar.current` вільним по таргету — відкинута: це та сама разова дисципліна, яку [крок 11](05-Development-Plan.md#крок-11--абстракції-оточення) уже визнав недієвою для `Date()`.

### ADR-33 — Мова оригіналу застосунку — українська; англійська стане першим перекладом

`developmentRegion` проєкту і `sourceLanguage` каталогу — `uk`.
Ключі в `Localizable.xcstrings` іменовані (`tab.catalog`), а не є самим текстом, тому мова оригіналу лишається однією з локалізацій, а не привілейованим носієм рядка.

Шаблон Xcode ставить `en`, і на порожньому каталозі це нічого не означало.
З першими рядками [кроку 15](05-Development-Plan.md#крок-15--каркас-застосунку-tabbar-і-роутери) значення стає видимим: усі тексти застосунку українські, тож при `sourceLanguage: "en"` вони лягли б у колонку `en` — і застосунок, запущений на пристрої з англійською мовою, показував би український текст, вважаючи його перекладеним.
Помилка тиха: перекладач отримав би файл, у якому англійська вже нібито є, і рядок «Друга мова — лише заповнення String Catalog, нуль правок у коді» з [таблиці напрямків](05-Development-Plan.md#після-завершення) перевіряв би не те, що обіцяє.

**Наслідок, про який треба пам'ятати.**
Ключ ніколи не є показуваним текстом: `Tab("tab.catalog", …)`, а не `Tab("Ресторани", …)`.
Автоматичне вилучення рядків Xcode при цьому працює навпаки до звички — воно кладе в каталог **ключ**, і український текст доводиться вписувати як переклад для `uk`, а не отримувати задарма.
Ціна визнана свідомо: текст-як-ключ читається в коді краще рівно доти, доки мов одна, а на другій дає ключі, що змінюються разом із редактурою оригіналу.

Альтернатива — лишити `en` і покласти український текст у колонку `en` — відкинута вище.
Альтернатива — текст оригіналу як ключ (`Tab("Ресторани", …)`), як прийнято в багатьох проєктах Apple — відкинута: будь-яка правка тексту оригіналу тоді перейменовує ключ і мовчки скидає всі наявні переклади, а сама правка виглядає в диффі як зміна одного рядка.

### ADR-34 — `AppRouter` не роздається через `@Environment`; фіча отримує замикання

Фіча не бачить `AppRouter` жодним способом — ані параметром, ані через `@Environment`.
Єдиний канал міжфічного переходу — вузьке замикання у складі залежностей фічі, у яке Composition Root підставляє `appRouter.showReservation`.
Правило тримає вартовий: будь-яка згадка типу з `App/` усередині `Features/` валить збірку.

Рішення потрібне тому, що документація суперечила сама собі з [кроку 0](05-Development-Plan.md#крок-0--підготовка-проєкту).
[Розділ 6](#environment--де-дозволено) називав `AppRouter` дозволеним вмістом `@Environment`, [розділ 7](#7-tabbar-і-трирівнева-навігація) — забороняв фічі знати про нього взагалі.
Доки жодної фічі не існувало, суперечність нічого не коштувала; [крок 15](05-Development-Plan.md#крок-15--каркас-застосунку-tabbar-і-роутери) дає обом роутерам першого власника, і далі кожен наступний крок обирав би між ними мовчки.
Обрано бік розділу 7, бо `@Environment` тут програє за тим самим критерієм, який розділ 6 сам застосовує до use cases: це нетипізований service locator, а фіча, що дістає з нього роутер, отримує доступ до **обох** вкладок і всього стеку сусідньої — тобто рівно те, чого межа між фічами не має пропускати.

**Наслідок, про який треба пам'ятати.**
Замикання оголошується як `@MainActor (ReservationID) -> Void` і живе в контейнері залежностей фічі поруч із use cases.
Через це кожен тест ViewModel-а й кожне превʼю мусять його підставити — у тесті це Spy (`#expect(capturedID == expected)`), у превʼю `{ _ in }`.
Ціна визнана: доданий параметр у кожному місці збірки фічі, натомість каталог не знає ані про другу вкладку, ані про те, що вкладки взагалі існують, і його тести не потребують роутера.
Перевірити правило руками неможливо — воно ламається додаванням одного рядка, який виглядає як зручність, — тому воно живе в інструменті, а не в тексті.

Альтернатива — лишити обидва формулювання й вибирати за ситуацією — відкинута: суперечність у документації не є гнучкістю, вона є відкладеним рішенням, яке ухвалить той, хто першим напише код.
Альтернатива — `@Environment` із протоколом-вужчим-за-`AppRouter` замість замикання — відкинута: вона зберігає ін'єкцію в рантаймі з падінням при відсутньому ключі, а виграє лише на кількості параметрів — тобто платить типобезпекою за стислість, і [ADR-09](#adr-09--di-без-фреймворків) уже відхилив цей обмін.

### ADR-35 — `FormattingContext` — носій `Locale` і `Calendar` для presentation; живе в `Application/Environment/`

`FormattingContext` — `Sendable`-структура з двох полів, `locale` і `calendar`.
Її будує Composition Root, вона лежить у контейнері залежностей кожної фічі, і `ViewStateFactory` тримає її **одним** полем `formatting`, а не двома окремими.

Тип названий двічі в [розділі 6](#6-dependency-injection) — у ланцюгу ін'єкції й у складі `RestaurantCatalogDependencies`, — але ніде не визначений, тож [крок 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) упирався в нього першим же файлом: без відповіді неможливо написати `Dependencies` фічі.

Місце обране за тим, хто його бачить.
Носій потрібен **обом** фічам, а фіча, що оголосила б його в себе, зробила б його невидимим для сусідньої: правило «фічі не бачать одна одну» тримає вартовий, тому спільний тип у `Features/RestaurantCatalog/` не є варіантом узагалі.
`DesignSystem` відпадає з іншої причини: його типи описують **вигляд**, і `Locale` серед них читається як випадковість, а не як рішення.
`Application/Environment/` уже містить рівно цей клас типів — абстракції оточення, які [ADR-32](#adr-32--оточення-пристрою-читається-лише-в-composition-root-правило-тримає-вартовий) дозволяє читати лише в Composition Root, — і від нього вже залежать обидві фічі, тож на [кроці 21](05-Development-Plan.md#крок-21--міграція-на-spm) у графі модулів не з'явиться жодного нового ребра.

**Наслідок, про який треба пам'ятати.**
Лістинг `ViewStateFactory` у [розділі 4](#viewstatefactory) показує два поля, `locale` і `calendar`; після цього рішення поле одне, і лістинг виправлено.
Виграш стане видимим на [кроці 18](05-Development-Plan.md#крок-18--список-бронювань): позначка «час у поясі закладу, бо він відрізняється від вашого» вимагає ще й пояс пристрою, і це буде третє поле в одному типі замість третього параметра в кожній фічі, кожній фабриці й кожному тесті.

Альтернатива — не заводити тип і носити `locale` та `calendar` двома полями — відкинута: вона дешевша рівно один раз, на першому екрані, а далі кожен наступний носій оточення коштує правки в усіх фічах одночасно.
Альтернатива — роздавати контекст через `@Environment` разом із токенами `DesignSystem` — відкинута з тієї ж причини, що й у [ADR-09](#adr-09--di-без-фреймворків): форматування визначає, що користувач прочитає, тому відсутній ключ має бути помилкою компіляції, а не значенням за замовчуванням, підставленим у рантаймі.

### ADR-36 — Превʼю-стаби живуть під `#if DEBUG` у файлі свого екрана, а не в `TestSupport`

Стаб use case-а, потрібний превʼю, оголошується `private` у файлі View того самого екрана, під `#if DEBUG`.
`TestSupport` для цього не використовується.

Причина механічна: `TestSupport` лінкується **лише** тестовим таргетом ([04-Testing §2](04-Testing.md#2-testsupport)), тому превʼю його не бачать, а перенести теку в основний таргет означало б покласти фейки в бандл, який іде користувачу, — рівно те, заради чого вона там і лежить.

**Наслідок, про який треба пам'ятати.**
Стаб дублюється на кожен екран фічі, і це прийнято свідомо: десять рядків на екран дешевші за спільну теку превʼю-фікстур, яка стає другою бібліотекою тестової підтримки — такою, що ніколи не запускається, тож її розходження з реальністю нічим не виявляється.
Друге: `#if DEBUG` виключає стаби з Release, але не з Debug — у відлагоджувальній збірці вони компілюються, і це ціна того, що превʼю взагалі існують.

Альтернатива — рендерити `content(state:)` прямо зі значення `ViewState`, без ViewModel і без стабів — відкинута: превʼю тоді доводить лише layout, а зв'язка «результат use case → ViewModel → фабрика → стан» лишається без жодної перевірки, хоча саме її [ADR-27](#adr-27--designsystem-тестується-на-межі-токенів-і-тонів-layout-лишається-за-превʼю) віддає превʼю разом із layout.
Альтернатива — спільна тека `Features/…/Previews/` — відкинута: вона заводить у структурі фічі теку, яку вартовий і [крок 21](05-Development-Plan.md#крок-21--міграція-на-spm) мусять трактувати окремо від решти, і превʼю-код починає жити власним життям замість того, щоб стояти поруч із тим, що ілюструє.

### ADR-37 — Інтенти View → ViewModel — іменовані методи, а не один `didTap(_ intent: Intent)`

ViewModel оголошує окремий метод на кожен намір екрана: `didSelectRestaurant(_:)`, `refresh()`, `didTapRetry()`.
Вкладеного `enum Intent` немає.

Лістинг [розділу 4](#viewmodel) показує `didTap(_ intent: Intent)`, і на одному екрані різниця виглядала б стилістичною.
Вона не стилістична: наміри цього екрана різні за асинхронністю.
`refresh()` має бути `async`, бо `.refreshable` тримає індикатор доти, доки метод не повернувся, і скасовує його разом із задачею; вибір рядка синхронний.
Єдиний `didTap` мусив би або загорнути асинхронну роботу в `Task { }` усередині себе — і тоді `.refreshable` втрачає і індикатор, і скасування, — або мати поруч другий метод, тобто бути правилом, яке отримує виняток на першому ж екрані.

**Наслідок, про який треба пам'ятати.**
Наміри більше не видно одним списком, тому їхня повнота тримається на іменуванні: метод-намір починається з `did…` або є `refresh()`, і нічого, крім намірів, у публічній поверхні ViewModel-а немає, окрім `state`.
Тест від цього не програє: `Intent` дав би параметризацію по кейсах, але кожен кейс усе одно перевіряється власним очікуванням, а не спільним.

Альтернатива — `enum Intent` заради «усі наміри одним списком» — відкинута: список, у якому половина кейсів несе асоційовані дані, а половина ні, і який усе одно обслуговується двома методами, не є ані списком, ані одним входом.

### ADR-38 — Ключі String Catalog іменуються `<область>.<екран>.<елемент>`

Ключ показуваного рядка складається з крапково розділених сегментів у нижньому регістрі: область (`catalog`, `reservations`, `tab`), далі екран, далі елемент, за потреби — варіант.
Кожен запис має заповнений `comment`: перекладач бачить ключ і текст, але не бачить екрана.

[ADR-33](#adr-33--мова-оригіналу-застосунку--українська-англійська-стане-першим-перекладом) уже вирішив, що ключі іменовані, а не згенеровані з тексту, — інакше український рядок сам був би ключем, і зміна формулювання мовчки осиротила б усі переклади.
Схеми при цьому не було, а [крок 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) додає до каталогу перший десяток справжніх рядків, тобто саме той момент, коли фактичний порядок перестає бути помітним і стає звичкою.

**Наслідок, про який треба пам'ятати.**
Перейменування екрана тягне перейменування його ключів, і зробити це треба в каталозі та в коді одночасно — компілятор `String(localized:)` із неіснуючим ключем не ловить, він поверне сам ключ як текст.
Саме тому сегмент «екран» лишається, попри спокусу скоротити: ключ без нього не підказує, де шукати рядок, який виглядає неправильно на знімку екрана.

Альтернатива — типізовані константи або згенерований `enum` замість рядкових ключів — відкинута не по суті, а за ціною: інструмент генерації є сторонньою залежністю, а писати власний генератор заради шести екранів означало б обслуговувати код, якого більше, ніж рядків, які він захищає.

### ADR-39 — `ViewState` не містить доменних типів, окрім ідентифікатора рядка

`ViewState` несе готові рядки й жодного доменного типу — з одним названим винятком: `Row.id` є доменним ідентифікатором (`RestaurantID`, `ReservationID`), а не рядком і не індексом.

Виняток потрібен тому, що документ вимагає обох речей одночасно й у двох різних місцях.
[Розділ 4](#viewstate) забороняє доменні типи у `ViewState`; [розділ 11](#продуктивність) вимагає, щоб ідентичність рядка списку була `Identifiable` за доменним ID і ніколи за позицією.
Доки жодного екрана не існувало, суперечність нічого не коштувала; [крок 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) дає їй перший рядок списку, а кроки 17–19 повторили б зроблений тут вибір, не знаючи, що він був вибором.

Обрано бік розділу 11, бо заборона в розділі 4 захищає конкретну річ — форматування, яке розповзається по `body`, — а ідентифікатор форматувати нічим: він не має ані вигляду, ані локалі, ані поясу.
Рядкове представлення (`id.value.uuidString`) не дешевше, а дорожче: воно знімає перевірку типів рівно там, де значення потім їде в маршрут, і плутанина `RestaurantID` з `ReservationID` стала б помилкою рантайму замість помилки компіляції — тобто ціною за букву правила був би відкат [ADR-20](#adr-20--кожен-протокол-сховища-має-власний-тип-помилок-спільного-notfound-немає) на рівні presentation.

**Наслідок, про який треба пам'ятати.**
Межа проходить по тому, чи можна з типу **прочитати дані**, а не по тому, з якого він шару: ідентифікатор непрозорий, тому View не має що з нього дістати, окрім рівності й хешу.
`Restaurant`, `DiningTable`, `TimeSlot`, `Date` і `ReservationStatus` у `ViewState` лишаються забороненими без винятків — саме з них починається форматування у `body`.
Формулювання розділу 4 виправлено, щоб виняток не доводилося щоразу виводити наново.

Альтернатива — покласти в `Row` рядковий ідентифікатор і перетворювати його назад при переході — відкинута: вона зберігає букву правила, втрачаючи його мету, бо єдиний споживач `Row.id` — це `router.show(.restaurantDetails(id))`, тобто маршрут, який за [розділом 5](#5-навігація-router) сам вимагає ідентифікатор, а не рядок.

### ADR-40 — Заклад для екрана деталей приходить окремим запитом `GetRestaurantUseCase`

Екран деталей отримує свій заклад через власний use case — запит «заклад за ідентифікатором», який передає виклик у `RestaurantRepository.restaurant(with:)` і нічого з результатом не робить.
Каталог він не читає й у списку нічого не шукає.

[ТЗ, розділ 3.2](01-Specification.md#32-деталі-ресторану-та-форма-бронювання) вимагає на цьому екрані назву, адресу й повний тижневий розклад, тобто сам агрегат, а не результат перевірки доступності.
Жодного способу отримати його на [кроці 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) не існувало: `GetRestaurantsUseCase` віддає весь каталог, а репозиторій фіча не бачить за правилом вартового.
Маршрут при цьому несе саме ідентифікатор ([розділ 5](#5-навігація-router)), і це не недогляд, а умова: екран, що прийняв би готовий `Restaurant` із маршруту, показував би знімок, зроблений у мить переходу.

**Наслідок, про який треба пам'ятати.**
Один прохід по екрану читає заклад двічі: один раз цим запитом, і ще раз усередині `GetRestaurantAvailability`, який теж починає з `restaurants.restaurant(with:)`.
Дублювання свідоме: перевірка доступності мусить читати заклад **у мить перевірки**, інакше вона рахувала б правила по копії, яку presentation тримає з моменту відкриття екрана, — а це рівно та помилка, від якої рятує ідентифікатор у маршруті.
Ціна сьогодні нульова (обидва читання йдуть до одного `actor` над розібраним JSON), і зростатиме вона разом із рядком 2 [реєстру технічного боргу](05-Development-Plan.md#реєстр-технічного-боргу), а не раніше.

Альтернатива — узяти `GetRestaurantsUseCase` і знайти потрібний заклад у ViewModel — відкинута: presentation почав би вирішувати, **як** шукати дані, а відповідь «такого закладу немає» перетворилася б на `nil` без причини, тоді як зараз це типізована помилка сховища, яку екран показує тим самим станом, що й будь-який інший збій читання.
Альтернатива — другий метод у наявному протоколі — відкинута за [ADR-21](#adr-21--запит-приймає-прямі-параметри-команда--окремий-тип): use case називає один намір, а протокол із двома методами змушує кожного стаба в тестах і превʼю реалізовувати той, якого він не кличе.

### ADR-41 — Debounce перерахунку доступності живе у ViewModel як `AsyncStream`; інтервал ін'єктований

Зміна будь-якого поля форми робить `yield` у `AsyncStream`, яким володіє ViewModel; окремий асинхронний метод споживає цей потік, витримує паузу й лише тоді викликає `GetRestaurantAvailability`.
View підписує споживача одним `.task`, як і будь-яке інше завантаження.
Тривалість паузи — ін'єктований `Duration`: у застосунку 300 мс, у тестах нуль.

Без паузи кожен крок `Stepper` і кожен рух `DatePicker` давав би власний запит, і відповіді поверталися б у довільному порядку — екран показував би доступність для параметрів, яких на ньому вже немає.
Потік створюється з політикою `bufferingNewest(1)`, тому проміжні значення не накопичуються: доганяє завжди останнє.
Після паузи запит порівнюється з поточним станом полів і відкидається, якщо той уже змінився, — порівнюються саме поля форми, а не тип-обгортка в Application, як того вимагає [ADR-21](#adr-21--запит-приймає-прямі-параметри-команда--окремий-тип).

**Наслідок, про який треба пам'ятати.**
Детермінованість тестів дає **не** нульовий інтервал, а ізоляція: споживач живе на головному акторі разом із ViewModel, тому він фізично не може вклинитися між синхронними присвоєннями полів у тесті.
Саме тому тест «три швидкі зміни дають один виклик» не має жодного `sleep` і не залежить від швидкості машини — нуль в інтервалі лише прибирає зайве очікування, а не створює правило.

Альтернатива — `.task(id:)` зі знімком форми у View замість потоку — відкинута попри те, що SwiftUI скасував би попередню задачу сам: правило про пропуск застарілих відповідей опинилося б у `body`, який [не тестується](04-Testing.md#9-чого-не-тестуємо), і перевірити його можна було б лише UI-тестом.
Альтернатива — узагальнений `Debouncer<Value>` в `Application/Environment/` — відкинута як абстракція з єдиним споживачем на весь v1: її форму довелося б вгадувати наперед, не маючи другого випадку, який показав би, що саме в ній спільне.

### ADR-42 — Поля форми зберігаються примітивами; доменні значення збираються в одній точці, а політику закладу форма не затискає

ViewModel тримає чотири прості поля — дата, час, тривалість у хвилинах, кількість гостей — і саме на них дивиться `@Bindable`.
`PartySize`, `ReservationDuration` і `TimeSlot` будуються з них рівно в одному приватному методі, який повертає запит або `nil`.
Верхня межа `Stepper` політику закладу **не** затискає: вона стоїть на одного гостя вище за `maxPartySize`, тому перевищення завжди можна виразити, і воно доходить до домену, повертаючись інлайновим повідомленням.

Доменні значення кидають при створенні, а `@Bindable` вимагає полів, у які можна писати без жодної перевірки, — тож тримати `ReservationDuration` прямо у формі означало б або кидати з `init`, який кличе View, або мати список допустимих значень, побудований у місці, де немає куди подіти помилку.
Одна точка збірки знімає обидва: списки тривалостей і діапазон гостей роблять невалідне значення невибірним, а `nil` лишається рівно за однією причиною — календар не завжди може скласти дату з обраного дня й обраної години (перехід на літній час), і цей випадок має видиме повідомлення, а не мовчання.

**Наслідок, про який треба пам'ятати.**
Затиснути `Stepper` політикою закладу було б простіше, але BR-2 при цьому зникло б з екрана: користувач упирався б у кнопку, яка не рухається, замість прочитати «більше N гостей цей заклад не приймає».
Правило живе в домені й перевіряється доменом ([розділ 3.2 ТЗ](01-Specification.md#32-деталі-ресторану-та-форма-бронювання) вимагає інлайнових повідомлень саме тому), а межа елемента керування лишається межею елемента керування — стелею, вищою за політику будь-якого закладу каталогу, і зростає разом із нею, якщо заклад виявиться більшим.

Альтернатива — окрема структура `FormState` з усіма полями всередині — відкинута: порівняння «той самий запит» вона справді робить одним `==`, але кожен біндинг у View перетворюється на дворівневий шлях, а виграш зникає, бо порівнюється однаково не форма, а зібраний із неї запит.

### ADR-43 — Відмова показується однією парою «поле + текст»; провал бронювання адресується рівню запиту

`ViewState` екрана деталей несе не набір повідомлень по полях, а одне: адресу поля й текст.
Поля три — дата, час, гості; четверта адреса, «рівень запиту», означає повідомлення під формою, біля кнопки.

Більше однієї відмови одночасно не буває за побудовою: `Restaurant.checkAvailability` повертає **перше** порушене правило у зафіксованому порядку ([розділ 3](#3-application-шар)), тому три з чотирьох полів у структурі з окремим повідомленням на кожне були б завжди порожні.
Розкладка така: `slotInThePast` — до дати, `restaurantClosed` — до часу, `partyTooLarge` — до гостей, `noTableAvailable` — до рівня запиту, бо жодне окреме поле в ньому не винне: столика немає саме для цієї комбінації всіх чотирьох.

**Наслідок, про який треба пам'ятати.**
Провал самого бронювання (`tableAlreadyBooked`, коли столик зайняли між перевіркою і записом) іде туди ж, рівнем запиту, і **тягне за собою повторний перерахунок доступності**.
Без перерахунку екран лишився б із зеленим «Столик T3 вільний» під червоним текстом «столик щойно зайняли» — тобто показував би два взаємно суперечливі твердження, з яких застаріле виглядає переконливіше.
Модального алерта тут немає свідомо: [розділ 3.2 ТЗ](01-Specification.md#32-деталі-ресторану-та-форма-бронювання) вимагає інлайнових повідомлень, і другий механізм показу помилок на одному екрані означав би, що місце появи тексту залежить від того, хто його породив, а не від того, чого він стосується.

Альтернатива — опціональне повідомлення біля кожного поля — відкинута вище.
Альтернатива — показувати всі порушені правила одразу — відкинута тому, що домен їх не рахує: щоб отримати другу причину, довелося б продовжити перевірку після першої відмови, тобто дублювати порядок перевірок [агрегату](02-Domain-Model.md) в Application заради тексту, який пояснює те саме.

### ADR-44 — Кількість активних бронювань доходить до бейджа вкладки замиканням із залежностей фічі

`RootTabView` малює `.badge` з `@Observable`-моделі рівня застосунку, яку наповнює сама фіча «Бронювання» через вузьке замикання `onActiveCountChanged` у своїх `Dependencies`.
Число не рахується вдруге ніде: воно береться з того самого `ViewState`, який показано на екрані.

Лістинг [розділу 7](#7-tabbar-і-трирівнева-навігація) пише `.badge(activeReservationsCount)`, не кажучи, звідки береться значення, а зійтися воно мусить із двох боків, які одне одного не бачать: вкладку малює `App`, дані живуть у фічі, і фіча не має права знати про рівень застосунку ([ADR-34](#adr-34--approuter-не-роздається-через-environment-фіча-отримує-замикання)).
Замикання — той самий механізм, яким уже зроблено міжфічний перехід: `Composition Root` підставляє в нього запис у свою модель, фіча бачить лише `(Int) -> Void`.

**Наслідок, про який треба пам'ятати.**
Бейдж знає рівно те, що бачив список: доки екран бронювань жодного разу не завантажувався, лічильник дорівнює нулю.
У v1 це не втрата, і саме тому рішення прийнятне: сховище бронювань живе в пам'яті (рядок 2 [реєстру технічного боргу](05-Development-Plan.md#реєстр-технічного-боргу)), тож після холодного старту бронювань справді нуль, а єдиний шлях створити бронювання проходить через `showReservation`, який відкриває вкладку й тим самим змушує список завантажитись.
Разом із персистентністю це перестає бути правдою — тому рішення записане в реєстр і переглядається в парі з рядком 2.

Альтернатива — окрема модель рівня застосунку, що сама викликає `getReservations` і сама вирішує, які бронювання активні, — відкинута: вона дає другого незалежного читача тих самих даних із власною копією правила «активне», і розійтися з екраном він може мовчки.
Це рівно та пастка, заради якої [ADR-22](#adr-22--reservationdetails-будується-композицією-з-reservationsummary-а-не-власним-набором-полів) заборонив другий join, з додатковою ціною подвійного запиту до сховища на кожне оновлення.

### ADR-45 — Алерт про невдале скасування — стан екрана; роутер тримає лише підтвердження

`ReservationListViewState` несе опційний `Alert` із готовими рядками від `ViewStateFactory`.
`ReservationsRouter.sheet` лишається з єдиним випадком — підтвердженням скасування, як і задумав [ADR-30](#adr-30--модальний-стан-заводиться-лише-під-наявний-модальний-екран-у-v1-він-один).

Межа проходить по тому, чи є показане **призначенням**, куди користувач пішов, чи **результатом** дії, яку він щойно зробив.
Підтвердження існує до дії, стосується конкретного бронювання й має пережити перебудову ієрархії — це стан навігації.
Відмова існує після дії й описує те, що вже сталося: відновити її при повторному відкритті екрана було б неправильно, а саме так поводиться стан роутера.

**Наслідок, про який треба пам'ятати.**
У фічі два різні механізми модального показу, і вибір між ними не є справою смаку: нове модальне питання йде в роутер, новий модальний результат — у `ViewState`.
Друга половина наслідку корисна: правило «після невдалого скасування список не змінився» перевіряється одним порівнянням значень, бо і алерт, і рядки лежать в одному `Equatable`-значенні, а не в двох об'єктах, які тест мусив би звіряти окремо.

Альтернатива — другий випадок `ReservationsSheet` — відкинута: роутер дістав би або показуваний рядок, ставши другим господарем локалізації поруч із фабрикою ([ADR-38](#adr-38--ключі-string-catalog-іменуються-областьекранелемент)), або доменну помилку, і тоді текст для користувача складався б у `body`, який тестами не покривається.

### ADR-46 — Час бронювання показується в поясі закладу з текстовою позначкою, без назви поясу

Рядок часу форматується в поясі закладу завжди.
Якщо цей пояс відрізняється від поясу, у якому працює застосунок, під часом стоїть позначка з каталогу — «за часом закладу».
Назва поясу й зсув від GMT не показуються.

Користувачу треба знати рівно одне: 19:00 є стінним часом там, де стоїть заклад, а не там, де стоїть він сам.
Це саме те, що позначка й говорить, і сказано воно рядком з каталогу, тобто перекладається разом з усім іншим.
Пояс пристрою для порівняння береться з `FormattingContext`, а не з `TimeZone.current`: оточення читається лише в Composition Root ([ADR-32](#adr-32--оточення-пристрою-читається-лише-в-composition-root-правило-тримає-вартовий)).

**Наслідок, про який треба пам'ятати.**
Позначка похідна від **двох** поясів, тому тест на неї мусить задавати обидва — і жоден із них не має збігатися з поясом машини, на якій іде прогін.
Це та сама помилка, що вже траплялась двічі (кроки 4 і 13), і обидва рази тест лишався зеленим із неправильної причини.

Альтернатива — дописати назву поясу («19:00 – 21:00 (GMT+9)») — відкинута: інформативність купується тестом, який зашиває вивід CLDR і залежить від того, чи діє на дату бронювання літній час, тож оновлення ICU в новій версії iOS робить його червоним без жодної зміни коду.
Альтернатива — показувати пояс у кожному рядку незалежно від збігу — відкинута тому, що для переважної більшості рядків заклад стоїть у поясі користувача, і позначка була б шумом, який навчає її не читати.

### ADR-47 — Модальне представлення роутера належить екрану, який його відкрив; випадок `sheet` несе джерело

`ReservationsSheet.cancellationConfirmation` несе, окрім `ReservationID`, ще й екран, з якого підтвердження запитали: `.list` або `.details`.
ViewModel визнає підтвердження своїм лише тоді, коли джерело збігається з її власним екраном; чуже вона бачить як «діалогу немає».

Без цього поля одне поле `sheet` мовчки стає спільним для всього стека вкладки, а з [кроку 19](05-Development-Plan.md#крок-19--деталі-бронювання) на нього претендують два екрани одразу — список і деталі, які живуть у стеку одночасно.
Наслідок конкретний: коли деталі відкривають підтвердження, біндинг `isPresented` у `ReservationListView` теж стає `true`, хоч список накритий екраном деталей.
SwiftUI ніде не обіцяє, який із двох `.confirmationDialog` виграє, а після повернення зі стека список має всі підстави показати діалог, якого користувач на ньому не викликав.
Ідентифікатор бронювання цього не рятує: він однаковий в обох претендентів саме тому, що йдеться про одне й те саме бронювання.

**Наслідок, про який треба пам'ятати.**
Правило [розділу 5](#5-навігація-router) «модальні екрани — теж стан роутера» з цього моменту читається точніше: роутер тримає модальний стан **вкладки**, а не екрана, тому кожен новий модальний випадок мусить сказати, чий він.
Перевіряється це тестом на кожному боці окремо: підтвердження, відкрите деталями, лишає `pendingConfirmation` списку порожнім, і навпаки. Один тест на один бік був би зелений і для реалізації, що джерело ігнорує.

Альтернатива — лишити спільний випадок і покластися на те, що показує лише верхній екран — відкинута: це не правило SwiftUI, а спостереження за поточною версією, і воно не має тесту, бо `body` тестами не покривається ([04-Testing §9](04-Testing.md#9-чого-не-тестуємо)).
Альтернатива — тримати підтвердження деталей у власному `ViewState` поруч з алертом — відкинута тому, що вона ділить одне питання на два різні механізми в межах однієї фічі й звужує [ADR-45](#adr-45--алерт-про-невдале-скасування--стан-екрана-роутер-тримає-лише-підтвердження) заради випадку, який поле джерела закриває дешевше.

### ADR-48 — Число для бейджа надсилає лише екран списку; деталі покладаються на його перезавантаження при поверненні

Скасування на екрані деталей не повідомляє нікого про кількість активних бронювань.
Список перечитує сховище при кожній появі, зокрема при поверненні зі стека, і надсилає число звідти — як і встановив [ADR-44](#adr-44--кількість-активних-бронювань-доходить-до-бейджа-вкладки-замиканням-із-залежностей-фічі).

Причина в тому, що екран деталей знає рівно одне бронювання й не може порахувати активні, не ставши другим читачем списку.
Число, зменшене на одиницю від запам'ятованого, було б третім місцем, де живе правило «яке бронювання вважається активним», — а воно вже живе в домені (`status(at:)`) і показується списком.

**Наслідок, про який треба пам'ятати.**
Доки користувач лишається на деталях після скасування, бейдж вкладки показує старе число.
Це видима користувачу неправда, тому вона записана рядком 17 [реєстру технічного боргу](05-Development-Plan.md#реєстр-технічного-боргу), а не залишена як деталь реалізації.
Друга половина наслідку — залежність від того, що `.task` кореневого екрана вкладки справді перезапускається при поверненні зі стека: це поведінка фреймворку, тому вона перевіряється запуском на симуляторі в межах кроку, а не приймається на віру.

Альтернатива — дати деталям `getReservations` і перечитувати список після скасування заради числа — відкинута: екран отримав би залежність, жодне поле якої він не показує, а «хто рахує активні» перестало б мати одну відповідь.
Альтернатива — спільний спостерігач сховища всередині фічі — відкинута як передчасна: вона переписує ADR-44 заради єдиного споживача й має сенс лише разом із персистентністю (рядок 2 реєстру), де питання «хто рахує активні» доведеться вирішувати наново.

### ADR-49 — Детермінований годинник під `-uiTesting` живе в основному таргеті під `#if DEBUG`, а фіксованим набором даних є наявний сід

Застосунок, запущений із launch-аргументом `-uiTesting`, отримує від Composition Root не `SystemDateProvider`, а годинник, затиснутий на одній миті.
Тип живе в `Application/Environment/` поруч із системною реалізацією й компілюється лише під `#if DEBUG`.
Другого набору даних при цьому не заводиться: «фіксований набір» із [04-Testing §8](04-Testing.md#8-ui-тести) — це вже наявні `restaurants.json` і порожнє сховище бронювань, обидва детерміновані за побудовою.

Причина в тому, що `FixedDateProvider` із `TestSupport/` для основного таргета не існує: тека лінкується лише тестовим таргетом ([ADR-36](#adr-36--превʼю-стаби-живуть-під-if-debug-у-файлі-свого-екрана-а-не-в-testsupport)), а UI-тест керує **окремим процесом** застосунку й підмінити в ньому нічого не може.
Дубль мусить бути в бінарнику самого застосунку, і `#if DEBUG` — межа, за якою він не потрапляє до користувача: гілка, що підмінює годинник за аргументом запуску, у релізі є способом змусити застосунок брехати про час.

**Наслідок, про який треба пам'ятати.**
Мить, на якій затиснутий годинник, є частиною перевірки, а не оформленням: вона мусить потрапляти в робочі години закладів сіду й лишати попереду достатньо часу, щоб дефолтний слот форми не порушив BR-3.
Обрана невдало, вона робить сценарій не червоним, а неможливим — кнопка бронювання просто не стає активною.
Друга половина наслідку: під Release-конфігурацією гілки не існує взагалі, тому UI-схема лишається прив'язаною до Debug, а не «працює й так».

Генератор ідентифікаторів лишається справжнім `UUIDReservationIDGenerator`: сценарій не показує ідентифікаторів і не звіряє їх, тож затискати ще й його означало б підмінити те, від чого перевірка не залежить.

Альтернатива — окремий `restaurants-uitest.json` — відкинута: другий сід розходиться з першим при першій же правці, і наскрізний сценарій починає перевіряти дані, яких не бачить жоден користувач.
Альтернатива — перенести `TestSupport/` в основний таргет — відкинута тією ж причиною, що й в [ADR-36](#adr-36--превʼю-стаби-живуть-під-if-debug-у-файлі-свого-екрана-а-не-в-testsupport): фейки поїхали б у бандл користувача.
Альтернатива — компілювати дубль завжди, без `#if DEBUG` — відкинута: вона лишає в релізі досяжний шлях, на якому час застосунку задається ззовні.

### ADR-50 — `accessibilityIdentifier` іменуються `<область>.<екран>.<елемент>` і ставляться лише на елементи, потрібні UI-тестам

Ідентифікатори доступності повторюють схему ключів String Catalog з [ADR-38](#adr-38--ключі-string-catalog-іменуються-областьекранелемент): `catalog.list.row`, `reservations.details.cancel`.
Вони не локалізуються, ніколи не виводяться з показуваного тексту й розставляються рівно на тих елементах, які адресує smoke-сценарій, — як і вимагає [розділ 11](#доступність).

Причина в тому, що обидва інші способи адресувати елемент уже показали, чим вони ламаються.
Пошук за показуваним написом прив'язує тест до тексту, тобто до того, що вичитується цим же кроком і перекладається другою мовою, — а перевірка «друга мова коштує нуль правок у коді» перестала б бути правдою через тести.
Пошук за позицією (`app.buttons.element(boundBy: 0)`) двічі — на [кроці 16](05-Development-Plan.md#крок-16--екран-списку-ресторанів) і [кроці 19](05-Development-Plan.md#крок-19--деталі-бронювання) — влучив у кнопку таб-бару замість картки закладу, і обидва рази це виглядало як дефект коду, а не як дефект запиту.

**Наслідок, про який треба пам'ятати.**
Ідентифікатор стає частиною контракту екрана нарівні з ключем локалізації: перейменування елемента ламає UI-тест, і саме тому їх лише стільки, скільки сценарій справді адресує.
Другий наслідок тонший: `accessibilityIdentifier` на контейнері, який VoiceOver об'єднує (`.accessibilityElement(children: .combine)`), належить об'єднаному елементу — тому ідентифікатор рядка списку ставиться на ту саму межу, що й його мітка для VoiceOver, а не на вкладений текст.

Альтернатива — узяти за ідентифікатор ключ локалізації того ж елемента — відкинута: картка закладу й рядок списку показуваного тексту, що належав би їм цілком, не мають, тож частині елементів ім'я довелося б вигадувати окремо, і схема розпалася б на дві.

### ADR-51 — Агентська сесія працює офлайн; мережеві клієнти заборонені

Застосунок не має мережевого шару ([ТЗ, §6](01-Specification.md#6-поза-скоупом-v1), [§7](01-Specification.md#7-персистентність-v1)), тож агентська сесія не запускає жодного мережевого клієнта: `curl`, `wget`, `nc`, `ssh`, `scp`, `rsync` та подібні інструменти заборонені.
`permissions.deny` у `.claude/settings.json` відмовляє їм, а також `WebFetch` і `WebSearch`; PreToolUse-вартовий `.claude/hooks/guard-bash.py` ловить мережеві клієнти в ланцюжках, обгортках і скриптових однорядках, де перевірка префікса команди їх не бачить.

Причина в тому, що проєкт не має жодного мережевого шару, а збірка й перевірки не потребують жодного хоста; мережа в агентській сесії не дає нічого, крім каналу витоку даних або невідтворюваної перевірки.

Альтернатива — дозволити мережу й обмежити її списком дозволених хостів — відкинута: список був би винятком без потреби, бо жодному крокові цього проєкту мережа не потрібна.

**Наслідок, про який треба пам'ятати.**
Якщо крокові знадобиться мережева залежність або перевірка, спершу змінюється це рішення, а не тихо розширюється `deny` чи список дозволених хостів.
Вартовий — політика для чесного агента, а не межа безпеки: Bash sandbox у `.claude/settings.json` дає додаткову ізоляцію, але й він не закриває мережевий клієнт, запущений поза інструментом Bash.
