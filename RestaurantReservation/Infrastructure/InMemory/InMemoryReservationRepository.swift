import Foundation

/// Сховище бронювань у пам'яті — і **межа консистентності BR-7**.
///
/// `actor` тут не заради «безпечного доступу до словника», а заради єдиної речі:
/// перевірка перетину й вставка мають виконатись як одна неподільна дія.
/// Доменна перевірка в `Restaurant.checkAvailability` цього не дає — вона працює
/// на даних, прочитаних раніше, тому між рішенням і записом лишається вікно
/// check-then-act ([Доменна модель, розділ 6](../../../docs/02-Domain-Model.md)).
///
/// Дані живуть лише до перезапуску — рядок 2 реєстру технічного боргу.
/// На поведінку сховища це не впливає: контракт однаковий для будь-якої реалізації,
/// і саме тому [контрактний набір](../../../RestaurantReservationTests/Infrastructure/ReservationRepositoryContract.swift)
/// параметризований фабрикою, а не написаний під цей тип.
actor InMemoryReservationRepository: ReservationRepository {
    private var stored: [ReservationID: Reservation] = [:]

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

    /// Додає бронювання, якщо столик на цей проміжок вільний.
    ///
    /// **Критична секція — усе тіло методу, і вона синхронна.**
    /// Жодного `await` між перевірками й вставкою немає й бути не може: `await`
    /// усередині актора є точкою призупинення, на якій актор реентрантний, — інший `add`
    /// вклинився б між перевіркою і записом, обидва побачили б столик вільним,
    /// обидва зберегли б своє. Це та сама причина, з якої домен зроблено синхронним
    /// ([ADR-14](../../../docs/03-Architecture.md)), і її неможливо відновити тестом
    /// після того, як `await` тут з'явиться: тест стане флакі, а не червоним.
    ///
    /// Порядок перевірок значущий: ідентифікатор перевіряється перший, бо повторне
    /// збереження того самого значення — дефект коду, і помилка має називати саме його,
    /// а не «столик щойно зайняли» ([ADR-17](../../../docs/03-Architecture.md)).
    func add(_ reservation: Reservation) async throws {
        guard stored[reservation.id] == nil else {
            throw ReservationRepositoryError.duplicateIdentifier
        }
        guard isTableFree(for: reservation) else {
            throw ReservationRepositoryError.tableAlreadyBooked
        }
        stored[reservation.id] = reservation
    }

    func update(_ reservation: Reservation) async throws {
        guard stored[reservation.id] != nil else {
            throw ReservationRepositoryError.notFound
        }
        stored[reservation.id] = reservation
    }

    /// Чи вільний столик бронювання на його проміжку.
    ///
    /// Синхронна за побудовою — див. пояснення критичної секції в `add`.
    ///
    /// Порівняння йде за `tableID` без пари «заклад + столик»: `DiningTableID`
    /// унікальний глобально, і додаткова умова створила б враження, що столики
    /// нумеруються в межах закладу.
    ///
    /// Скасовані не рахуються — BR-8: скасування звільняє столик, інакше слот
    /// лишався б зайнятим назавжди й кнопка «Скасувати» не мала б сенсу.
    private func isTableFree(for reservation: Reservation) -> Bool {
        stored.values.contains { existing in
            existing.tableID == reservation.tableID
                && existing.cancelledAt == nil
                && existing.slot.overlaps(reservation.slot)
        } == false
    }
}
