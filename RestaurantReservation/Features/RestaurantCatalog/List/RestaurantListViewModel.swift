import Observation

/// Стан і життєвий цикл екрана списку ресторанів.
///
/// Не імпортує `SwiftUI` — лише `Observation`. Межа не декоративна: тип View, який
/// просочився б сюди, зробив би цей набір тестів залежним від рендеру
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// Форматуванням не займається взагалі: будь-який рядок, який побачить користувач,
/// приходить від `RestaurantListViewStateFactory`.
@MainActor
@Observable
final class RestaurantListViewModel {
    private(set) var state: RestaurantListViewState

    /// Змінюється, коли користувач попросив повторити спробу.
    ///
    /// View тримає завантаження в `.task(id: reloadToken)`, тому повтор перезапускає
    /// **структуровану** задачу: вона скасовується разом зі зникненням екрана, як і перше
    /// завантаження. Альтернатива — `Task { }` у замиканні кнопки — пережила б екран,
    /// і саме її забороняє [розділ 8](../../../../docs/03-Architecture.md).
    private(set) var reloadToken = 0

    private let getRestaurants: any GetRestaurantsUseCase
    private let stateFactory: RestaurantListViewStateFactory
    private let dateProvider: any DateProvider
    private let router: CatalogRouter

    /// Лише присвоєння: жодного звернення до сховища, бо `init` викликається при кожній
    /// переоцінці `body` батьківської View, а завантаження має статися один раз і бути
    /// скасовуваним. Виклик фабрики тут — чиста функція без вводу-виводу: вона складає
    /// підпис індикатора, і робити це в `onAppear()` означало б показати порожній екран
    /// до першого кадру.
    init(
        getRestaurants: any GetRestaurantsUseCase,
        stateFactory: RestaurantListViewStateFactory,
        dateProvider: any DateProvider,
        router: CatalogRouter
    ) {
        self.getRestaurants = getRestaurants
        self.stateFactory = stateFactory
        self.dateProvider = dateProvider
        self.router = router
        self.state = stateFactory.makeLoading()
    }

    /// Екран з'явився — зокрема при поверненні з деталей.
    ///
    /// Перезавантаження при кожній появі навмисне: бейдж «відчинено зараз» похідний від
    /// часу, тому список, показаний годину тому, бреше рівно на межі робочих годин.
    func onAppear() async {
        await load()
    }

    /// Користувач потягнув список донизу.
    ///
    /// Робить те саме, що `onAppear()`, і це збіг сьогоднішньої поведінки, а не синонім:
    /// назви фіксують **чому** сталося завантаження, і на кроці 18 вони розійдуться —
    /// оновлення за жестом там не має права згорнути секції.
    /// Поточний стан лишається на екрані до відповіді: індикатор малює сам `.refreshable`,
    /// а підміна списку на `.loading` прибрала б із-під пальця те, що користувач тягне.
    func refresh() async {
        await load()
    }

    /// Повтор після помилки: єдиний випадок, коли екран свідомо повертається в `.loading`.
    ///
    /// Синхронний навмисно — стан має змінитися в тому ж кадрі, у якому натиснуто кнопку.
    /// Саму роботу підхопить `.task(id:)`, тому асинхронний варіант тут означав би задачу,
    /// створену повз механізм скасування SwiftUI ([ADR-37](../../../../docs/03-Architecture.md)).
    func didTapRetry() {
        state = stateFactory.makeLoading()
        reloadToken += 1
    }

    /// Навігацію ініціює ViewModel, а не View: View лише повідомляє, по якому рядку тапнули.
    func didSelectRestaurant(_ id: RestaurantID) {
        router.show(.restaurantDetails(id))
    }

    /// Після `await` стан записується лише живою задачею.
    ///
    /// Перевірка стоїть в **обох** гілках: скасування під час запиту приходить сюди або
    /// значенням, або помилкою, і без другої перевірки зниклий екран показав би стан
    /// помилки — той, який користувач уже не просив і не побачить, доки не повернеться.
    private func load() async {
        do {
            let restaurants = try await getRestaurants.execute()
            guard Task.isCancelled == false else { return }
            state = stateFactory.makeState(from: restaurants, now: dateProvider.now)
        } catch {
            guard Task.isCancelled == false else { return }
            state = stateFactory.makeFailure()
        }
    }
}
