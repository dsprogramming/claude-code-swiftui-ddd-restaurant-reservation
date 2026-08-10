import Foundation
import Testing
@testable import RestaurantReservation

/// Найдешевший рівень тестів у проєкті: чисті функції, без async і без моків
/// ([Стратегія тестування, розділ 6](../../docs/04-Testing.md)).
///
/// Локаль і календар ін'єктовані, тому жоден результат не залежить від налаштувань машини:
/// інакше набір червонів на CI з іншою локаллю й був би зеленим локально з неправильної причини.
@Suite("RestaurantDetailsViewStateFactory")
struct RestaurantDetailsViewStateFactoryTests {
    // MARK: - Мапінг відмов

    /// Кожен `ReservationError` має своє поле й своє повідомлення — [ADR-43](../../docs/03-Architecture.md).
    /// Таблиця перевіряє саме адресу: текст біля неправильного поля гірший за його відсутність,
    /// бо посилає користувача виправляти те, що виправляти не треба.
    @Test(
        "кожна відмова адресована своєму полю",
        arguments: [
            (ReservationError.slotInThePast, RestaurantDetailsViewState.Field.date),
            (ReservationError.restaurantClosed, RestaurantDetailsViewState.Field.time),
            (ReservationError.partyTooLarge(max: 10), RestaurantDetailsViewState.Field.guests),
            (ReservationError.noTableAvailable, RestaurantDetailsViewState.Field.request)
        ]
    )
    func rejectionAddressesItsField(error: ReservationError, expected: RestaurantDetailsViewState.Field) {
        guard case .rejected(let field, let message) = Self.factory.makeRejection(error) else {
            Issue.record("очікувалась відмова, отримано \(Self.factory.makeRejection(error))")
            return
        }

        #expect(field == expected)
        #expect(message.isEmpty == false)
    }

    /// Найбільша компанія — не просто підставлене число: у ключі є множина.
    ///
    /// Форма тут **не та сама**, що в лічильнику гостей: «2 гості» — називний, а тут
    /// дієслово «приймає» керує знахідним, який для істот дорівнює родовому, тобто
    /// «приймає 2 гостей». Аргументи покривають усі три форми, і саме двійка робить
    /// різницю видимою: доти, доки тест брав лише `max: 10`, форма `few` не рендерилась
    /// у наборі жодного разу й могла бути будь-якою.
    @Test(
        "відмова за розміром компанії називає межу закладу в правильній формі",
        arguments: [(1, "1 гостя"), (2, "2 гостей"), (10, "10 гостей")]
    )
    func partyTooLargeNamesTheLimit(_ max: Int, _ expected: String) {
        guard case .rejected(_, let message) = Self.factory.makeRejection(.partyTooLarge(max: max)) else {
            Issue.record("очікувалась відмова")
            return
        }

        #expect(message.contains(expected))
    }

    @Test("повідомлення показується лише під своїм полем")
    func messageBelongsToOneFieldOnly() throws {
        let content = try Self.content(availability: Self.factory.makeRejection(.restaurantClosed))

        #expect(content.message(for: .time) != nil)
        for field in RestaurantDetailsViewState.Field.allCases where field != .time {
            #expect(content.message(for: field) == nil)
        }
    }

    @Test("коли столик вільний, повідомлення немає під жодним полем")
    func availabilityLeavesAllFieldsClean() throws {
        let content = try Self.content(availability: Self.factory.makeAvailable(try Fixtures.table("T3", seats: 4)))

        for field in RestaurantDetailsViewState.Field.allCases {
            #expect(content.message(for: field) == nil)
        }
    }

    // MARK: - Доступність

    @Test("виділений столик показується міткою й місткістю")
    func availabilityShowsLabelAndSeats() throws {
        let table = try Fixtures.table("T3", seats: 4)

        guard case .available(let title, let detail) = Self.factory.makeAvailable(table) else {
            Issue.record("очікувався вільний столик")
            return
        }

        #expect(title == "Столик T3")
        #expect(detail == "4 місця")
    }

    // MARK: - Дія

    /// Головна вимога [кроку 17](../../docs/05-Development-Plan.md): кнопка активна
    /// **лише** при підтвердженій доступності.
    @Test("кнопка активна лише при вільному столику")
    func actionIsEnabledOnlyWhenTableIsAvailable() throws {
        let available = try Self.content(
            availability: Self.factory.makeAvailable(try Fixtures.table("T3", seats: 4))
        )
        let rejected = try Self.content(availability: Self.factory.makeRejection(.noTableAvailable))
        let evaluating = try Self.content(availability: Self.factory.makeEvaluating())

        guard case .enabled = available.action else {
            Issue.record("очікувалась активна дія, отримано \(available.action)")
            return
        }
        guard case .disabled = rejected.action else {
            Issue.record("очікувалась неактивна дія, отримано \(rejected.action)")
            return
        }
        guard case .disabled = evaluating.action else {
            Issue.record("очікувалась неактивна дія, отримано \(evaluating.action)")
            return
        }
    }

    /// Доки триває бронювання, кнопка не активна навіть при вільному столику:
    /// інакше другий тап відправив би другу команду на той самий слот.
    @Test("під час бронювання дія показує роботу, а не пропонує повтор")
    func actionShowsProgressWhileBooking() throws {
        let content = try Self.content(
            availability: Self.factory.makeAvailable(try Fixtures.table("T3", seats: 4)),
            booking: true
        )

        guard case .inProgress = content.action else {
            Issue.record("очікувалась дія в процесі, отримано \(content.action)")
            return
        }
    }

    // MARK: - Форма

    /// Множина складається String Catalog-ом, а не `if count == 1`: українська має три форми,
    /// і «2 гостей» — це не та сама помилка, що «1 гостей», лише менш помітна.
    @Test(
        "кількість гостей узгоджена з числівником",
        arguments: [(1, "1 гість"), (2, "2 гості"), (5, "5 гостей"), (21, "21 гість")]
    )
    func guestsUsePluralRules(guests: Int, expected: String) throws {
        #expect(try Self.content(guests: guests).form.guestsValue == expected)
    }

    /// Верхня межа на одиницю більша за політику закладу — [ADR-42](../../docs/03-Architecture.md).
    /// Затиснута політикою, вона сховала б BR-2: користувач упирався б у нерухому кнопку
    /// замість прочитати, скільки гостей заклад приймає.
    @Test("степер дозволяє переступити політику закладу рівно на одного гостя")
    func guestRangeExceedsRestaurantPolicyByOne() throws {
        let restaurant = try Fixtures.restaurant(tables: [try Fixtures.table("T1", seats: 4)], maxPartySize: 6)

        #expect(try Self.content(restaurant: restaurant).form.guestRange == 1...7)
    }

    /// Вибірка тривалостей будується з констант домену: зміна кроку чи меж
    /// `ReservationDuration` мусить дійти до екрана сама.
    @Test("вибірка тривалостей повторює межі й крок домену")
    func durationOptionsFollowDomainBounds() throws {
        let options = try Self.content().form.durationOptions

        #expect(options.first?.id == ReservationDuration.minimumMinutes)
        #expect(options.last?.id == ReservationDuration.maximumMinutes)
        #expect(options.count == 15)
        #expect(options.allSatisfy { $0.title.isEmpty == false })
    }

    /// Пояс закладу їде у форму, бо обидва `DatePicker` показують стінний час саме там,
    /// де стоїть заклад.
    @Test("форма несе пояс закладу, а не пристрою")
    func formCarriesRestaurantTimeZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let restaurant = try Fixtures.restaurant(
            timeZone: tokyo,
            tables: [try Fixtures.table("T1", seats: 4)]
        )

        #expect(try Self.content(restaurant: restaurant).form.timeZone == tokyo)
    }

    // MARK: - Тижневий розклад

    @Test("розклад показує всі сім днів у порядку календаря")
    func scheduleCoversWholeWeek() throws {
        let schedule = try Self.content().schedule

        #expect(schedule.count == 7)
        // Перший день тижня заданий тестом, а не машиною: `Calendar(identifier:)` бере його
        // з налаштувань регіону, тому очікування «понеділок першим» було б зеленим у Києві
        // й червоним у Нью-Йорку — тобто доводило б налаштування машини, а не код.
        #expect(schedule.map(\.id) == [2, 3, 4, 5, 6, 7, 1])
        #expect(schedule.allSatisfy { $0.day.isEmpty == false })
    }

    /// Три випадки, а не два: рівні межі означають цілодобову роботу за контрактом `DayHours`,
    /// і «18:00 – 18:00» на екрані читалося б як протилежне.
    @Test("розклад розрізняє вихідний, цілодобову роботу й звичайний інтервал")
    func scheduleDistinguishesThreeCases() throws {
        let allDay = DayHours(
            open: try TimeOfDay(hour: 18, minute: 0),
            close: try TimeOfDay(hour: 18, minute: 0)
        )
        let regular = DayHours(
            open: try TimeOfDay(hour: 10, minute: 0),
            close: try TimeOfDay(hour: 22, minute: 30)
        )
        let days: [Weekday: DayHours?] = [.monday: allDay, .tuesday: regular]
        let restaurant = try Fixtures.restaurant(
            hours: OperatingHours(days: days),
            tables: [try Fixtures.table("T1", seats: 4)]
        )
        let schedule = try Self.content(restaurant: restaurant).schedule

        #expect(schedule.first { $0.id == Weekday.monday.rawValue }?.hours == "Цілодобово")
        #expect(schedule.first { $0.id == Weekday.tuesday.rawValue }?.hours == "10:00 – 22:30")
        #expect(schedule.first { $0.id == Weekday.sunday.rawValue }?.hours == "Вихідний")
    }

    /// «Сьогодні» — доба **закладу**: о 20:00 UTC у київському закладі ще середа,
    /// а в токійському вже четвер. Позначка, виведена з доби пристрою, помилялася б рідко
    /// й непомітно — лише для закладів у чужому поясі.
    @Test("сьогоднішній день позначається за добою закладу")
    func todayIsMarkedInRestaurantTimeZone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let kyiv = try #require(TimeZone(identifier: "Europe/Kyiv"))
        let tables = [try Fixtures.table("T1", seats: 4)]
        let instant = try Self.instant(utcHour: 20)

        let inTokyo = try Self.content(
            restaurant: try Fixtures.restaurant(timeZone: tokyo, tables: tables),
            now: instant
        )
        let inKyiv = try Self.content(
            restaurant: try Fixtures.restaurant(timeZone: kyiv, tables: tables),
            now: instant
        )

        #expect(inTokyo.schedule.first { $0.isToday }?.id == Weekday.thursday.rawValue)
        #expect(inKyiv.schedule.first { $0.isToday }?.id == Weekday.wednesday.rawValue)
    }

    /// Формат часу задає ін'єктована локаль, а не пристрій: у США той самий інтервал
    /// показується в 12-годинному вигляді.
    @Test("час розкладу форматується ін'єктованою локаллю")
    func scheduleTimeUsesInjectedLocale() throws {
        let american = RestaurantDetailsViewStateFactory(
            formatting: FormattingContext(
                locale: Locale(identifier: "en_US"),
                calendar: Fixtures.calendar,
                deviceTimeZone: Fixtures.deviceTimeZone
            )
        )
        let restaurant = try Fixtures.restaurant(
            hours: try Fixtures.operatingHours(open: 10, close: 22),
            tables: [try Fixtures.table("T1", seats: 4)]
        )

        guard case .loaded(let content) = american.makeContent(
            for: restaurant,
            guests: 2,
            availability: american.makeEvaluating(),
            booking: false,
            now: try Self.instant(utcHour: 12)
        ) else {
            Issue.record("очікувався завантажений стан")
            return
        }

        // Порівнюється не рядок цілком: між часом і «AM» система ставить вузький нерозривний
        // пробіл, і тест на дослівну рівність ловив би зміну цього пробілу, а не локалі.
        let hours = try #require(content.schedule.first?.hours)
        #expect(hours.contains("AM"))
        #expect(hours.contains("PM"))
        #expect(hours.contains("10:00"))
    }

    // MARK: - Допоміжне

    private static let factory = RestaurantDetailsViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    /// Календар із **явним** першим днем тижня.
    ///
    /// `Calendar(identifier:)` бере його з налаштувань регіону машини, тому порядок днів
    /// у розкладі без цього рядка залежав би від того, хто запустив тести.
    /// Та сама причина, що й у `Fixtures.calendar` із його чужим поясом.
    private static var calendar: Calendar {
        var calendar = Fixtures.calendar
        calendar.firstWeekday = 2
        return calendar
    }

    private static func content(
        restaurant: Restaurant? = nil,
        guests: Int = 2,
        availability: RestaurantDetailsViewState.Availability? = nil,
        booking: Bool = false,
        now: Date? = nil
    ) throws -> RestaurantDetailsViewState.Content {
        let restaurant = try restaurant ?? Fixtures.restaurant(tables: [try Fixtures.table("T1", seats: 4)])

        let state = factory.makeContent(
            for: restaurant,
            guests: guests,
            availability: availability ?? factory.makeEvaluating(),
            booking: booking,
            now: try now ?? instant(utcHour: 12)
        )

        guard case .loaded(let content) = state else {
            throw FixtureError.notFound
        }
        return content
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
