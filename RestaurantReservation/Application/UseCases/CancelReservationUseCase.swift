import Foundation

/// Скасувати бронювання.
protocol CancelReservationUseCase: Sendable {
    /// - Returns: скасоване бронювання — нове значення, а не змінене старе.
    /// - Throws: `CancellationError`, якщо бронювання вже скасоване або вже завершене;
    ///   `ReservationRepositoryError.notFound`, якщо його немає у сховищі.
    func execute(reservationID: ReservationID) async throws -> Reservation
}

/// Прочитати, дати домену вирішити, записати результат.
///
/// Правило «скасувати можна лише активне» тут не перевіряється й не повторюється:
/// його знає `Reservation.cancel`, і знає в парі з `status(at:)`, тому воно не може
/// розійтися з тим, що показує екран. Перевірка на кшталт `guard reservation.cancelledAt == nil`
/// у цьому типі була б третім екземпляром того самого правила — і саме тим, який
/// найлегше забути оновити.
///
/// Мить скасування береться з `DateProvider`: вона зберігається в бронюванні
/// (`cancelledAt`) і далі визначає його статус, тому системний годинник тут зробив би
/// невідтворюваним не лише тест, а й саме значення.
///
/// Повертається записане значення, а не прочитане: викликач отримує рівно те,
/// що лежить у сховищі, і не мусить перечитувати його заради оновлення екрана.
struct DefaultCancelReservationUseCase: CancelReservationUseCase {
    private let reservations: any ReservationRepository
    private let dateProvider: any DateProvider

    init(reservations: any ReservationRepository, dateProvider: any DateProvider) {
        self.reservations = reservations
        self.dateProvider = dateProvider
    }

    func execute(reservationID: ReservationID) async throws -> Reservation {
        let reservation = try await reservations.reservation(with: reservationID)
        let cancelled = try reservation.cancel(at: dateProvider.now)
        try await reservations.update(cancelled)
        return cancelled
    }
}
