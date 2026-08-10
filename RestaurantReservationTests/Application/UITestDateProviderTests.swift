import Foundation
import Testing
@testable import RestaurantReservation

/// Мить, на якій зупинений годинник UI-прогону.
///
/// Набір існує тому, що [ADR-49](../../docs/03-Architecture.md) називає вибір цієї миті
/// частиною перевірки, а не оформленням: невдало обрана, вона не робить UI-тест червоним —
/// вона робить сценарій неможливим, і падіння виглядає як зламаний екран, а не як
/// зламана фікстура. Число `timeIntervalSince1970` саме собою нічого не каже, тому
/// тут перевіряється рівно те, що про нього стверджує докстрінг.
@Suite("UITestDateProvider")
struct UITestDateProviderTests {
    /// Календар навмисно з явним поясом: `Calendar(identifier:)` бере пояс машини,
    /// і на машині в Києві тест був би зелений, не перевіривши нічого, — та сама пастка,
    /// яку мутаційна перевірка знайшла на кроках 4 і 13.
    private static var kyiv: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv") ?? .gmt
        return calendar
    }

    @Test("годинник зупинений на середі, 10 червня 2026 року, 17:00 за київським часом")
    func momentIsTheClaimedWallClockTime() throws {
        let components = Self.kyiv.dateComponents(
            [.year, .month, .day, .hour, .minute, .weekday],
            from: UITestDateProvider.moment
        )

        #expect(components.year == 2026)
        #expect(components.month == 6)
        #expect(components.day == 10)
        #expect(components.hour == 17)
        #expect(components.minute == 0)
        #expect(Weekday(calendarWeekday: try #require(components.weekday)) == .wednesday)
    }

    /// Форма деталей округлює початок слота **вгору** до найближчої чверті години.
    /// Мить, що стоїть рівно на чверті, лишається після округлення собою, тому слот
    /// починається саме тоді, коли годинник каже «зараз», — інакше сценарій довелося б
    /// звіряти з округленням, а не з миттю.
    @Test("мить стоїть рівно на чверті години")
    func momentSitsOnQuarterHour() {
        let minute = Self.kyiv.component(.minute, from: UITestDateProvider.moment)
        let second = Self.kyiv.component(.second, from: UITestDateProvider.moment)

        #expect(minute.isMultiple(of: 15))
        #expect(second == 0)
    }

    /// Головне, заради чого мить обрана саме такою: слот, який форма пропонує
    /// за замовчуванням, у першому закладі каталогу справді вільний.
    ///
    /// Перевіряється на **справжньому** каталозі з бандла, а не на фікстурі: зміна
    /// розкладу в `restaurants.json` — рівно той випадок, коли UI-тест почав би падати
    /// на кнопці, яка не стає активною, і причину довелося б шукати в екрані.
    @Test("слот за замовчуванням у першому закладі каталогу вільний")
    func defaultSlotIsAvailableInFirstRestaurant() async throws {
        let root = await CompositionRoot(arguments: [CompositionRoot.uiTestingArgument])
        let restaurants = try await root.getRestaurants.execute()
        let first = try #require(restaurants.first)

        let result = try await root.getAvailability.execute(
            restaurantID: first.id,
            party: try PartySize(2),
            slot: TimeSlot(
                start: UITestDateProvider.moment,
                duration: try ReservationDuration(minutes: 90)
            )
        )

        guard case .available = result else {
            Issue.record("слот за замовчуванням недоступний: \(result)")
            return
        }
    }
}
