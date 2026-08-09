import SwiftUI

/// Єдина точка входу у фічу «Ресторани».
///
/// Composition Root знає лише `makeRootView()`; решта `make…` викликається всередині самої
/// фічі — з `navigationDestination`, і більше нізвідки
/// ([Архітектура, розділ 6](../../../docs/03-Architecture.md)). У межах одного таргету це
/// домовленість, але після [кроку 21](../../../docs/05-Development-Plan.md) вона стає
/// різницею між `public` і `internal` без жодної правки логіки.
///
/// `navigationDestination(for:)` прив'язується тут, у корені стека вкладки, і рівно один раз.
/// Прив'язка на кожному екрані окремо працює до першого випадку, коли той самий маршрут
/// відкривається з двох місць, — далі SwiftUI бере перший знайдений, і поведінка починає
/// залежати від глибини стека.
@MainActor
struct RestaurantCatalogFactory {
    /// Пауза перед перерахунком доступності — [ADR-41](../../../docs/03-Architecture.md).
    ///
    /// Живе тут, а не в `init` ViewModel-а зі значенням за замовчуванням: параметр
    /// із дефолтом читається як налаштування, якого можна не помітити, а це — рішення
    /// про поведінку застосунку, і воно має бути видно в тому місці, де застосунок збирають.
    private static let availabilityDebounce = Duration.milliseconds(300)

    private let dependencies: RestaurantCatalogDependencies
    private let router: CatalogRouter

    init(dependencies: RestaurantCatalogDependencies, router: CatalogRouter) {
        self.dependencies = dependencies
        self.router = router
    }

    func makeRootView() -> some View {
        RestaurantListView(viewModel: makeListViewModel())
            .navigationDestination(for: CatalogRoute.self) { route in
                switch route {
                case .restaurantDetails(let id):
                    makeRestaurantDetailsView(restaurantID: id)
                }
            }
    }

    /// Екран деталей закладу з формою бронювання.
    ///
    /// Приймає ідентифікатор, а не заклад: саме це робить екран здатним показати свіжі дані
    /// й відновитися з deep link, де доменного об'єкта не існує
    /// ([Архітектура, розділ 5](../../../docs/03-Architecture.md)).
    func makeRestaurantDetailsView(restaurantID: RestaurantID) -> some View {
        RestaurantDetailsView(viewModel: makeDetailsViewModel(restaurantID: restaurantID))
    }

    /// Виклик цього методу відкладає `@autoclosure` в `RestaurantListView.init`.
    ///
    /// Сам метод повертає готовий екземпляр; лінивим його робить місце виклику, і це не
    /// дрібниця: `State(wrappedValue:)` бере значення лише при першому створенні View,
    /// а без автоклоужера ViewModel будувався б при кожній переоцінці `body` батька
    /// й одразу викидався разом з усім, що встиг завантажити.
    private func makeDetailsViewModel(restaurantID: RestaurantID) -> RestaurantDetailsViewModel {
        RestaurantDetailsViewModel(
            restaurantID: restaurantID,
            getRestaurant: dependencies.getRestaurant,
            getAvailability: dependencies.getAvailability,
            bookTable: dependencies.bookTable,
            stateFactory: RestaurantDetailsViewStateFactory(formatting: dependencies.formatting),
            dateProvider: dependencies.dateProvider,
            formatting: dependencies.formatting,
            debounceInterval: Self.availabilityDebounce,
            onReservationCreated: dependencies.onReservationCreated
        )
    }

    private func makeListViewModel() -> RestaurantListViewModel {
        RestaurantListViewModel(
            getRestaurants: dependencies.getRestaurants,
            stateFactory: RestaurantListViewStateFactory(formatting: dependencies.formatting),
            dateProvider: dependencies.dateProvider,
            router: router
        )
    }
}
