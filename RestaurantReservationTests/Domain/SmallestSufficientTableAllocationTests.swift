import Foundation
import Testing
@testable import RestaurantReservation

@Suite("SmallestSufficientTableAllocation")
struct SmallestSufficientTableAllocationTests {
    private let allocation = SmallestSufficientTableAllocation()

    // MARK: - Місткість, BR-6

    @Test("обирається найменший достатній столик")
    func picksSmallestSufficient() throws {
        let tables = try Self.tables([("T1", 2), ("T2", 4), ("T3", 6)])

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: try Fixtures.slot(fromHour: 18),
            among: tables,
            blockedBy: []
        )

        #expect(chosen == tables[1].id)
    }

    @Test("точний збіг місткості вважається достатнім")
    func exactFitIsSufficient() throws {
        let tables = try Self.tables([("T1", 2), ("T2", 4), ("T3", 6)])

        let chosen = allocation.allocate(
            party: try PartySize(4),
            slot: try Fixtures.slot(fromHour: 18),
            among: tables,
            blockedBy: []
        )

        #expect(chosen == tables[1].id)
    }

    @Test("замалі столики не пропонуються")
    func rejectsTooSmall() throws {
        let tables = try Self.tables([("T1", 2), ("T2", 2)])

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: try Fixtures.slot(fromHour: 18),
            among: tables,
            blockedBy: []
        )

        #expect(chosen == nil)
    }

    // MARK: - Зайнятість, BR-7 і BR-8

    @Test("зайнятий столик пропускається")
    func skipsBookedTable() throws {
        let tables = try Self.tables([("T1", 4), ("T2", 6)])
        let restaurant = try Fixtures.restaurant(tables: tables)
        let slot = try Fixtures.slot(fromHour: 18)
        let blocking = try Fixtures.reservation(in: restaurant, tableID: tables[0].id, slot: slot)

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: slot,
            among: tables,
            blockedBy: [blocking]
        )

        #expect(chosen == tables[1].id)
    }

    /// BR-8: скасоване бронювання звільняє столик.
    /// Репозиторій на кроці 10 і так не поверне скасованих, але політика не має
    /// покладатися на чужу обіцянку: правило «скасоване не блокує» належить їй самій.
    @Test("скасоване бронювання не блокує столик")
    func cancelledDoesNotBlock() throws {
        let tables = try Self.tables([("T1", 4)])
        let restaurant = try Fixtures.restaurant(tables: tables)
        let slot = try Fixtures.slot(fromHour: 18)
        let cancelled = try Fixtures.reservation(in: restaurant, tableID: tables[0].id, slot: slot)
            .cancel(at: slot.start.addingTimeInterval(-60))

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: slot,
            among: tables,
            blockedBy: [cancelled]
        )

        #expect(chosen == tables[0].id)
    }

    /// Наслідок напіввідкритого інтервалу з кроку 2: бронювання 18:00–20:00
    /// не заважає бронюванню 20:00–22:00. Якби заважало, половина вечора зникла б із продажу.
    @Test("суміжне бронювання не блокує столик")
    func adjacentDoesNotBlock() throws {
        let tables = try Self.tables([("T1", 4)])
        let restaurant = try Fixtures.restaurant(tables: tables)
        let earlier = try Fixtures.slot(fromHour: 18)
        let later = try Fixtures.slot(fromHour: 20)
        let blocking = try Fixtures.reservation(in: restaurant, tableID: tables[0].id, slot: earlier)

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: later,
            among: tables,
            blockedBy: [blocking]
        )

        #expect(chosen == tables[0].id)
    }

    @Test("бронювання іншого столика не блокує")
    func reservationOfAnotherTableDoesNotBlock() throws {
        let tables = try Self.tables([("T1", 4), ("T2", 6)])
        let restaurant = try Fixtures.restaurant(tables: tables)
        let slot = try Fixtures.slot(fromHour: 18)
        let blocking = try Fixtures.reservation(in: restaurant, tableID: tables[1].id, slot: slot)

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: slot,
            among: tables,
            blockedBy: [blocking]
        )

        #expect(chosen == tables[0].id)
    }

    // MARK: - Детермінованість, BR-9

    /// Без tie-break `min(by:)` поверне той столик, що трапився першим, і результат
    /// почне залежати від порядку рядків у JSON. Тест став би флакі не від конкурентності,
    /// а від порядку даних — найгірший вид флакі, бо він виглядає як випадковість.
    @Test("при однаковій місткості обирається лексикографічно менша мітка")
    func breaksTiesByLabel() throws {
        let tables = try Self.tables([("T2", 4), ("T1", 4)])

        let chosen = allocation.allocate(
            party: try PartySize(3),
            slot: try Fixtures.slot(fromHour: 18),
            among: tables,
            blockedBy: []
        )

        #expect(chosen == tables[1].id, "очікується T1")
    }

    @Test("результат не залежить від порядку столиків у вхідних даних")
    func isIndependentOfInputOrder() throws {
        let tables = try Self.tables([("T1", 4), ("T2", 4), ("T3", 6), ("T4", 2)])
        let party = try PartySize(3)
        let slot = try Fixtures.slot(fromHour: 18)

        let straight = allocation.allocate(party: party, slot: slot, among: tables, blockedBy: [])
        let reversed = allocation.allocate(party: party, slot: slot, among: tables.reversed(), blockedBy: [])
        let rotated = allocation.allocate(
            party: party,
            slot: slot,
            among: Array(tables.dropFirst()) + tables.prefix(1),
            blockedBy: []
        )

        #expect(straight == tables[0].id)
        #expect(reversed == straight)
        #expect(rotated == straight)
    }

    // MARK: - Фікстури

    private static func tables(_ specification: [(label: String, seats: Int)]) throws -> [DiningTable] {
        try specification.enumerated().map { index, item in
            try Fixtures.table(item.label, seats: item.seats, id: index + 1)
        }
    }
}
