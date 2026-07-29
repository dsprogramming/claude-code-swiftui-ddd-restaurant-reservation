import Foundation

/// Єдина причина, з якої `PartySize` неможливо створити.
///
/// «Забагато гостей» тут відсутнє свідомо: верхня межа — політика ресторану,
/// і вона живе в `ReservationError.partyTooLarge(max:)`.
enum PartySizeError: Error, Sendable {
    case notPositive
}
