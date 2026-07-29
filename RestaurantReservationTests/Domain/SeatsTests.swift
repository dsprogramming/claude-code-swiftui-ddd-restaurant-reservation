import Testing
@testable import RestaurantReservation

@Suite("Seats")
struct SeatsTests {
    @Test("столик без місць не існує", arguments: [0, -1, Int.min])
    func rejectsNonPositive(_ value: Int) {
        #expect(throws: SeatsError.notPositive) {
            try Seats(value)
        }
    }

    @Test("додатна місткість створюється й зберігає значення", arguments: [1, 2, 4, 12])
    func acceptsPositive(_ value: Int) throws {
        let seats = try Seats(value)

        #expect(seats.value == value)
    }

    /// `Seats` і `PartySize` мають однакове представлення, але різний сенс, тож
    /// залишаються різними типами. Порівнюються вони не голим `>=` у випадковому
    /// місці коду, а доменним `DiningTable.canSeat(_:)` — крок 4.
    ///
    /// Те, що один не можна передати замість іншого, перевіряє компілятор, а не тест:
    /// код із такою підміною просто не збереться.
    @Test("однакова місткість — однакове значення")
    func equatableByValue() throws {
        #expect(try Seats(4) == Seats(4))
        #expect(try Seats(4) != Seats(2))
    }
}
