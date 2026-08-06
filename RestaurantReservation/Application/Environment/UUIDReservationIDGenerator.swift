import Foundation

/// Єдине місце в застосунку, де викликається `UUID()`.
///
/// Стану не має: `UUID()` уже дає унікальність, тож генератору нема чого пам'ятати
/// між викликами — звідси `struct` і відсутність будь-якої синхронізації.
/// Лічильник з'являється лише в тестовому дублі, і саме тому він, а не ця реалізація,
/// є посилальним типом — [ADR-19](../../../docs/03-Architecture.md).
struct UUIDReservationIDGenerator: ReservationIDGenerator {
    func next() -> ReservationID {
        ReservationID(UUID())
    }
}
