import Testing
@testable import RestaurantReservation

@Suite("DiningTable")
struct DiningTableTests {
    @Test("столик вміщає компанію, не більшу за його місткість", arguments: [
        (party: 1, fits: true),
        (party: 3, fits: true),
        (party: 4, fits: true),
        (party: 5, fits: false),
        (party: 40, fits: false)
    ])
    func canSeat(party: Int, fits: Bool) throws {
        let table = try Fixtures.table("T1", seats: 4)

        #expect(table.canSeat(try PartySize(party)) == fits)
    }

    /// `DiningTable` — сутність, а не value object: її тотожність визначає `id`,
    /// а не вміст полів. Столик, якому змінили мітку чи місткість, залишається тим самим столиком.
    @Test("тотожність столика визначає ідентифікатор, а не поля")
    func identityIsByIdentifier() throws {
        let table = try Fixtures.table("T1", seats: 4, id: 1)
        let changed = try Fixtures.table("Тераса 3", seats: 8, id: 1)
        let other = try Fixtures.table("T1", seats: 4, id: 2)

        #expect(table == changed)
        #expect(table != other)
    }
}
