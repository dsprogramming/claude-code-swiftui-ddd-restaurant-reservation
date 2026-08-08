import Foundation
import Testing
@testable import RestaurantReservation

/// Перевіряється оркестрація двох читань: бронювання за ідентифікатором, заклад —
/// за тим ідентифікатором, що лежить **усередині** бронювання.
///
/// Складання моделі перевірене окремо ([ReservationSummaryTests], [ReservationDetailsTests]);
/// тут важливо, звідки взялись дані й що сталося, коли одне з читань не вдалося.
@Suite("DefaultGetReservationDetailsUseCase")
struct GetReservationDetailsUseCaseTests {
    @Test("деталі складаються з бронювання й закладу, на який воно посилається")
    func returnsDetailsForStoredReservation() async throws {
        let context = try await Self.context()
        let useCase = Self.useCase(catalog: [context.restaurant], reservations: context.storage)

        let details = try await useCase.execute(reservationID: context.reservation.id)

        #expect(details.id == context.reservation.id)
        #expect(details.summary.restaurantName == context.restaurant.name)
        #expect(details.summary.tableLabel == "T2")
        #expect(details.summary.restaurantTimeZone == context.restaurant.timeZone)
        #expect(details.address == context.restaurant.address)
    }

    /// Заклад запитується за ідентифікатором із бронювання, а не за якимось іншим:
    /// каталог містить два заклади, і взятий має бути той, на який посилається запис.
    @Test("заклад береться за ідентифікатором із бронювання")
    func restaurantComesFromReservation() async throws {
        let context = try await Self.context()
        let foreign = try Fixtures.restaurant(
            id: 2, name: "Другий", tables: [Fixtures.table("Ч1", seats: 4, id: 21)]
        )
        let useCase = Self.useCase(
            catalog: [foreign, context.restaurant],
            reservations: context.storage
        )

        let details = try await useCase.execute(reservationID: context.reservation.id)

        #expect(details.summary.restaurantName == context.restaurant.name)
    }

    @Test("невідоме бронювання дає помилку сховища бронювань")
    func unknownReservationThrowsReservationError() async throws {
        let context = try await Self.context()
        let useCase = Self.useCase(catalog: [context.restaurant], reservations: context.storage)

        await #expect(throws: ReservationRepositoryError.notFound) {
            try await useCase.execute(reservationID: Fixtures.reservationID(999))
        }
    }

    /// Два різні `.notFound` у проєкті існують навмисно ([ADR-20]): зникле бронювання
    /// й зниклий заклад — різні збої, і тип помилки має їх розрізняти.
    @Test("зниклий заклад дає помилку каталогу, а не сховища бронювань")
    func missingRestaurantThrowsCatalogError() async throws {
        let context = try await Self.context()
        let useCase = Self.useCase(catalog: [], reservations: context.storage)

        await #expect(throws: RestaurantRepositoryError.notFound) {
            try await useCase.execute(reservationID: context.reservation.id)
        }
    }

    /// Заклад на місці, столика в ньому вже немає — не помилка сховища, а розбіжність
    /// даних, і саме так вона й називається ([ADR-23]).
    @Test("зниклий столик дає помилку моделі читання")
    func missingTableThrowsReadModelError() async throws {
        let context = try await Self.context()
        let shrunk = try Fixtures.restaurant(
            name: "Перший", tables: [Fixtures.table("T1", seats: 4, id: 11)]
        )
        let useCase = Self.useCase(catalog: [shrunk], reservations: context.storage)

        await #expect(throws: ReadModelError.unknownTable(context.reservation.tableID)) {
            try await useCase.execute(reservationID: context.reservation.id)
        }
    }

    // MARK: - Фікстури

    private struct Context {
        let restaurant: Restaurant
        let storage: InMemoryReservationRepository
        let reservation: Reservation
    }

    private static func context() async throws -> Context {
        let restaurant = try Fixtures.restaurant(
            name: "Перший",
            tables: [
                Fixtures.table("T1", seats: 4, id: 11),
                Fixtures.table("T2", seats: 4, id: 12)
            ]
        )
        let reservation = try Fixtures.reservation(
            in: restaurant,
            tableID: restaurant.tables[1].id,
            slot: try Fixtures.slot(fromHour: 18),
            id: 101
        )
        let storage = InMemoryReservationRepository()
        try await storage.add(reservation)

        return Context(restaurant: restaurant, storage: storage, reservation: reservation)
    }

    private static func useCase(
        catalog: [Restaurant],
        reservations: any ReservationRepository
    ) -> DefaultGetReservationDetailsUseCase {
        DefaultGetReservationDetailsUseCase(
            reservations: reservations,
            restaurants: StubRestaurantRepository(restaurants: catalog)
        )
    }
}
