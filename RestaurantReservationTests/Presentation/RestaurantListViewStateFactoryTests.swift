import Foundation
import Testing
@testable import RestaurantReservation

/// Найдешевший рівень тестів у проєкті: чиста функція, без async і без жодного дубля.
///
/// Локаль і календар ін'єктовані, тому набір детермінований на будь-якій машині.
/// Календар навмисно взятий у третьому поясі (`Fixtures.calendar` — America/New_York):
/// розклад рахується в поясі **закладу**, і реалізація, що взяла б пояс із календаря,
/// провалить рівно ті тести, які це перевіряють, а не всі підряд.
@Suite("RestaurantListViewStateFactory")
struct RestaurantListViewStateFactoryTests {
    private static let ukrainian = RestaurantListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    private static let american = RestaurantListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "en_US"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    // MARK: - Стани

    /// Порожній результат — це `.empty`, а не `.loaded([])`.
    /// Різниця не косметична: `.loaded` з нулем рядків намалював би порожній список
    /// без жодного пояснення, і користувач не відрізнив би його від збою.
    @Test("порожній каталог дає порожній стан із поясненням")
    func emptyCatalogGivesEmptyState() throws {
        let state = Self.ukrainian.makeState(from: [], now: try Self.instant(utcHour: 12))

        guard case .empty(let empty) = state else {
            Issue.record("очікувався .empty, отримано \(state)")
            return
        }
        #expect(empty.title == "Жодного закладу немає")
        #expect(empty.message == "Потягніть список донизу, щоб оновити каталог.")
    }

    /// Обидва рядки мусять прийти з каталогу, а не з коду: `String(localized:)` повертає
    /// сам ключ, коли запису немає, — і екран показав би «catalog.list.failed.message».
    @Test("стан помилки несе текст користувачу й назву дії")
    func failureCarriesUserFacingText() {
        let state = Self.ukrainian.makeFailure()

        #expect(state == .failed(message: "Не вдалося завантажити список закладів.", retryTitle: "Спробувати ще"))
    }

    @Test("стан завантаження несе підпис для індикатора")
    func loadingCarriesLabel() {
        #expect(Self.ukrainian.makeLoading() == .loading(message: "Завантажуємо заклади…"))
    }

    /// Порядок задає сховище, presentation його не змінює: правила сортування каталогу
    /// в ТЗ немає, і вигадане тут стало б продуктовим рішенням, прийнятим мовчки.
    @Test("порядок закладів зберігається")
    func preservesOrder() throws {
        let restaurants = [
            try Self.restaurant(seed: 1, name: "Ясна"),
            try Self.restaurant(seed: 2, name: "Аркадія"),
            try Self.restaurant(seed: 3, name: "Бавовна")
        ]

        let rows = try Self.rows(Self.ukrainian.makeState(from: restaurants, now: try Self.instant(utcHour: 12)))

        #expect(rows.map(\.name) == ["Ясна", "Аркадія", "Бавовна"])
        #expect(rows.map(\.id) == [Fixtures.restaurantID(1), Fixtures.restaurantID(2), Fixtures.restaurantID(3)])
    }

    // MARK: - Форматування

    @Test("адреса складається з вулиці й міста")
    func addressJoinsStreetAndCity() throws {
        let restaurant = try Self.restaurant(address: Address(street: "вул. Городоцька, 12", city: "Львів"))

        let row = try Self.row(from: restaurant, at: try Self.instant(utcHour: 12))

        #expect(row.address == "вул. Городоцька, 12, Львів")
    }

    @Test("розклад на сьогодні показується як інтервал")
    func hoursAreShownAsRange() throws {
        let row = try Self.row(from: try Self.restaurant(open: 10, close: 22), at: try Self.instant(utcHour: 12))

        #expect(row.hours == "10:00 – 22:00")
    }

    /// Форматом часу розпоряджається локаль, а не код: 12-годинний вигляд, роздільник
    /// і порядок частин у різних мовах різні, тому ручна конкатенація тут заборонена.
    /// Тест дивиться на присутність AM/PM, а не на дослівний рядок: ICU ставить між часом
    /// і AM вузький нерозривний пробіл, і звірка по символах ламалася б від оновлення iOS,
    /// нічого не кажучи про саме правило.
    @Test("формат часу задає ін'єктована локаль, а не пристрій")
    func timeFormatFollowsInjectedLocale() throws {
        let restaurant = try Self.restaurant(open: 10, close: 22)
        let instant = try Self.instant(utcHour: 12)

        let ukrainian = try Self.row(from: restaurant, at: instant, using: Self.ukrainian)
        let american = try Self.row(from: restaurant, at: instant, using: Self.american)

        #expect(ukrainian.hours == "10:00 – 22:00")
        #expect(american.hours.contains("AM"))
        #expect(american.hours.contains("PM"))
    }

    /// «Сьогодні» — це доба закладу. О 20:00 UTC у Києві ще 15-те, у Токіо вже 16-те,
    /// і розклад заданий лише на токійський день: київський заклад мусить показати вихідний.
    @Test("розклад береться за добою закладу, а не пристрою")
    func hoursUseRestaurantTimeZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let instant = try Self.instant(utcHour: 20)
        let tokyoWeekday = try #require(
            Weekday(calendarWeekday: Fixtures.calendar(in: tokyo).component(.weekday, from: instant))
        )
        let schedule = OperatingHours(days: [
            tokyoWeekday: DayHours(open: try TimeOfDay(hour: 10, minute: 0), close: try TimeOfDay(hour: 22, minute: 0))
        ])

        let inTokyo = try Self.row(
            from: try Self.restaurant(timeZone: tokyo, schedule: schedule),
            at: instant
        )
        let inKyiv = try Self.row(
            from: try Self.restaurant(timeZone: kyiv, schedule: schedule),
            at: instant
        )

        #expect(inTokyo.hours == "10:00 – 22:00")
        #expect(inKyiv.hours == "Сьогодні зачинено")
    }

    @Test("у вихідний замість інтервалу показується текст")
    func dayOffShowsText() throws {
        let row = try Self.row(
            from: try Self.restaurant(schedule: OperatingHours(days: [:])),
            at: try Self.instant(utcHour: 12)
        )

        #expect(row.hours == "Сьогодні зачинено")
    }

    /// `DayHours` трактує рівні межі як цілодобову роботу, а не як нульовий інтервал.
    /// Без цієї гілки екран написав би «18:00 – 18:00», тобто «зачинено завжди» —
    /// протилежне до того, що означає запис у розкладі.
    @Test("рівні межі розкладу показуються як цілодобова робота")
    func equalBoundsMeanAllDay() throws {
        let row = try Self.row(from: try Self.restaurant(open: 18, close: 18), at: try Self.instant(utcHour: 12))

        #expect(row.hours == "Цілодобово")
    }

    // MARK: - Бейдж «відчинено зараз»

    /// Тон — семантичний, а не колір: `DesignSystem` не знає ані доменного статусу,
    /// ані слова «відчинено», і мапінг живе рівно тут.
    @Test("бейдж відчиненого закладу — позитивний тон")
    func openBadge() throws {
        // 12:00 UTC = 15:00 у Києві: усередині 10:00–22:00.
        let row = try Self.row(
            from: try Self.restaurant(timeZone: try Self.kyiv, open: 10, close: 22),
            at: try Self.instant(utcHour: 12)
        )

        #expect(row.openTitle == "Відчинено")
        #expect(row.openTone == .positive)
    }

    @Test("бейдж зачиненого закладу — нейтральний тон")
    func closedBadge() throws {
        // 20:00 UTC = 23:00 у Києві: уже після закриття.
        let row = try Self.row(
            from: try Self.restaurant(timeZone: try Self.kyiv, open: 10, close: 22),
            at: try Self.instant(utcHour: 20)
        )

        #expect(row.openTitle == "Зачинено")
        #expect(row.openTone == .neutral)
    }

    /// Розклад показується й тоді, коли заклад зараз зачинений: «сьогодні 10:00–22:00»
    /// має сенс о будь-якій годині, і плутати його з бейджем не можна.
    @Test("зачинений заклад усе одно показує сьогоднішній розклад")
    func closedRestaurantStillShowsHours() throws {
        let row = try Self.row(
            from: try Self.restaurant(timeZone: try Self.kyiv, open: 10, close: 22),
            at: try Self.instant(utcHour: 20)
        )

        #expect(row.hours == "10:00 – 22:00")
        #expect(row.openTitle == "Зачинено")
    }

    // MARK: - Побудова

    private static var kyiv: TimeZone {
        get throws { try #require(TimeZone(identifier: "Europe/Kyiv")) }
    }

    private static func restaurant(
        seed: Int = 1,
        name: String = "Тест",
        address: Address = Address(street: "Хрещатик, 1", city: "Київ"),
        timeZone: TimeZone = .gmt,
        schedule: OperatingHours? = nil,
        open: Int = 10,
        close: Int = 22
    ) throws -> Restaurant {
        try Fixtures.restaurant(
            id: seed,
            name: name,
            address: address,
            timeZone: timeZone,
            hours: schedule ?? (try Fixtures.operatingHours(open: open, close: close)),
            tables: [try Fixtures.table("T1", seats: 4)]
        )
    }

    private static func row(
        from restaurant: Restaurant,
        at instant: Date,
        using factory: RestaurantListViewStateFactory = ukrainian
    ) throws -> RestaurantListViewState.Row {
        let rows = try rows(factory.makeState(from: [restaurant], now: instant))
        return try #require(rows.first)
    }

    private static func rows(_ state: RestaurantListViewState) throws -> [RestaurantListViewState.Row] {
        guard case .loaded(let rows) = state else {
            Issue.record("очікувався .loaded, отримано \(state)")
            return []
        }
        return rows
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
