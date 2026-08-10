import Foundation
import SwiftUI

/// Єдине місце в застосунку, де відомі конкретні реалізації.
///
/// Граф збирається знизу вгору — інфраструктура, оточення, use cases — і кожен рівень
/// отримує залежності ініціалізатором, тому незібраний граф не компілюється
/// ([Архітектура, розділ 6](../../docs/03-Architecture.md)). Контейнерів, резолверів
/// і `@Environment` для бізнес-залежностей у проєкті немає свідомо: усі вони переносять
/// помилку конфігурації з часу компіляції в рантайм.
///
/// Тут же — межа, за якою застосунок не читає оточення пристрою: `Calendar` далі йде
/// параметром, а не береться з `Calendar.current` у місці вжитку
/// ([ADR-32](../../docs/03-Architecture.md)).
///
/// **Що цей тип збирає.**
/// Увесь граф: сховища, оточення, use cases, залежності обох фіч і їхні фабрики.
/// Типи залежностей оголошує фіча, а не Composition Root, тому кожна пара «залежності +
/// фабрика» з'являлася тут разом зі своєю фічею — каталог на [кроці 16](../../docs/05-Development-Plan.md),
/// бронювання на [кроці 18](../../docs/05-Development-Plan.md).
@MainActor
final class CompositionRoot {
    /// Навігація застосунку. Обидва дочірні роутери живуть усередині неї, тому стек
    /// кожної вкладки переживає перемикання.
    let appRouter: AppRouter

    // MARK: - Інфраструктура

    private let restaurants: any RestaurantRepository
    private let reservations: any ReservationRepository

    // MARK: - Оточення

    private let dateProvider: any DateProvider
    private let idGenerator: any ReservationIDGenerator

    /// `autoupdatingCurrent`, а не `current`: користувач може змінити часовий пояс, не
    /// перезапускаючи застосунок, і знімок, зроблений на старті, показував би час у поясі,
    /// якого вже немає ([ADR-32](../../docs/03-Architecture.md)).
    private let calendar: Calendar

    // MARK: - Use cases
    //
    // Внутрішні, а не приватні: це і є зібраний граф, з якого фічі набирають свої залежності.
    // Тест `CompositionRootTests` бере їх звідси й проганяє каталог наскрізь — інакше
    // «ресурс поклали в бандл» перевірялося б лише запуском на симуляторі.
    //
    // Зібраний граф лежить одним значенням, а назовні дивиться сімома іменами: `init` через
    // це лишається списком того, **з чого** складається застосунок, не перетворюючись
    // на інструкцію складання кожної частини.

    private let useCases: UseCases

    var getRestaurants: any GetRestaurantsUseCase { useCases.getRestaurants }
    var getRestaurant: any GetRestaurantUseCase { useCases.getRestaurant }
    var getAvailability: any GetRestaurantAvailabilityUseCase { useCases.getAvailability }
    var bookTable: any BookTableUseCase { useCases.bookTable }
    var getReservations: any GetReservationsUseCase { useCases.getReservations }
    var getReservationDetails: any GetReservationDetailsUseCase { useCases.getReservationDetails }
    var cancelReservation: any CancelReservationUseCase { useCases.cancelReservation }

    /// Число на бейджі вкладки «Бронювання».
    ///
    /// Живе тут, бо його читає `RootTabView`, а пише фіча — і зустрітись їм більше ніде
    /// ([ADR-44](../../docs/03-Architecture.md)).
    let reservationsBadge: ReservationsBadge

    // MARK: - Фічі
    //
    // Фабрика — єдина точка входу у фічу: Composition Root знає `makeRootView()` і не знає
    // ані її ViewModel-ів, ані фабрик стану.

    private let catalog: RestaurantCatalogFactory

    /// Ім'я з суфіксом, бо `reservations` вище вже зайняте сховищем: два різні поняття
    /// в одному типі не мають ділити назву, навіть коли контекст їх розрізняє.
    private let reservationsFeature: ReservationsFactory

    /// Аргументи запуску приходять параметром зі значенням за замовчуванням, а не читаються
    /// всередині: інакше зібраний граф неможливо було б перевірити на детермінованому
    /// годиннику, бо тестовий процес запускається не застосунком і потрібного аргументу
    /// в собі не має.
    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        let restaurants = JSONRestaurantRepository.bundled()
        let reservations = InMemoryReservationRepository()
        let allocation = SmallestSufficientTableAllocation()
        let dateProvider = Self.makeDateProvider(arguments: arguments)
        let idGenerator = UUIDReservationIDGenerator()
        let calendar = Calendar.autoupdatingCurrent
        // Локаль і пояс читаються тут і більше ніде: далі вони їдуть полями `FormattingContext`
        // (ADR-32, ADR-35). `autoupdatingCurrent` — з тієї ж причини, що й у календаря:
        // користувач може змінити мову або пояс, не перезапускаючи застосунок, і знімок,
        // зроблений на старті, показував би позначку «за часом закладу» там, де вона вже зайва.
        let formatting = FormattingContext(
            locale: .autoupdatingCurrent,
            calendar: calendar,
            deviceTimeZone: .autoupdatingCurrent
        )
        let appRouter = AppRouter()

        self.appRouter = appRouter
        self.restaurants = restaurants
        self.reservations = reservations
        self.dateProvider = dateProvider
        self.idGenerator = idGenerator
        self.calendar = calendar

        let useCases = Self.makeUseCases(
            restaurants: restaurants,
            reservations: reservations,
            allocation: allocation,
            dateProvider: dateProvider,
            idGenerator: idGenerator,
            calendar: calendar
        )
        let badge = ReservationsBadge()

        self.useCases = useCases
        reservationsBadge = badge

        catalog = Self.makeCatalog(
            useCases: useCases,
            dateProvider: dateProvider,
            formatting: formatting,
            appRouter: appRouter
        )
        reservationsFeature = Self.makeReservations(
            useCases: useCases,
            dateProvider: dateProvider,
            formatting: formatting,
            badge: badge,
            router: appRouter.reservations
        )
    }

    /// Аргумент запуску, за яким застосунок бере зупинений годинник замість системного.
    ///
    /// Рядок дублюється в UI-тесті свідомо: той запускає застосунок **окремим процесом**
    /// і модуля застосунку не лінкує, тому спільної константи в них бути не може.
    /// Дублікат при цьому не мовчазний — саме цей рядок перевіряє `CompositionRootTests`.
    static let uiTestingArgument = "-uiTesting"

    /// Джерело часу застосунку.
    ///
    /// Аргументи запуску приходять параметром, а не читаються тут із `ProcessInfo`:
    /// інакше обидві гілки правила лишились би без тесту, бо тестовий процес запускається
    /// не застосунком, і підставити йому потрібний аргумент нічим
    /// ([ADR-49](../../docs/03-Architecture.md#adr-49--детермінований-годинник-під--uitesting-живе-в-основному-таргеті-під-if-debug-а-фіксованим-набором-даних-є-наявний-сід)).
    ///
    /// У Release-конфігурації гілки не існує взагалі, тому UI-схема лишається прив'язаною
    /// до Debug — не «працює й так», а не працює свідомо.
    static func makeDateProvider(arguments: [String]) -> any DateProvider {
        #if DEBUG
        if arguments.contains(uiTestingArgument) {
            return UITestDateProvider()
        }
        #endif
        return SystemDateProvider()
    }

    /// Сім use case-ів одним значенням.
    ///
    /// Структура, а не сім параметрів у кожній фабриці фічі: фіча однаково бере з графа
    /// лише те, що назвала у своїх `Dependencies`, і довгий список тут нічого не захищав би,
    /// зате розходився б із графом при кожному новому use case.
    private struct UseCases {
        let getRestaurants: any GetRestaurantsUseCase
        let getRestaurant: any GetRestaurantUseCase
        let getAvailability: any GetRestaurantAvailabilityUseCase
        let bookTable: any BookTableUseCase
        let getReservations: any GetReservationsUseCase
        let getReservationDetails: any GetReservationDetailsUseCase
        let cancelReservation: any CancelReservationUseCase
    }

    private static func makeUseCases(
        restaurants: any RestaurantRepository,
        reservations: any ReservationRepository,
        allocation: any TableAllocation,
        dateProvider: any DateProvider,
        idGenerator: any ReservationIDGenerator,
        calendar: Calendar
    ) -> UseCases {
        UseCases(
            getRestaurants: DefaultGetRestaurantsUseCase(restaurants: restaurants),
            getRestaurant: DefaultGetRestaurantUseCase(restaurants: restaurants),
            getAvailability: DefaultGetRestaurantAvailabilityUseCase(
                restaurants: restaurants,
                reservations: reservations,
                allocation: allocation,
                dateProvider: dateProvider,
                calendar: calendar
            ),
            bookTable: DefaultBookTableUseCase(
                restaurants: restaurants,
                reservations: reservations,
                allocation: allocation,
                dateProvider: dateProvider,
                idGenerator: idGenerator,
                calendar: calendar
            ),
            getReservations: DefaultGetReservationsUseCase(
                reservations: reservations,
                restaurants: restaurants,
                dateProvider: dateProvider
            ),
            getReservationDetails: DefaultGetReservationDetailsUseCase(
                reservations: reservations,
                restaurants: restaurants
            ),
            cancelReservation: DefaultCancelReservationUseCase(
                reservations: reservations,
                dateProvider: dateProvider
            )
        )
    }

    /// Збірка фічі винесена з `init` окремим методом, бо разом вони не вміщаються
    /// в межу довжини функції — і це не примха лінтера: `init` має читатись як список
    /// того, з чого складається застосунок, а не як інструкція складання кожної частини.
    private static func makeCatalog(
        useCases: UseCases,
        dateProvider: any DateProvider,
        formatting: FormattingContext,
        appRouter: AppRouter
    ) -> RestaurantCatalogFactory {
        RestaurantCatalogFactory(
            dependencies: RestaurantCatalogDependencies(
                getRestaurants: useCases.getRestaurants,
                getRestaurant: useCases.getRestaurant,
                getAvailability: useCases.getAvailability,
                bookTable: useCases.bookTable,
                dateProvider: dateProvider,
                formatting: formatting,
                // Єдине місце, де дві фічі зустрічаються, — і зустрічаються вони тут, а не
                // одна в одній: каталог отримує вузьке замикання й не знає, що станеться далі
                // ([ADR-34](../../docs/03-Architecture.md)).
                onReservationCreated: appRouter.showReservation
            ),
            router: appRouter.catalog
        )
    }

    private static func makeReservations(
        useCases: UseCases,
        dateProvider: any DateProvider,
        formatting: FormattingContext,
        badge: ReservationsBadge,
        router: ReservationsRouter
    ) -> ReservationsFactory {
        ReservationsFactory(
            dependencies: ReservationsDependencies(
                getReservations: useCases.getReservations,
                getReservationDetails: useCases.getReservationDetails,
                cancelReservation: useCases.cancelReservation,
                dateProvider: dateProvider,
                formatting: formatting,
                // Друге місце, де фіча щось повідомляє назовні, — і воно так само вузьке,
                // як `onReservationCreated`: фіча передає число й не знає ані про вкладки,
                // ані про те, що з ним станеться далі ([ADR-44](../../docs/03-Architecture.md)).
                onActiveCountChanged: badge.update(activeCount:)
            ),
            router: router
        )
    }

    func makeAppView() -> some View {
        RootTabView(
            router: appRouter,
            catalog: catalog,
            reservations: reservationsFeature,
            badge: reservationsBadge
        )
    }
}
