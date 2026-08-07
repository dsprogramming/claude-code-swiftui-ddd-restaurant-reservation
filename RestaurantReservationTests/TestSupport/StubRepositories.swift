import Foundation
@testable import RestaurantReservation

/// Мінімальні реалізації протоколів репозиторіїв: віддають те, чим їх заповнили.
///
/// Жодної логіки BR-7 тут немає й не буде — атомарна перевірка перетину є предметом
/// кроку 10 і його контрактного набору тестів. Ці стаби існують, щоб перевірити
/// сам контракт: що протоколи реалізовні актором і що доменні значення проходять
/// через межу ізоляції.
///
/// Каталог закладів лишається стабом і в тестах Application, на відміну від сховища
/// бронювань: `RestaurantRepository` не несе жодного інваріанта, який стаб міг би
/// відтворити неправильно — він або віддає збережений заклад, або кидає `.notFound`.
/// Обмеження нижче стосується саме сховища бронювань і саме тому, що там інваріант є.
actor StubRestaurantRepository: RestaurantRepository {
    private let restaurants: [Restaurant]
    private let failure: StubRepositoryFailure?

    /// - Parameter failure: якщо заданий, обидва методи кидають його замість відповіді.
    ///   Потрібно, щоб перевірити, що use case пропускає помилку сховища крізь себе,
    ///   а не перетворює її на порожній результат.
    init(restaurants: [Restaurant], failing failure: StubRepositoryFailure? = nil) {
        self.restaurants = restaurants
        self.failure = failure
    }

    func allRestaurants() async throws -> [Restaurant] {
        if let failure { throw failure }
        return restaurants
    }

    func restaurant(with id: RestaurantID) async throws -> Restaurant {
        if let failure { throw failure }
        guard let found = restaurants.first(where: { $0.id == id }) else {
            throw RestaurantRepositoryError.notFound
        }
        return found
    }
}

/// Збій сховища, заданий тестом навмисно.
///
/// Свідомо **не** доменна й не репозиторійна помилка: тест має довести, що use case
/// пропускає крізь себе будь-яку помилку сховища, а не лише ту, яку вміє розпізнати.
/// Якби тут стояв `ReservationError`, перевірка «помилка сховища не стає `.unavailable`»
/// нічого не доводила б — саме такий тип use case і перетворює на `.unavailable`.
enum StubRepositoryFailure: Error, Equatable, Sendable {
    case unavailable
}

/// Сховище бронювань без жодного інваріанта: `add` тут перезаписує що завгодно.
///
/// - Warning: контракту сховища цей тип **не проходить** — ані BR-7, ані
///   `.duplicateIdentifier` він не перевіряє. Тому тести Application ним не користуються:
///   тест оркестрації проти нього був би зелений і для use case, що ігнорує конфлікт
///   бронювань, тобто для порушення саме того правила, заради якого існує крок 10.
///   Там береться справжній `InMemoryReservationRepository`, за потреби загорнутий
///   у `RecordingReservationRepository`, а межу тримає вартовий (`Scripts/check-layers.sh`),
///   а не домовленість — рядок 8 реєстру технічного боргу.
///
///   Тут він лишається для контрактних тестів кроку 8, яким потрібна саме реалізація
///   без поведінки: вони перевіряють, що протокол реалізовний актором.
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
