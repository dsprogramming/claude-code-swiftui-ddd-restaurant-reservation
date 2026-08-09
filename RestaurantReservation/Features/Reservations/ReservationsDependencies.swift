/// Повний контракт фічі «Бронювання» із зовнішнім світом.
///
/// Власний контейнер фічі, а не спільний «god-контейнер» на застосунок
/// ([Архітектура, розділ 6](../../../docs/03-Architecture.md)): читаючи цей тип, видно
/// рівно те, від чого фіча залежить, і додати їй непомічену залежність неможливо —
/// поле довелося б дописати сюди, і воно з'явиться в дифі.
///
/// Тут немає ані репозиторіїв, ані `AppRouter`: фіча не інстанціює інфраструктуру
/// й не знає про існування вкладок ([ADR-34](../../../docs/03-Architecture.md)).
///
/// **Склад росте разом з екранами фічі.** `getReservationDetails` з'явився тут разом
/// із екраном деталей на [кроці 19](../../../docs/05-Development-Plan.md), а не раніше:
/// поле, заведене до свого читача, довелося б підставляти в кожен тест і кожне превʼю
/// без жодної причини.
///
/// `getReservations` лишається в однині: числа для бейджа деталі не повідомляють, і другого
/// читача списку у фічі немає ([ADR-48](../../../docs/03-Architecture.md)).
struct ReservationsDependencies: Sendable {
    let getReservations: any GetReservationsUseCase
    let getReservationDetails: any GetReservationDetailsUseCase
    let cancelReservation: any CancelReservationUseCase
    let dateProvider: any DateProvider
    let formatting: FormattingContext

    /// Скільки бронювань активні — для бейджа вкладки ([ADR-44](../../../docs/03-Architecture.md)).
    ///
    /// Замикання, а не звернення до рівня застосунку: бейдж малює `RootTabView`, а фіча
    /// не знає, що вкладки взагалі існують. Composition Root підставляє сюди запис
    /// у свою модель, тест — лічильник, превʼю — порожню дію.
    ///
    /// Той самий механізм, що й `onReservationCreated` у сусідній фічі, і з тієї ж причини:
    /// це єдиний дозволений спосіб фічі щось повідомити назовні.
    let onActiveCountChanged: @MainActor @Sendable (Int) -> Void
}
