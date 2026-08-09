import Foundation

/// Один заклад за його ідентифікатором — для екрана, відкритого з маршруту.
///
/// Аргумент передається напряму, без типу-обгортки: тип-команду отримують команди
/// ([ADR-21](../../../docs/03-Architecture.md)).
protocol GetRestaurantUseCase: Sendable {
    /// - Throws: помилку сховища — зокрема `RestaurantRepositoryError.notFound`, якщо
    ///   закладу з таким ідентифікатором у каталозі немає.
    func execute(id: RestaurantID) async throws -> Restaurant
}

/// Передає заклад далі, нічого з ним не роблячи.
///
/// Існує окремо від `GetRestaurantsUseCase` тому, що екран деталей питає інше:
/// не «покажи каталог», а «покажи цей заклад» — [ADR-40](../../../docs/03-Architecture.md).
/// Пошук у завантаженому каталозі виглядав би дешевшим, але переніс би в presentation
/// рішення про те, як шукати дані, а відповідь «такого закладу немає» перетворив би
/// на `nil` без причини.
struct DefaultGetRestaurantUseCase: GetRestaurantUseCase {
    private let restaurants: any RestaurantRepository

    init(restaurants: any RestaurantRepository) {
        self.restaurants = restaurants
    }

    func execute(id: RestaurantID) async throws -> Restaurant {
        try await restaurants.restaurant(with: id)
    }
}
