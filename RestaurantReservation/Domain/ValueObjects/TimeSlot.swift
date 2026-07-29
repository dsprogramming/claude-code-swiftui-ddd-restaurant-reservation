import Foundation

/// Проміжок часу, на який бронюється столик.
///
/// Семантика — **напіввідкритий інтервал** `[start, end)`: момент `start` належить слоту,
/// момент `end` — уже ні.
struct TimeSlot: Hashable, Sendable {
    let start: Date
    let duration: ReservationDuration

    /// Кінець слота слоту не належить: див. семантику інтервалу в описі типу.
    var end: Date {
        start.addingTimeInterval(TimeInterval(duration.minutes * 60))
    }

    init(start: Date, duration: ReservationDuration) {
        self.start = start
        self.duration = duration
    }

    /// Чи перетинається слот з іншим.
    ///
    /// **Дотик кінцями перетином не є.** Слоти 18:00–20:00 і 20:00–22:00 не перетинаються,
    /// бо о 20:00 перший уже закінчився, а другий щойно почався — це наслідок
    /// напіввідкритого інтервалу `[start, end)`.
    ///
    /// Саме тут живе BR-7, і саме тут найлегше зробити off-by-one: одне зайве `=`
    /// у будь-якому з порівнянь — і застосунок тихо відмовлятиме в бронюванні
    /// одразу після попереднього, не показуючи жодної помилки.
    ///
    /// Відношення симетричне: `a.overlaps(b) == b.overlaps(a)` для будь-якої пари.
    func overlaps(_ other: TimeSlot) -> Bool {
        start < other.end && other.start < end
    }
}
