import Foundation
import Testing
@testable import RestaurantReservation

/// Join двох агрегатів живе в ініціалізаторі, тож і перевіряється тут, а не через
/// кожен use case окремо: обидва запити бронювань складають зведення тим самим кодом.
@Suite("ReservationSummary")
struct ReservationSummaryTests {
    @Test("зведення бере назву, мітку столика й пояс із закладу")
    func takesNameLabelAndTimeZoneFromRestaurant() throws {
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation(in: restaurant, table: restaurant.tables[1])

        let summary = try ReservationSummary(reservation: reservation, restaurant: restaurant)

        #expect(summary.restaurantName == "Перший")
        #expect(summary.tableLabel == "T2")
        #expect(summary.restaurantTimeZone == restaurant.timeZone)
        #expect(summary.reservation.id == reservation.id)
    }

    /// Ідентичність зведення — ідентичність бронювання: зведення не є самостійною
    /// сутністю, і власний ідентифікатор зробив би можливими два різні зведення
    /// того самого бронювання.
    @Test("ідентичність зведення дорівнює ідентичності бронювання")
    func identityMatchesReservation() throws {
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation(in: restaurant, table: restaurant.tables[0])

        let summary = try ReservationSummary(reservation: reservation, restaurant: restaurant)

        #expect(summary.id == reservation.id)
    }

    /// Перевірка закладу закриває інший шлях, ніж пошук у каталозі: тут заклад
    /// знайдений успішно, але не той. Без неї підстановка сусіднього закладу дала б
    /// зведення з чужою назвою — і виглядало б воно бездоганно.
    @Test("чужий заклад відхиляється, а не підставляється мовчки")
    func foreignRestaurantIsRejected() throws {
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation(in: restaurant, table: restaurant.tables[0])
        let foreign = try Fixtures.restaurant(
            id: 2, name: "Другий", tables: [Fixtures.table("Ч1", seats: 4, id: 21)]
        )

        #expect(throws: ReadModelError.unknownRestaurant(restaurant.id)) {
            try ReservationSummary(reservation: reservation, restaurant: foreign)
        }
    }

    /// Заклад справний, розійшовся склад його столиків — окремий випадок помилки,
    /// бо відповідає на інше питання, ніж «закладу немає».
    @Test("зниклий столик відхиляється окремою помилкою")
    func missingTableIsRejected() throws {
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation(in: restaurant, table: restaurant.tables[1])
        let shrunk = try Self.restaurant(tables: [Fixtures.table("T1", seats: 4, id: 11)])

        #expect(throws: ReadModelError.unknownTable(restaurant.tables[1].id)) {
            try ReservationSummary(reservation: reservation, restaurant: shrunk)
        }
    }

    // MARK: - Фікстури

    /// Заклад із двома столиками: перевірка мітки має розрізняти їх, а не збігатися
    /// з єдиним можливим значенням.
    static func restaurant(tables: [DiningTable]? = nil) throws -> Restaurant {
        try Fixtures.restaurant(
            name: "Перший",
            tables: try tables ?? [
                Fixtures.table("T1", seats: 4, id: 11),
                Fixtures.table("T2", seats: 4, id: 12)
            ]
        )
    }

    static func reservation(in restaurant: Restaurant, table: DiningTable) throws -> Reservation {
        try Fixtures.reservation(
            in: restaurant,
            tableID: table.id,
            slot: try Fixtures.slot(fromHour: 18),
            id: 101
        )
    }
}
