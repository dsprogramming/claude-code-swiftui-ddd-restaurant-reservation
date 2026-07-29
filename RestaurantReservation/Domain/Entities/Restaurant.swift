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

    static func == (lhs: Restaurant, rhs: Restaurant) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
