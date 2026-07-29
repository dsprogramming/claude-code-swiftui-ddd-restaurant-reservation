import Foundation

/// Ідентифікатор бронювання.
///
/// Значення передається ззовні: генерацію інкапсулює `ReservationIDGenerator`
/// із шару Application (крок 11), тому домен залишається детермінованим.
struct ReservationID: Hashable, Sendable {
    let value: UUID

    init(_ value: UUID) {
        self.value = value
    }
}
