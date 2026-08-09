import Foundation
import Testing
@testable import RestaurantReservation

/// Найдешевший рівень піраміди: чиста функція, без async і без дублів
/// ([Стратегія тестування, розділ 6](../../docs/04-Testing.md)).
///
/// Локаль, календар і пояс пристрою ін'єктовані, тому жоден із тестів не залежить від
/// налаштувань машини, на якій його запустили.
@Suite("ReservationListViewStateFactory")
struct ReservationListViewStateFactoryTests {
    // MARK: - Секції

    /// Порожній список — окремий стан, а не `.loaded([])`: екран має що сказати,
    /// і сказати це має фабрика, а не `body`.
    @Test("порожній список стає порожнім станом із текстом")
    func emptyListBecomesEmptyState() throws {
        guard case .empty(let empty) = Self.factory.makeState(from: [], now: Self.now, alert: nil) else {
            Issue.record("очікувався порожній стан")
            return
        }

        #expect(empty.title.isEmpty == false)
        #expect(empty.message.isEmpty == false)
    }

    /// Поділ іде за доменним `status(at:)`, а не за порівнянням часу з `now`.
    ///
    /// Скасоване бронювання **майбутнього** — саме той випадок, що розрізняє два правила:
    /// за часом воно попереду, за статусом воно в історії. Без нього мутація «ділити за
    /// часом» лишалась би зеленою — точнісінько як на кроці 13, де та сама підміна вижила
    /// перший прогін.
    @Test("скасоване бронювання майбутнього лежить в історії, а не серед активних")
    func cancelledFutureReservationBelongsToHistory() throws {
        let summaries = [
            try Self.summary(startHour: 19, id: 1),
            try Self.summary(startHour: 21, id: 2, cancelled: true)
        ]

        let sections = try Self.sections(from: summaries)

        // Пошук за видом, а не за позицією: індекс у масиві з однієї секції валить процес,
        // і мутація «ділити за часом» дала б не червоний тест, а зламаний прогін — рівно те,
        // що вже коштувало кроку 17 одного нічого не вартого прогону мутацій.
        let active = try #require(sections.first { $0.kind == .active })
        let history = try #require(sections.first { $0.kind == .history })

        #expect(sections.map(\.kind) == [.active, .history])
        #expect(active.rows.map(\.id) == [Fixtures.reservationID(1)])
        #expect(history.rows.map(\.id) == [Fixtures.reservationID(2)])
    }

    /// Завершене бронювання — друга гілка історії, і вона не збігається зі скасованою:
    /// статус той самий розділ списку, але інший чип і інша доступність дії.
    @Test("завершене бронювання лежить в історії")
    func completedReservationBelongsToHistory() throws {
        let summaries = [try Self.summary(startHour: 9, id: 1)]

        let sections = try Self.sections(from: summaries, now: Self.now.addingTimeInterval(48 * 3_600))

        #expect(sections.map(\.kind) == [.history])
    }

    /// Секція без рядків не показується взагалі: заголовок «Активні» над порожнечею
    /// читається як збій завантаження.
    @Test("секція без рядків не з'являється")
    func emptySectionIsOmitted() throws {
        let sections = try Self.sections(from: [try Self.summary(startHour: 19, id: 1)])

        #expect(sections.map(\.kind) == [.active])
    }

    /// Порядок усередині секції задає `GetReservationsUseCase`, і фабрика його не чіпає:
    /// сортування є частиною контракту запиту, а не рішенням presentation.
    @Test("порядок усередині секції зберігається тим, який дали")
    func orderInsideSectionIsPreserved() throws {
        let summaries = [
            try Self.summary(startHour: 21, id: 2),
            try Self.summary(startHour: 19, id: 1)
        ]

        let active = try #require(try Self.sections(from: summaries).first { $0.kind == .active })

        #expect(active.rows.map(\.id) == [Fixtures.reservationID(2), Fixtures.reservationID(1)])
    }

    // MARK: - Форматування часу

    /// Година читається в поясі **закладу**, а не пристрою.
    ///
    /// Токіо о 19:00 — це 06:00 у Нью-Йорку, тобто пояси розходяться настільки, що підміна
    /// одного одним стає видимою одразу. Пояс пристрою тут третій і не збігається ані
    /// з поясом закладу, ані з поясом машини, на якій іде прогін.
    @Test("час показується в поясі закладу, не пристрою")
    func scheduleUsesRestaurantTimeZone() throws {
        let row = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1)]).first)

        #expect(row.schedule.contains("19:00"))
        #expect(row.schedule.contains("21:00"))
        #expect(row.schedule.contains("06:00") == false)
    }

    /// Формат години задає ін'єктована локаль: у США той самий інтервал стає 12-годинним.
    @Test("час форматується ін'єктованою локаллю")
    func scheduleUsesInjectedLocale() throws {
        let row = try #require(
            try Self.rows(from: [try Self.summary(startHour: 19, id: 1)], factory: Self.american).first
        )

        #expect(row.schedule.contains("PM"))
        #expect(row.schedule.contains("7:00"))
    }

    // MARK: - Позначка поясу (ADR-46)

    /// Позначка з'являється рівно тоді, коли гість і заклад в різних поясах.
    @Test("позначка поясу з'являється, коли пояс закладу відрізняється від поясу пристрою")
    func timeZoneNoteAppearsWhenZonesDiffer() throws {
        let row = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1)]).first)

        #expect(row.timeZoneNote?.isEmpty == false)
    }

    /// Друга половина правила, без якої перша була б зелена й для позначки, що стоїть завжди.
    @Test("позначка поясу відсутня, коли пояси збігаються")
    func timeZoneNoteIsAbsentWhenZonesMatch() throws {
        let local = ReservationListViewStateFactory(
            formatting: FormattingContext(
                locale: Locale(identifier: "uk_UA"),
                calendar: Fixtures.calendar,
                deviceTimeZone: Self.restaurantTimeZone
            )
        )

        let row = try #require(
            try Self.rows(from: [try Self.summary(startHour: 19, id: 1)], factory: local).first
        )

        #expect(row.timeZoneNote == nil)
    }

    // MARK: - Статус

    /// Кожен доменний статус має власний заголовок і власний тон.
    ///
    /// Перевіряється попарна відмінність, а не конкретні значення: тест на рівність рядку
    /// «Активне» падав би від правки тексту, нічого при цьому не захищаючи, тоді як збіг
    /// двох статусів в одному тоні — справжній дефект, бо чип перестає розрізняти стани.
    @Test("три статуси дають три різні заголовки й три різні тони")
    func statusesMapToDistinctTitlesAndTones() throws {
        let active = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1)]).first)
        let cancelled = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 2, cancelled: true)]).first)
        let completed = try #require(
            try Self.rows(
                from: [try Self.summary(startHour: 9, id: 3)],
                now: Self.now.addingTimeInterval(48 * 3_600)
            ).first
        )

        let titles = [active.statusTitle, cancelled.statusTitle, completed.statusTitle]
        let tones = [active.statusTone, cancelled.statusTone, completed.statusTone]

        #expect(Set(titles).count == 3)
        #expect(Set(tones).count == 3)
    }

    // MARK: - Дія скасування

    /// BR-11 на рівні екрана: скасувати можна лише активне.
    /// Для решти дії **немає**, а не «є, але задизейблена» — [ТЗ, розділ 3.5](../../docs/01-Specification.md).
    @Test("дія скасування присутня лише для активного бронювання")
    func cancelActionExistsOnlyForActive() throws {
        let active = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1)]).first)
        let cancelled = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 2, cancelled: true)]).first)
        let completed = try #require(
            try Self.rows(
                from: [try Self.summary(startHour: 9, id: 3)],
                now: Self.now.addingTimeInterval(48 * 3_600)
            ).first
        )

        #expect(active.cancelTitle?.isEmpty == false)
        #expect(cancelled.cancelTitle == nil)
        #expect(completed.cancelTitle == nil)
    }

    // MARK: - Множина

    /// Українська має три форми, і всі три різні. `if count == 1` дав би дві.
    @Test("кількість гостей має три різні форми", arguments: [1, 2, 5])
    func guestCountUsesPlural(_ party: Int) throws {
        let row = try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1, party: party)]).first)

        #expect(row.guests.contains("\(party)"))
    }

    /// Порівнюється **словоформа**, а не рядок цілком.
    ///
    /// Рядки цілком різняться вже самим числом, тому `Set(forms).count == 3` було б зелене
    /// й для «1 гостей / 2 гостей / 5 гостей», тобто для повної відсутності плюралізації.
    /// Це та сама пастка хибно-зеленого, що й фікстурний пояс машини: тест міряв би те,
    /// що змінюється завжди, замість того, що має змінюватись за правилом.
    @Test("три форми множини не збігаються між собою")
    func pluralFormsDiffer() throws {
        let words = try [1, 2, 5].map { party in
            try #require(try Self.rows(from: [try Self.summary(startHour: 19, id: 1, party: party)]).first)
                .guests
                .filter { $0.isNumber == false }
        }

        #expect(Set(words).count == 3)
    }

    // MARK: - Алерт і бейдж

    /// Алерт приходить у стан ззовні й не змінює списку — [ADR-45](../../docs/03-Architecture.md).
    @Test("алерт лягає в стан, не чіпаючи рядків")
    func alertIsCarriedWithoutTouchingRows() throws {
        let summaries = [try Self.summary(startHour: 19, id: 1)]
        let alert = Self.factory.makeCancellationFailure()

        let withAlert = Self.factory.makeState(from: summaries, now: Self.now, alert: alert)
        let without = Self.factory.makeState(from: summaries, now: Self.now, alert: nil)

        let loadedWithAlert = try #require(Self.loadedValue(of: withAlert))
        let loadedWithout = try #require(Self.loadedValue(of: without))

        #expect(loadedWithAlert.alert == alert)
        #expect(loadedWithout.alert == nil)
        #expect(loadedWithAlert.sections == loadedWithout.sections)
    }

    /// Число для бейджа береться зі стану, тому дорівнює тому, що видно на екрані.
    @Test("бейдж рахує лише активні бронювання")
    func activeCountCountsActiveRowsOnly() throws {
        let summaries = [
            try Self.summary(startHour: 19, id: 1),
            try Self.summary(startHour: 20, id: 2),
            try Self.summary(startHour: 21, id: 3, cancelled: true)
        ]

        #expect(Self.factory.makeState(from: summaries, now: Self.now, alert: nil).activeCount == 2)
        #expect(Self.factory.makeState(from: [], now: Self.now, alert: nil).activeCount == 0)
    }

    /// Незнання — не нуль: під час завантаження й при відмові бейдж не має права
    /// обнулитись ([ADR-44](../../docs/03-Architecture.md)).
    @Test("завантаження й відмова не повідомляють числа взагалі")
    func loadingAndFailureReportNoCount() {
        #expect(Self.factory.makeLoading().activeCount == nil)
        #expect(Self.factory.makeFailure().activeCount == nil)
    }

    // MARK: - Допоміжне

    /// Пояс закладу. Відмінний і від поясу пристрою у фікстурі, і від поясу машини автора.
    static let restaurantTimeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt

    /// 9 червня 2026 року, 12:00 за Токіо — раніше за всі слоти тестів того самого дня.
    static let now = Date(timeIntervalSince1970: 1_780_974_000)

    static let factory = ReservationListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    static let american = ReservationListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "en_US"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    /// Зведення про бронювання на 9 червня 2026 року, з годиною за стінним часом Токіо.
    static func summary(
        startHour: Int,
        id seed: Int,
        party: Int = 2,
        cancelled: Bool = false
    ) throws -> ReservationSummary {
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

        let start = try #require(calendar.date(from: components))

        // Мить бронювання — початок слота, а не `now` тесту: BR-3 забороняє бронювати
        // минуле, а тестам потрібні й слоти, що вже минули (їх статус — `.completed`).
        // Момент **створення** до перевірок екрана стосунку не має; має лише `now`,
        // з яким рахується статус.
        let reservation = try Fixtures.reservation(
            in: restaurant,
            tableID: restaurant.tables[0].id,
            party: party,
            slot: TimeSlot(start: start, duration: try ReservationDuration(minutes: 120)),
            id: seed
        )

        return try ReservationSummary(
            reservation: cancelled ? try reservation.cancel(at: now) : reservation,
            restaurant: restaurant
        )
    }

    static func sections(
        from summaries: [ReservationSummary],
        now moment: Date = now
    ) throws -> [ReservationListViewState.RowGroup] {
        try #require(loadedValue(of: factory.makeState(from: summaries, now: moment, alert: nil))).sections
    }

    static func rows(
        from summaries: [ReservationSummary],
        now moment: Date = now,
        factory used: ReservationListViewStateFactory = factory
    ) throws -> [ReservationListViewState.Row] {
        try #require(loadedValue(of: used.makeState(from: summaries, now: moment, alert: nil)))
            .sections
            .flatMap(\.rows)
    }

    /// Розгортання стану окремим методом, бо `#require` не вміє зіставляти зі зразком,
    /// а `guard case` у кожному тесті повторював би шість рядків заради одного значення.
    static func loadedValue(of state: ReservationListViewState) -> ReservationListViewState.Loaded? {
        guard case .loaded(let loaded) = state else { return nil }
        return loaded
    }
}
