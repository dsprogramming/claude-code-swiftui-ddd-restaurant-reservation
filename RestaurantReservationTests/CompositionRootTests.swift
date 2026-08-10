import Foundation
import Testing
@testable import RestaurantReservation

/// Зібраний граф залежностей застосунку.
///
/// Лежить у корені тестів поруч із `BuildConfigurationTests`, а не в `Presentation/`,
/// з тієї самої причини: обидва перевіряють **зібраний продукт**, а не шар.
///
/// Перевіряється саме **збірка графа**, а не поведінка складників: кожен із них уже має
/// власний набір, де залежності підставлені тестом. Тут вони не підставлені — і тому
/// видно те, чого не видно ніде більше: чи справді use case дістався тієї реалізації,
/// яку йому призначено, чи не переплутані два сховища місцями, чи не порожній граф.
/// Помилка складання не ловиться жодним із наявних наборів за побудовою: усі вони
/// починаються з того, що самі складають потрібний їм шматок графа.
///
/// Крок 20 додав сюди те, чого набір доти не доводив: що всі use cases поділяють **один**
/// екземпляр сховища бронювань. Довести це можна лише записом через `bookTable` і читанням
/// через `getReservations`, а запис вимагає слота, не минулого й у межах розкладу закладу, —
/// тобто керованого годинника, який дає launch-аргумент `-uiTesting`
/// ([ADR-49](../docs/03-Architecture.md)).
@MainActor
@Suite("CompositionRoot")
struct CompositionRootTests {
    /// Каталог із бандла доходить до use case цілим.
    ///
    /// Те, що `restaurants.json` лежить у ресурсах таргету, перевіряє й
    /// `JSONRestaurantRepositoryTests.bundledCatalogLoads`; новим тут є шлях —
    /// не репозиторій напряму, а той, який Composition Root вручив use case.
    @Test("каталог із бандла доходить до use case цілим")
    func bundledCatalogReachesUseCase() async throws {
        let root = CompositionRoot()

        let restaurants = try await root.getRestaurants.execute()

        #expect(restaurants.count == 4)
        #expect(restaurants.allSatisfy { $0.tables.isEmpty == false })
    }

    /// Сховище бронювань порожнє на старті, і запит крізь нього не падає.
    ///
    /// Перевіряється не порожність як така, а те, що join read model проходить весь шлях
    /// на справжніх реалізаціях: `GetReservationsUseCase` звіряє кожне бронювання з каталогом,
    /// і на неузгодженості кидає ([ADR-23](../docs/03-Architecture.md)).
    @Test("свіжий застосунок не має жодного бронювання")
    func startsWithoutReservations() async throws {
        let root = CompositionRoot()

        let reservations = try await root.getReservations.execute()

        #expect(reservations.isEmpty)
    }

    /// Скасування невідомого бронювання доходить до сховища **бронювань** і повертає його
    /// помилку, а не помилку каталогу закладів. Це та сама межа, яку встановив
    /// [ADR-20](../docs/03-Architecture.md), і переплутати два репозиторії місцями в графі
    /// залежностей — помилка, яку компілятор не спіймає: обидва приймаються як `any`-протокол.
    @Test("скасування невідомого бронювання повертає помилку сховища бронювань")
    func cancellingUnknownReservationFailsFromReservationStore() async throws {
        let root = CompositionRoot()

        await #expect(throws: ReservationRepositoryError.notFound) {
            try await root.cancelReservation.execute(reservationID: Fixtures.reservationID(1))
        }
    }

    /// Дзеркальна перевірка для каталогу: невідомий заклад повертає помилку **каталогу**.
    /// Разом із попереднім тестом це фіксує, що два сховища не переплутані місцями —
    /// поодинці кожен із них лишався б зеленим і при переплутаних залежностях.
    @Test("доступність у невідомому закладі повертає помилку каталогу")
    func availabilityInUnknownRestaurantFailsFromCatalog() async throws {
        let root = CompositionRoot()
        let slot = try Fixtures.slot(fromHour: 19)
        let party = try PartySize(2)

        await #expect(throws: RestaurantRepositoryError.notFound) {
            try await root.getAvailability.execute(
                restaurantID: Fixtures.restaurantID(999),
                party: party,
                slot: slot
            )
        }
    }

    /// Аргумент запуску вмикає зупинений годинник.
    ///
    /// Перевіряється не лише тип, а й **рядок**: UI-тест запускає застосунок окремим
    /// процесом і константи з ним не поділяє, тому єдине, що тримає два дублікати разом, —
    /// саме цей тест ([ADR-49](../docs/03-Architecture.md)).
    @Test("аргумент -uiTesting дає зупинений годинник")
    func uiTestingArgumentSelectsFixedClock() {
        let provider = CompositionRoot.makeDateProvider(arguments: ["-uiTesting"])

        #expect(provider.now == UITestDateProvider.moment)
    }

    /// Дзеркальна половина: без аргументу застосунок бере системний час. Без неї тест вище
    /// лишався б зеленим і для реалізації, що зупиняє годинник **завжди**, — тобто для
    /// застосунку, який показує користувачу червень 2026 року.
    @Test("без аргументу застосунок бере системний час")
    func absentArgumentKeepsSystemClock() {
        let provider = CompositionRoot.makeDateProvider(arguments: [])

        #expect(provider is SystemDateProvider)
    }

    /// Одне сховище бронювань на весь граф.
    ///
    /// Прогалина, яку [крок 15](../docs/05-Development-Plan.md) назвав прямо й лишив цьому
    /// кроку: `bookTable` і `getReservations` отримують сховище кожен своїм параметром,
    /// і граф, у якому їм дісталися **два** порожні `InMemoryReservationRepository`,
    /// компілюється, збирається й лишає всі інші тести зеленими — бронювання просто
    /// зникає після створення.
    ///
    /// Слот той самий, що бере наскрізний UI-сценарій, і з тієї ж причини: запис вимагає
    /// часу, не минулого й у межах розкладу закладу.
    @Test("бронювання, створене use case-ом, видно наскрізь через інший use case")
    func bookedReservationIsVisibleThroughAnotherUseCase() async throws {
        let root = CompositionRoot(arguments: [CompositionRoot.uiTestingArgument])
        let first = try #require(try await root.getRestaurants.execute().first)

        let created = try await root.bookTable.execute(
            BookTableCommand(
                restaurantID: first.id,
                partySize: try PartySize(2),
                slot: TimeSlot(
                    start: UITestDateProvider.moment,
                    duration: try ReservationDuration(minutes: 90)
                )
            )
        )
        let reservations = try await root.getReservations.execute()

        #expect(reservations.map(\.id) == [created.id])
    }
}
