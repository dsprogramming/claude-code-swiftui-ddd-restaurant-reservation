import Foundation

/// Створити бронювання за наміром, зібраним у формі.
protocol BookTableUseCase: Sendable {
    /// - Returns: створене бронювання — те саме значення, що записане у сховище.
    /// - Throws: `ReservationError`, якщо правило бронювання порушене;
    ///   `ReservationRepositoryError.tableAlreadyBooked`, якщо столик зайняли між
    ///   перевіркою і записом; помилку сховища — якщо читання не вдалося.
    ///
    ///   На відміну від `GetRestaurantAvailabilityUseCase`, відмова тут **кидається**,
    ///   а не повертається значенням: запит про доступність питає «чи можна», і «ні» є
    ///   повноцінною відповіддю, а команда наказує «зроби», і невиконаний наказ —
    ///   це збій, а не відповідь.
    func execute(_ command: BookTableCommand) async throws -> Reservation
}

/// Оркеструє, але не вирішує.
///
/// Порядок кроків із [Архітектури, розділ 3](../../../docs/03-Architecture.md):
/// прочитати заклад, прочитати бронювання, що блокують його столики на цьому проміжку,
/// віддати те й інше в домен, записати результат. Жодного бізнес-`if` тут немає —
/// усі правила живуть в `Restaurant.reserve`, разом із порядком, у якому вони перевіряються.
///
/// **Дві перевірки BR-7, і жодна з них не зайва.**
/// Домен перевіряє перетин на даних, прочитаних кроком раніше, тому між його рішенням
/// і записом лишається вікно (check-then-act): паралельний виклик може зайняти столик
/// саме в цей проміжок. Остаточно правило захищає `add`, атомарно всередині свого актора
/// ([Доменна модель, розділ 6](../../../docs/02-Domain-Model.md)).
/// Доменна перевірка при цьому потрібна не «про всяк випадок»: вона єдина розрізняє
/// причини відмови — зачинено, завелика компанія, немає потрібного столика, — тоді як
/// сховище знає лише «зайнято».
///
/// Час і ідентифікатор ін'єктовані, а не взяті звідкись: `Date()` чи `UUID()` тут
/// зробили б результат невідтворюваним, і найважливіший тест кроку — той, що доводить
/// протилежне, — перестав би щось доводити.
struct DefaultBookTableUseCase: BookTableUseCase {
    private let restaurants: any RestaurantRepository
    private let reservations: any ReservationRepository
    private let allocation: any TableAllocation
    private let dateProvider: any DateProvider
    private let idGenerator: any ReservationIDGenerator
    private let calendar: Calendar

    init(
        restaurants: any RestaurantRepository,
        reservations: any ReservationRepository,
        allocation: any TableAllocation,
        dateProvider: any DateProvider,
        idGenerator: any ReservationIDGenerator,
        calendar: Calendar
    ) {
        self.restaurants = restaurants
        self.reservations = reservations
        self.allocation = allocation
        self.dateProvider = dateProvider
        self.idGenerator = idGenerator
        self.calendar = calendar
    }

    func execute(_ command: BookTableCommand) async throws -> Reservation {
        let restaurant = try await restaurants.restaurant(with: command.restaurantID)
        let blocking = try await reservations.blockingReservations(
            for: command.restaurantID,
            overlapping: command.slot
        )

        let reservation = try restaurant.reserve(
            id: idGenerator.next(),
            party: command.partySize,
            slot: command.slot,
            blockedBy: blocking,
            using: allocation,
            now: dateProvider.now,
            calendar: calendar
        )

        try await reservations.add(reservation)
        return reservation
    }
}
