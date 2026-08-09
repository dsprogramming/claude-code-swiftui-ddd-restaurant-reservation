import Testing
@testable import RestaurantReservation

/// Стек і модальний стан вкладки «Бронювання».
///
/// Стекова частина дзеркалить `CatalogRouterTests` і повторена свідомо: два роутери —
/// два незалежні типи, і спільної реалізації, яку можна було б перевірити один раз,
/// між ними немає. Набір, написаний лише для одного, лишив би другий без захисту рівно
/// доти, доки в нього не внесуть правку.
@MainActor
@Suite("ReservationsRouter")
struct ReservationsRouterTests {
    @Test("на старті стек порожній і нічого не показано модально")
    func startsEmpty() {
        let router = ReservationsRouter()

        #expect(router.path.isEmpty)
        #expect(router.sheet == nil)
    }

    @Test("show додає екран у кінець стека")
    func showAppends() {
        let router = ReservationsRouter()

        router.show(.details(Fixtures.reservationID(1)))
        router.show(.details(Fixtures.reservationID(2)))

        #expect(router.path == [
            .details(Fixtures.reservationID(1)),
            .details(Fixtures.reservationID(2))
        ])
    }

    @Test("pop знімає лише останній екран")
    func popRemovesLastOnly() {
        let router = ReservationsRouter()
        router.show(.details(Fixtures.reservationID(1)))
        router.show(.details(Fixtures.reservationID(2)))

        router.pop()

        #expect(router.path == [.details(Fixtures.reservationID(1))])
    }

    @Test("pop на порожньому стеку нічого не робить")
    func popOnEmptyStackIsSafe() {
        let router = ReservationsRouter()

        router.pop()

        #expect(router.path.isEmpty)
    }

    @Test("popToRoot очищає стек будь-якої глибини")
    func popToRootClearsEverything() {
        let router = ReservationsRouter()
        router.show(.details(Fixtures.reservationID(1)))
        router.show(.details(Fixtures.reservationID(2)))
        router.show(.details(Fixtures.reservationID(3)))

        router.popToRoot()

        #expect(router.path.isEmpty)
    }

    /// Підтвердження скасування несе ідентифікатор мішені, а не саме лише «показано»
    /// ([ADR-30](../../docs/03-Architecture.md)): інакше стан «діалог відкрито, а бронювання
    /// невідоме» був би представимим, і скасувати довелося б те, що трапиться під рукою.
    @Test("модальний стан несе бронювання, для якого запитано підтвердження")
    func sheetCarriesItsTarget() {
        let router = ReservationsRouter()
        let target = Fixtures.reservationID(5)

        router.sheet = .cancellationConfirmation(target, from: .list)

        #expect(router.sheet == .cancellationConfirmation(target, from: .list))
        #expect(router.sheet != .cancellationConfirmation(Fixtures.reservationID(6), from: .list))
    }

    /// Джерело — друга половина мішені ([ADR-47](../../docs/03-Architecture.md)):
    /// підтвердження запитують обидва екрани вкладки, і живуть вони в стеку одночасно.
    /// Без цієї перевірки роутер віддавав би те саме підтвердження обом, і діалог,
    /// відкритий на деталях, вважався б відкритим і на списку.
    @Test("підтвердження бачить лише той екран, який його відкрив")
    func confirmationBelongsToItsSource() {
        let router = ReservationsRouter()
        let target = Fixtures.reservationID(5)

        router.showConfirmation(target, from: .details)

        #expect(router.confirmation(from: .details) == target)
        #expect(router.confirmation(from: .list) == nil)
    }

    /// Дзеркальна половина: закриття теж належить власнику.
    /// Безумовне `sheet = nil` дало б екрану право закрити діалог, якого він не відкривав, —
    /// а біндинг показу є в обох, і SwiftUI пише в нього при кожній перебудові ієрархії.
    @Test("чужий екран не закриває підтвердження")
    func dismissingFromAnotherSourceKeepsConfirmation() {
        let router = ReservationsRouter()
        let target = Fixtures.reservationID(5)
        router.showConfirmation(target, from: .details)

        router.dismissConfirmation(from: .list)

        #expect(router.confirmation(from: .details) == target)

        router.dismissConfirmation(from: .details)

        #expect(router.sheet == nil)
    }

    @Test("модальний стан незалежний від стека")
    func sheetIsIndependentOfStack() {
        let router = ReservationsRouter()
        router.show(.details(Fixtures.reservationID(1)))

        router.sheet = .cancellationConfirmation(Fixtures.reservationID(1), from: .list)

        #expect(router.path == [.details(Fixtures.reservationID(1))])
        #expect(router.sheet != nil)
    }
}
