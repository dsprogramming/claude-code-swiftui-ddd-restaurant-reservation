import Foundation
@testable import RestaurantReservation

/// Сховище бронювань, що записує звернення до себе й делегує їх далі.
///
/// **Декоратор, а не стаб.** Поведінку задає обгорнута реалізація, тому тест оркестрації
/// йде проти справжнього `InMemoryReservationRepository` — того, що пройшов контрактний
/// набір кроку 10. Стаб із власною копією фільтрації був би зелений і для use case,
/// який ігнорує конфлікт бронювань: перевірялася б копія правила, а не правило
/// (рядок 8 реєстру технічного боргу).
///
/// Записує три звернення з п'яти: `blockingReservations`, `add` і `update`.
///
/// `blockingReservations` — бо це єдиний запит, аргументи якого use case **обчислює**,
/// а не отримує ззовні готовими, тож помилитися в них він може.
///
/// `add` і `update` — бо перевірка «не викликано» через стан сховища неможлива в принципі:
/// зайвий `update` записав би те саме значення, яке там уже лежить, і сховище виглядало б
/// точно так само, як якби виклику не було. Читання ж (`allReservations`, `reservation(with:)`)
/// не записується: їхні аргументи й результат видно в тому, що use case повернув.
actor RecordingReservationRepository: ReservationRepository {
    /// Аргументи одного запиту блокувальних бронювань.
    ///
    /// `Equatable`, бо перевірка формулюється як «запитано рівно це»: порівняння
    /// цілого запиту не дає забути один із двох аргументів, на відміну від двох
    /// окремих перевірок полів.
    struct BlockingQuery: Equatable, Sendable {
        let restaurantID: RestaurantID
        let slot: TimeSlot
    }

    private let wrapped: any ReservationRepository
    private(set) var blockingQueries: [BlockingQuery] = []

    /// Бронювання, передані в `add`, у порядку викликів.
    ///
    /// Записуються **до** делегування, тому невдалий `add` теж лишає слід: тест про
    /// `.tableAlreadyBooked` перевіряє, що use case спробував записати й зупинився,
    /// а не що він мовчки нічого не робив.
    private(set) var added: [Reservation] = []

    /// Бронювання, передані в `update`, у порядку викликів. Записуються до делегування
    /// з тієї ж причини, що й `added`.
    private(set) var updated: [Reservation] = []

    init(wrapping wrapped: any ReservationRepository) {
        self.wrapped = wrapped
    }

    func allReservations() async throws -> [Reservation] {
        try await wrapped.allReservations()
    }

    func reservation(with id: ReservationID) async throws -> Reservation {
        try await wrapped.reservation(with: id)
    }

    func blockingReservations(
        for restaurantID: RestaurantID,
        overlapping slot: TimeSlot
    ) async throws -> [Reservation] {
        blockingQueries.append(BlockingQuery(restaurantID: restaurantID, slot: slot))
        return try await wrapped.blockingReservations(for: restaurantID, overlapping: slot)
    }

    func add(_ reservation: Reservation) async throws {
        added.append(reservation)
        try await wrapped.add(reservation)
    }

    func update(_ reservation: Reservation) async throws {
        updated.append(reservation)
        try await wrapped.update(reservation)
    }
}
