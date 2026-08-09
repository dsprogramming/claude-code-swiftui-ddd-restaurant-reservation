import Foundation
import Observation

/// Стан і життєвий цикл екрана списку бронювань.
///
/// Не імпортує `SwiftUI` — лише `Observation` і `Foundation`. Межа не декоративна:
/// тип View, який просочився б сюди, зробив би цей набір тестів залежним від рендеру
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// Форматуванням не займається взагалі: будь-який рядок, який побачить користувач,
/// приходить від `ReservationListViewStateFactory`.
///
/// Це перший екран застосунку, що **змінює** дані, тому в ньому є те, чого немає в каталозі:
/// підтвердження перед незворотною дією, повідомлення про її відмову й перечитування списку
/// після успіху.
@MainActor
@Observable
final class ReservationListViewModel {
    private(set) var state: ReservationListViewState

    /// Змінюється, коли користувач попросив повторити невдале завантаження.
    ///
    /// View тримає завантаження в `.task(id: reloadToken)`, тому повтор перезапускає
    /// **структуровану** задачу: вона вмирає разом з екраном. Альтернатива — `Task { }`
    /// у замиканні кнопки — пережила б екран, і саме її забороняє
    /// [розділ 8](../../../../docs/03-Architecture.md).
    private(set) var reloadToken = 0

    /// Змінюється, коли користувач підтвердив скасування.
    ///
    /// Та сама техніка, що на екрані деталей закладу: кнопка діалогу не може запустити
    /// задачу сама, тому вона лише зсуває токен, а роботу робить `.task(id:)`.
    private(set) var cancellationToken = 0

    private let getReservations: any GetReservationsUseCase
    private let cancelReservation: any CancelReservationUseCase
    private let stateFactory: ReservationListViewStateFactory
    private let dateProvider: any DateProvider
    private let router: ReservationsRouter

    /// Куди повідомити кількість активних бронювань для бейджа вкладки
    /// ([ADR-44](../../../../docs/03-Architecture.md)).
    ///
    /// Замикання, а не звернення до рівня застосунку: фіча не знає ані про вкладки,
    /// ані про `AppRouter` ([ADR-34](../../../../docs/03-Architecture.md)).
    private let onActiveCountChanged: @MainActor @Sendable (Int) -> Void

    /// Останні прочитані зведення.
    ///
    /// Потрібні, щоб перебудувати стан **без** повторного читання: після невдалого
    /// скасування список має лишитись тим самим, і перечитування сховища заради показу
    /// алерта виглядало б для користувача як оновлений список, у якому нічого не змінилось.
    private var summaries: [ReservationSummary]?

    /// Кого скасовуємо. `nil` — підтвердження не було, і робота не має починатись:
    /// `.task(id:)` виконується вже при появі екрана, з нульовим токеном.
    private var pendingCancellation: ReservationID?

    private var alert: ReservationListViewState.Alert?

    /// Лише присвоєння: сховище не опитується, бо `init` викликається при кожній переоцінці
    /// `body` батьківської View. Виклик фабрики тут — чиста функція без вводу-виводу.
    init(
        getReservations: any GetReservationsUseCase,
        cancelReservation: any CancelReservationUseCase,
        stateFactory: ReservationListViewStateFactory,
        dateProvider: any DateProvider,
        router: ReservationsRouter,
        onActiveCountChanged: @escaping @MainActor @Sendable (Int) -> Void
    ) {
        self.getReservations = getReservations
        self.cancelReservation = cancelReservation
        self.stateFactory = stateFactory
        self.dateProvider = dateProvider
        self.router = router
        self.onActiveCountChanged = onActiveCountChanged
        self.state = stateFactory.makeLoading()
    }

    // MARK: - Життєвий цикл

    /// Екран з'явився — зокрема при поверненні на вкладку.
    ///
    /// Перезавантаження при кожній появі навмисне, і тут воно потрібніше, ніж у каталозі:
    /// бронювання створюють на сусідній вкладці, а статус кожного з них похідний від часу,
    /// тому список, показаний годину тому, помиляється двічі — складом і поділом на секції.
    func onAppear() async {
        await load()
    }

    /// Користувач потягнув список донизу.
    ///
    /// Поточний стан лишається на екрані до відповіді: індикатор малює сам `.refreshable`,
    /// а підміна на `.loading` згорнула б секції під пальцем.
    func refresh() async {
        await load()
    }

    /// Робота скасування, запущена підтвердженням і підхоплена `.task(id: cancellationToken)`.
    ///
    /// Успіх тягне перечитування списку: рядок мусить переїхати в історію, а зробити це
    /// з відповіді use case неможливо — вона знає лише про одне бронювання, тоді як поділ
    /// на секції залежить від усіх.
    ///
    /// Відмова списку **не** чіпає: користувач має побачити, що його дія не подіяла
    /// ([04-Testing, розділ 7](../../../../docs/04-Testing.md)). Оновлений список під
    /// повідомленням «не вдалося скасувати» виглядав би так, ніби щось усе-таки сталося.
    func performCancellation() async {
        guard let id = pendingCancellation else { return }

        do {
            _ = try await cancelReservation.execute(reservationID: id)
            guard Task.isCancelled == false else { return }

            pendingCancellation = nil
            alert = nil
            await load()
        } catch {
            guard Task.isCancelled == false else { return }

            pendingCancellation = nil
            alert = stateFactory.makeCancellationFailure()
            rebuildState()
        }
    }

    // MARK: - Інтенти

    /// Повтор після невдалого завантаження: єдиний випадок, коли екран свідомо повертається
    /// в `.loading`. Синхронний, щоб стан змінився в тому ж кадрі, у якому натиснуто кнопку
    /// ([ADR-37](../../../../docs/03-Architecture.md)).
    func didTapRetry() {
        setState(stateFactory.makeLoading())
        reloadToken += 1
    }

    /// Навігацію ініціює ViewModel, а не View: View лише повідомляє, по якому рядку тапнули.
    func didSelectReservation(_ id: ReservationID) {
        router.show(.details(id))
    }

    /// Свайп по рядку не скасовує, а питає.
    ///
    /// Стан діалогу тримає роутер: підтвердження стосується конкретного бронювання й має
    /// пережити перебудову ієрархії ([ADR-30](../../../../docs/03-Architecture.md)).
    func didRequestCancellation(_ id: ReservationID) {
        router.showConfirmation(id, from: .list)
    }

    /// Користувач підтвердив скасування саме цього бронювання.
    ///
    /// Ідентифікатор приходить параметром, а не читається з `router.sheet`: SwiftUI скидає
    /// біндинг показу до виконання дії кнопки, тому читання роутера тут залежало б від
    /// порядку, який фреймворк ніде не обіцяє.
    func didConfirmCancellation(of id: ReservationID) {
        router.dismissConfirmation(from: .list)
        pendingCancellation = id
        cancellationToken += 1
    }

    /// Бронювання, для якого зараз відкрито діалог підтвердження; `nil` — діалог закритий.
    ///
    /// Обчислювана властивість над станом роутера, а не власне поле: два джерела правди
    /// дали б стан «діалог показано, а мішені немає». Запис потрібен тому, що `.confirmationDialog`
    /// вимагає біндингу й сам скидає його при закритті свайпом чи тапом повз діалог —
    /// це і є єдиний спосіб дізнатись, що користувач передумав.
    ///
    /// Властивість тримає роутер поза View: рішення про навігацію лишається у ViewModel,
    /// а View лише проєктує біндинг ([Архітектура, розділ 5](../../../../docs/03-Architecture.md)).
    ///
    /// Чуже підтвердження — те, яке відкрили деталі, — цей екран не бачить
    /// ([ADR-47](../../../../docs/03-Architecture.md)): обидва екрани живуть у стеку
    /// одночасно, і без перевірки джерела список показав би діалог, відкритий не на ньому.
    var pendingConfirmation: ReservationID? {
        get { router.confirmation(from: .list) }
        set {
            guard let newValue else {
                router.dismissConfirmation(from: .list)
                return
            }

            router.showConfirmation(newValue, from: .list)
        }
    }

    /// Чи показувати алерт про невдале скасування.
    ///
    /// Теж обчислювана: сам текст лежить у стані, і окремий булевий прапорець поруч із ним
    /// дав би стан «показати нічого». Запис у `false` дорівнює закриттю алерта користувачем.
    var isShowingAlert: Bool {
        get { alert != nil }
        set {
            guard newValue == false else { return }
            didDismissAlert()
        }
    }

    /// Закриття алерта прибирає повідомлення й не чіпає списку.
    func didDismissAlert() {
        guard alert != nil else { return }

        alert = nil
        rebuildState()
    }

    // MARK: - Робота

    /// Після `await` стан записується лише живою задачею.
    ///
    /// Перевірка стоїть в **обох** гілках: скасування під час запиту приходить сюди або
    /// значенням, або помилкою, і без другої перевірки зниклий екран показав би стан
    /// помилки — той, який користувач уже не просив і не побачить, доки не повернеться.
    private func load() async {
        do {
            let loaded = try await getReservations.execute()
            guard Task.isCancelled == false else { return }

            summaries = loaded
            rebuildState()
        } catch {
            guard Task.isCancelled == false else { return }

            setState(stateFactory.makeFailure())
        }
    }

    private func rebuildState() {
        guard let summaries else { return }

        setState(stateFactory.makeState(from: summaries, now: dateProvider.now, alert: alert))
    }

    /// Єдина точка запису стану — і єдина, звідки йде число для бейджа.
    ///
    /// Число береться зі стану, а не рахується поруч: бейдж показує рівно те, що показує
    /// екран. `nil` означає «стан не знає числа» — під час завантаження й при відмові бейдж
    /// лишається тим, яким був, бо нуль сказав би користувачу неправду
    /// ([ADR-44](../../../../docs/03-Architecture.md)).
    private func setState(_ newState: ReservationListViewState) {
        state = newState

        if let count = newState.activeCount {
            onActiveCountChanged(count)
        }
    }
}
