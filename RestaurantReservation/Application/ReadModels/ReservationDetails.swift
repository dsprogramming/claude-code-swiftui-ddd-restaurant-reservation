import Foundation

/// Усе, що показує екран деталей бронювання: зведення плюс адреса закладу.
///
/// Побудований композицією, а не власним набором полів — [ADR-22](../../../docs/03-Architecture.md).
/// Назва закладу, мітка столика й часовий пояс тут не перелічуються заново, хоча
/// екран деталей показує їх усі: join двох агрегатів існує рівно в одному місці,
/// тому список і деталі не можуть розійтися в тому, що саме вони показують.
///
/// Адреса — єдине, чого списку не треба, тож саме вона й додається.
struct ReservationDetails: Identifiable, Sendable {
    let summary: ReservationSummary
    let address: Address

    var id: ReservationID { summary.id }

    /// - Throws: `ReadModelError`, якщо бронювання й заклад не узгоджені — перевірку
    ///   робить `ReservationSummary`, і другого її екземпляра тут навмисно немає.
    init(reservation: Reservation, restaurant: Restaurant) throws(ReadModelError) {
        summary = try ReservationSummary(reservation: reservation, restaurant: restaurant)
        address = restaurant.address
    }
}
