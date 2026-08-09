/// Повний контракт фічі «Ресторани» із зовнішнім світом.
///
/// Власний контейнер фічі, а не спільний «god-контейнер» на застосунок
/// ([Архітектура, розділ 6](../../../docs/03-Architecture.md)): читаючи цей тип, видно
/// рівно те, від чого фіча залежить, і додати їй непомічену залежність неможливо —
/// поле довелося б дописати сюди, і воно з'явиться в дифі.
///
/// Тут немає ані репозиторіїв, ані `AppRouter`: фіча не інстанціює інфраструктуру
/// й не знає про існування вкладок ([ADR-34](../../../docs/03-Architecture.md)).
///
/// **Склад росте разом з екранами фічі.** Чотири поля з'явилися на
/// [кроці 17](../../../docs/05-Development-Plan.md) разом з екраном деталей і не могли
/// з'явитися раніше: поля, яких ніхто не читає, довелося б підставляти кожному тесту
/// й кожному превʼю без жодної причини.
struct RestaurantCatalogDependencies: Sendable {
    let getRestaurants: any GetRestaurantsUseCase
    let getRestaurant: any GetRestaurantUseCase
    let getAvailability: any GetRestaurantAvailabilityUseCase
    let bookTable: any BookTableUseCase
    let dateProvider: any DateProvider
    let formatting: FormattingContext

    /// Що зробити після успішного бронювання.
    ///
    /// Замикання, а не виклик роутера: каталог не знає ані про фічу бронювань, ані про
    /// існування вкладок ([ADR-34](../../../docs/03-Architecture.md)). Composition Root
    /// підставляє сюди `appRouter.showReservation`, тест — Spy, превʼю — порожню дію.
    let onReservationCreated: @MainActor @Sendable (ReservationID) -> Void
}
