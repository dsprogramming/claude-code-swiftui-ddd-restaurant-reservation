import Foundation

/// Тижневий розклад роботи закладу.
///
/// `nil` для дня означає вихідний. Відсутній ключ трактується так само:
/// неповний розклад — це не помилка, а те саме «того дня не працюємо».
///
/// Розклад заданий у стінному часі закладу, тому всі операції приймають
/// часовий пояс і календар параметрами: домен не має власного уявлення про «зараз»
/// і не звертається до налаштувань пристрою.
struct OperatingHours: Hashable, Sendable {
    private let days: [Weekday: DayHours?]

    init(days: [Weekday: DayHours?]) {
        self.days = days
    }

    /// Розклад дня або `nil`, якщо це вихідний.
    func hours(for weekday: Weekday) -> DayHours? {
        days[weekday] ?? nil
    }

    /// Чи накриває розклад слот повністю.
    ///
    /// Перевіряються **два** дні: день початку слота й попередній.
    /// Попередній обов'язковий через overnight-інтервали: слот о 00:30 накривається
    /// інтервалом «вчора 18:00 – сьогодні 02:00», і реалізація, що дивиться лише
    /// на день початку слота, відмовить у цілком робочому часі.
    ///
    /// Накриття повне: `[slot.start, slot.end)` має вміщатися в інтервал роботи цілком,
    /// частковий перетин накриттям не є.
    func covers(_ slot: TimeSlot, in timeZone: TimeZone, calendar: Calendar) -> Bool {
        workingIntervals(around: slot.start, in: timeZone, calendar: calendar).contains { interval in
            interval.lowerBound <= slot.start && slot.end <= interval.upperBound
        }
    }

    /// Чи відчинено заклад у вказану мить — для бейджа «відчинено зараз».
    ///
    /// Межі напіввідкриті, як і в `TimeSlot`: мить закриття вважається вже зачиненою.
    func isOpen(at instant: Date, in timeZone: TimeZone, calendar: Calendar) -> Bool {
        workingIntervals(around: instant, in: timeZone, calendar: calendar).contains { interval in
            interval.contains(instant)
        }
    }

    /// Конкретні інтервали роботи, що можуть накривати вказану мить:
    /// той, що починається в її добу, і той, що почався добою раніше.
    private func workingIntervals(
        around instant: Date,
        in timeZone: TimeZone,
        calendar: Calendar
    ) -> [Range<Date>] {
        var calendar = calendar
        calendar.timeZone = timeZone

        let today = calendar.startOfDay(for: instant)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return [] }

        return [yesterday, today].compactMap { day in
            interval(startingOn: day, calendar: calendar)
        }
    }

    /// Інтервал роботи, що починається у вказану добу, у вигляді `[open, close)`.
    private func interval(startingOn day: Date, calendar: Calendar) -> Range<Date>? {
        guard
            let weekday = Weekday(calendarWeekday: calendar.component(.weekday, from: day)),
            let hours = hours(for: weekday),
            let opening = date(at: hours.open, on: day, calendar: calendar),
            let sameDayClosing = date(at: hours.close, on: day, calendar: calendar)
        else {
            return nil
        }

        guard hours.isOvernight else { return opening..<sameDayClosing }

        // Закриття припадає на наступну добу; додавання доби календарем, а не 86400 секунд,
        // тримає результат правильним при переході на літній час.
        guard let closing = calendar.date(byAdding: .day, value: 1, to: sameDayClosing) else { return nil }
        return opening..<closing
    }

    private func date(at time: TimeOfDay, on day: Date, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = time.hour
        components.minute = time.minute
        return calendar.date(from: components)
    }
}
