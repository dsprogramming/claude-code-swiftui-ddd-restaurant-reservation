import Foundation

/// Повна інформація про одне бронювання.
protocol GetReservationDetailsUseCase: Sendable {
    /// Аргумент передається напряму, без типу-обгортки — [ADR-21](../../../docs/03-Architecture.md).
    ///
    /// - Throws: `ReservationRepositoryError.notFound`, якщо бронювання немає;
    ///   `RestaurantRepositoryError.notFound`, якщо каталог не містить його закладу;
    ///   `ReadModelError`, якщо заклад є, але не містить потрібного столика.
    func execute(reservationID: ReservationID) async throws -> ReservationDetails
}

/// Два читання й побудова моделі — жодного рішення.
///
/// Заклад запитується за ідентифікатором **із бронювання**, а не отримується ззовні:
/// екран деталей відкривається за ідентифікатором бронювання й не зобов'язаний знати,
/// до якого закладу воно належить, — інакше цей зв'язок довелося б протягувати
/// через маршрут навігації, де він мовчки застарів би після зміни бронювання.
struct DefaultGetReservationDetailsUseCase: GetReservationDetailsUseCase {
    private let reservations: any ReservationRepository
    private let restaurants: any RestaurantRepository

    init(reservations: any ReservationRepository, restaurants: any RestaurantRepository) {
        self.reservations = reservations
        self.restaurants = restaurants
    }

    func execute(reservationID: ReservationID) async throws -> ReservationDetails {
        let reservation = try await reservations.reservation(with: reservationID)
        let restaurant = try await restaurants.restaurant(with: reservation.restaurantID)
        return try ReservationDetails(reservation: reservation, restaurant: restaurant)
    }
}
