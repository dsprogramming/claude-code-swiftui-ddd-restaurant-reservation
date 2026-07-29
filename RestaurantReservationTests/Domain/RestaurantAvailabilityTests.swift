import Foundation
import Testing
@testable import RestaurantReservation

@Suite("Restaurant.checkAvailability і reserve")
struct RestaurantAvailabilityTests {
    private let allocation = SmallestSufficientTableAllocation()

    // MARK: - Успішні випадки

    @Test("валідний запит повертає бронювання на виділений столик")
    func validRequestReserves() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)

        let reservation = try restaurant.reserve(
            id: Fixtures.reservationID(1),
            party: try PartySize(3),
            slot: slot,
            blockedBy: [],
            using: allocation,
            now: slot.start,
            calendar: Fixtures.calendar
        )

        #expect(reservation.tableID == restaurant.tables[1].id, "очікується найменший достатній — T2 на 4 місця")
        #expect(reservation.slot == slot)
        #expect(reservation.cancelledAt == nil)
    }

    /// BR-3 забороняє минуле, а не теперішнє: рівність — допустима межа.
    /// Інакше бронювання «на зараз» відхилялося б через мілісекунди затримки мережі.
    @Test("слот, що починається рівно зараз, приймається")
    func slotStartingNowIsAccepted() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)

        let table = try restaurant.checkAvailability(
            party: try PartySize(2),
            slot: slot,
            blockedBy: [],
            using: allocation,
            now: slot.start,
            calendar: Fixtures.calendar
        )

        #expect(table.label == "T1")
    }

    @Test("компанія рівно за політикою закладу приймається")
    func partyExactlyAtLimitIsAccepted() throws {
        let restaurant = try Self.restaurant(maxPartySize: 6)
        let slot = try Fixtures.slot(fromHour: 18)

        let table = try restaurant.checkAvailability(
            party: try PartySize(6),
            slot: slot,
            blockedBy: [],
            using: allocation,
            now: slot.start,
            calendar: Fixtures.calendar
        )

        #expect(table.label == "T3")
    }

    // MARK: - Правила

    @Test("слот у минулому відхиляється")
    func rejectsPastSlot() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)

        #expect(throws: ReservationError.slotInThePast) {
            try restaurant.checkAvailability(
                party: try PartySize(2),
                slot: slot,
                blockedBy: [],
                using: allocation,
                now: slot.start.addingTimeInterval(1),
                calendar: Fixtures.calendar
            )
        }
    }

    @Test("компанія більша за політику закладу відхиляється")
    func rejectsTooLargeParty() throws {
        let restaurant = try Self.restaurant(maxPartySize: 6)
        let slot = try Fixtures.slot(fromHour: 18)

        #expect(throws: ReservationError.partyTooLarge(max: 6)) {
            try restaurant.checkAvailability(
                party: try PartySize(7),
                slot: slot,
                blockedBy: [],
                using: allocation,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    @Test("слот поза робочими годинами відхиляється")
    func rejectsClosedRestaurant() throws {
        let restaurant = try Self.restaurant()
        // Заклад працює 10:00–22:00; слот 23:00–01:00 не накривається.
        let slot = try Fixtures.slot(fromHour: 23)

        #expect(throws: ReservationError.restaurantClosed) {
            try restaurant.checkAvailability(
                party: try PartySize(2),
                slot: slot,
                blockedBy: [],
                using: allocation,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    @Test("зайнятість усіх придатних столиків відхиляється")
    func rejectsWhenAllSuitableTablesBusy() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let blocking = try restaurant.tables.enumerated().map { index, table in
            try Fixtures.reservation(in: restaurant, tableID: table.id, slot: slot, id: index + 1)
        }

        #expect(throws: ReservationError.noTableAvailable) {
            try restaurant.checkAvailability(
                party: try PartySize(2),
                slot: slot,
                blockedBy: blocking,
                using: allocation,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    // MARK: - Пріоритет помилок

    /// Запит порушує всі чотири правила одразу. Користувач побачить лише першу помилку,
    /// тому її вибір — рішення продукту, а не випадковість реалізації.
    ///
    /// Без цього тесту перестановка двох `guard` місцями лишилася б непоміченою:
    /// решта тестів порушує рівно по одному правилу кожен.
    @Test("порядок перевірок зафіксований: минуле раніше за все інше")
    func errorPriorityIsFixed() throws {
        let restaurant = try Self.restaurant(maxPartySize: 4)
        // Слот 23:00 поза робочими годинами, компанія більша за політику,
        // політика алокації нікого не знаходить, а сам слот у минулому.
        let slot = try Fixtures.slot(fromHour: 23)

        #expect(throws: ReservationError.slotInThePast) {
            try restaurant.checkAvailability(
                party: try PartySize(9),
                slot: slot,
                blockedBy: [],
                using: Self.nothingAvailable,
                now: slot.start.addingTimeInterval(1),
                calendar: Fixtures.calendar
            )
        }
    }

    @Test("розмір компанії перевіряється раніше за робочі години")
    func partySizeOutranksSchedule() throws {
        let restaurant = try Self.restaurant(maxPartySize: 4)
        let slot = try Fixtures.slot(fromHour: 23)

        #expect(throws: ReservationError.partyTooLarge(max: 4)) {
            try restaurant.checkAvailability(
                party: try PartySize(9),
                slot: slot,
                blockedBy: [],
                using: allocation,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    /// Політика, що не знаходить нікого, — надійніший спосіб задати «столиків немає»,
    /// ніж набір зайнятих бронювань: бронювання поза робочими годинами створити вже неможливо,
    /// бо `reserve` сам перевіряє розклад. Тут це працює на нас: якби порядок перевірок
    /// був зворотний, тест побачив би `.noTableAvailable` замість `.restaurantClosed`.
    @Test("робочі години перевіряються раніше за наявність столика")
    func scheduleOutranksAllocation() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 23)

        #expect(throws: ReservationError.restaurantClosed) {
            try restaurant.checkAvailability(
                party: try PartySize(2),
                slot: slot,
                blockedBy: [],
                using: Self.nothingAvailable,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    // MARK: - Узгодженість прев'ю й бронювання

    /// Екран деталей показує столик через `checkAvailability`, а кнопка бронює через `reserve`.
    /// Якби вони обирали по-різному, гість бачив би один столик, а отримував інший —
    /// помилка, яку неможливо помітити в коді, бо обидва шляхи «працюють».
    @Test("checkAvailability і reserve обирають той самий столик")
    func previewMatchesReservation() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let party = try PartySize(5)

        let previewed = try restaurant.checkAvailability(
            party: party,
            slot: slot,
            blockedBy: [],
            using: allocation,
            now: slot.start,
            calendar: Fixtures.calendar
        )
        let reserved = try restaurant.reserve(
            id: Fixtures.reservationID(1),
            party: party,
            slot: slot,
            blockedBy: [],
            using: allocation,
            now: slot.start,
            calendar: Fixtures.calendar
        )

        #expect(reserved.tableID == previewed.id)
    }

    /// Агрегат зобов'язаний передати політиці свої столики й отримані бронювання без змін.
    /// Якби він щось відфільтрував «для зручності», зміст BR-7 змінився б непомітно:
    /// політика ухвалювала б рішення на іншому наборі даних, ніж той, що описаний у правилі.
    @Test("політиці передаються всі столики закладу й усі отримані бронювання")
    func passesFullContextToAllocation() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let blocking = try Fixtures.reservation(in: restaurant, tableID: restaurant.tables[0].id, slot: slot)
        let recorder = FixedTableAllocation.Recorder()
        let spy = FixedTableAllocation(tableID: restaurant.tables[1].id, recorder: recorder)

        _ = try restaurant.checkAvailability(
            party: try PartySize(2),
            slot: slot,
            blockedBy: [blocking],
            using: spy,
            now: slot.start,
            calendar: Fixtures.calendar
        )

        let call = try #require(recorder.calls.first)
        #expect(recorder.calls.count == 1)
        #expect(call.tables == restaurant.tables)
        #expect(call.reservations == [blocking])
    }

    /// Політика не може вигадати столик, якого в закладі немає: `checkAvailability`
    /// зобов'язаний перевірити відповідь, а не довіряти їй. Інакше некоректна реалізація
    /// `TableAllocation` створила б бронювання неіснуючого столика.
    @Test("столик, якого немає в закладі, політика нав'язати не може")
    func rejectsAllocationOfUnknownTable() throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let rogue = FixedTableAllocation(tableID: Fixtures.tableID(99))

        #expect(throws: ReservationError.noTableAvailable) {
            try restaurant.checkAvailability(
                party: try PartySize(2),
                slot: slot,
                blockedBy: [],
                using: rogue,
                now: slot.start,
                calendar: Fixtures.calendar
            )
        }
    }

    // MARK: - Фікстури

    /// Політика, що ніколи нічого не знаходить.
    private static let nothingAvailable = FixedTableAllocation(tableID: nil)

    /// Столики на 2, 4 і 6 місць — той самий набір, що в таблиці тест-кейсів алокації.
    private static func restaurant(maxPartySize: Int = 10) throws -> Restaurant {
        try Fixtures.restaurant(
            tables: [
                try Fixtures.table("T1", seats: 2, id: 1),
                try Fixtures.table("T2", seats: 4, id: 2),
                try Fixtures.table("T3", seats: 6, id: 3)
            ],
            maxPartySize: maxPartySize
        )
    }
}
