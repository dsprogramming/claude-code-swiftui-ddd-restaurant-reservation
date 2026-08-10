import Foundation

/// Транспортне представлення закладу.
///
/// **Окремий тип від `Restaurant` свідомо.** Доменні типи `Codable` не отримують:
/// інакше форма сховища почала б диктувати форму домену, а зміна формату файлу
/// стала б зміною доменної моделі. Ціна — ручний мапінг; вигода — незалежність шарів.
///
/// Друга, менш очевидна причина: `Codable`-ініціалізатор обходить будь-які інваріанти.
/// `Restaurant`, згенерований декодером, існував би без перевірки непорожності столиків
/// і унікальності міток — тобто саме те, що агрегат гарантує, зникло б.
struct RestaurantDTO: Decodable, Sendable {
    let id: String
    let name: String
    let address: AddressDTO
    let timeZone: String
    let operatingHours: [String: DayHoursDTO?]
    let tables: [DiningTableDTO]
    let maxPartySize: Int
}

struct AddressDTO: Decodable, Sendable {
    let street: String
    let city: String
}

struct DiningTableDTO: Decodable, Sendable {
    let id: String
    let label: String
    let seats: Int
}

/// Час у форматі `"HH:mm"` — файл каталогу редагують люди, тож читабельність важливіша
/// за зручність декодування.
struct DayHoursDTO: Decodable, Sendable {
    let open: String
    let close: String
}

// MARK: - Мапінг у домен

extension RestaurantDTO {
    /// Перетворює транспортне представлення на агрегат.
    ///
    /// Помилки не перехоплюються й не перепаковуються: невалідний JSON має завершитися
    /// помилкою, а не силувано створеним агрегатом. Порушення доменних правил
    /// (`RestaurantError`, `SeatsError`, `PartySizeError`, `TimeOfDayError`) підіймаються
    /// як є — вони не стають іншими лише тому, що дані прийшли з файлу.
    ///
    /// Правило діє без винятків — [ADR-16](../../../docs/03-Architecture.md#adr-16--помилки-формату-відокремлені-від-доменних-мапінг-доменні-не-перепаковує).
    func makeRestaurant() throws -> Restaurant {
        try Restaurant(
            id: RestaurantID(Self.uuid(from: id)),
            name: name,
            address: Address(street: address.street, city: address.city),
            timeZone: Self.timeZone(from: timeZone),
            operatingHours: Self.operatingHours(from: operatingHours),
            tables: tables.map { try $0.makeTable() },
            maxPartySize: try PartySize(maxPartySize)
        )
    }

    private static func uuid(from raw: String) throws -> UUID {
        guard let uuid = UUID(uuidString: raw) else {
            throw RestaurantCatalogError.invalidIdentifier(raw)
        }
        return uuid
    }

    private static func timeZone(from identifier: String) throws -> TimeZone {
        guard let timeZone = TimeZone(identifier: identifier) else {
            throw RestaurantCatalogError.unknownTimeZone(identifier)
        }
        return timeZone
    }

    /// Дні, відсутні у файлі, вважаються вихідними — так само як явний `null`.
    /// Це дозволяє не перелічувати сім днів там, де заклад працює три.
    private static func operatingHours(from raw: [String: DayHoursDTO?]) throws -> OperatingHours {
        var days: [Weekday: DayHours?] = [:]
        for (name, hours) in raw {
            let weekday = try Self.weekday(from: name)
            days[weekday] = try hours.map { try $0.makeDayHours() }
        }
        return OperatingHours(days: days)
    }

    private static func weekday(from name: String) throws -> Weekday {
        guard let weekday = Weekday.byLowercasedName[name.lowercased()] else {
            throw RestaurantCatalogError.unknownWeekday(name)
        }
        return weekday
    }
}

extension DiningTableDTO {
    func makeTable() throws -> DiningTable {
        guard let uuid = UUID(uuidString: id) else {
            throw RestaurantCatalogError.invalidIdentifier(id)
        }
        return DiningTable(id: DiningTableID(uuid), label: label, seats: try Seats(seats))
    }
}

extension DayHoursDTO {
    func makeDayHours() throws -> DayHours {
        DayHours(open: try Self.timeOfDay(from: open), close: try Self.timeOfDay(from: close))
    }

    /// Розбір `"HH:mm"` вручну, без `DateFormatter`: формат фіксований і не залежить
    /// від локалі, а форматер тут дав би залежність від налаштувань пристрою
    /// у місці, де її бути не повинно.
    ///
    /// Межа відповідальності проходить по тому, чи можна відповісти **не знаючи доменних
    /// правил** ([ADR-16](../../../docs/03-Architecture.md#adr-16--помилки-формату-відокремлені-від-доменних-мапінг-доменні-не-перепаковує)).
    /// `"10"` і `"abc"` не мають форми часу — це бачить парсер, і помилка його.
    /// `"25:00"` за формою бездоганне; що такої години не існує, знає лише `TimeOfDay`,
    /// тому `TimeOfDayError` підіймається як є.
    ///
    /// Обидві частини перевіряються на цифри окремо від `Int`, бо `Int` приймає знак:
    /// без цієї перевірки `"+11:00"` мовчки читалося б як 11:00, а `"-1:00"` давало б
    /// помилку діапазону від `TimeOfDay` замість помилки форми від парсера — тобто
    /// межа [ADR-16](../../../docs/03-Architecture.md#adr-16--помилки-формату-відокремлені-від-доменних-мапінг-доменні-не-перепаковує)
    /// проходила б не там, де її оголошено.
    private static func timeOfDay(from raw: String) throws -> TimeOfDay {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard
            parts.count == 2,
            parts.allSatisfy(isDecimalDigits),
            let hour = Int(parts[0]),
            let minute = Int(parts[1])
        else {
            throw RestaurantCatalogError.invalidTimeOfDay(raw)
        }

        return try TimeOfDay(hour: hour, minute: minute)
    }

    /// Порожній рядок цифрами не є: `allSatisfy` на порожній колекції істинний.
    ///
    /// Спостережуваного наслідку ця половина не має — `":30"` однаково відсіє `Int("")`, —
    /// і саме тому вона тут: без неї правило «частина складається з цифр» трималося б
    /// побічним ефектом сусідньої перевірки, а не власним твердженням.
    private static func isDecimalDigits(_ part: Substring) -> Bool {
        !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

private extension Weekday {
    /// Ключі JSON — англійські назви днів у нижньому регістрі.
    ///
    /// Таблиця живе тут, а не в `Weekday`: домен не має знати, як його значення
    /// називаються у чужому форматі. Завтра з'явиться API з числами — з'явиться інша таблиця,
    /// і `Weekday` знову не зміниться.
    static let byLowercasedName: [String: Weekday] = [
        "sunday": .sunday,
        "monday": .monday,
        "tuesday": .tuesday,
        "wednesday": .wednesday,
        "thursday": .thursday,
        "friday": .friday,
        "saturday": .saturday
    ]
}
