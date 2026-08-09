import Foundation
import Synchronization
import Testing
@testable import RestaurantReservation

/// Переходи станів екрана списку — без View і без SwiftUI.
///
/// `ViewState` — `Equatable`, тому більшість перевірок зводиться до порівняння значень:
/// саме заради цього стан несе готові рядки, а не доменні об'єкти
/// ([Архітектура, розділ 4](../../docs/03-Architecture.md)).
@MainActor
@Suite("RestaurantListViewModel")
struct RestaurantListViewModelTests {
    private static let factory = RestaurantListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    // MARK: - Життєвий цикл

    /// В `init` немає роботи: сховище не опитується, доки екран не з'явився.
    /// Інакше кожна переоцінка `body` батьківської View тягла б за собою запит.
    @Test("на старті — завантаження, жодного звернення до сховища")
    func initialStateIsLoading() throws {
        let stub = GetRestaurantsUseCaseStub(restaurants: [try Self.restaurant()])

        let viewModel = Self.makeViewModel(stub)

        #expect(viewModel.state == Self.factory.makeLoading())
        #expect(stub.callCount == 0)
    }

    @Test("успішне завантаження показує рядки")
    func successfulLoadShowsRows() async throws {
        let stub = GetRestaurantsUseCaseStub(restaurants: [try Self.restaurant(name: "Ясна")])
        let viewModel = Self.makeViewModel(stub)

        await viewModel.onAppear()

        guard case .loaded(let rows) = viewModel.state else {
            Issue.record("очікувався .loaded, отримано \(viewModel.state)")
            return
        }
        #expect(rows.map(\.name) == ["Ясна"])
        #expect(stub.callCount == 1)
    }

    /// Порожній результат — `.empty`, а не `.loaded([])`: різницю видно лише тут,
    /// бо обидва варіанти малюють список без жодного рядка.
    @Test("порожній каталог дає порожній стан")
    func emptyCatalogGivesEmptyState() async {
        let viewModel = Self.makeViewModel(GetRestaurantsUseCaseStub(restaurants: []))

        await viewModel.onAppear()

        guard case .empty = viewModel.state else {
            Issue.record("очікувався .empty, отримано \(viewModel.state)")
            return
        }
    }

    @Test("помилка сховища дає стан із дією повтору")
    func failureShowsRetry() async {
        let viewModel = Self.makeViewModel(GetRestaurantsUseCaseStub(failingWith: .unavailable))

        await viewModel.onAppear()

        #expect(viewModel.state == Self.factory.makeFailure())
    }

    // MARK: - Повтор і оновлення

    /// Повтор проходить через `.loading` **синхронно**, у тому ж кадрі, у якому натиснуто
    /// кнопку: інакше екран лишався б з текстом помилки, доки не прийде відповідь,
    /// і другий тап виглядав би для користувача як відсутність реакції на перший.
    @Test("повтор повертає стан у завантаження й перезапитує каталог")
    func retryReturnsToLoadingAndReloads() async throws {
        let stub = GetRestaurantsUseCaseStub(restaurants: [try Self.restaurant()], failingWith: .unavailable)
        let viewModel = Self.makeViewModel(stub)
        await viewModel.onAppear()
        let tokenBeforeRetry = viewModel.reloadToken

        viewModel.didTapRetry()

        #expect(viewModel.state == Self.factory.makeLoading())
        // Токен — це і є запит на перезапуск: `.task(id:)` у View підхопить його зміну.
        #expect(viewModel.reloadToken != tokenBeforeRetry)

        await viewModel.onAppear()
        #expect(stub.callCount == 2)
    }

    /// Оновлення жестом не прибирає список з-під пальця.
    ///
    /// Спостерігач заглядає в стан у мить, коли запит ще триває, — без нього обидві
    /// реалізації (та, що ставить `.loading`, і та, що не ставить) лишають після себе
    /// однаковий кінцевий стан, і правило було б неперевірним.
    @Test("оновлення жестом лишає поточний список на екрані")
    func refreshKeepsContentOnScreen() async throws {
        let box = ViewModelBox()
        let observed = Mutex<[RestaurantListViewState]>([])
        let stub = GetRestaurantsUseCaseStub(restaurants: [try Self.restaurant(name: "Ясна")]) {
            guard let state = box.viewModel?.state else { return }
            observed.withLock { $0.append(state) }
        }
        let viewModel = Self.makeViewModel(stub)
        box.viewModel = viewModel

        await viewModel.onAppear()
        let loadedState = viewModel.state
        await viewModel.refresh()

        // Перше завантаження застає екран у `.loading` — показувати ще нічого;
        // оновлення жестом застає його з готовим списком, і список лишається на місці.
        #expect(observed.withLock { $0 } == [Self.factory.makeLoading(), loadedState])
        #expect(loadedState != Self.factory.makeLoading())
    }

    // MARK: - Навігація

    @Test("тап по рядку кладе в стек деталі саме цього закладу")
    func selectingRowPushesDetails() throws {
        let router = CatalogRouter()
        let viewModel = Self.makeViewModel(GetRestaurantsUseCaseStub(), router: router)
        let id = Fixtures.restaurantID(7)

        viewModel.didSelectRestaurant(id)

        #expect(router.path == [.restaurantDetails(id)])
    }

    // MARK: - Скасування

    /// Відповідь, що прийшла після зникнення екрана, нікуди не записується.
    ///
    /// Задача створюється й скасовується без жодного `await` між цими рядками, тому її тіло
    /// гарантовано ще не починалось: воно потребує головного актора, який тест не відпускав.
    /// Через це тест детермінований, а не «майже завжди зелений».
    @Test("скасована задача стан не змінює")
    func cancelledTaskDoesNotWriteState() async throws {
        let viewModel = Self.makeViewModel(GetRestaurantsUseCaseStub(restaurants: [try Self.restaurant()]))

        let task = Task { await viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(viewModel.state == Self.factory.makeLoading())
    }

    /// Друга перевірка скасування — у гілці `catch` — має власний тест, бо це окреме
    /// правило з окремим наслідком: скасування під час запиту приходить або значенням,
    /// або помилкою, і без цієї гілки зниклий екран показав би стан помилки, якої
    /// користувач уже не просив.
    @Test("скасована задача не пише навіть помилку")
    func cancelledTaskDoesNotWriteFailure() async {
        let viewModel = Self.makeViewModel(GetRestaurantsUseCaseStub(failingWith: .unavailable))

        let task = Task { await viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(viewModel.state == Self.factory.makeLoading())
    }

    // MARK: - Джерело часу

    /// «Відчинено зараз» рахується від `dateProvider.now`, а не від системного годинника.
    /// Два однакові екрани, що відрізняються лише зупиненою миттю, мусять дати різні бейджі.
    @Test("мить для бейджа береться з провайдера часу")
    func nowComesFromDateProvider() async throws {
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let restaurant = try Self.restaurant(timeZone: kyiv)

        let duringWork = Self.makeViewModel(
            GetRestaurantsUseCaseStub(restaurants: [restaurant]),
            now: try Self.instant(utcHour: 12)
        )
        let afterClosing = Self.makeViewModel(
            GetRestaurantsUseCaseStub(restaurants: [restaurant]),
            now: try Self.instant(utcHour: 20)
        )

        await duringWork.onAppear()
        await afterClosing.onAppear()

        #expect(try Self.firstRow(duringWork.state).openTone == .positive)
        #expect(try Self.firstRow(afterClosing.state).openTone == .neutral)
    }

    // MARK: - Побудова

    /// Спостерігач стаба не може отримати ViewModel параметром: стаб створюється раніше
    /// за неї. Бокс замикає коло, лишаючись локальним для одного тесту — статична
    /// властивість зробила б це спільним станом між тестами, які Swift Testing
    /// виконує паралельно.
    ///
    /// `@MainActor` робить тип `Sendable` неявно, тому замикання стаба має право його
    /// захопити, а доступ лишається серіалізованим головним актором.
    @MainActor
    private final class ViewModelBox {
        var viewModel: RestaurantListViewModel?
    }

    private static func makeViewModel(
        _ getRestaurants: GetRestaurantsUseCaseStub,
        router: CatalogRouter = CatalogRouter(),
        now: Date = Date(timeIntervalSince1970: 0)
    ) -> RestaurantListViewModel {
        RestaurantListViewModel(
            getRestaurants: getRestaurants,
            stateFactory: factory,
            dateProvider: FixedDateProvider(now),
            router: router
        )
    }

    private static func restaurant(
        name: String = "Тест",
        timeZone: TimeZone = .gmt
    ) throws -> Restaurant {
        try Fixtures.restaurant(
            name: name,
            timeZone: timeZone,
            hours: try Fixtures.operatingHours(open: 10, close: 22),
            tables: [try Fixtures.table("T1", seats: 4)]
        )
    }

    private static func firstRow(_ state: RestaurantListViewState) throws -> RestaurantListViewState.Row {
        guard case .loaded(let rows) = state else {
            Issue.record("очікувався .loaded, отримано \(state)")
            throw FixtureError.notFound
        }
        return try #require(rows.first)
    }

    private static func instant(utcHour: Int) throws -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 15
        components.hour = utcHour
        components.timeZone = .gmt
        return try #require(Fixtures.calendar(in: .gmt).date(from: components))
    }
}
