import Foundation

/// Каталог закладів для екрана списку.
///
/// Протокол існує не «щоб мокати», а щоб фіча залежала від контракту, оголошеного
/// в Application, і компілювалася без жодної реалізації — [Архітектура, розділ 3](../../../docs/03-Architecture.md).
/// Названий `Get`, а не `Load`: `Load` описує механіку доступу до даних, а не те,
/// що потрібно тому, хто викликає.
protocol GetRestaurantsUseCase: Sendable {
    func execute() async throws -> [Restaurant]
}

/// Передає каталог далі, нічого з ним не роблячи.
///
/// Відсутність логіки тут — виконана вимога, а не незавершеність: сортування залежить
/// від того, як список показується, і тому належить presentation, а фільтрація
/// «показувати лише відчинені» була б бізнес-правилом, якого немає в [ТЗ](../../../docs/01-Specification.md).
/// Порядок навмисно лишається тим, який дало сховище: use case, що почав би його
/// змінювати, мовчки став би місцем прийняття рішення про вигляд екрана.
struct DefaultGetRestaurantsUseCase: GetRestaurantsUseCase {
    private let restaurants: any RestaurantRepository

    init(restaurants: any RestaurantRepository) {
        self.restaurants = restaurants
    }

    func execute() async throws -> [Restaurant] {
        try await restaurants.allRestaurants()
    }
}
