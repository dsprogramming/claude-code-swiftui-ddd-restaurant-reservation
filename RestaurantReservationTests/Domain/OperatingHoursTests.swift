import Foundation
import Testing
@testable import RestaurantReservation

@Suite("OperatingHours")
struct OperatingHoursTests {
    /// Випадок із таблиці [04-Testing](../../docs/04-Testing.md).
    /// Розклад однаковий на всі дні тижня, тому конкретна дата не впливає на результат —
    /// це навмисно: тест перевіряє логіку інтервалів, а не арифметику календаря.
    struct CoverCase: Sendable, CustomTestStringConvertible {
        let name: String
        let openHour: Int
        let closeHour: Int
        let slotHour: Int
        let slotMinute: Int
        let slotMinutes: Int
        let expected: Bool

        var testDescription: String {
            let mark = expected ? "накривається" : "не накривається"
            return "\(name): розклад \(openHour):00–\(closeHour):00, слот \(slotHour):\(slotMinute)+\(slotMinutes)хв \(mark)"
        }
    }

    /// Таблиця з документації містить рядок «точно по межах» зі слотом 10:00–22:00.
    /// Такий слот неможливий: `ReservationDuration` обмежений чотирма годинами (крок 2),
    /// тож рядок розділено на дві межі — слот, що починається рівно на відкритті,
    /// і слот, що закінчується рівно на закритті. Обидві межі включні.
    static let coverCases: [CoverCase] = [
        .init(name: "усередині", openHour: 10, closeHour: 22,
              slotHour: 18, slotMinute: 0, slotMinutes: 120, expected: true),
        .init(name: "початок рівно на відкритті", openHour: 10, closeHour: 22,
              slotHour: 10, slotMinute: 0, slotMinutes: 120, expected: true),
        .init(name: "кінець рівно на закритті", openHour: 10, closeHour: 22,
              slotHour: 18, slotMinute: 0, slotMinutes: 240, expected: true),
        .init(name: "виходить за закриття", openHour: 10, closeHour: 22,
              slotHour: 21, slotMinute: 0, slotMinutes: 120, expected: false),
        .init(name: "раніше відкриття", openHour: 10, closeHour: 22,
              slotHour: 9, slotMinute: 0, slotMinutes: 120, expected: false),
        .init(name: "overnight, до півночі", openHour: 18, closeHour: 2,
              slotHour: 23, slotMinute: 0, slotMinutes: 120, expected: true),
        .init(name: "overnight, після півночі", openHour: 18, closeHour: 2,
              slotHour: 0, slotMinute: 30, slotMinutes: 60, expected: true),
        .init(name: "overnight, за межею", openHour: 18, closeHour: 2,
              slotHour: 1, slotMinute: 30, slotMinutes: 90, expected: false)
    ]

    /// Рядок «overnight, після півночі» — найлегший до пропуску: слот о 00:30 накривається
    /// інтервалом, що почався **вчора** о 18:00. Реалізація, яка дивиться лише на день
    /// початку слота, пройде всі інші сім випадків і провалить цей один.
    @Test("накриття слота розкладом", arguments: coverCases)
    func covers(_ testCase: CoverCase) throws {
        let hours = try schedule(open: testCase.openHour, close: testCase.closeHour)
        let slot = try slot(
            hour: testCase.slotHour,
            minute: testCase.slotMinute,
            minutes: testCase.slotMinutes
        )

        #expect(hours.covers(slot, in: Self.timeZone, calendar: Self.calendar) == testCase.expected)
    }

    @Test("у вихідний не накривається жоден слот")
    func dayOffCoversNothing() throws {
        let open = try TimeOfDay(hour: 10, minute: 0)
        let close = try TimeOfDay(hour: 22, minute: 0)
        let slot = try slot(hour: 18, minute: 0, minutes: 120)
        // День тижня береться в поясі закладу — саме за ним розклад шукає свій запис.
        let scheduleCalendar = Fixtures.calendar(in: Self.timeZone)
        let slotWeekday = try #require(Weekday(calendarWeekday: scheduleCalendar.component(.weekday, from: slot.start)))

        var days = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, DayHours(open: open, close: close) as DayHours?) })
        days[slotWeekday] = .some(nil)
        let hours = OperatingHours(days: days)

        #expect(hours.covers(slot, in: Self.timeZone, calendar: Self.calendar) == false)
    }

    /// Розклад заданий у стінному часі закладу, тому та сама абсолютна мить накривається
    /// або ні залежно від поясу ресторану, а не поясу пристрою.
    @Test("накриття обчислюється в часовому поясі ресторану")
    func evaluatesInRestaurantTimeZone() throws {
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let hours = try schedule(open: 10, close: 22)
        // 15:00 UTC = 18:00 у Києві влітку, 20:00 UTC = 23:00.
        let inside = try slot(hour: 15, minute: 0, minutes: 120, in: Self.utc)
        let outside = try slot(hour: 20, minute: 0, minutes: 120, in: Self.utc)

        #expect(hours.covers(inside, in: kyiv, calendar: Self.calendar))
        #expect(hours.covers(outside, in: kyiv, calendar: Self.calendar) == false)
    }

    @Test("бейдж «відчинено зараз» дивиться на ту саму сітку інтервалів")
    func isOpenFollowsSchedule() throws {
        let hours = try schedule(open: 18, close: 2)

        #expect(hours.isOpen(at: try instant(hour: 20, minute: 0), in: Self.timeZone, calendar: Self.calendar))
        #expect(hours.isOpen(at: try instant(hour: 1, minute: 0), in: Self.timeZone, calendar: Self.calendar))
        #expect(hours.isOpen(at: try instant(hour: 3, minute: 0), in: Self.timeZone, calendar: Self.calendar) == false)
    }

    // MARK: - Побудова фікстур

    /// Пояс, у якому заданий розклад у цих тестах.
    private static let timeZone = TimeZone.gmt
    private static let utc = TimeZone.gmt

    /// Календар, що передається доменним методам, навмисно в третьому поясі:
    /// його пояс не має впливати на результат, і тест має це доводити на будь-якій машині.
    private static var calendar: Calendar { Fixtures.calendar }

    private func schedule(open openHour: Int, close closeHour: Int) throws -> OperatingHours {
        let hours = DayHours(
            open: try TimeOfDay(hour: openHour, minute: 0),
            close: try TimeOfDay(hour: closeHour, minute: 0)
        )
        return OperatingHours(days: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, hours as DayHours?) }))
    }

    private func slot(hour: Int, minute: Int, minutes: Int, in timeZone: TimeZone? = nil) throws -> TimeSlot {
        TimeSlot(
            start: try instant(hour: hour, minute: minute, in: timeZone),
            duration: try ReservationDuration(minutes: minutes)
        )
    }

    /// 15 липня 2026 — середа; конкретний день значення не має, бо розклад однаковий на всі дні.
    private func instant(hour: Int, minute: Int, in timeZone: TimeZone? = nil) throws -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 15
        components.hour = hour
        components.minute = minute
        components.timeZone = timeZone ?? Self.timeZone
        return try #require(Fixtures.calendar(in: components.timeZone ?? Self.timeZone).date(from: components))
    }
}
