import Foundation
import Testing
@testable import RestaurantReservation

/// Деталі — це зведення плюс адреса ([ADR-22]), тому перевіряється рівно те, що додано,
/// і те, що перевірки зведення не загубились дорогою.
@Suite("ReservationDetails")
struct ReservationDetailsTests {
    @Test("деталі додають до зведення адресу закладу")
    func addsRestaurantAddress() throws {
        let restaurant = try ReservationSummaryTests.restaurant()
        let reservation = try ReservationSummaryTests.reservation(in: restaurant, table: restaurant.tables[1])

        let details = try ReservationDetails(reservation: reservation, restaurant: restaurant)

        #expect(details.address == restaurant.address)
        #expect(details.summary.restaurantName == "Перший")
        #expect(details.summary.tableLabel == "T2")
        #expect(details.id == reservation.id)
    }

    /// Композиція означає, що перевірка узгодженості робиться один раз і діє на обидві
    /// моделі. Реалізація, що зібрала б деталі власними полями, могла б пройти цей випадок.
    @Test("неузгоджені дані відхиляються так само, як у зведенні")
    func inconsistentDataIsRejected() throws {
        let restaurant = try ReservationSummaryTests.restaurant()
        let reservation = try ReservationSummaryTests.reservation(in: restaurant, table: restaurant.tables[1])
        let shrunk = try ReservationSummaryTests.restaurant(
            tables: [Fixtures.table("T1", seats: 4, id: 11)]
        )

        #expect(throws: ReadModelError.unknownTable(restaurant.tables[1].id)) {
            try ReservationDetails(reservation: reservation, restaurant: shrunk)
        }
    }
}
