import Foundation
@testable import RestaurantReservation

/// Мінімальні реалізації протоколів репозиторіїв: віддають те, чим їх заповнили.
///
/// Жодної логіки BR-7 тут немає й не буде — атомарна перевірка перетину є предметом
/// кроку 10 і його контрактного набору тестів. Ці стаби існують, щоб перевірити
/// сам контракт: що протоколи реалізовні актором і що доменні значення проходять
/// через межу ізоляції.
actor StubRestaurantRepository: RestaurantRepository {
    private let restaurants: [Restaurant]

    init(restaurants: [Restaurant]) {
        self.restaurants = restaurants
    }

    func allRestaurants() async throws -> [Restaurant] {
        restaurants
    }

    func restaurant(with id: RestaurantID) async throws -> Restaurant {
        guard let found = restaurants.first(where: { $0.id == id }) else {
            throw FixtureError.notFound
        }
        return found
    }
}

actor StubReservationRepository: ReservationRepository {
    private var stored: [ReservationID: Reservation]

    init(reservations: [Reservation] = []) {
        stored = Dictionary(uniqueKeysWithValues: reservations.map { ($0.id, $0) })
    }

    func allReservations() async throws -> [Reservation] {
        Array(stored.values)
    }

    func reservation(with id: ReservationID) async throws -> Reservation {
        guard let found = stored[id] else { throw ReservationRepositoryError.notFound }
        return found
    }

    func blockingReservations(
        for restaurantID: RestaurantID,
        overlapping slot: TimeSlot
    ) async throws -> [Reservation] {
        stored.values.filter { reservation in
            reservation.restaurantID == restaurantID
                && reservation.cancelledAt == nil
                && reservation.slot.overlaps(slot)
        }
    }

    func add(_ reservation: Reservation) async throws {
        stored[reservation.id] = reservation
    }

    func update(_ reservation: Reservation) async throws {
        guard stored[reservation.id] != nil else { throw ReservationRepositoryError.notFound }
        stored[reservation.id] = reservation
    }
}
