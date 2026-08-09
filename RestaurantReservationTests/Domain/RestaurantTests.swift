import Foundation
import Testing
@testable import RestaurantReservation

@Suite("Restaurant")
struct RestaurantTests {
    /// Ресторан без столиків не є ресторапном у сенсі цієї моделі: на ньому неможливо
    /// виконати жодну операцію, заради якої агрегат існує. Тому це інваріант створення,
    /// а не перевірка при бронюванні.
    @Test("ресторан без столиків створити неможливо")
    func rejectsEmptyTables() {
        #expect(throws: RestaurantError.noTables) {
            try Fixtures.restaurant(tables: [])
        }
    }

    /// Мітка — те, що гість чує від адміністратора: «ваш столик T3».
    /// Два столики з однією міткою роблять цю фразу неоднозначною, тому дублікати
    /// заборонені на рівні агрегату, а не сподіванням на дисципліну даних.
    @Test("столики з однаковими мітками створити неможливо")
    func rejectsDuplicateLabels() throws {
        let tables = [
            try Fixtures.table("T1", seats: 2, id: 1),
            try Fixtures.table("T1", seats: 4, id: 2)
        ]

        #expect(throws: RestaurantError.duplicateTableLabels) {
            try Fixtures.restaurant(tables: tables)
        }
    }

    @Test("ресторан з унікальними мітками створюється й зберігає столики")
    func acceptsUniqueLabels() throws {
        let tables = [
            try Fixtures.table("T1", seats: 2, id: 1),
            try Fixtures.table("T2", seats: 4, id: 2)
        ]

        let restaurant = try Fixtures.restaurant(tables: tables)

        #expect(restaurant.tables.count == 2)
        #expect(restaurant.tables.map(\.label) == ["T1", "T2"])
    }

    @Test("столик знаходиться за ідентифікатором")
    func findsTableByIdentifier() throws {
        let tables = [
            try Fixtures.table("T1", seats: 2, id: 1),
            try Fixtures.table("T2", seats: 4, id: 2)
        ]
        let restaurant = try Fixtures.restaurant(tables: tables)

        #expect(restaurant.table(with: Fixtures.tableID(2))?.label == "T2")
        #expect(restaurant.table(with: Fixtures.tableID(99)) == nil)
    }

    /// Розклад заданий у стінному часі закладу, тому «відчинено зараз» рахується
    /// в поясі ресторану, а не пристрою. Та сама абсолютна мить дає різні відповіді
    /// для закладів у різних поясах — і це правильна поведінка, а не помилка.
    @Test("«відчинено зараз» рахується в поясі ресторану")
    func opennessUsesRestaurantTimeZone() throws {
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let restaurant = try Fixtures.restaurant(
            timeZone: kyiv,
            hours: try Fixtures.operatingHours(open: 10, close: 22),
            tables: [try Fixtures.table("T1", seats: 4)]
        )
        // 15:00 UTC = 18:00 у Києві влітку; 20:00 UTC = 23:00, тобто вже зачинено.
        // Календар навмисно в третьому поясі: якщо код візьме пояс із нього, тест почервоніє.
        let calendar = Fixtures.calendar

        #expect(restaurant.isOpen(at: try Self.instant(utcHour: 15), calendar: calendar))
        #expect(restaurant.isOpen(at: try Self.instant(utcHour: 20), calendar: calendar) == false)
    }

    /// Розклад «на сьогодні» визначається добою закладу, а не добою пристрою.
    ///
    /// Мить одна, поясів два: о 20:00 UTC у Києві ще 15-те, а в Токіо вже 16-те.
    /// Розклад заданий рівно на токійський день, тому заклад у Токіо мусить його побачити,
    /// а київський — ні. Реалізація, що взяла б день із переданого календаря
    /// (він у третьому поясі, America/New_York), провалить обидві половини.
    @Test("розклад на сьогодні береться за добою закладу, а не пристрою")
    func todayHoursUseRestaurantTimeZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let instant = try Self.instant(utcHour: 20)
        let tokyoWeekday = try #require(
            Weekday(calendarWeekday: Fixtures.calendar(in: tokyo).component(.weekday, from: instant))
        )
        let schedule = OperatingHours(days: [
            tokyoWeekday: DayHours(open: try TimeOfDay(hour: 10, minute: 0), close: try TimeOfDay(hour: 22, minute: 0))
        ])
        let tables = [try Fixtures.table("T1", seats: 4)]

        let inTokyo = try Fixtures.restaurant(timeZone: tokyo, hours: schedule, tables: tables)
        let inKyiv = try Fixtures.restaurant(timeZone: kyiv, hours: schedule, tables: tables)

        #expect(inTokyo.hours(on: instant, calendar: Fixtures.calendar)?.open.hour == 10)
        #expect(inKyiv.hours(on: instant, calendar: Fixtures.calendar) == nil)
    }

    /// Вихідний і «розклад на день відсутній» — те саме за [доменною моделлю](../../docs/02-Domain-Model.md),
    /// тому обидва дають `nil`, а не порожній інтервал.
    @Test("у вихідний розкладу на сьогодні немає")
    func todayHoursAreNilOnDayOff() throws {
        let restaurant = try Fixtures.restaurant(
            timeZone: .gmt,
            hours: OperatingHours(days: [:]),
            tables: [try Fixtures.table("T1", seats: 4)]
        )

        #expect(restaurant.hours(on: try Self.instant(utcHour: 15), calendar: Fixtures.calendar) == nil)
    }

    /// Та сама мить і ті самі два пояси, що в тесті розкладу, — але питання інше.
    ///
    /// Тижневий розклад на екрані деталей мусить позначити рядок «сьогодні», і день для цієї
    /// позначки береться в закладі, а не в пристрої: о 20:00 UTC київський заклад ще в середу,
    /// токійський уже в четвер. Реалізація, що взяла б день із переданого календаря
    /// (він у третьому поясі), дала б обом однакову відповідь і провалила б порівняння.
    @Test("день тижня береться за добою закладу, а не пристрою")
    func weekdayUsesRestaurantTimeZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let instant = try Self.instant(utcHour: 20)
        let tables = [try Fixtures.table("T1", seats: 4)]

        let inTokyo = try Fixtures.restaurant(timeZone: tokyo, tables: tables)
        let inKyiv = try Fixtures.restaurant(timeZone: kyiv, tables: tables)

        #expect(inTokyo.weekday(on: instant, calendar: Fixtures.calendar) == .thursday)
        #expect(inKyiv.weekday(on: instant, calendar: Fixtures.calendar) == .wednesday)
    }

    private static func instant(utcHour: Int) throws -> Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 7
        components.day = 15
        components.hour = utcHour
        components.timeZone = .gmt
        return try #require(Fixtures.calendar(in: .gmt).date(from: components))
    }
}
