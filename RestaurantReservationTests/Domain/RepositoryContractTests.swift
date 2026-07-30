import Foundation
import Testing
@testable import RestaurantReservation

/// Крок 8 не додає поведінки — лише контракти. Перевіряти тут можна єдине,
/// але саме те, заради чого протоколи існують: що вони **реалізовні актором**
/// і що доменні значення проходять через межу ізоляції без обгорток.
///
/// Це компіляційна перевірка більшою мірою, ніж поведінкова: якби `Restaurant`
/// чи `Reservation` перестали бути `Sendable` — наприклад, хтось додав би посилальний тип
/// у поле, — цей файл не зібрався б. Помилку видно на кроці 8, а не на кроці 10,
/// коли з'явиться справжній актор і причину доведеться шукати серед сотні рядків.
@Suite("Контракт репозиторіїв")
struct RepositoryContractTests {
    @Test("каталог закладів доступний через протокол з іншої ізоляції")
    func restaurantRepositoryCrossesIsolation() async throws {
        let restaurant = try Self.restaurant()
        let repository = StubRestaurantRepository(restaurants: [restaurant])

        let loaded = try await Self.loadFirst(from: repository)

        #expect(loaded.id == restaurant.id)
        #expect(loaded.tables.count == 1)
    }

    @Test("бронювання проходять через межу ізоляції в обидва боки")
    func reservationRepositoryCrossesIsolation() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot)
        let repository = StubReservationRepository()

        try await repository.add(reservation)
        let blocking = try await Self.loadBlocking(from: repository, for: restaurant.id, overlapping: slot)

        #expect(blocking == [reservation])
    }

    /// BR-8 у контракті `blockingReservations`: скасовані не повертаються.
    /// Правило перевіряється тут на стабі, а на кроці 10 — на справжній реалізації
    /// тим самим контрактним набором.
    @Test("скасовані бронювання не потрапляють у блокувальні")
    func cancelledAreNotBlocking() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let cancelled = try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot)
            .cancel(at: slot.start.addingTimeInterval(-60))
        let repository = StubReservationRepository(reservations: [cancelled])

        let blocking = try await Self.loadBlocking(from: repository, for: restaurant.id, overlapping: slot)

        #expect(blocking.isEmpty)
    }

    // MARK: - Виклики з іншої ізоляції
    //
    // `@MainActor` тут не декоративний: він змушує значення справді перетнути межу.
    // Виклик актора з тієї самої ізоляції нічого не довів би.

    @MainActor
    private static func loadFirst(from repository: some RestaurantRepository) async throws -> Restaurant {
        let all = try await repository.allRestaurants()
        guard let first = all.first else { throw FixtureError.notFound }
        return first
    }

    @MainActor
    private static func loadBlocking(
        from repository: some ReservationRepository,
        for restaurantID: RestaurantID,
        overlapping slot: TimeSlot
    ) async throws -> [Reservation] {
        try await repository.blockingReservations(for: restaurantID, overlapping: slot)
    }

    private static func restaurant() throws -> Restaurant {
        try Fixtures.restaurant(tables: [try Fixtures.table("T1", seats: 4, id: 1)])
    }
}
