import Testing
@testable import RestaurantReservation

@Suite("PartySize")
struct PartySizeTests {
    @Test("кількість гостей менша за одного не існує", arguments: [0, -1, Int.min])
    func rejectsNonPositive(_ value: Int) {
        #expect(throws: PartySizeError.notPositive) {
            try PartySize(value)
        }
    }

    @Test("додатна кількість гостей створюється й зберігає значення", arguments: [1, 2, 10, 50])
    func acceptsPositive(_ value: Int) throws {
        let size = try PartySize(value)

        #expect(size.value == value)
    }

    /// BR-2 («не більше `maxPartySize`») належить `Restaurant`, а не цьому типу:
    /// «не більше десяти» — політика конкретного закладу, а не властивість поняття
    /// «кількість гостей». Тест падає, щойно хтось зашиє верхню межу в інваріант VO.
    @Test("верхня межа не є інваріантом типу")
    func hasNoUpperBound() throws {
        let size = try PartySize(1_000)

        #expect(size.value == 1_000)
    }

    @Test("однакова кількість гостей — однакове значення")
    func equatableByValue() throws {
        #expect(try PartySize(4) == PartySize(4))
        #expect(try PartySize(4) != PartySize(5))
    }
}
