import Foundation
import Testing
@testable import RestaurantReservation

/// Перевіряються дві речі, за які відповідає саме цей use case: join двох агрегатів
/// і порядок показу. Правила бронювання його не стосуються.
///
/// Слоти навмисно взяті в межах робочих годин фікстури (10:00–22:00 GMT), бо бронювання
/// поза розкладом неможливо створити — його відхилить домен, і тест упав би на підготовці
/// даних, а не на тому, що перевіряє.
@Suite("DefaultGetReservationsUseCase")
struct GetReservationsUseCaseTests {
    @Test("зведення містить назву закладу, мітку столика й пояс закладу")
    func joinsRestaurantAndTable() async throws {
        let restaurant = try Self.other()
        // Година взята так, щоб слот потрапив у розклад закладу **в його поясі**:
        // 10:00 UTC — це 19:00 у Токіо, тоді як 18:00 UTC вийшло б за 22:00 і бронювання
        // не створилося б узагалі. Пояс закладу впливає на дані вже на цьому кроці.
        let slot = try Fixtures.slot(fromHour: 10)
        let storage = InMemoryReservationRepository()
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101)
        )
        let useCase = Self.useCase(catalog: [restaurant], reservations: storage, now: slot.start)

        let summaries = try await useCase.execute()

        let summary = try #require(summaries.first)
        #expect(summaries.count == 1)
        #expect(summary.id == Fixtures.reservationID(101))
        #expect(summary.restaurantName == "Другий")
        #expect(summary.tableLabel == "Ч1")
        #expect(summary.restaurantTimeZone == Self.tokyo)
    }

    @Test("порожнє сховище дає порожній список, а не помилку")
    func emptyStorageReturnsEmptyList() async throws {
        let useCase = Self.useCase(
            catalog: [try Self.restaurant()],
            reservations: InMemoryReservationRepository(),
            now: Date(timeIntervalSince1970: 0)
        )

        let summaries = try await useCase.execute()

        #expect(summaries.isEmpty)
    }

    /// Порядок показу: активні за зростанням часу, історія за спаданням.
    ///
    /// Скасоване бронювання **майбутнього** тут не випадкове: воно доводить, що поділ
    /// іде за доменним статусом, а не за порівнянням часу з `now`. Реалізація, що ділила б
    /// список за часом, поставила б його між активними — і користувач побачив би скасоване
    /// бронювання у списку майбутніх.
    ///
    /// Його час обраний **між** двома активними навмисно. Спершу він стояв після обох,
    /// і тест був зелений при обох реалізаціях: останнє місце серед активних за зростанням
    /// і перше в історії за спаданням — та сама позиція в підсумковому списку.
    /// Це видно лише з мутації, тому вибір години тут — частина перевірки, а не оформлення.
    @Test("активні йдуть за зростанням часу, історія — за спаданням")
    func ordersActiveAscendingAndHistoryDescending() async throws {
        let restaurant = try Self.restaurant()
        let storage = InMemoryReservationRepository()
        for (seed, hour) in Self.orderingHours {
            try await storage.add(
                try Fixtures.reservation(
                    in: restaurant, tableID: restaurant.tables[0].id,
                    slot: try Fixtures.slot(fromHour: hour), id: seed
                )
            )
        }
        let cancelledSlot = try Fixtures.slot(fromHour: 36)
        try await storage.add(
            try Fixtures.reservation(
                in: restaurant, tableID: restaurant.tables[0].id, slot: cancelledSlot, id: 105
            ).cancel(at: cancelledSlot.start.addingTimeInterval(-3_600))
        )

        let useCase = Self.useCase(catalog: [restaurant], reservations: storage, now: Self.now)

        let summaries = try await useCase.execute()

        #expect(summaries.map(\.id) == [103, 104, 105, 102, 101].map(Fixtures.reservationID))
    }

    /// Порядок залежить від `now`, і лише від нього: те саме сховище на двох митях
    /// дає різні списки, тому реалізація з `Date()` не пройде обидві половини.
    @Test("поділ на активні й історію йде від DateProvider")
    func splitComesFromDateProvider() async throws {
        let restaurant = try Self.restaurant()
        let storage = InMemoryReservationRepository()
        let early = try Fixtures.slot(fromHour: 34)
        let late = try Fixtures.slot(fromHour: 40)
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: early, id: 101)
        )
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: late, id: 102)
        )

        let beforeBoth = try await Self.useCase(
            catalog: [restaurant], reservations: storage, now: early.start.addingTimeInterval(-3_600)
        ).execute()
        let afterFirst = try await Self.useCase(
            catalog: [restaurant], reservations: storage, now: early.end.addingTimeInterval(3_600)
        ).execute()

        #expect(beforeBoth.map(\.id) == [101, 102].map(Fixtures.reservationID))
        #expect(afterFirst.map(\.id) == [102, 101].map(Fixtures.reservationID))
    }

    /// Два бронювання можуть починатися одночасно за різними столиками, а порядок вибірки
    /// зі сховища контрактом не визначений. Без тай-брейка їхній взаємний порядок
    /// успадкував би порядок вибірки — і список перестрибував би між прогонами.
    ///
    /// Та сама перевірка, що й для політики вибору столика на кроці 6: одна перестановка
    /// може випадково збігтися з правильною відповіддю, тому подаються обидві.
    @Test("однаковий час дає той самий порядок незалежно від порядку вибірки")
    func equalStartTimesAreOrderedDeterministically() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let storage = InMemoryReservationRepository()
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101)
        )
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[1].id, slot: slot, id: 102)
        )

        let expected = [101, 102].map(Fixtures.reservationID)
        for reorder in Self.orderings {
            let useCase = Self.useCase(
                catalog: [restaurant],
                reservations: ReorderingReservationRepository(wrapping: storage, reordering: reorder),
                now: slot.start
            )

            let summaries = try await useCase.execute()

            #expect(summaries.map(\.id) == expected)
        }
    }

    /// Неузгодженість даних лишається помилкою й не ховається пропущеним рядком:
    /// зникле бронювання не має жодного видимого сліду — ані для користувача,
    /// ані для тесту ([ADR-23]).
    @Test("бронювання без свого закладу в каталозі валить запит")
    func missingRestaurantIsAnError() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let storage = InMemoryReservationRepository()
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101)
        )
        let useCase = Self.useCase(catalog: [try Self.other()], reservations: storage, now: slot.start)

        await #expect(throws: ReadModelError.unknownRestaurant(restaurant.id)) {
            try await useCase.execute()
        }
    }

    @Test("збій каталогу проходить крізь use case незміненим")
    func catalogFailurePropagates() async throws {
        let useCase = Self.useCase(
            catalog: [try Self.restaurant()],
            reservations: InMemoryReservationRepository(),
            failing: .unavailable,
            now: Date(timeIntervalSince1970: 0)
        )

        await #expect(throws: StubRepositoryFailure.unavailable) {
            try await useCase.execute()
        }
    }

    // MARK: - Фікстури

    /// Мить, на яку рахується порядок: 01:00 другої доби.
    /// Слоти першої доби до неї вже завершились, слоти другої — ще ні.
    private static let now = Date(timeIntervalSince1970: 25 * 3_600)

    /// Пара «номер бронювання — година початку слота».
    /// Години розкидані по двох добах у межах розкладу 10:00–22:00.
    private static let orderingHours = [(101, 10), (102, 18), (103, 34), (104, 40)]

    /// Дві протилежні подачі тієї самої вибірки.
    private static let orderings: [@Sendable ([Reservation]) -> [Reservation]] = [
        { $0.sorted { $0.id.value.uuidString < $1.id.value.uuidString } },
        { $0.sorted { $0.id.value.uuidString > $1.id.value.uuidString } }
    ]

    /// Пояс, свідомо відмінний і від фікстурного `.gmt`, і від пояса машини.
    ///
    /// Спершу тут стояв Київ — і тест був би зелений для реалізації, що бере
    /// `TimeZone.current`, на будь-якій машині в Києві. Рівно та сама пастка, що й у
    /// `Fixtures.calendar` на кроці 4: тест, зелений із неправильної причини, червоніє
    /// лише в колеги з іншого поясу.
    private static let tokyo = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    private static func restaurant() throws -> Restaurant {
        try Fixtures.restaurant(
            name: "Перший",
            tables: [
                Fixtures.table("T1", seats: 4, id: 11),
                Fixtures.table("T2", seats: 4, id: 12)
            ]
        )
    }

    /// Другий заклад — у власному часовому поясі: без цього тест join-у був би зелений
    /// і для реалізації, що підставляє пояс пристрою замість пояса закладу.
    private static func other() throws -> Restaurant {
        try Fixtures.restaurant(
            id: 2,
            name: "Другий",
            timeZone: tokyo,
            tables: [Fixtures.table("Ч1", seats: 4, id: 21)]
        )
    }

    private static func useCase(
        catalog: [Restaurant],
        reservations: any ReservationRepository,
        failing failure: StubRepositoryFailure? = nil,
        now: Date
    ) -> DefaultGetReservationsUseCase {
        DefaultGetReservationsUseCase(
            reservations: reservations,
            restaurants: StubRestaurantRepository(restaurants: catalog, failing: failure),
            dateProvider: FixedDateProvider(now)
        )
    }
}
