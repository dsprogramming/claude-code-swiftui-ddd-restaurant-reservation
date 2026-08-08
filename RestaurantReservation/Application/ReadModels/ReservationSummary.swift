import Foundation

/// Бронювання разом із тим, що про нього треба знати екрану списку.
///
/// `Reservation` посилається на заклад і столик лише ідентифікаторами, а показати
/// треба назву закладу й мітку столика. Об'єднання даних із двох агрегатів —
/// робота Application-шару ([Архітектура, розділ 3](../../../docs/03-Architecture.md)):
/// presentation отримує готову модель і ніколи не робить join сам, інакше екран
/// умів би ходити по домену й тягнути другий агрегат заради одного рядка тексту.
///
/// Часовий пояс належить закладу, а не пристрою: бронювання на 19:00 у Львові
/// лишається бронюванням на 19:00 у Львові, з якого міста на нього не дивись.
/// Форматування тут не робиться — це справа `ViewStateFactory`, який єдиний знає `Locale`.
struct ReservationSummary: Identifiable, Sendable {
    let reservation: Reservation
    let restaurantName: String
    let tableLabel: String
    let restaurantTimeZone: TimeZone

    /// Ідентичність бере в бронювання: зведення — те саме бронювання під іншим кутом,
    /// а не самостійна сутність.
    var id: ReservationID { reservation.id }

    /// Збирає зведення, перевіряючи, що заклад справді той і столик справді його.
    ///
    /// Ініціалізатор єдиний, тому memberwise-версія недоступна, і зведення неможливо
    /// зібрати в обхід перевірок — та сама техніка, якою `Restaurant` захищає
    /// створення бронювання.
    ///
    /// Перша перевірка **не** дублює пошук у каталозі, який робить
    /// `DefaultGetReservationsUseCase`: вона закриває інший шлях — виклик із закладом,
    /// знайденим правильно, але не тим. Без неї підстановка сусіднього закладу дала б
    /// зведення з чужою назвою й правильним виглядом.
    ///
    /// - Throws: `ReadModelError` — неузгодженість даних, а не стан предметної області
    ///   ([ADR-23](../../../docs/03-Architecture.md)).
    init(reservation: Reservation, restaurant: Restaurant) throws(ReadModelError) {
        guard restaurant.id == reservation.restaurantID else {
            throw .unknownRestaurant(reservation.restaurantID)
        }
        guard let table = restaurant.table(with: reservation.tableID) else {
            throw .unknownTable(reservation.tableID)
        }

        self.reservation = reservation
        restaurantName = restaurant.name
        tableLabel = table.label
        restaurantTimeZone = restaurant.timeZone
    }
}
