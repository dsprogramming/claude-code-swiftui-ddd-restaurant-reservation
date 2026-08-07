import Foundation

/// Чи можна забронювати столик за заданими параметрами — і який саме столик.
///
/// Аргументи передаються напряму, без типу-обгортки: тип-команду отримують команди,
/// бо намір існує окремо від виклику, а запит — це сам виклик і нічого більше
/// ([ADR-21](../../../docs/03-Architecture.md)).
protocol GetRestaurantAvailabilityUseCase: Sendable {
    /// - Returns: `.available` з виділеним столиком або `.unavailable` із причиною відмови.
    /// - Throws: помилку сховища — відсутній заклад, збій каталогу. Порушення правил
    ///   бронювання помилкою **не** є: воно повертається значенням.
    func execute(
        restaurantID: RestaurantID,
        party: PartySize,
        slot: TimeSlot
    ) async throws -> AvailabilityResult
}

/// Оркеструє, але не вирішує.
///
/// Три дії й жодного бізнес-`if`: прочитати заклад, прочитати бронювання, що блокують
/// його столики на цьому проміжку, і передати те й інше в домен. Усі правила —
/// BR-2, BR-3, BR-5, BR-6, BR-7, BR-9 — живуть в `Restaurant.checkAvailability`,
/// разом із порядком, у якому вони перевіряються.
///
/// Поява тут умови на кшталт «якщо заклад зачинений» означала б, що правило
/// продубльоване поза агрегатом, і два його екземпляри рано чи пізно розійдуться.
///
/// Час і політика вибору столика ін'єктовані, а не взяті звідкись: домен не читає
/// годинник, а `SmallestSufficientTableAllocation` — змінне бізнес-рішення,
/// яке має підмінятися без правок цього типу.
struct DefaultGetRestaurantAvailabilityUseCase: GetRestaurantAvailabilityUseCase {
    private let restaurants: any RestaurantRepository
    private let reservations: any ReservationRepository
    private let allocation: any TableAllocation
    private let dateProvider: any DateProvider
    private let calendar: Calendar

    init(
        restaurants: any RestaurantRepository,
        reservations: any ReservationRepository,
        allocation: any TableAllocation,
        dateProvider: any DateProvider,
        calendar: Calendar
    ) {
        self.restaurants = restaurants
        self.reservations = reservations
        self.allocation = allocation
        self.dateProvider = dateProvider
        self.calendar = calendar
    }

    func execute(
        restaurantID: RestaurantID,
        party: PartySize,
        slot: TimeSlot
    ) async throws -> AvailabilityResult {
        let restaurant = try await restaurants.restaurant(with: restaurantID)
        let blocking = try await reservations.blockingReservations(
            for: restaurantID,
            overlapping: slot
        )

        // `catch` тут не ковтає помилку, а переносить її в тип результату: відмова
        // в бронюванні — очікувана відповідь екрану доступності, а не виняткова ситуація.
        // Помилки сховища крізь цей `do` не проходять, бо `checkAvailability` — єдиний
        // його кидок, і його typed throws звужує зловлене до `ReservationError`.
        do {
            let table = try restaurant.checkAvailability(
                party: party,
                slot: slot,
                blockedBy: blocking,
                using: allocation,
                now: dateProvider.now,
                calendar: calendar
            )
            return .available(table)
        } catch {
            return .unavailable(error)
        }
    }
}
