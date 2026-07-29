import Foundation
import Testing
@testable import RestaurantReservation

/// Три ідентифікатори мають спільний контракт, тому перевіряється він, а не кожен тип окремо.
///
/// Головна властивість — те, що `RestaurantID` не можна передати туди, де очікується
/// `ReservationID`, — перевіряється компілятором: код із такою підміною не збереться.
/// Тестом це не виражається, і саме тому типи окремі, а не `typealias`.
@Suite("Ідентифікатори")
struct IdentifiersTests {
    private let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")
    private let second = UUID(uuidString: "00000000-0000-0000-0000-000000000002")

    @Test("ідентифікатор рівний іншому з тим самим UUID")
    func equalityFollowsWrappedValue() throws {
        let value = try #require(first)
        let other = try #require(second)

        #expect(RestaurantID(value) == RestaurantID(value))
        #expect(RestaurantID(value) != RestaurantID(other))
        #expect(DiningTableID(value) == DiningTableID(value))
        #expect(ReservationID(value) == ReservationID(value))
    }

    /// Ідентифікатори використовуються ключами словників — `InMemoryReservationRepository`
    /// на кроці 10 тримає `[ReservationID: Reservation]`, — тож контракт `Hashable`
    /// має виконуватись, а не просто бути оголошеним.
    @Test("ідентифікатор придатний як ключ словника")
    func usableAsDictionaryKey() throws {
        let value = try #require(first)
        let other = try #require(second)

        var storage: [ReservationID: Int] = [:]
        storage[ReservationID(value)] = 1
        storage[ReservationID(other)] = 2
        storage[ReservationID(value)] = 3

        #expect(storage.count == 2)
        #expect(storage[ReservationID(value)] == 3)
    }

    @Test("ідентифікатор віддає загорнутий UUID без змін")
    func exposesWrappedValue() throws {
        let value = try #require(first)

        #expect(RestaurantID(value).value == value)
        #expect(DiningTableID(value).value == value)
        #expect(ReservationID(value).value == value)
    }
}
