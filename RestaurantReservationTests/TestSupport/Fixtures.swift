import Foundation
@testable import RestaurantReservation

/// Побудовники доменних значень для тестів.
///
/// Живуть у `TestSupport`, який лінкується лише тестовим таргетом і не потрапляє в бандл.
/// Усі значення детерміновані: жодного `UUID()` чи `Date()`, інакше тест, що впав,
/// неможливо відтворити.
enum Fixtures {
    /// Детермінований `UUID` із номера.
    ///
    /// Побудова з байтів, а не з рядка, навмисна: рядковий ініціалізатор повертає
    /// optional, і будь-який резерв на випадок `nil` мовчки ховав би помилку в самій фікстурі.
    ///
    /// Номер займає чотири молодші байти, а не один: `SequentialReservationIDGenerator`
    /// видає ідентифікатори підряд, і при однобайтовому кодуванні 256-й збігся б із нульовим —
    /// тест зіткнувся б із повтором ідентифікатора там, де перевіряє щось геть інше.
    /// Значення для номерів до 255 при цьому не змінились: старші байти для них нульові.
    static func uuid(_ seed: Int) -> UUID {
        let number = UInt32(truncatingIfNeeded: seed)
        return UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            UInt8(truncatingIfNeeded: number >> 24),
            UInt8(truncatingIfNeeded: number >> 16),
            UInt8(truncatingIfNeeded: number >> 8),
            UInt8(truncatingIfNeeded: number)
        ))
    }

    /// Календар із поясом, свідомо відмінним від поясів, що фігурують у тестах.
    ///
    /// Календар передається доменним методам як налаштування середовища, і його пояс
    /// **не** має впливати на результат: розклад рахується в поясі закладу.
    /// Якби тут стояв `Calendar(identifier: .gregorian)`, він узяв би пояс машини —
    /// і на машині в Києві тест «рахується в поясі ресторану» проходив би навіть тоді,
    /// коли код бере пояс із календаря. Такий тест зелений з неправильної причини
    /// й червоніє лише в колеги з іншого поясу.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }

    /// Пояс «пристрою» для `FormattingContext` — той, у якому нібито дивиться користувач.
    ///
    /// Відмінний і від `.gmt`, у якому стоять заклади фікстур, і від поясу машини автора:
    /// позначка «за часом закладу» ([ADR-46](../../../docs/03-Architecture.md)) похідна
    /// від **пари** поясів, тому збіг будь-якого з них із поясом машини зробив би тест
    /// зеленим із неправильної причини. Та сама помилка вже траплялась на кроках 4 і 13.
    static let deviceTimeZone = TimeZone(identifier: "America/New_York") ?? .gmt

    /// Календар, прив'язаний до конкретного поясу, — для побудови й розбору дат у тесті,
    /// коли потрібен саме цей пояс, а не «якийсь».
    static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func tableID(_ seed: Int) -> DiningTableID {
        DiningTableID(uuid(seed))
    }

    static func restaurantID(_ seed: Int) -> RestaurantID {
        RestaurantID(uuid(seed))
    }

    static func reservationID(_ seed: Int) -> ReservationID {
        ReservationID(uuid(seed))
    }

    static func table(_ label: String, seats: Int, id seed: Int = 1) throws -> DiningTable {
        DiningTable(id: tableID(seed), label: label, seats: try Seats(seats))
    }

    /// Однаковий розклад на всі дні тижня: тести накриття цілять у логіку інтервалів,
    /// а не в арифметику календаря, тож конкретний день має бути неважливим.
    static func operatingHours(open openHour: Int, close closeHour: Int) throws -> OperatingHours {
        let hours = DayHours(
            open: try TimeOfDay(hour: openHour, minute: 0),
            close: try TimeOfDay(hour: closeHour, minute: 0)
        )
        return OperatingHours(days: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, hours as DayHours?) }))
    }

    /// Слот, побудований від довільної фіксованої точки: години тут — зміщення,
    /// а не стінний час, бо перевірки перетину є чистою арифметикою над `Date`.
    static func slot(fromHour hour: Int, minutes: Int = 120) throws -> TimeSlot {
        TimeSlot(
            start: Date(timeIntervalSince1970: TimeInterval(hour * 3_600)),
            duration: try ReservationDuration(minutes: minutes)
        )
    }

    /// Бронювання можна створити лише через `Restaurant.reserve` — грант не існує
    /// поза `Restaurant.swift`, а `reserve` є його єдиним джерелом.
    ///
    /// Щоб отримати бронювання на **конкретний** столик, підставляється `FixedTableAllocation`:
    /// звичайна політика обрала б столик сама, і тест не міг би задати вихідні умови.
    /// Це і є користь від того, що політика — параметр, а не зашита функція.
    ///
    /// `now` за замовчуванням дорівнює початку слота: BR-3 вимагає, щоб слот не був у минулому,
    /// а рівність — допустима межа.
    static func reservation(
        in restaurant: Restaurant,
        tableID: DiningTableID,
        party: Int = 2,
        slot: TimeSlot,
        now: Date? = nil,
        id seed: Int = 1
    ) throws -> Reservation {
        try restaurant.reserve(
            id: reservationID(seed),
            party: try PartySize(party),
            slot: slot,
            blockedBy: [],
            using: FixedTableAllocation(tableID: tableID),
            now: now ?? slot.start,
            calendar: calendar
        )
    }

    /// Зведення про бронювання — вхід усіх тестів екрана бронювань.
    ///
    /// Будується через `Restaurant.reserve`, як і саме бронювання: підробити зведення
    /// в обхід перевірок неможливо, бо його ініціалізатор звіряє заклад і столик.
    ///
    /// - Parameter cancelledAt: мить скасування; `nil` — бронювання не скасовували.
    ///   Скасування робить домен, а не підміна поля: правило «скасувати можна лише активне»
    ///   має діяти й у фікстурі, інакше тест побудував би стан, неможливий у застосунку.
    static func summary(
        in restaurant: Restaurant,
        slot: TimeSlot,
        party: Int = 2,
        cancelledAt: Date? = nil,
        id seed: Int = 1
    ) throws -> ReservationSummary {
        let booked = try reservation(
            in: restaurant,
            tableID: restaurant.tables[0].id,
            party: party,
            slot: slot,
            id: seed
        )

        return try ReservationSummary(
            reservation: try cancelledAt.map { try booked.cancel(at: $0) } ?? booked,
            restaurant: restaurant
        )
    }

    /// Деталі бронювання — вхід усіх тестів однойменного екрана.
    ///
    /// Будуються з того самого зведення, що й рядок списку ([ADR-22](../../../docs/03-Architecture.md)):
    /// власного набору полів у `ReservationDetails` немає, тому й фікстура не має другого
    /// способу його зібрати.
    static func details(
        in restaurant: Restaurant,
        slot: TimeSlot,
        party: Int = 2,
        cancelledAt: Date? = nil,
        id seed: Int = 1
    ) throws -> ReservationDetails {
        let summary = try summary(
            in: restaurant,
            slot: slot,
            party: party,
            cancelledAt: cancelledAt,
            id: seed
        )

        return try ReservationDetails(reservation: summary.reservation, restaurant: restaurant)
    }

    static func restaurant(
        id seed: Int = 1,
        name: String = "Тест",
        address: Address = Address(street: "Хрещатик, 1", city: "Київ"),
        timeZone: TimeZone = .gmt,
        hours: OperatingHours? = nil,
        tables: [DiningTable],
        maxPartySize: Int = 10
    ) throws -> Restaurant {
        try Restaurant(
            id: restaurantID(seed),
            name: name,
            address: address,
            timeZone: timeZone,
            operatingHours: hours ?? (try operatingHours(open: 10, close: 22)),
            tables: tables,
            maxPartySize: try PartySize(maxPartySize)
        )
    }
}

/// Помилка самої фікстури, а не предметної області: означає, що тест зібрано неправильно.
enum FixtureError: Error {
    case tableNotInRestaurant
    case notFound
}
