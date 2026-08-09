import Foundation

/// Заклад — корінь агрегату, що володіє своїми столиками.
///
/// Сутність: порівняння й хешування за `id` — [ADR-15](../../../docs/03-Architecture.md).
///
/// Інваріанти агрегату перевіряються при створенні, тому невалідного ресторану
/// не існує в жодній точці програми: список столиків непорожній, мітки унікальні.
struct Restaurant: Identifiable, Hashable, Sendable {
    let id: RestaurantID
    let name: String
    let address: Address

    /// Пояс закладу, а не пристрою: розклад заданий у стінному часі,
    /// тож «відчинено о 18:00» означає 18:00 там, де стоїть заклад.
    let timeZone: TimeZone

    let operatingHours: OperatingHours
    let tables: [DiningTable]

    /// Політика закладу, а не властивість поняття «компанія»: саме тому верхня межа
    /// живе тут, а не в інваріанті `PartySize`.
    let maxPartySize: PartySize

    init(
        id: RestaurantID,
        name: String,
        address: Address,
        timeZone: TimeZone,
        operatingHours: OperatingHours,
        tables: [DiningTable],
        maxPartySize: PartySize
    ) throws(RestaurantError) {
        guard tables.isEmpty == false else { throw .noTables }
        guard Set(tables.map(\.label)).count == tables.count else { throw .duplicateTableLabels }

        self.id = id
        self.name = name
        self.address = address
        self.timeZone = timeZone
        self.operatingHours = operatingHours
        self.tables = tables
        self.maxPartySize = maxPartySize
    }

    func table(with id: DiningTableID) -> DiningTable? {
        tables.first { $0.id == id }
    }

    /// Чи відчинений заклад у вказану мить — для бейджа «відчинено зараз».
    ///
    /// Пояс не є параметром: він належить закладу. Календар передається ззовні,
    /// бо це налаштування середовища, а не властивість ресторану.
    func isOpen(at instant: Date, calendar: Calendar) -> Bool {
        operatingHours.isOpen(at: instant, in: timeZone, calendar: calendar)
    }

    /// Розклад доби, у якій перебуває **заклад** у вказану мить; `nil` — вихідний.
    ///
    /// Питання «який у вас сьогодні розклад» не має відповіді без вибору доби, а доба
    /// в закладу своя: о 20:00 UTC у київському закладі ще 15-те, у токійському вже 16-те.
    /// Метод живе тут, а не в presentation, саме тому: інакше кожен екран, якому потрібен
    /// сьогоднішній рядок розкладу, самотужки виводив би день тижня — і найпростіший
    /// спосіб зробити це (взяти добу пристрою) дає правильну відповідь усюди, крім
    /// закладів у чужому поясі, тобто помиляється рідко й непомітно.
    ///
    /// Це **не** те саме, що `isOpen(at:)`: розклад повертається й тоді, коли заклад
    /// зараз зачинений, бо показати «сьогодні 10:00–22:00» треба о будь-якій годині.
    func hours(on instant: Date, calendar: Calendar) -> DayHours? {
        guard let weekday = weekday(on: instant, calendar: calendar) else { return nil }
        return operatingHours.hours(for: weekday)
    }

    /// День тижня, у якому перебуває **заклад** у вказану мить.
    ///
    /// Та сама причина, що й у `hours(on:)`, застосована до окремого питання: екран деталей
    /// показує весь тижневий розклад і мусить позначити в ньому сьогоднішній рядок, а «сьогодні»
    /// в закладу своє. Виводити день у presentation означало б, що найпростіший спосіб
    /// (узяти добу пристрою) дає правильну відповідь усюди, крім закладів у чужому поясі.
    ///
    /// `nil` можливий лише тоді, коли календар віддав компонент поза `1...7`, — стан,
    /// якого `Foundation` не створює, але тип системи про це не знає.
    func weekday(on instant: Date, calendar: Calendar) -> Weekday? {
        var calendar = calendar
        calendar.timeZone = timeZone

        return Weekday(calendarWeekday: calendar.component(.weekday, from: instant))
    }

    /// Створює бронювання за столиком цього закладу, не перевіряючи правил доступності.
    ///
    /// `private` навмисно: єдиний вхід — `reserve`, який спершу проганяє всі правила.
    /// Завдяки цьому `TableGrant` є не перепусткою, а **доказом**, що перевірки пройдені —
    /// саме існування гранта означає, що BR-3, BR-2, BR-5 і алокація виконані.
    private func issueReservation(
        id: ReservationID,
        table: DiningTable,
        party: PartySize,
        slot: TimeSlot
    ) -> Reservation {
        Reservation(
            id: id,
            grant: TableGrant(restaurantID: self.id, tableID: table.id),
            party: party,
            slot: slot
        )
    }

    static func == (lhs: Restaurant, rhs: Restaurant) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

extension Restaurant {
    /// Перевіряє всі правила бронювання й повертає столик, який буде виділено.
    ///
    /// Нічого не створює: використовується екраном деталей для прев'ю доступності,
    /// тому результат має збігатися з тим, що потім поверне `reserve` — інакше користувач
    /// побачив би один столик, а отримав інший.
    ///
    /// **Порядок перевірок зафіксований** і є частиною контракту, бо запит може порушувати
    /// кілька правил одразу, а користувач побачить лише першу помилку.
    /// Обраний порядок веде від найзагальнішого до найконкретнішого:
    ///
    /// 1. BR-3 — слот не в минулому; безглуздо повідомляти про зачинений заклад,
    ///    якщо дата вже минула;
    /// 2. BR-2 — компанія в межах політики закладу; це властивість запиту, а не часу;
    /// 3. BR-5 — заклад працює в цей час;
    /// 4. алокація — BR-6, BR-7, BR-9; єдина перевірка, що залежить від чужих бронювань.
    ///
    /// Три параметри передаються ззовні свідомо: `now` — бо домен не читає годинник,
    /// `existingReservations` — бо агрегат не тягне дані іншого агрегату сам,
    /// `allocation` — бо політика вибору столика змінна.
    func checkAvailability(
        party: PartySize,
        slot: TimeSlot,
        blockedBy existingReservations: [Reservation],
        using allocation: some TableAllocation,
        now: Date,
        calendar: Calendar
    ) throws(ReservationError) -> DiningTable {
        guard slot.start >= now else { throw .slotInThePast }
        guard party.value <= maxPartySize.value else { throw .partyTooLarge(max: maxPartySize.value) }
        guard operatingHours.covers(slot, in: timeZone, calendar: calendar) else { throw .restaurantClosed }

        guard
            let allocated = allocation.allocate(
                party: party,
                slot: slot,
                among: tables,
                blockedBy: existingReservations
            ),
            let table = table(with: allocated)
        else {
            throw .noTableAvailable
        }

        return table
    }

    /// Створює бронювання, якщо всі правила виконані.
    ///
    /// Реалізований **через** `checkAvailability`, а не паралельно до нього: два набори
    /// однакових перевірок неминуче розійшлися б, і прев'ю доступності почало б обіцяти те,
    /// чого бронювання не робить.
    ///
    /// Ідентифікатор передається ззовні, бо домен не викликає `UUID()`.
    ///
    /// - Important: успіх тут **не** гарантує, що столик справді вільний. Перевірка йде
    ///   на даних, прочитаних раніше, тож між нею й записом лишається вікно
    ///   (класичний check-then-act). BR-7 остаточно захищає репозиторій, атомарно
    ///   всередині свого актора — [Доменна модель, розділ 6](../../../docs/02-Domain-Model.md).
    func reserve(
        id: ReservationID,
        party: PartySize,
        slot: TimeSlot,
        blockedBy existingReservations: [Reservation],
        using allocation: some TableAllocation,
        now: Date,
        calendar: Calendar
    ) throws(ReservationError) -> Reservation {
        let table = try checkAvailability(
            party: party,
            slot: slot,
            blockedBy: existingReservations,
            using: allocation,
            now: now,
            calendar: calendar
        )
        return issueReservation(id: id, table: table, party: party, slot: slot)
    }
}

/// Дозвіл на створення бронювання за конкретним столиком конкретного закладу.
///
/// **Capability token.** Проєкт живе в одному таргеті, тому `internal` нічого не захищає
/// й `Reservation.init` був би доступний звідусіль ([ADR-12](../../../docs/03-Architecture.md)).
/// Натомість ініціалізатор цього типу `fileprivate`, отже створити грант можна лише
/// всередині `Restaurant.swift` — і бронювання неможливо сконструювати в обхід закладу.
/// Інваріант тримає компілятор, а не дисципліна.
///
/// Після міграції на SPM (крок 21) межу триматиме модуль, і техніку можна буде спростити
/// до `internal`-ініціалізатора `Reservation`.
struct TableGrant: Hashable, Sendable {
    let restaurantID: RestaurantID
    let tableID: DiningTableID

    fileprivate init(restaurantID: RestaurantID, tableID: DiningTableID) {
        self.restaurantID = restaurantID
        self.tableID = tableID
    }
}
