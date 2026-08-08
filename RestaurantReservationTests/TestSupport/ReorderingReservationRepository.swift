import Foundation
@testable import RestaurantReservation

/// Сховище, що віддає `allReservations()` у заданому тестом порядку.
///
/// **Декоратор, а не стаб:** зберігає, перевіряє й фільтрує все та сама справжня
/// реалізація, змінюється лише те, що контракт прямо називає невизначеним —
/// порядок вибірки (`ReservationRepository.allReservations`).
///
/// Потрібен, бо «результат не залежить від порядку» неможливо довести на сховищі,
/// порядок якого від тесту не залежить: словник віддає значення як віддає, і тест,
/// що просто звірив результат, лишався б зеленим випадково. Тут та сама вибірка
/// подається у двох протилежних порядках, і однаковий результат є доказом,
/// а не збігом — той самий прийом, що й перестановки на кроці 6.
actor ReorderingReservationRepository: ReservationRepository {
    private let wrapped: any ReservationRepository
    private let reorder: @Sendable ([Reservation]) -> [Reservation]

    init(
        wrapping wrapped: any ReservationRepository,
        reordering reorder: @escaping @Sendable ([Reservation]) -> [Reservation]
    ) {
        self.wrapped = wrapped
        self.reorder = reorder
    }

    func allReservations() async throws -> [Reservation] {
        reorder(try await wrapped.allReservations())
    }

    func reservation(with id: ReservationID) async throws -> Reservation {
        try await wrapped.reservation(with: id)
    }

    func blockingReservations(
        for restaurantID: RestaurantID,
        overlapping slot: TimeSlot
    ) async throws -> [Reservation] {
        try await wrapped.blockingReservations(for: restaurantID, overlapping: slot)
    }

    func add(_ reservation: Reservation) async throws {
        try await wrapped.add(reservation)
    }

    func update(_ reservation: Reservation) async throws {
        try await wrapped.update(reservation)
    }
}
