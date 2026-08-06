import Foundation

/// Джерело ідентифікаторів нових бронювань.
///
/// Домен ідентифікатор не вигадує: `Restaurant.reserve` приймає готовий `ReservationID`
/// параметром, тому доменний тест відтворюваний, а не «щоразу інший». Генерація —
/// відповідальність Application, бо це та сама межа з оточенням, що й системний час.
///
/// Вимога синхронна з тієї ж причини, що й `DateProvider.now`:
/// [ADR-19](../../../docs/03-Architecture.md).
protocol ReservationIDGenerator: Sendable {
    func next() -> ReservationID
}
