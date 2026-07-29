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
