import Foundation
import Testing
@testable import RestaurantReservation

@Suite("Reservation")
struct ReservationTests {
    // MARK: - Статус як похідна величина

    @Test("до кінця слота бронювання активне")
    func activeBeforeEnd() throws {
        let reservation = try Self.reservation()

        #expect(reservation.status(at: try Self.slotStart) == .active)
        #expect(reservation.status(at: try Self.slotEnd.addingTimeInterval(-1)) == .active)
    }

    /// Межа напіввідкритого інтервалу `[start, end)`: мить `end` слоту вже не належить,
    /// тому бронювання в цю саму секунду вважається завершеним, а не активним.
    /// Та сама межа, що й у `TimeSlot.overlaps` — і зламати її так само легко.
    @Test("у мить закінчення слота бронювання вже завершене")
    func completedExactlyAtEnd() throws {
        let reservation = try Self.reservation()

        #expect(reservation.status(at: try Self.slotEnd) == .completed)
    }

    /// Порядок перевірок у `status` значущий: скасоване бронювання, час якого вже минув,
    /// має залишитись скасованим. Інакше історія показувала б його як «відвідано»,
    /// хоча гість не прийшов — і зробила б скасування невидимим заднім числом.
    @Test("скасування має пріоритет над завершенням")
    func cancellationOutranksCompletion() throws {
        let cancelled = try Self.reservation().cancel(at: try Self.slotStart.addingTimeInterval(-60))

        #expect(cancelled.status(at: try Self.slotEnd.addingTimeInterval(3_600)) == .cancelled)
    }

    // MARK: - Скасування

    @Test("скасування записує мить і змінює статус")
    func cancelRecordsMoment() throws {
        let now = try Self.slotStart.addingTimeInterval(-60)

        let cancelled = try Self.reservation().cancel(at: now)

        #expect(cancelled.cancelledAt == now)
        #expect(cancelled.status(at: now) == .cancelled)
    }

    /// `Reservation` незмінна, тому «зміна стану» — це створення нового значення.
    /// Оригінал зобов'язаний лишитись недоторканим: саме на цьому тримається безпечність
    /// передачі бронювань між ізоляціями на кроці 10.
    @Test("скасування повертає нове значення, не змінюючи оригінал")
    func cancelDoesNotMutateOriginal() throws {
        let original = try Self.reservation()

        let cancelled = try original.cancel(at: try Self.slotStart.addingTimeInterval(-60))

        #expect(original.cancelledAt == nil)
        #expect(cancelled.cancelledAt != nil)
    }

    @Test("повторне скасування неможливе")
    func rejectsSecondCancellation() throws {
        let cancelled = try Self.reservation().cancel(at: try Self.slotStart.addingTimeInterval(-60))

        #expect(throws: CancellationError.alreadyCancelled) {
            try cancelled.cancel(at: try Self.slotStart)
        }
    }

    @Test("завершене бронювання скасувати неможливо")
    func rejectsCancellingCompleted() throws {
        let reservation = try Self.reservation()

        #expect(throws: CancellationError.alreadyCompleted) {
            try reservation.cancel(at: try Self.slotEnd)
        }
    }

    // MARK: - Межа агрегату

    /// Бронювання посилається на ресторан і столик лише ідентифікаторами.
    /// Об'єктне посилання дозволило б двом копіям того самого ресторану розійтися,
    /// а завантаження бронювання тягло б за собою весь чужий агрегат.
    @Test("бронювання посилається на інший агрегат лише за ідентифікатором")
    func referencesOtherAggregateByIdentifier() throws {
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation()

        #expect(reservation.restaurantID == restaurant.id)
        #expect(reservation.tableID == Fixtures.tableID(1))
    }

    // MARK: - Фікстури

    /// Слот 18:00–20:00 у робочих годинах фікстурного закладу.
    private static var slot: TimeSlot {
        get throws { try Fixtures.slot(fromHour: 18) }
    }

    private static var slotStart: Date {
        get throws { try slot.start }
    }

    private static var slotEnd: Date {
        get throws { try slot.end }
    }

    private static func restaurant() throws -> Restaurant {
        try Fixtures.restaurant(tables: [try Fixtures.table("T1", seats: 4, id: 1)])
    }

    private static func reservation() throws -> Reservation {
        try Fixtures.reservation(in: try restaurant(), tableID: Fixtures.tableID(1), slot: try slot)
    }
}
