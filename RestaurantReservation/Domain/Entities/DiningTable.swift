import Foundation

/// Столик у залі.
///
/// Сутність, а не value object: тотожність визначає `id`, тому порівняння й хешування
/// йдуть за ним, а не за вмістом полів — [ADR-15](../../../docs/03-Architecture.md).
struct DiningTable: Identifiable, Hashable, Sendable {
    let id: DiningTableID

    /// Те, що гість чує від адміністратора: «ваш столик T3».
    /// Унікальність мітки — інваріант ресторану, а не столика: сам по собі столик
    /// не знає про інші столики.
    let label: String

    let seats: Seats

    /// Чи поміститься компанія за цим столиком.
    ///
    /// Єдине місце, де місткість порівнюється з кількістю гостей. `Seats` і `PartySize` —
    /// різні типи саме для того, щоб таке порівняння не з'явилося деінде випадково.
    func canSeat(_ party: PartySize) -> Bool {
        seats.value >= party.value
    }

    static func == (lhs: DiningTable, rhs: DiningTable) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
