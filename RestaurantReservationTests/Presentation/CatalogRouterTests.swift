import Testing
@testable import RestaurantReservation

/// Стек вкладки «Ресторани».
///
/// Набір навмисно перевіряє й `pop()` на порожньому стеку: метод реалізований через
/// `popLast()`, і найпростіша «очевидна» заміна — `removeLast()` — виглядає так само,
/// але падає рівно там, де користувач швидко тапнув «назад» двічі.
@MainActor
@Suite("CatalogRouter")
struct CatalogRouterTests {
    @Test("на старті стек порожній")
    func startsEmpty() {
        #expect(CatalogRouter().path.isEmpty)
    }

    @Test("show додає екран у кінець стека")
    func showAppends() {
        let router = CatalogRouter()

        router.show(.restaurantDetails(Fixtures.restaurantID(1)))
        router.show(.restaurantDetails(Fixtures.restaurantID(2)))

        #expect(router.path == [
            .restaurantDetails(Fixtures.restaurantID(1)),
            .restaurantDetails(Fixtures.restaurantID(2))
        ])
    }

    @Test("pop знімає лише останній екран")
    func popRemovesLastOnly() {
        let router = CatalogRouter()
        router.show(.restaurantDetails(Fixtures.restaurantID(1)))
        router.show(.restaurantDetails(Fixtures.restaurantID(2)))

        router.pop()

        #expect(router.path == [.restaurantDetails(Fixtures.restaurantID(1))])
    }

    @Test("pop на порожньому стеку нічого не робить")
    func popOnEmptyStackIsSafe() {
        let router = CatalogRouter()

        router.pop()

        #expect(router.path.isEmpty)
    }

    @Test("popToRoot очищає стек будь-якої глибини")
    func popToRootClearsEverything() {
        let router = CatalogRouter()
        router.show(.restaurantDetails(Fixtures.restaurantID(1)))
        router.show(.restaurantDetails(Fixtures.restaurantID(2)))
        router.show(.restaurantDetails(Fixtures.restaurantID(3)))

        router.popToRoot()

        #expect(router.path.isEmpty)
    }
}
