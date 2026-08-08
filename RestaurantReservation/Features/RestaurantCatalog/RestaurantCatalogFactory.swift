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

    /// Екран деталей закладу з формою бронювання з'явиться на
    /// [кроці 17](../../../docs/05-Development-Plan.md); ідентифікатор уже їде маршрутом,
    /// бо саме він, а не доменний об'єкт, робить екран здатним показати свіжі дані.
    func makeRestaurantDetailsView(restaurantID: RestaurantID) -> some View {
        let locale = dependencies.formatting.locale

        return RestaurantDetailsPlaceholderView(
            title: String(localized: "catalog.details.placeholder.title", locale: locale),
            message: String(localized: "catalog.details.placeholder.message", locale: locale),
            navigationTitle: String(localized: "catalog.details.placeholder.navigationTitle", locale: locale)
        )
    }

    /// Виклик цього методу відкладає `@autoclosure` в `RestaurantListView.init`.
    ///
    /// Сам метод повертає готовий екземпляр; лінивим його робить місце виклику, і це не
    /// дрібниця: `State(wrappedValue:)` бере значення лише при першому створенні View,
    /// а без автоклоужера ViewModel будувався б при кожній переоцінці `body` батька
    /// й одразу викидався разом з усім, що встиг завантажити.
    private func makeListViewModel() -> RestaurantListViewModel {
        RestaurantListViewModel(
            getRestaurants: dependencies.getRestaurants,
            stateFactory: RestaurantListViewStateFactory(formatting: dependencies.formatting),
            dateProvider: dependencies.dateProvider,
            router: router
        )
    }
}
