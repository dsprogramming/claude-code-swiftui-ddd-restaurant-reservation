import Foundation

/// Місткість столика.
///
/// Інваріант: `value >= 1`.
///
/// Окремий тип від `PartySize`, попри однакове представлення: це різні поняття,
/// і компілятор має ловити їх плутанину. Порівнюються вони доменним методом
/// `DiningTable.canSeat(_:)`, а не голим `>=` у випадковому місці коду.
struct Seats: Hashable, Sendable {
    let value: Int

    init(_ value: Int) throws(SeatsError) {
        guard value >= 1 else { throw .notPositive }
        self.value = value
    }
}
