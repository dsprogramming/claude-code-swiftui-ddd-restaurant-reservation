import Foundation

/// Причини, з яких бронювання неможливо скасувати.
///
/// Обидві описують перехід стану, а не помилку введення: гість зробив осмислену дію,
/// але бронювання вже не в тому стані, у якому її видно було на екрані.
enum CancellationError: Error, Sendable {
    case alreadyCancelled
    case alreadyCompleted
}
