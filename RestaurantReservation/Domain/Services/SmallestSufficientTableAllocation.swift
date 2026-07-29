import Foundation

/// Політика «найменший достатній столик».
///
/// Порядок кроків:
/// 1. відкинути столики, що не вміщують компанію — BR-6;
/// 2. відкинути зайняті бронюванням, яке перетинається зі слотом — BR-7, BR-8;
/// 3. серед решти взяти з мінімальною місткістю;
/// 4. при однаковій місткості — з лексикографічно меншою міткою — BR-9.
///
/// Сенс четвертого кроку — детермінованість. Без нього результат залежав би від порядку
/// столиків у вхідному масиві, тобто від порядку рядків у JSON: два запуски на тих самих
/// даних могли б виділити різні столики, а тест став би флакі без жодної конкурентності.
struct SmallestSufficientTableAllocation: TableAllocation {
    func allocate(
        party: PartySize,
        slot: TimeSlot,
        among tables: [DiningTable],
        blockedBy reservations: [Reservation]
    ) -> DiningTableID? {
        tables
            .filter { $0.canSeat(party) }
            .filter { isFree($0, during: slot, given: reservations) }
            .min { lhs, rhs in
                (lhs.seats.value, lhs.label) < (rhs.seats.value, rhs.label)
            }?
            .id
    }

    /// Столик вільний, якщо жодне **чинне** бронювання саме цього столика
    /// не перетинається зі слотом.
    ///
    /// Скасовані відсіюються тут, а не покладаються на репозиторій: BR-8 — правило
    /// цієї політики, і воно має триматися незалежно від того, яку вибірку їй подали.
    private func isFree(_ table: DiningTable, during slot: TimeSlot, given reservations: [Reservation]) -> Bool {
        reservations.contains { reservation in
            reservation.tableID == table.id
                && reservation.cancelledAt == nil
                && reservation.slot.overlaps(slot)
        } == false
    }
}
