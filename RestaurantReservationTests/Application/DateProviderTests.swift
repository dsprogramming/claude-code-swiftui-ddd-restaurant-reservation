import Foundation
import Testing
@testable import RestaurantReservation

@Suite("SystemDateProvider")
struct SystemDateProviderTests {
    /// Єдине правило реалізації — «повертає системний час», і перевіряється воно
    /// затиском між двома реальними читаннями годинника, а не порівнянням із конкретною датою.
    ///
    /// Будь-яка константа, зсув чи закешоване значення виходять за межі проміжку
    /// й валять тест; при цьому сам тест не залежить від того, о котрій його запустили.
    @Test("now лежить між двома читаннями системного годинника")
    func nowIsTakenFromSystemClock() {
        let before = Date()
        let now = SystemDateProvider().now
        let after = Date()

        #expect(now >= before)
        #expect(now <= after)
    }
}

@Suite("FixedDateProvider")
struct FixedDateProviderTests {
    @Test("повертає задану мить")
    func returnsGivenInstant() {
        let instant = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(FixedDateProvider(instant).now == instant)
    }

    /// Незмінність — не деталь реалізації, а причина існування дубля: тест, що спирається
    /// на час, має бути відтворюваним. Провайдер, який між двома читаннями віддав різні
    /// значення, зробив би червоний результат невідтворюваним, і саме це тут виключається.
    @Test("повторні читання дають те саме значення")
    func doesNotDrift() {
        let provider = FixedDateProvider(Date(timeIntervalSince1970: 1_800_000_000))

        let first = provider.now
        let second = provider.now

        #expect(first == second)
    }
}
