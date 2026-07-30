import Foundation
import Testing
@testable import RestaurantReservation

@Suite("JSONRestaurantRepository")
struct JSONRestaurantRepositoryTests {
    // MARK: - Сідовий файл

    /// Критерій кроку: **усі** заклади з файлу перетворюються на валідні агрегати.
    /// Якщо сід колись поповнять невалідним записом, це помітить збірка, а не користувач.
    @Test("сідовий каталог повністю перетворюється на агрегати")
    func bundledCatalogLoads() async throws {
        let repository = JSONRestaurantRepository.bundled()

        let restaurants = try await repository.allRestaurants()

        #expect(restaurants.count == 4)
        #expect(restaurants.allSatisfy { $0.tables.isEmpty == false })
        #expect(restaurants.contains { $0.timeZone.identifier == "Europe/Warsaw" })
    }

    /// Сід зобов'язаний містити обидва нетривіальні випадки розкладу — інакше вручну
    /// перевірити overnight і вихідний на екрані буде ніде.
    @Test("сід містить overnight-розклад і заклад із вихідним днем")
    func seedCoversScheduleEdgeCases() async throws {
        let repository = JSONRestaurantRepository.bundled()

        let restaurants = try await repository.allRestaurants()

        let hasOvernight = restaurants.contains { restaurant in
            Weekday.allCases.contains { restaurant.operatingHours.hours(for: $0)?.isOvernight == true }
        }
        let hasDayOff = restaurants.contains { restaurant in
            Weekday.allCases.contains { restaurant.operatingHours.hours(for: $0) == nil }
        }

        #expect(hasOvernight)
        #expect(hasDayOff)
    }

    // MARK: - Мапінг

    @Test("коректний JSON перетворюється на агрегат зі збереженням даних")
    func decodesValidJSON() async throws {
        let repository = Self.repository(json: Self.validJSON)

        let restaurants = try await repository.allRestaurants()
        let restaurant = try #require(restaurants.first)

        #expect(restaurant.name == "Тест")
        #expect(restaurant.address.city == "Київ")
        #expect(restaurant.timeZone.identifier == "Europe/Kyiv")
        #expect(restaurant.maxPartySize.value == 10)
        #expect(restaurant.tables.map(\.label) == ["T1", "T2"])
        #expect(restaurant.tables.map(\.seats.value) == [2, 4])
        #expect(restaurant.operatingHours.hours(for: .monday)?.open.hour == 11)
        #expect(restaurant.operatingHours.hours(for: .tuesday) == nil, "явний null — вихідний")
        #expect(restaurant.operatingHours.hours(for: .sunday) == nil, "відсутній ключ — теж вихідний")
    }

    // MARK: - Невалідні дані

    /// Три випадки з плану. Усі троє — порушення **доменних** інваріантів, тому й помилки
    /// доменні: мапінг не перепаковує їх у власні. «0 столиків» лишається порушенням
    /// інваріанта агрегату незалежно від того, звідки прийшли дані.
    @Test("заклад без столиків не створюється")
    func rejectsRestaurantWithoutTables() async {
        let repository = Self.repository(json: Self.json(tables: "[]"))

        await #expect(throws: RestaurantError.noTables) {
            try await repository.allRestaurants()
        }
    }

    @Test("дублікат мітки столика не створюється")
    func rejectsDuplicateLabels() async {
        let tables = """
        [{ "id": "\(Self.tableID1)", "label": "T1", "seats": 2 },
         { "id": "\(Self.tableID2)", "label": "T1", "seats": 4 }]
        """
        let repository = Self.repository(json: Self.json(tables: tables))

        await #expect(throws: RestaurantError.duplicateTableLabels) {
            try await repository.allRestaurants()
        }
    }

    @Test("столик без місць не створюється")
    func rejectsZeroSeats() async {
        let tables = """
        [{ "id": "\(Self.tableID1)", "label": "T1", "seats": 0 }]
        """
        let repository = Self.repository(json: Self.json(tables: tables))

        await #expect(throws: SeatsError.notPositive) {
            try await repository.allRestaurants()
        }
    }

    @Test("невідомий часовий пояс не приймається")
    func rejectsUnknownTimeZone() async {
        let repository = Self.repository(json: Self.json(timeZone: "Europe/Atlantis"))

        await #expect(throws: RestaurantCatalogError.unknownTimeZone("Europe/Atlantis")) {
            try await repository.allRestaurants()
        }
    }

    @Test("некоректний час у розкладі не приймається", arguments: ["25:00", "10:70", "10", "abc"])
    func rejectsInvalidTime(_ raw: String) async {
        let repository = Self.repository(json: Self.json(mondayOpen: raw))

        await #expect(throws: RestaurantCatalogError.invalidTimeOfDay(raw)) {
            try await repository.allRestaurants()
        }
    }

    @Test("невідомий день тижня не приймається")
    func rejectsUnknownWeekday() async {
        let repository = Self.repository(json: Self.json(mondayKey: "moonday"))

        await #expect(throws: RestaurantCatalogError.unknownWeekday("moonday")) {
            try await repository.allRestaurants()
        }
    }

    @Test("некоректний ідентифікатор не приймається")
    func rejectsInvalidIdentifier() async {
        let repository = Self.repository(json: Self.json(restaurantID: "не-uuid"))

        await #expect(throws: RestaurantCatalogError.invalidIdentifier("не-uuid")) {
            try await repository.allRestaurants()
        }
    }

    /// Тестовий бандл свідомо не містить каталогу — саме тому він тут і використовується:
    /// це найдешевший спосіб відтворити ситуацію «ресурс зник через помилку конфігурації».
    @Test("відсутній ресурс дає помилку, а не падіння")
    func missingResourceThrows() async {
        let repository = JSONRestaurantRepository.bundled(in: Bundle(for: BundleToken.self))

        await #expect(throws: RestaurantCatalogError.resourceMissing(name: "restaurants.json")) {
            try await repository.allRestaurants()
        }
    }

    // MARK: - Кеш і пошук

    /// «Декодує один раз і кешує» — вимога кроку. Перевіряється лічильником звернень
    /// до джерела, а не швидкістю: вимірювання часу зробило б тест флакі.
    @Test("файл читається один раз попри кілька звернень")
    func decodesOnlyOnce() async throws {
        let counter = CallCounter()
        let repository = JSONRestaurantRepository {
            counter.increment()
            return Data(Self.validJSON.utf8)
        }

        _ = try await repository.allRestaurants()
        _ = try await repository.allRestaurants()
        _ = try await repository.restaurant(with: RestaurantID(try #require(UUID(uuidString: Self.restaurantID))))

        #expect(counter.value == 1)
    }

    @Test("заклад знаходиться за ідентифікатором")
    func findsByIdentifier() async throws {
        let repository = Self.repository(json: Self.validJSON)
        let id = RestaurantID(try #require(UUID(uuidString: Self.restaurantID)))

        let restaurant = try await repository.restaurant(with: id)

        #expect(restaurant.id == id)
    }

    @Test("невідомий ідентифікатор дає notFound")
    func unknownIdentifierThrows() async {
        let repository = Self.repository(json: Self.validJSON)

        await #expect(throws: ReservationRepositoryError.notFound) {
            try await repository.restaurant(with: Fixtures.restaurantID(99))
        }
    }

    // MARK: - Фікстури

    private static let restaurantID = "8A1F0C10-0000-4000-8000-0000000000FF"
    private static let tableID1 = "8A1F0C10-0001-4000-8000-0000000000F1"
    private static let tableID2 = "8A1F0C10-0001-4000-8000-0000000000F2"

    private static func repository(json: String) -> JSONRestaurantRepository {
        JSONRestaurantRepository { Data(json.utf8) }
    }

    private static var validJSON: String { json() }

    /// Один шаблон із точками підміни: кожен негативний тест змінює рівно одне поле,
    /// тому зрозуміло, що саме він перевіряє.
    private static func json(
        restaurantID: String = restaurantID,
        timeZone: String = "Europe/Kyiv",
        mondayKey: String = "monday",
        mondayOpen: String = "11:00",
        tables: String = """
        [{ "id": "\(tableID1)", "label": "T1", "seats": 2 },
         { "id": "\(tableID2)", "label": "T2", "seats": 4 }]
        """
    ) -> String {
        """
        [{
          "id": "\(restaurantID)",
          "name": "Тест",
          "address": { "street": "Хрещатик, 1", "city": "Київ" },
          "timeZone": "\(timeZone)",
          "maxPartySize": 10,
          "operatingHours": {
            "\(mondayKey)": { "open": "\(mondayOpen)", "close": "22:00" },
            "tuesday": null
          },
          "tables": \(tables)
        }]
        """
    }
}

/// Прив'язка до **тестового** бандла. Каталог закладів лежить у бандлі застосунку,
/// тож `Bundle(for:)` тут дає гарантовано порожнє місце — і саме це потрібно тесту
/// на відсутній ресурс.
private final class BundleToken {}

/// Лічильник звернень до джерела даних.
private final class CallCounter: @unchecked Sendable {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}
