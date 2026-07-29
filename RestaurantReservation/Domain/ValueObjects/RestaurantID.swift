import Foundation

/// Ідентифікатор ресторану.
///
/// Окремий тип, а не `typealias UUID`: підміна одного ідентифікатора іншим стає
/// помилкою компіляції замість помилки під час виконання.
///
/// Значення передається ззовні — домен не генерує `UUID` сам.
struct RestaurantID: Hashable, Sendable {
    let value: UUID

    init(_ value: UUID) {
        self.value = value
    }
}
