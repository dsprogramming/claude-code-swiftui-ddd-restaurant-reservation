import Testing
@testable import RestaurantReservation

@Suite("ReservationDuration")
struct ReservationDurationTests {
    @Test("тривалість коротша за пів години не приймається", arguments: [15, 29, 0, -30])
    func rejectsTooShort(_ minutes: Int) {
        #expect(throws: DurationError.tooShort) {
            try ReservationDuration(minutes: minutes)
        }
    }

    @Test("тривалість довша за чотири години не приймається", arguments: [255, 300, 1_440])
    func rejectsTooLong(_ minutes: Int) {
        #expect(throws: DurationError.tooLong) {
            try ReservationDuration(minutes: minutes)
        }
    }

    @Test("тривалість поза сіткою в 15 хвилин не приймається", arguments: [40, 31, 100, 239])
    func rejectsNotAligned(_ minutes: Int) {
        #expect(throws: DurationError.notAligned) {
            try ReservationDuration(minutes: minutes)
        }
    }

    @Test("допустима тривалість створюється", arguments: [30, 45, 90, 120, 240])
    func acceptsValid(_ minutes: Int) throws {
        let duration = try ReservationDuration(minutes: minutes)

        #expect(duration.minutes == minutes)
    }

    /// Значення на кшталт 20 хвилин порушує обидва інваріанти одразу.
    /// Порядок перевірок — частина контракту: користувачу корисніше почути «занадто коротко»,
    /// ніж «не кратно 15», бо перше пояснює, що робити далі.
    @Test("межі діапазону перевіряються раніше за кратність", arguments: [
        (minutes: 20, expected: DurationError.tooShort),
        (minutes: 250, expected: DurationError.tooLong),
    ])
    func rangeIsCheckedBeforeAlignment(minutes: Int, expected: DurationError) {
        #expect(throws: expected) {
            try ReservationDuration(minutes: minutes)
        }
    }

    @Test("межі діапазону включні")
    func boundsAreInclusive() throws {
        #expect(try ReservationDuration(minutes: 30).minutes == 30)
        #expect(try ReservationDuration(minutes: 240).minutes == 240)
    }
}
