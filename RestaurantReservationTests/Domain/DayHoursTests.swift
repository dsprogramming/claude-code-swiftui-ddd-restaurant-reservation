import Testing
@testable import RestaurantReservation

@Suite("DayHours")
struct DayHoursTests {
    @Test("звичайний день не переходить через північ")
    func regularDayIsNotOvernight() throws {
        let hours = DayHours(
            open: try TimeOfDay(hour: 10, minute: 0),
            close: try TimeOfDay(hour: 22, minute: 0)
        )

        #expect(hours.isOvernight == false)
    }

    @Test("закриття раніше за відкриття означає перехід через північ")
    func closingBeforeOpeningIsOvernight() throws {
        let hours = DayHours(
            open: try TimeOfDay(hour: 18, minute: 0),
            close: try TimeOfDay(hour: 2, minute: 0)
        )

        #expect(hours.isOvernight)
    }

    /// Межовий випадок із визначення `close <= open`: рівність теж означає overnight,
    /// тобто цілодобову роботу, а не нульовий інтервал. Інакше «18:00–18:00» довелося б
    /// трактувати як заклад, зачинений увесь день, що суперечить здоровому глузду розкладу.
    @Test("однаковий час відкриття й закриття означає цілодобову роботу")
    func equalBoundsAreOvernight() throws {
        let hours = DayHours(
            open: try TimeOfDay(hour: 18, minute: 0),
            close: try TimeOfDay(hour: 18, minute: 0)
        )

        #expect(hours.isOvernight)
    }
}
