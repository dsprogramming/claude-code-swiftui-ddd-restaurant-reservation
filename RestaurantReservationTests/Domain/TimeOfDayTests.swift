import Testing
@testable import RestaurantReservation

@Suite("TimeOfDay")
struct TimeOfDayTests {
    @Test("година поза добою не приймається", arguments: [24, 25, -1])
    func rejectsInvalidHour(_ hour: Int) {
        #expect(throws: TimeOfDayError.invalidHour) {
            try TimeOfDay(hour: hour, minute: 0)
        }
    }

    @Test("хвилина поза годиною не приймається", arguments: [60, 61, -1])
    func rejectsInvalidMinute(_ minute: Int) {
        #expect(throws: TimeOfDayError.invalidMinute) {
            try TimeOfDay(hour: 12, minute: minute)
        }
    }

    @Test("межі доби включні")
    func boundsAreInclusive() throws {
        #expect(try TimeOfDay(hour: 0, minute: 0).hour == 0)
        #expect(try TimeOfDay(hour: 23, minute: 59).minute == 59)
    }

    /// Порівняння потрібне `DayHours` для визначення переходу через північ,
    /// тому воно є частиною контракту типу, а не зручністю.
    @Test("час дня впорядкований хронологічно")
    func comparesChronologically() throws {
        #expect(try TimeOfDay(hour: 9, minute: 30) < TimeOfDay(hour: 10, minute: 0))
        #expect(try TimeOfDay(hour: 10, minute: 0) < TimeOfDay(hour: 10, minute: 30))
        #expect(try TimeOfDay(hour: 22, minute: 0) > TimeOfDay(hour: 2, minute: 0))
        #expect(try TimeOfDay(hour: 10, minute: 0) == TimeOfDay(hour: 10, minute: 0))
    }
}
