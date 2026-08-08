import Testing
@testable import RestaurantReservation

/// Навігація рівня застосунку.
///
/// Роутер — звичайний стан, тому весь набір тут синхронний і не потребує ані View,
/// ані SwiftUI: типізований `[Route]` порівнюється як значення, і саме заради цього
/// [розділ 5](../../docs/03-Architecture.md) відмовився від `NavigationPath`.
@MainActor
@Suite("AppRouter")
struct AppRouterTests {
    @Test("на старті відкритий каталог, обидва стеки порожні")
    func initialState() {
        let router = AppRouter()

        #expect(router.selectedTab == .catalog)
        #expect(router.catalog.path.isEmpty)
        #expect(router.reservations.path.isEmpty)
    }

    // MARK: - Міжфічний перехід

    @Test("showReservation перемикає вкладку і ставить шлях")
    func showReservationSwitchesTabAndPath() {
        let router = AppRouter()
        let id = Fixtures.reservationID(1)

        router.showReservation(id)

        #expect(router.selectedTab == .reservations)
        #expect(router.reservations.path == [.details(id)])
    }

    /// Стек замінюється, а не доповнюється: інакше щойно створене бронювання лягло б поверх
    /// деталей чужого, які користувач лишив відкритими минулого разу, і кнопка «назад»
    /// повела б його в чуже минуле замість списку.
    @Test("showReservation замінює наявний стек, а не доповнює його")
    func showReservationReplacesStack() {
        let router = AppRouter()
        router.reservations.show(.details(Fixtures.reservationID(1)))
        let created = Fixtures.reservationID(2)

        router.showReservation(created)

        #expect(router.reservations.path == [.details(created)])
    }

    @Test("showReservation не чіпає стек каталогу")
    func showReservationLeavesCatalogAlone() {
        let router = AppRouter()
        router.catalog.show(.restaurantDetails(Fixtures.restaurantID(1)))

        router.showReservation(Fixtures.reservationID(1))

        #expect(router.catalog.path == [.restaurantDetails(Fixtures.restaurantID(1))])
    }

    // MARK: - Вибір вкладки

    /// Перевіряється на **кожній** вкладці, а не на одній: правило сформульоване як
    /// «повторний тап по активній», тож і триматись має на будь-якій із них.
    @Test("повторний тап по активній вкладці очищає її стек", arguments: AppTab.allCases)
    func reselectingActiveTabPopsToRoot(tab: AppTab) {
        let router = AppRouter()
        router.select(tab)
        push(into: tab, of: router)

        router.select(tab)

        #expect(router.selectedTab == tab)
        #expect(stackDepth(of: tab, in: router) == 0)
    }

    /// Половина правила, яку найлегше втратити: без умови `tab == selectedTab` стек чистився б
    /// при кожному перемиканні вкладок, і тест вище лишався б зеленим — він перевіряє лише те,
    /// що чистка **сталася**.
    ///
    /// Перевіряються обидва стеки, а не лише той, з якого йдемо. Ранній варіант цього тесту
    /// дивився тільки на покинуту вкладку — і мутація «чистити завжди» проходила крізь нього:
    /// вона чистить ту вкладку, яку **обрали**, а не ту, яку лишили.
    @Test("перемикання на іншу вкладку не чистить жодного стека", arguments: AppTab.allCases)
    func switchingTabsKeepsStack(tab: AppTab) {
        let router = AppRouter()
        router.select(tab)
        push(into: .catalog, of: router)
        push(into: .reservations, of: router)

        router.select(other(than: tab))

        #expect(router.selectedTab == other(than: tab))
        #expect(stackDepth(of: tab, in: router) == 1)
        #expect(stackDepth(of: other(than: tab), in: router) == 1)
    }

    /// Критерій кроку 15 дослівно: стек вкладки переживає перемикання **туди й назад**.
    /// Тримається на тому, що обидва дочірні роутери належать `AppRouter`, а не View вкладки:
    /// SwiftUI вільний викинути ієрархію неактивної вкладки, і разом із нею пішов би стан.
    @Test("стек вкладки переживає перехід на сусідню й назад")
    func stackSurvivesRoundTrip() {
        let router = AppRouter()
        let id = Fixtures.restaurantID(7)
        router.catalog.show(.restaurantDetails(id))

        router.select(.reservations)
        router.select(.catalog)

        #expect(router.catalog.path == [.restaurantDetails(id)])
    }

    @Test("повторний тап не чіпає стек сусідньої вкладки")
    func reselectingDoesNotTouchOtherTab() {
        let router = AppRouter()
        router.catalog.show(.restaurantDetails(Fixtures.restaurantID(1)))
        router.select(.reservations)
        router.reservations.show(.details(Fixtures.reservationID(1)))

        router.select(.reservations)

        #expect(router.reservations.path.isEmpty)
        #expect(router.catalog.path.count == 1)
    }

    // MARK: - popToRoot

    @Test("popToRoot очищає лише названу вкладку", arguments: AppTab.allCases)
    func popToRootClearsOnlyNamedTab(tab: AppTab) {
        let router = AppRouter()
        push(into: .catalog, of: router)
        push(into: .reservations, of: router)

        router.popToRoot(tab)

        #expect(stackDepth(of: tab, in: router) == 0)
        #expect(stackDepth(of: other(than: tab), in: router) == 1)
    }

    // MARK: - Хелпери

    /// Кладе у стек названої вкладки рівно один екран.
    ///
    /// Існує тому, що маршрути двох вкладок — різні типи: без нього кожен тест,
    /// параметризований по `AppTab`, розпадався б на `switch` усередині себе.
    private func push(into tab: AppTab, of router: AppRouter) {
        switch tab {
        case .catalog:
            router.catalog.show(.restaurantDetails(Fixtures.restaurantID(1)))
        case .reservations:
            router.reservations.show(.details(Fixtures.reservationID(1)))
        }
    }

    private func stackDepth(of tab: AppTab, in router: AppRouter) -> Int {
        switch tab {
        case .catalog: router.catalog.path.count
        case .reservations: router.reservations.path.count
        }
    }

    private func other(than tab: AppTab) -> AppTab {
        switch tab {
        case .catalog: .reservations
        case .reservations: .catalog
        }
    }
}
