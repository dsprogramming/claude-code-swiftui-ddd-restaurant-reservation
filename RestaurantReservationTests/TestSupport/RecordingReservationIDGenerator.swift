import Foundation
import Synchronization
@testable import RestaurantReservation

/// Генератор ідентифікаторів, що записує видане й делегує саму видачу далі.
///
/// **Декоратор, а не власна послідовність.** Значення дає обгорнутий генератор, тому тест
/// може одночасно порівняти ідентифікатор бронювання з очікуваним і перевірити, що
/// `next()` викликано **рівно один раз**. Друга половина потрібна саме тут: use case,
/// який запитав би ідентифікатор двічі й використав другий, дав би той самий результат
/// у всьому, крім кількості звернень, — а на реальному генераторі це означало б
/// пропущений (і назавжди втрачений) ідентифікатор при кожному бронюванні.
///
/// Мутований стан у `Sendable`-типі тримає `Mutex` — [ADR-19](../../docs/03-Architecture.md);
/// `actor` неможливий, бо `next()` синхронний за контрактом протоколу.
final class RecordingReservationIDGenerator: ReservationIDGenerator {
    private let wrapped: any ReservationIDGenerator
    private let recorded = Mutex<[ReservationID]>([])

    /// Видані ідентифікатори в порядку викликів.
    var issued: [ReservationID] { recorded.withLock { $0 } }

    init(wrapping wrapped: any ReservationIDGenerator = SequentialReservationIDGenerator()) {
        self.wrapped = wrapped
    }

    func next() -> ReservationID {
        let id = wrapped.next()
        recorded.withLock { $0.append(id) }
        return id
    }
}
