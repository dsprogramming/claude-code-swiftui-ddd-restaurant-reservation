import Foundation
import Synchronization
@testable import RestaurantReservation

/// Генератор ідентифікаторів із передбачуваною послідовністю: `n`-й виклик повертає
/// `Fixtures.reservationID(n)`, нумерація починається з одиниці.
///
/// Збіг із `Fixtures` навмисний: тест може порівняти результат use case-а з очікуваним
/// ідентифікатором, не заглядаючи всередину генератора.
///
/// Тип **посилальний**, на відміну від решти фікстур: лічильник має бути спільним,
/// інакше кожна копія починала б послідовність заново й два виклики дали б однакове
/// значення. Наслідок, про який доводиться пам'ятати: один екземпляр, переданий
/// у два use case-и, продовжує ту саму послідовність, а не починає її наново.
///
/// Мутований стан у `Sendable`-типі тримає `Mutex` — [ADR-19](../../docs/03-Architecture.md).
/// `actor` тут неможливий: `next()` синхронний за контрактом протоколу, а ізольований
/// метод актора ззовні асинхронний.
final class SequentialReservationIDGenerator: ReservationIDGenerator {
    private let issued = Mutex(0)

    func next() -> ReservationID {
        issued.withLock { count in
            count += 1
            return Fixtures.reservationID(count)
        }
    }
}
