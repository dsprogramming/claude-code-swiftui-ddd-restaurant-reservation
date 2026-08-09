import Foundation
import Testing
@testable import RestaurantReservation

/// Найдешевший рівень піраміди: чиста функція, без async і без дублів
/// ([Стратегія тестування, розділ 6](../../docs/04-Testing.md)).
///
/// Локаль, календар і пояс пристрою ін'єктовані, тому жоден із тестів не залежить від
/// налаштувань машини, на якій його запустили.
///
/// Набір дзеркалить `ReservationListViewStateFactoryTests` там, де правило те саме
/// (пояс закладу, три статуси, множина), і повторення тут свідоме: правило живе у двох
/// фабриках, і набір, написаний лише для однієї, лишив би другу без захисту рівно доти,
/// доки в неї не внесуть правку.
@Suite("ReservationDetailsViewStateFactory")
struct ReservationDetailsViewStateFactoryTests {
    // MARK: - Повна інформація

    /// [ТЗ, розділ 3.5](../../docs/01-Specification.md): повна інформація **плюс адреса**.
    ///
    /// Перевіряється наявність кожного поля за видом, а не за позицією: порядок є питанням
    /// верстки й може змінитись, а відсутнє поле — це відсутня інформація.
    @Test("екран показує заклад, адресу, дату, час, столик і гостей")
    func contentCarriesEveryField() throws {
        let content = try Self.content(of: try Self.details(startHour: 19))

        #expect(content.fields.map(\.id) == [.restaurant, .address, .date, .time, .table, .guests])
        #expect(content.fields.allSatisfy { $0.title.isEmpty == false })
        #expect(content.fields.allSatisfy { $0.value.isEmpty == false })
    }

    /// Адреса — єдине, чого немає в рядку списку, і саме заради неї існує `ReservationDetails`
    /// ([ADR-22](../../docs/03-Architecture.md)). Тест іменує обидві її частини: адреса
    /// з самою лише вулицею виглядає правильно рівно доти, доки заклади в одному місті.
    @Test("адреса містить і вулицю, і місто")
    func addressCarriesStreetAndCity() throws {
        let content = try Self.content(of: try Self.details(startHour: 19))
        let address = try #require(content.field(.address))

        #expect(address.value.contains("Хрещатик, 1"))
        #expect(address.value.contains("Київ"))
    }

    @Test("столик і заклад показуються так, як їх називає сховище")
    func restaurantAndTableComeFromSummary() throws {
        let content = try Self.content(of: try Self.details(startHour: 19))

        #expect(try #require(content.field(.restaurant)).value == "Перший")
        #expect(try #require(content.field(.table)).value == "T3")
    }

    // MARK: - Форматування часу

    /// Година читається в поясі **закладу**, а не пристрою.
    ///
    /// Токіо о 19:00 — це 06:00 у Нью-Йорку, тобто пояси розходяться настільки, що підміна
    /// одного одним стає видимою одразу. Пояс пристрою тут третій і не збігається ані
    /// з поясом закладу, ані з поясом машини, на якій іде прогін.
    @Test("час показується в поясі закладу, не пристрою")
    func timeUsesRestaurantTimeZone() throws {
        let content = try Self.content(of: try Self.details(startHour: 19))
        let time = try #require(content.field(.time))

        #expect(time.value.contains("19:00"))
        #expect(time.value.contains("21:00"))
        #expect(time.value.contains("06:00") == false)
    }

    /// Формат години задає ін'єктована локаль: у США той самий інтервал стає 12-годинним.
    @Test("час форматується ін'єктованою локаллю")
    func timeUsesInjectedLocale() throws {
        let content = try Self.content(of: try Self.details(startHour: 19), factory: Self.american)
        let time = try #require(content.field(.time))

        #expect(time.value.contains("PM"))
        #expect(time.value.contains("7:00"))
    }

    /// Дата на цьому екрані повніша за рядок списку: бронювання тут одне, і сусідні рядки
    /// контексту не дають. Рік — те, що відрізняє минулорічний візит від сьогоднішнього.
    @Test("дата містить рік і читається в поясі закладу")
    func dateCarriesYearInRestaurantTimeZone() throws {
        // 9 червня 2026 року, 00:30 за Токіо — це ще 8 червня в поясі пристрою.
        let content = try Self.content(of: try Self.details(startHour: 0, minute: 30))
        let date = try #require(content.field(.date))

        #expect(date.value.contains("2026"))
        #expect(date.value.contains("9"))
        #expect(date.value.contains("8") == false)
    }

    // MARK: - Позначка поясу (ADR-46)

    @Test("позначка поясу з'являється, коли пояс закладу відрізняється від поясу пристрою")
    func timeZoneNoteAppearsWhenZonesDiffer() throws {
        let content = try Self.content(of: try Self.details(startHour: 19))

        #expect(content.timeZoneNote?.isEmpty == false)
    }

    /// Друга половина правила, без якої перша була б зелена й для позначки, що стоїть завжди.
    @Test("позначка поясу відсутня, коли пояси збігаються")
    func timeZoneNoteIsAbsentWhenZonesMatch() throws {
        let local = ReservationDetailsViewStateFactory(
            formatting: FormattingContext(
                locale: Locale(identifier: "uk_UA"),
                calendar: Fixtures.calendar,
                deviceTimeZone: Self.restaurantTimeZone
            )
        )

        let content = try Self.content(of: try Self.details(startHour: 19), factory: local)

        #expect(content.timeZoneNote == nil)
    }

    // MARK: - Статус

    /// Кожен доменний статус має власний заголовок і власний тон.
    ///
    /// Перевіряється попарна відмінність, а не конкретні значення: тест на рівність рядку
    /// «Активне» падав би від правки тексту, нічого при цьому не захищаючи, тоді як збіг
    /// двох статусів в одному тоні — справжній дефект, бо чип перестає розрізняти стани.
    @Test("три статуси дають три різні заголовки й три різні тони")
    func statusesMapToDistinctTitlesAndTones() throws {
        let active = try Self.content(of: try Self.details(startHour: 19))
        let cancelled = try Self.content(of: try Self.details(startHour: 19, cancelled: true))
        let completed = try Self.content(
            of: try Self.details(startHour: 9),
            now: Self.now.addingTimeInterval(48 * 3_600)
        )

        let titles = [active.statusTitle, cancelled.statusTitle, completed.statusTitle]
        let tones = [active.statusTone, cancelled.statusTone, completed.statusTone]

        #expect(Set(titles).count == 3)
        #expect(Set(tones).count == 3)
    }

    // MARK: - Дія скасування

    /// Головна вимога кроку: для завершеного або скасованого кнопка **відсутня**, а не
    /// задизейблена — [ТЗ, розділ 3.5](../../docs/01-Specification.md).
    ///
    /// `nil` замість варіанта `.disabled` робить різницю перевірною тут, а не оком
    /// на симуляторі: задизейблену кнопку від активної `ViewState` не відрізнив би.
    @Test("дія скасування присутня лише для активного бронювання")
    func cancelActionExistsOnlyForActive() throws {
        let active = try Self.content(of: try Self.details(startHour: 19))
        let cancelled = try Self.content(of: try Self.details(startHour: 19, cancelled: true))
        let completed = try Self.content(
            of: try Self.details(startHour: 9),
            now: Self.now.addingTimeInterval(48 * 3_600)
        )

        #expect(active.cancelAction == .enabled(title: Self.cancelTitle))
        #expect(cancelled.cancelAction == nil)
        #expect(completed.cancelAction == nil)
    }

    /// Доки триває скасування, дія лишається на місці, але стає індикатором.
    ///
    /// Зникла кнопка читалась би як «уже скасовано», хоча відповіді сховища ще немає;
    /// натискна — дозволила б другу команду на те саме бронювання, і відповіддю на неї
    /// була б відмова «вже скасоване».
    @Test("під час скасування дія стає індикатором, а не зникає")
    func cancellingReplacesActionWithProgress() throws {
        let content = try Self.content(of: try Self.details(startHour: 19), cancelling: true)

        guard case .inProgress = try #require(content.cancelAction) else {
            Issue.record("очікувався індикатор, отримано \(String(describing: content.cancelAction))")
            return
        }
    }

    /// Скасоване бронювання не отримує дії навіть тоді, коли робота нібито триває:
    /// правило BR-11 сильніше за прапорець екрана.
    @Test("прапорець скасування не воскрешає дію для неактивного бронювання")
    func cancellingDoesNotRevivActionForInactive() throws {
        let content = try Self.content(of: try Self.details(startHour: 19, cancelled: true), cancelling: true)

        #expect(content.cancelAction == nil)
    }

    // MARK: - Множина

    /// Українська має три форми, і всі три різні. `if count == 1` дав би дві.
    @Test("кількість гостей несе саме своє число", arguments: [1, 2, 5])
    func guestCountCarriesItsNumber(_ party: Int) throws {
        let content = try Self.content(of: try Self.details(startHour: 19, party: party))

        #expect(try #require(content.field(.guests)).value.contains("\(party)"))
    }

    /// Порівнюється **словоформа**, а не рядок цілком.
    ///
    /// Рядки цілком різняться вже самим числом, тому `Set(forms).count == 3` було б зелене
    /// й для «1 гостей / 2 гостей / 5 гостей», тобто для повної відсутності плюралізації.
    @Test("три форми множини не збігаються між собою")
    func pluralFormsDiffer() throws {
        let words = try [1, 2, 5].map { party in
            try #require(try Self.content(of: try Self.details(startHour: 19, party: party)).field(.guests))
                .value
                .filter { $0.isNumber == false }
        }

        #expect(Set(words).count == 3)
    }

    // MARK: - Заголовок і алерт

    /// Заголовок панелі однаковий у всіх трьох станах: підпис, що змінюється після відповіді
    /// сховища, читається як перехід на інший екран замість появи даних на тому самому.
    @Test("заголовок екрана не залежить від стану")
    func titleIsTheSameInEveryState() throws {
        let loaded = Self.factory.makeContent(
            for: try Self.details(startHour: 19),
            now: Self.now,
            cancelling: false,
            alert: nil
        )

        #expect(Self.factory.makeLoading().title == Self.factory.makeFailure().title)
        #expect(loaded.title == Self.factory.makeLoading().title)
        #expect(loaded.title.isEmpty == false)
    }

    /// Алерт приходить у стан ззовні й не змінює показаного — [ADR-45](../../docs/03-Architecture.md).
    @Test("алерт лягає в стан, не чіпаючи полів")
    func alertIsCarriedWithoutTouchingFields() throws {
        let details = try Self.details(startHour: 19)
        let alert = Self.factory.makeCancellationFailure()

        let withAlert = try Self.content(of: details, alert: alert)
        let without = try Self.content(of: details)

        #expect(withAlert.alert == alert)
        #expect(without.alert == nil)
        #expect(withAlert.fields == without.fields)
    }

    /// Тексти діалогу підтвердження задає фабрика, а не `body`: діалог питає користувача
    /// словами, і слова належать тому, хто володіє локалізацією екрана ([ADR-38](../../docs/03-Architecture.md)).
    @Test("діалог підтвердження приходить із текстами")
    func confirmationCarriesItsTexts() throws {
        let confirmation = try Self.content(of: try Self.details(startHour: 19)).confirmation

        #expect(confirmation == Self.factory.makeConfirmation())
        #expect(confirmation.title.isEmpty == false)
        #expect(confirmation.message.isEmpty == false)
        #expect(confirmation.confirmTitle.isEmpty == false)
        #expect(confirmation.cancelTitle.isEmpty == false)
    }

    // MARK: - Допоміжне

    /// Пояс закладу. Відмінний і від поясу пристрою у фікстурі, і від поясу машини автора.
    static let restaurantTimeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    /// 9 червня 2026 року, 00:00 за Токіо — раніше за всі слоти тестів того самого дня.
    static let now = Date(timeIntervalSince1970: 1_780_930_800)

    static let factory = ReservationDetailsViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    static let american = ReservationDetailsViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "en_US"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    /// Підпис активної дії скасування — той самий рядок, що й у фабриці.
    ///
    /// Береться з каталогу, а не з літерала: тест на рівність слову «Скасувати» падав би
    /// від правки тексту, нічого при цьому не захищаючи.
    static let cancelTitle = String(
        localized: "reservations.details.cancel",
        locale: Locale(identifier: "uk_UA")
    )

    /// Деталі бронювання на 9 червня 2026 року, з годиною за стінним часом Токіо.
    static func details(
        startHour: Int,
        minute: Int = 0,
        party: Int = 2,
        cancelled: Bool = false
    ) throws -> ReservationDetails {
        let restaurant = try Fixtures.restaurant(
            name: "Перший",
            timeZone: restaurantTimeZone,
            hours: try Fixtures.operatingHours(open: 0, close: 0),
            tables: [try Fixtures.table("T3", seats: 4)]
        )
        let calendar = Fixtures.calendar(in: restaurantTimeZone)
        var components = DateComponents()
        components.year = 2_026
        components.month = 6
        components.day = 9
        components.hour = startHour
        components.minute = minute

        let start = try #require(calendar.date(from: components))

        return try Fixtures.details(
            in: restaurant,
            slot: TimeSlot(start: start, duration: try ReservationDuration(minutes: 120)),
            party: party,
            cancelledAt: cancelled ? now : nil
        )
    }

    static func content(
        of details: ReservationDetails,
        now moment: Date = now,
        cancelling: Bool = false,
        alert: ReservationDetailsViewState.Alert? = nil,
        factory used: ReservationDetailsViewStateFactory = factory
    ) throws -> ReservationDetailsViewState.Content {
        try #require(
            loadedValue(
                of: used.makeContent(for: details, now: moment, cancelling: cancelling, alert: alert)
            )
        )
    }

    /// Розгортання стану окремим методом, бо `#require` не вміє зіставляти зі зразком,
    /// а `guard case` у кожному тесті повторював би шість рядків заради одного значення.
    static func loadedValue(of state: ReservationDetailsViewState) -> ReservationDetailsViewState.Content? {
        guard case .loaded(_, let content) = state else { return nil }
        return content
    }
}
