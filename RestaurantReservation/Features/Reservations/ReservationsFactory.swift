import SwiftUI

/// Єдина точка входу у фічу «Бронювання».
///
/// Composition Root знає лише `makeRootView()`; решта `make…` викликається всередині самої
/// фічі — з `navigationDestination`, і більше нізвідки
/// ([Архітектура, розділ 6](../../../docs/03-Architecture.md)). У межах одного таргету це
/// домовленість, але після [кроку 21](../../../docs/05-Development-Plan.md) вона стає
/// різницею між `public` і `internal` без жодної правки логіки.
///
/// `navigationDestination(for:)` прив'язується тут, у корені стека вкладки, і рівно один раз.
/// Прив'язка на кожному екрані окремо працює до першого випадку, коли той самий маршрут
/// відкривається з двох місць, — а тут таких місць уже два: тап по рядку списку й перехід
/// із сусідньої вкладки після успішного бронювання ([крок 17](../../../docs/05-Development-Plan.md)).
@MainActor
struct ReservationsFactory {
    private let dependencies: ReservationsDependencies
    private let router: ReservationsRouter

    init(dependencies: ReservationsDependencies, router: ReservationsRouter) {
        self.dependencies = dependencies
        self.router = router
    }

    func makeRootView() -> some View {
        ReservationListView(viewModel: makeListViewModel())
            .navigationDestination(for: ReservationsRoute.self) { route in
                switch route {
                case .details(let id):
                    makeReservationDetailsView(reservationID: id)
                }
            }
    }

    /// Екран деталей бронювання.
    ///
    /// Приймає ідентифікатор, а не бронювання: саме це робить екран здатним показати свіжі
    /// дані й відновитися з переходу, у якому доменного об'єкта не існує
    /// ([Архітектура, розділ 5](../../../docs/03-Architecture.md)).
    ///
    /// Виклик `makeDetailsViewModel` відкладає `@autoclosure` в `ReservationDetailsView.init` —
    /// з тієї ж причини, що й на кореневому екрані.
    func makeReservationDetailsView(reservationID: ReservationID) -> some View {
        ReservationDetailsView(viewModel: makeDetailsViewModel(reservationID: reservationID))
    }

    private func makeDetailsViewModel(reservationID: ReservationID) -> ReservationDetailsViewModel {
        ReservationDetailsViewModel(
            reservationID: reservationID,
            getReservationDetails: dependencies.getReservationDetails,
            cancelReservation: dependencies.cancelReservation,
            stateFactory: ReservationDetailsViewStateFactory(formatting: dependencies.formatting),
            dateProvider: dependencies.dateProvider,
            router: router
        )
    }

    /// Виклик цього методу відкладає `@autoclosure` в `ReservationListView.init`.
    ///
    /// Сам метод повертає готовий екземпляр; лінивим його робить місце виклику, і це не
    /// дрібниця: `State(wrappedValue:)` бере значення лише при першому створенні View,
    /// а без автоклоужера ViewModel будувався б при кожній переоцінці `body` батька
    /// й одразу викидався разом з усім, що встиг завантажити.
    private func makeListViewModel() -> ReservationListViewModel {
        ReservationListViewModel(
            getReservations: dependencies.getReservations,
            cancelReservation: dependencies.cancelReservation,
            stateFactory: ReservationListViewStateFactory(formatting: dependencies.formatting),
            dateProvider: dependencies.dateProvider,
            router: router,
            onActiveCountChanged: dependencies.onActiveCountChanged
        )
    }
}
