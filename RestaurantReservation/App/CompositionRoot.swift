import Foundation
import SwiftUI

/// Єдине місце в застосунку, де відомі конкретні реалізації.
///
/// Граф збирається знизу вгору — інфраструктура, оточення, use cases — і кожен рівень
/// отримує залежності ініціалізатором, тому незібраний граф не компілюється
/// ([Архітектура, розділ 6](../../docs/03-Architecture.md)). Контейнерів, резолверів
/// і `@Environment` для бізнес-залежностей у проєкті немає свідомо: усі вони переносять
/// помилку конфігурації з часу компіляції в рантайм.
///
/// Тут же — межа, за якою застосунок не читає оточення пристрою: `Calendar` далі йде
/// параметром, а не береться з `Calendar.current` у місці вжитку
/// ([ADR-32](../../docs/03-Architecture.md)).
///
/// **Що цей тип збирає, а що ні.**
/// [Крок 15](../../docs/05-Development-Plan.md) доводить граф до use cases; залежності фіч
/// і фабрики екранів з'являються разом зі своїми фічами на кроках 16 і 18, бо їхні типи
/// оголошує фіча, а не Composition Root. До того вкладки показують тимчасовий вміст.
@MainActor
final class CompositionRoot {
    /// Навігація застосунку. Обидва дочірні роутери живуть усередині неї, тому стек
    /// кожної вкладки переживає перемикання.
    let appRouter = AppRouter()

    // MARK: - Інфраструктура

    private let restaurants: any RestaurantRepository
    private let reservations: any ReservationRepository

    // MARK: - Оточення

    private let dateProvider: any DateProvider
    private let idGenerator: any ReservationIDGenerator

    /// `autoupdatingCurrent`, а не `current`: користувач може змінити часовий пояс, не
    /// перезапускаючи застосунок, і знімок, зроблений на старті, показував би час у поясі,
    /// якого вже немає ([ADR-32](../../docs/03-Architecture.md)).
    private let calendar: Calendar

    // MARK: - Use cases
    //
    // Внутрішні, а не приватні: це і є зібраний граф, з якого кроки 16 і 18 наберуть
    // залежності своїх фіч. Тест `CompositionRootTests` бере їх звідси й проганяє каталог
    // наскрізь — інакше «ресурс поклали в бандл» перевірялося б лише запуском на симуляторі.

    let getRestaurants: any GetRestaurantsUseCase
    let getAvailability: any GetRestaurantAvailabilityUseCase
    let bookTable: any BookTableUseCase
    let getReservations: any GetReservationsUseCase
    let getReservationDetails: any GetReservationDetailsUseCase
    let cancelReservation: any CancelReservationUseCase

    init() {
        let restaurants = JSONRestaurantRepository.bundled()
        let reservations = InMemoryReservationRepository()
        let allocation = SmallestSufficientTableAllocation()
        let dateProvider = SystemDateProvider()
        let idGenerator = UUIDReservationIDGenerator()
        let calendar = Calendar.autoupdatingCurrent

        self.restaurants = restaurants
        self.reservations = reservations
        self.dateProvider = dateProvider
        self.idGenerator = idGenerator
        self.calendar = calendar

        getRestaurants = DefaultGetRestaurantsUseCase(restaurants: restaurants)
        getAvailability = DefaultGetRestaurantAvailabilityUseCase(
            restaurants: restaurants,
            reservations: reservations,
            allocation: allocation,
            dateProvider: dateProvider,
            calendar: calendar
        )
        bookTable = DefaultBookTableUseCase(
            restaurants: restaurants,
            reservations: reservations,
            allocation: allocation,
            dateProvider: dateProvider,
            idGenerator: idGenerator,
            calendar: calendar
        )
        getReservations = DefaultGetReservationsUseCase(
            reservations: reservations,
            restaurants: restaurants,
            dateProvider: dateProvider
        )
        getReservationDetails = DefaultGetReservationDetailsUseCase(
            reservations: reservations,
            restaurants: restaurants
        )
        cancelReservation = DefaultCancelReservationUseCase(
            reservations: reservations,
            dateProvider: dateProvider
        )
    }

    func makeAppView() -> some View {
        RootTabView(router: appRouter)
    }
}
