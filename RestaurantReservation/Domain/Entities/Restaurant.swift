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

    /// Створює бронювання за столиком цього закладу, **не перевіряючи правил доступності**.
    ///
    /// Повертає `nil`, якщо столик закладу не належить: дозвіл на чужий столик не видається,
    /// інакше бронювання посилалося б на пару `(ресторан, столик)`, якої не існує.
    ///
    /// Це низькорівнева фабрика. На кроці 7 над нею з'явиться `reserve`, що спершу
    /// виконує BR-3, BR-2, BR-5 і алокацію, після чого метод стане `private`,
    /// і `reserve` залишиться єдиним входом.
    func issueReservation(
        id: ReservationID,
        tableID: DiningTableID,
        party: PartySize,
        slot: TimeSlot
    ) -> Reservation? {
        guard table(with: tableID) != nil else { return nil }
        return Reservation(
            id: id,
            grant: TableGrant(restaurantID: self.id, tableID: tableID),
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
