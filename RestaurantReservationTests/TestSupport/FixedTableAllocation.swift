import Foundation
@testable import RestaurantReservation

/// Політика, що завжди повертає наперед заданий столик — або нічого.
///
/// Потрібна там, де тест задає вихідні умови («хай цей столик буде зайнятий»)
/// або перевіряє поведінку `Restaurant` незалежно від того, як саме обирається столик.
/// Реальна політика вибрала б столик сама, і тест перевіряв би дві речі замість однієї.
struct FixedTableAllocation: TableAllocation {
    let tableID: DiningTableID?

    /// Запити, з якими політику викликали. Дозволяє перевірити, що `Restaurant`
    /// передав саме ті дані, які отримав, — без цього легко не помітити, що агрегат
    /// відфільтрував бронювання «для зручності» й тим змінив зміст правила.
    struct Call: Sendable {
        let party: PartySize
        let slot: TimeSlot
        let tables: [DiningTable]
        let reservations: [Reservation]
    }

    final class Recorder: @unchecked Sendable {
        private(set) var calls: [Call] = []

        func record(_ call: Call) {
            calls.append(call)
        }
    }

    let recorder: Recorder?

    init(tableID: DiningTableID?, recorder: Recorder? = nil) {
        self.tableID = tableID
        self.recorder = recorder
    }

    func allocate(
        party: PartySize,
        slot: TimeSlot,
        among tables: [DiningTable],
        blockedBy reservations: [Reservation]
    ) -> DiningTableID? {
        recorder?.record(Call(party: party, slot: slot, tables: tables, reservations: reservations))
        return tableID
    }
}
