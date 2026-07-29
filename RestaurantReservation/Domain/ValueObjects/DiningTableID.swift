import Foundation

/// Ідентифікатор столика.
///
/// Унікальний **у межах ресторану**, а не глобально: глобальне посилання на столик —
/// завжди пара `(RestaurantID, DiningTableID)`.
///
/// Значення передається ззовні — домен не генерує `UUID` сам.
struct DiningTableID: Hashable, Sendable {
    let value: UUID

    init(_ value: UUID) {
        self.value = value
    }
}
