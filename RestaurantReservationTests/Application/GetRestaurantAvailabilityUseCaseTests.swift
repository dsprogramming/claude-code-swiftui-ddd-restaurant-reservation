import Foundation
import Testing
@testable import RestaurantReservation

/// Перевіряється **оркестрація**: що use case дістав правильні дані, передав їх у домен
/// незміненими й переніс відповідь домену в тип результату.
///
/// Самі правила бронювання тут не перевіряються — вони покриті доменними тестами кроків
/// 6 і 7, і дублювати їх означало б подвоїти вартість будь-якої зміни правила
/// ([Стратегія тестування, розділ 4](../../docs/04-Testing.md)). Тому кожен випадок
/// `.unavailable` перевіряє не «домен вирішив правильно», а «рішення домену дійшло
/// до викликача цілим, із тією самою причиною».
///
/// Сховище бронювань — **справжнє** `InMemoryReservationRepository`, а не стаб:
/// стаб із власною копією фільтрації лишав би тести зеленими для use case, що ігнорує
/// конфлікт бронювань (рядок 8 реєстру технічного боргу).
@Suite("GetRestaurantAvailabilityUseCase")
struct GetRestaurantAvailabilityUseCaseTests {
    @Test("вільний столик повертається разом із рішенням політики")
    func returnsAllocatedTable() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [restaurant], now: slot.start)

        let result = try await useCase.execute(
            restaurantID: restaurant.id,
            party: try PartySize(3),
            slot: slot
        )

        // Поля, а не значення цілком: `DiningTable` рівний собі за `id` ([ADR-15]),
        // тож `table == expected` було б зелене й для столика з чужою місткістю.
        let table = try #require(Self.availableTable(in: result))
        #expect(table.id == restaurant.tables[1].id)
        #expect(table.seats.value == 4)
    }

    @Test("зайнятий столик робить запит нездійсненним")
    func blockedTableIsUnavailable() async throws {
        let restaurant = try Self.restaurant(tables: [try Fixtures.table("T1", seats: 4, id: 11)])
        let slot = try Fixtures.slot(fromHour: 18)
        let storage = InMemoryReservationRepository()
        try await storage.add(
            try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101)
        )
        let useCase = Self.useCase(catalog: [restaurant], reservations: storage, now: slot.start)

        let result = try await useCase.execute(
            restaurantID: restaurant.id,
            party: try PartySize(3),
            slot: slot
        )

        #expect(Self.reason(of: result) == .noTableAvailable)
    }

    @Test("завелика компанія повертає причину відмови, а не помилку")
    func partyTooLargeIsUnavailable() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [restaurant], now: slot.start)

        let result = try await useCase.execute(
            restaurantID: restaurant.id,
            party: try PartySize(11),
            slot: slot
        )

        // Значення `max` теж переноситься: екран показує «не більше 10», і втрата
        // навантаження помилки залишила б повідомлення без числа.
        #expect(Self.reason(of: result) == .partyTooLarge(max: 10))
    }

    @Test("зачинений заклад повертає причину відмови")
    func closedRestaurantIsUnavailable() async throws {
        let restaurant = try Self.restaurant(hours: try Fixtures.operatingHours(open: 10, close: 12))
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [restaurant], now: slot.start)

        let result = try await useCase.execute(
            restaurantID: restaurant.id,
            party: try PartySize(3),
            slot: slot
        )

        #expect(Self.reason(of: result) == .restaurantClosed)
    }

    /// Головний тест джерела часу.
    ///
    /// Один і той самий слот дає протилежні відповіді залежно **виключно** від провайдера,
    /// тому use case, який узяв би `Date()`, не може пройти обидві половини: реальний
    /// годинник не буває водночас раніше й пізніше фіксованої миті.
    @Test("мить береться з DateProvider, а не з системного годинника")
    func nowComesFromDateProvider() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let party = try PartySize(3)

        let beforeSlot = Self.useCase(catalog: [restaurant], now: slot.start.addingTimeInterval(-1))
        let afterSlot = Self.useCase(catalog: [restaurant], now: slot.start.addingTimeInterval(1))

        let early = try await beforeSlot.execute(restaurantID: restaurant.id, party: party, slot: slot)
        let late = try await afterSlot.execute(restaurantID: restaurant.id, party: party, slot: slot)

        #expect(Self.availableTable(in: early) != nil)
        #expect(Self.reason(of: late) == .slotInThePast)
    }

    @Test("блокувальні бронювання запитуються за закладом і слотом запиту")
    func queriesBlockingReservationsForRequestedRestaurantAndSlot() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let recording = RecordingReservationRepository(wrapping: InMemoryReservationRepository())
        let useCase = Self.useCase(catalog: [restaurant], reservations: recording, now: slot.start)

        _ = try await useCase.execute(restaurantID: restaurant.id, party: try PartySize(3), slot: slot)

        let queries = await recording.blockingQueries
        #expect(queries == [.init(restaurantID: restaurant.id, slot: slot)])
    }

    /// Доказ того, що use case запитує саме блокувальні бронювання й не фільтрує їх сам.
    ///
    /// Сховище відсіює скасоване (BR-8) і чуже (інший заклад), а політика має отримати
    /// рівно те, що воно віддало. Use case, який викликав би `allReservations`, дав би
    /// політиці всі три записи; use case, який «про всяк випадок» відфільтрував би
    /// скасовані сам, дав би той самий результат, але правило BR-8 існувало б у двох
    /// місцях і рано чи пізно розійшлося б.
    @Test("бронювання зі сховища доходять до політики без фільтрації")
    func passesRepositoryReservationsToPolicyUnfiltered() async throws {
        let restaurant = try Self.restaurant()
        let other = try Self.restaurant(id: 2, tables: [try Fixtures.table("Ч1", seats: 4, id: 21)])
        let slot = try Fixtures.slot(fromHour: 18)

        let blocking = try Fixtures.reservation(
            in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101
        )
        let cancelled = try Fixtures.reservation(
            in: restaurant, tableID: restaurant.tables[1].id, slot: slot, id: 102
        ).cancel(at: slot.start.addingTimeInterval(-60))
        let foreign = try Fixtures.reservation(
            in: other, tableID: other.tables[0].id, slot: slot, id: 103
        )

        let storage = InMemoryReservationRepository()
        for reservation in [blocking, cancelled, foreign] {
            try await storage.add(reservation)
        }

        let recorder = FixedTableAllocation.Recorder()
        let useCase = Self.useCase(
            catalog: [restaurant, other],
            reservations: storage,
            allocation: FixedTableAllocation(tableID: restaurant.tables[2].id, recorder: recorder),
            now: slot.start
        )

        _ = try await useCase.execute(restaurantID: restaurant.id, party: try PartySize(3), slot: slot)

        let call = try #require(recorder.calls.first)
        #expect(recorder.calls.count == 1)
        #expect(call.reservations.map(\.id) == [blocking.id])
    }

    /// Межа між «нездійсненно» і «зламалось».
    ///
    /// Відсутній заклад — не причина відмови в бронюванні, а порушення узгодженості даних,
    /// тому він лишається кидком і зберігає тип свого сховища ([ADR-20]).
    /// Перетворення його на `.unavailable` показало б користувачу «столиків немає»
    /// там, де насправді екран відкрито за неіснуючим ідентифікатором.
    @Test("невідомий заклад лишається помилкою каталогу, а не стає unavailable")
    func unknownRestaurantThrowsCatalogError() async throws {
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [], now: slot.start)

        await #expect(throws: RestaurantRepositoryError.notFound) {
            try await useCase.execute(
                restaurantID: Fixtures.restaurantID(99),
                party: try PartySize(3),
                slot: slot
            )
        }
    }

    @Test("збій сховища проходить крізь use case незміненим")
    func storageFailurePropagates() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [restaurant], failing: .unavailable, now: slot.start)

        await #expect(throws: StubRepositoryFailure.unavailable) {
            try await useCase.execute(
                restaurantID: restaurant.id,
                party: try PartySize(3),
                slot: slot
            )
        }
    }

    // MARK: - Фікстури

    /// Три столики різної місткості: запит на трьох має однозначну правильну відповідь,
    /// тому тест ловить і помилку в передачі списку столиків, і мовчазну підміну політики.
    private static func restaurant(
        id seed: Int = 1,
        hours: OperatingHours? = nil,
        tables: [DiningTable]? = nil
    ) throws -> Restaurant {
        try Fixtures.restaurant(
            id: seed,
            hours: hours,
            tables: try tables ?? [
                Fixtures.table("T1", seats: 2, id: 11),
                Fixtures.table("T2", seats: 4, id: 12),
                Fixtures.table("T3", seats: 6, id: 13)
            ]
        )
    }

    /// Календар навмисно в третьому поясі — ні пристрою, ні закладу: розклад рахується
    /// в поясі закладу, і календар не має на це впливати.
    private static func useCase(
        catalog: [Restaurant],
        reservations: any ReservationRepository = InMemoryReservationRepository(),
        allocation: any TableAllocation = SmallestSufficientTableAllocation(),
        failing failure: StubRepositoryFailure? = nil,
        now: Date
    ) -> DefaultGetRestaurantAvailabilityUseCase {
        DefaultGetRestaurantAvailabilityUseCase(
            restaurants: StubRestaurantRepository(restaurants: catalog, failing: failure),
            reservations: reservations,
            allocation: allocation,
            dateProvider: FixedDateProvider(now),
            calendar: Fixtures.calendar
        )
    }

    private static func availableTable(in result: AvailabilityResult) -> DiningTable? {
        guard case .available(let table) = result else { return nil }
        return table
    }

    private static func reason(of result: AvailabilityResult) -> ReservationError? {
        guard case .unavailable(let error) = result else { return nil }
        return error
    }
}
