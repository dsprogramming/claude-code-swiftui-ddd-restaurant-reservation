import Foundation

/// Час доби без дати: година й хвилина.
///
/// Інваріанти: `0...23` і `0...59`.
///
/// Окремий тип потрібен тому, що робочі години — не `Date`: «відчинено з 18:00»
/// не має ні дня, ні часового поясу, доки не зустрінеться з конкретною датою.
/// Перетворення на момент часу робить `OperatingHours`, отримавши календар і пояс ззовні.
struct TimeOfDay: Hashable, Sendable, Comparable {
    let hour: Int
    let minute: Int

    /// Хвилини від початку доби. Основа впорядкування й побудови інтервалів.
    var minutesSinceMidnight: Int {
        hour * 60 + minute
    }

    init(hour: Int, minute: Int) throws(TimeOfDayError) {
        guard (0...23).contains(hour) else { throw .invalidHour }
        guard (0...59).contains(minute) else { throw .invalidMinute }
        self.hour = hour
        self.minute = minute
    }

    static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }
}
