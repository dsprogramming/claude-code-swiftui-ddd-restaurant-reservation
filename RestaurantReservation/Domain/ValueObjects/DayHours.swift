import Foundation

/// Інтервал роботи в межах доби.
///
/// Якщо `close <= open`, інтервал переходить через північ: «18:00–02:00» означає,
/// що заклад зачиняється о другій ночі **наступної** доби.
///
/// Рівність меж теж є переходом через північ, тобто цілодобовою роботою.
/// Трактувати «18:00–18:00» як нульовий інтервал не можна: у розкладі закладу
/// такий запис означає «працюємо цілодобово», а вихідний виражається `nil`.
struct DayHours: Hashable, Sendable {
    let open: TimeOfDay
    let close: TimeOfDay

    var isOvernight: Bool {
        close <= open
    }

    init(open: TimeOfDay, close: TimeOfDay) {
        self.open = open
        self.close = close
    }
}
