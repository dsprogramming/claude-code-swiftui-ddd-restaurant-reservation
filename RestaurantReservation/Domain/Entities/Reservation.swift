import Foundation

/// Бронювання столика — корінь власного агрегату.
///
/// Посилається на ресторан і столик **лише ідентифікаторами**, ніколи об'єктами:
/// об'єктне посилання дозволило б двом копіям того самого ресторану розійтися,
/// а завантаження бронювання тягло б за собою чужий агрегат цілком.
///
/// Незмінна структура. «Зміна стану» — це створення нового значення й запис його
/// в репозиторій, тому value semantics прибирають цілий клас багів зі спільним станом
/// і роблять тип `Sendable` безкоштовно.
///
/// Створити бронювання можна лише через `Restaurant`: ініціалізатор вимагає `TableGrant`,
/// чий власний ініціалізатор `fileprivate` для `Restaurant.swift` — [ADR-12](../../../docs/03-Architecture.md).
///
/// Сутність: порівняння за `id` — [ADR-15](../../../docs/03-Architecture.md).
struct Reservation: Identifiable, Hashable, Sendable {
    let id: ReservationID
    let restaurantID: RestaurantID
    let tableID: DiningTableID
    let partySize: PartySize
    let slot: TimeSlot

    /// Мить скасування або `nil`. Єдине поле стану, що зберігається:
    /// решта, включно зі статусом, з нього обчислюється.
    let cancelledAt: Date?

    init(id: ReservationID, grant: TableGrant, party: PartySize, slot: TimeSlot) {
        self.id = id
        self.restaurantID = grant.restaurantID
        self.tableID = grant.tableID
        self.partySize = party
        self.slot = slot
        self.cancelledAt = nil
    }

    private init(replacing other: Reservation, cancelledAt: Date) {
        self.id = other.id
        self.restaurantID = other.restaurantID
        self.tableID = other.tableID
        self.partySize = other.partySize
        self.slot = other.slot
        self.cancelledAt = cancelledAt
    }

    /// Стан бронювання на вказану мить.
    ///
    /// Порядок перевірок значущий і є частиною контракту:
    /// скасування має пріоритет над завершенням, тому скасоване бронювання,
    /// час якого минув, залишається `.cancelled`. Зворотний порядок зробив би
    /// скасування невидимим заднім числом — в історії воно виглядало б як відвідане.
    ///
    /// Межа `slot.end` виключна, як і в `TimeSlot`: у саму мить закінчення
    /// бронювання вже завершене.
    func status(at now: Date) -> ReservationStatus {
        if cancelledAt != nil { return .cancelled }
        if slot.end <= now { return .completed }
        return .active
    }

    /// Скасовує бронювання, повертаючи **нове** значення.
    ///
    /// Оригінал не змінюється: єдиний спосіб зафіксувати скасування — записати
    /// повернене значення в репозиторій.
    func cancel(at now: Date) throws(CancellationError) -> Reservation {
        switch status(at: now) {
        case .cancelled: throw .alreadyCancelled
        case .completed: throw .alreadyCompleted
        case .active: return Reservation(replacing: self, cancelledAt: now)
        }
    }

    static func == (lhs: Reservation, rhs: Reservation) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
