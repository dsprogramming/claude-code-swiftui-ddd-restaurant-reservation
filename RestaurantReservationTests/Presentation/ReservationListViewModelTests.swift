import Foundation
import Synchronization
import Testing
@testable import RestaurantReservation

/// Переходи станів екрана списку бронювань — без View і без SwiftUI.
///
/// `ViewState` — `Equatable`, тому більшість перевірок зводиться до порівняння значень.
/// Саме заради цього стан несе готові рядки, а не доменні об'єкти
/// ([Архітектура, розділ 4](../../docs/03-Architecture.md)), і саме тому правило
/// «після невдалого скасування список не змінився» перевіряється одним порівнянням.
@MainActor
@Suite("ReservationListViewModel")
struct ReservationListViewModelTests {
    // MARK: - Життєвий цикл

    /// В `init` немає роботи: сховище не опитується, доки екран не з'явився.
    /// Інакше кожна переоцінка `body` батьківської View тягла б за собою запит.
    @Test("на старті — завантаження, жодного звернення до сховища")
    func initialStateIsLoading() throws {
        let stub = GetReservationsUseCaseStub(summaries: [try Self.active()])

        let viewModel = Self.makeViewModel(stub)

        #expect(viewModel.state == Self.factory.makeLoading())
        #expect(stub.callCount == 0)
    }

    @Test("успішне завантаження розкладає бронювання по секціях")
    func successfulLoadShowsSections() async throws {
        let stub = GetReservationsUseCaseStub(
            summaries: [try Self.active(id: 1), try Self.cancelled(id: 2)]
        )
        let viewModel = Self.makeViewModel(stub)

        await viewModel.onAppear()

        let loaded = try #require(Self.loadedValue(of: viewModel.state))
        #expect(loaded.sections.map(\.kind) == [.active, .history])
        #expect(stub.callCount == 1)
    }

    /// Порожній результат — `.empty`, а не `.loaded([])`: різницю видно лише тут,
    /// бо обидва варіанти малюють список без жодного рядка.
    @Test("порожнє сховище дає порожній стан")
    func emptyStorageGivesEmptyState() async {
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(summaries: []))

        await viewModel.onAppear()

        guard case .empty = viewModel.state else {
            Issue.record("очікувався .empty, отримано \(viewModel.state)")
            return
        }
    }

    @Test("помилка сховища дає стан із дією повтору")
    func failureShowsRetry() async {
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(failingWith: .unavailable))

        await viewModel.onAppear()

        #expect(viewModel.state == Self.factory.makeFailure())
    }

    // MARK: - Повтор і оновлення

    /// Повтор проходить через `.loading` **синхронно**, у тому ж кадрі, у якому натиснуто
    /// кнопку: інакше другий тап виглядав би як відсутність реакції на перший.
    @Test("повтор повертає стан у завантаження й перезапитує сховище")
    func retryReturnsToLoadingAndReloads() async throws {
        let stub = GetReservationsUseCaseStub(failingWith: .unavailable)
        let viewModel = Self.makeViewModel(stub)
        await viewModel.onAppear()
        let tokenBeforeRetry = viewModel.reloadToken

        viewModel.didTapRetry()

        #expect(viewModel.state == Self.factory.makeLoading())
        #expect(viewModel.reloadToken != tokenBeforeRetry)

        stub.fail(with: nil)
        stub.replace(with: [try Self.active()])
        await viewModel.onAppear()

        #expect(stub.callCount == 2)
        #expect(Self.loadedValue(of: viewModel.state) != nil)
    }

    /// Оновлення жестом не прибирає список з-під пальця.
    ///
    /// Спостерігач заглядає в стан у мить, коли запит ще триває: без нього обидві реалізації
    /// лишають після себе однаковий кінцевий стан, і правило було б неперевірним.
    @Test("оновлення жестом лишає поточний список на екрані")
    func refreshKeepsContentOnScreen() async throws {
        let box = ViewModelBox()
        let observed = Mutex<[ReservationListViewState]>([])
        let stub = GetReservationsUseCaseStub(summaries: [try Self.active()]) { _ in
            guard let state = box.viewModel?.state else { return }
            observed.withLock { $0.append(state) }
        }
        let viewModel = Self.makeViewModel(stub)
        box.viewModel = viewModel

        await viewModel.onAppear()
        let loadedState = viewModel.state
        await viewModel.refresh()

        #expect(observed.withLock { $0 } == [Self.factory.makeLoading(), loadedState])
        #expect(loadedState != Self.factory.makeLoading())
    }

    // MARK: - Навігація

    @Test("тап по рядку кладе в стек деталі саме цього бронювання")
    func selectingRowPushesDetails() {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(), router: router)
        let id = Fixtures.reservationID(7)

        viewModel.didSelectReservation(id)

        #expect(router.path == [.details(id)])
    }

    // MARK: - Скасування

    /// Свайп не скасовує, а питає: скасування незворотне, тому між жестом і дією стоїть
    /// підтвердження ([ADR-30](../../docs/03-Architecture.md)).
    @Test("свайп просить підтвердження саме для того бронювання, по якому свайпнули")
    func swipeAsksConfirmationForThatReservation() {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(), router: router)
        let id = Fixtures.reservationID(7)

        viewModel.didRequestCancellation(id)

        #expect(router.sheet == .cancellationConfirmation(id, from: .list))
        // Сам жест нічого не скасовує: доти, доки користувач не підтвердив, робота не почалась.
        #expect(viewModel.state == Self.factory.makeLoading())
    }

    /// Повний шлях: підтвердження → скасування → перезавантаження → бронювання в історії.
    @Test("підтвердження скасовує саме те бронювання й перечитує список")
    func confirmingCancellationCancelsAndReloads() async throws {
        let router = ReservationsRouter()
        let active = try Self.active()
        let cancelled = try Self.cancelled()
        let reservations = GetReservationsUseCaseStub(summaries: [active])
        // Побічна дія повторює те, що в застосунку робить сховище: наступне читання
        // повертає вже скасоване бронювання. Без неї «переїхало в історію» неперевірне.
        let cancel = CancelReservationUseCaseStub(outcome: .cancelled(cancelled.reservation)) { _ in
            reservations.replace(with: [cancelled])
        }
        let viewModel = Self.makeViewModel(reservations, cancel: cancel, router: router)
        await viewModel.onAppear()
        // Діалог справді відкритий до підтвердження: без цього рядка перевірка
        // «діалог закрився» була б зелена й для реалізації, що його не закриває, —
        // роутер і так починає життя з порожнім `sheet`.
        viewModel.didRequestCancellation(active.id)
        #expect(router.sheet != nil)

        viewModel.didConfirmCancellation(of: active.id)
        await viewModel.performCancellation()

        #expect(cancel.cancelledIDs == [active.id])
        #expect(router.sheet == nil)
        let loaded = try #require(Self.loadedValue(of: viewModel.state))
        #expect(loaded.sections.map(\.kind) == [.history])
        #expect(loaded.alert == nil)
        #expect(reservations.callCount == 2)
    }

    /// [04-Testing, розділ 7](../../docs/04-Testing.md): показано алерт, **список не змінився**.
    ///
    /// Друга половина важливіша за першу: перезавантаження після відмови приховало б
    /// від користувача те, що його дія не подіяла, — список виглядав би оновленим.
    @Test("невдале скасування показує алерт і лишає список недоторканим")
    func failedCancellationShowsAlertAndKeepsList() async throws {
        let active = try Self.active()
        let reservations = GetReservationsUseCaseStub(summaries: [active])
        let cancel = CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        let viewModel = Self.makeViewModel(reservations, cancel: cancel)
        await viewModel.onAppear()
        let sectionsBefore = try #require(Self.loadedValue(of: viewModel.state)).sections

        viewModel.didConfirmCancellation(of: active.id)
        await viewModel.performCancellation()

        let loaded = try #require(Self.loadedValue(of: viewModel.state))
        #expect(loaded.alert == Self.factory.makeCancellationFailure())
        #expect(loaded.sections == sectionsBefore)
        #expect(reservations.callCount == 1)
    }

    @Test("закриття алерта прибирає його зі стану, не чіпаючи списку")
    func dismissingAlertClearsItOnly() async throws {
        let active = try Self.active()
        let reservations = GetReservationsUseCaseStub(summaries: [active])
        let viewModel = Self.makeViewModel(
            reservations,
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()
        let sectionsBefore = try #require(Self.loadedValue(of: viewModel.state)).sections
        viewModel.didConfirmCancellation(of: active.id)
        await viewModel.performCancellation()

        viewModel.didDismissAlert()

        let loaded = try #require(Self.loadedValue(of: viewModel.state))
        #expect(loaded.alert == nil)
        #expect(loaded.sections == sectionsBefore)
    }

    /// `.task(id:)` виконується вже при появі екрана, з нульовим токеном і без наміру
    /// скасовувати. Без цієї перевірки перший же показ списку скасовував би бронювання.
    @Test("робота скасування без підтвердження не починається")
    func cancellationWithoutConfirmationDoesNothing() async throws {
        let cancel = CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        let viewModel = Self.makeViewModel(
            GetReservationsUseCaseStub(summaries: [try Self.active()]),
            cancel: cancel
        )
        await viewModel.onAppear()

        await viewModel.performCancellation()

        #expect(cancel.cancelledIDs.isEmpty)
        #expect(try #require(Self.loadedValue(of: viewModel.state)).alert == nil)
    }

    // MARK: - Адаптери біндингів

    /// `pendingConfirmation` — не гетер без логіки, а єдине джерело правди про те,
    /// для кого відкрито діалог: воно читає стан роутера, а не власне поле.
    @Test("властивість підтвердження показує бронювання з роутера")
    func pendingConfirmationReadsRouter() {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(), router: router)
        let id = Fixtures.reservationID(7)

        #expect(viewModel.pendingConfirmation == nil)
        viewModel.didRequestCancellation(id)

        #expect(viewModel.pendingConfirmation == id)
    }

    /// Підтвердження, відкрите екраном деталей, цей екран своїм не бачить
    /// ([ADR-47](../../docs/03-Architecture.md)): обидва живуть у стеку одночасно, і без
    /// перевірки джерела список показав би діалог, якого на ньому не викликали.
    @Test("чуже підтвердження список не бачить і не закриває")
    func foreignConfirmationIsInvisible() {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(), router: router)
        let id = Fixtures.reservationID(7)
        router.showConfirmation(id, from: .details)

        #expect(viewModel.pendingConfirmation == nil)

        viewModel.pendingConfirmation = nil

        #expect(router.confirmation(from: .details) == id)
    }

    /// Запис `nil` — це те, як SwiftUI повідомляє, що користувач закрив діалог, не обравши
    /// нічого: свайпом або тапом повз нього. Без цього шляху роутер лишався б із відкритим
    /// діалогом назавжди, і наступний свайп по рядку не показав би нічого.
    @Test("закриття діалога повз кнопки очищає стан роутера")
    func dismissingConfirmationClearsRouter() {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(), router: router)
        viewModel.didRequestCancellation(Fixtures.reservationID(7))

        viewModel.pendingConfirmation = nil

        #expect(router.sheet == nil)
        #expect(viewModel.pendingConfirmation == nil)
    }

    /// `isShowingAlert` перекладає опційний текст у булеве «показано», якого вимагає `.alert`.
    /// Запис `true` ігнорується навмисно: показати алерт без тексту неможливо, і мовчазне
    /// «показано» дало б порожнє вікно замість повідомлення.
    @Test("закриття алерта через біндинг прибирає його, а спроба показати без тексту — ні")
    func alertBindingOnlyDismisses() async throws {
        let active = try Self.active()
        let viewModel = Self.makeViewModel(
            GetReservationsUseCaseStub(summaries: [active]),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()

        #expect(viewModel.isShowingAlert == false)
        viewModel.isShowingAlert = true
        #expect(viewModel.isShowingAlert == false)

        viewModel.didConfirmCancellation(of: active.id)
        await viewModel.performCancellation()
        #expect(viewModel.isShowingAlert)

        viewModel.isShowingAlert = false

        #expect(viewModel.isShowingAlert == false)
        #expect(try #require(Self.loadedValue(of: viewModel.state)).alert == nil)
    }

    // MARK: - Скасування задачі

    /// Відповідь, що прийшла після зникнення екрана, нікуди не записується.
    ///
    /// Задача створюється й скасовується без жодного `await` між цими рядками, тому її тіло
    /// гарантовано ще не починалось: воно потребує головного актора, який тест не відпускав.
    @Test("скасована задача стан не змінює")
    func cancelledTaskDoesNotWriteState() async throws {
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(summaries: [try Self.active()]))

        let task = Task { await viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(viewModel.state == Self.factory.makeLoading())
    }

    /// Друга перевірка — у гілці `catch`: скасування приходить сюди або значенням,
    /// або помилкою, і без неї зниклий екран показав би стан помилки, якої користувач
    /// уже не просив.
    @Test("скасована задача не пише навіть помилку")
    func cancelledTaskDoesNotWriteFailure() async {
        let viewModel = Self.makeViewModel(GetReservationsUseCaseStub(failingWith: .unavailable))

        let task = Task { await viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(viewModel.state == Self.factory.makeLoading())
    }

    /// Те саме правило в роботі скасування: після зникнення екрана ані алерт,
    /// ані перезавантажений список нікуди не пишуться.
    ///
    /// Дзеркального тесту на **успішну** гілку тут немає свідомо, на відміну від екрана
    /// деталей. Мутаційна перевірка [кроку 19](../../docs/05-Development-Plan.md) показала,
    /// що зняття `Task.isCancelled` після вдалого скасування в цьому екрані спостережуваного
    /// наслідку не має: усе, що той `guard` захищає, або ідемпотентне (`alert = nil`), або ще
    /// раз перевіряється всередині `load()` після її власного `await`. Написаний тест був
    /// зелений і для мутанта, тобто не доводив нічого, — і тому прибраний.
    @Test("скасована задача скасування стан не змінює")
    func cancelledCancellationTaskDoesNotWriteState() async throws {
        let active = try Self.active()
        let viewModel = Self.makeViewModel(
            GetReservationsUseCaseStub(summaries: [active]),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()
        let stateBefore = viewModel.state
        viewModel.didConfirmCancellation(of: active.id)

        let task = Task { await viewModel.performCancellation() }
        task.cancel()
        await task.value

        #expect(viewModel.state == stateBefore)
    }

    // MARK: - Бейдж вкладки

    /// Число для бейджа приходить від екрана замиканням — [ADR-44](../../docs/03-Architecture.md).
    @Test("після завантаження екран повідомляє кількість активних")
    func loadReportsActiveCount() async throws {
        let counts = Mutex<[Int]>([])
        let viewModel = Self.makeViewModel(
            GetReservationsUseCaseStub(summaries: [
                try Self.active(id: 1),
                try Self.active(id: 2, hour: 6),
                try Self.cancelled(id: 3)
            ]),
            onActiveCountChanged: { count in counts.withLock { $0.append(count) } }
        )

        await viewModel.onAppear()

        #expect(counts.withLock { $0 } == [2])
    }

    /// Невдале завантаження бейджа не чіпає: нуль означав би «бронювань немає»,
    /// а насправді невідомо ([ADR-44](../../docs/03-Architecture.md)).
    @Test("невдале завантаження не повідомляє числа взагалі")
    func failedLoadReportsNothing() async {
        let counts = Mutex<[Int]>([])
        let viewModel = Self.makeViewModel(
            GetReservationsUseCaseStub(failingWith: .unavailable),
            onActiveCountChanged: { count in counts.withLock { $0.append(count) } }
        )

        await viewModel.onAppear()

        #expect(counts.withLock { $0 }.isEmpty)
    }

    // MARK: - Побудова

    /// Спостерігач стаба не може отримати ViewModel параметром: стаб створюється раніше
    /// за неї. Бокс замикає коло, лишаючись локальним для одного тесту.
    @MainActor
    private final class ViewModelBox {
        var viewModel: ReservationListViewModel?
    }

    /// Пояс закладу у фікстурах — `.gmt`, пояс пристрою — третій, тож позначка
    /// «за часом закладу» в цих тестах присутня. Перевіряють її тести фабрики;
    /// тут важливо лише, щоб пояс не збігався з поясом машини.
    static let factory = ReservationListViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    /// Мить, від якої рахуються статуси: раніша за всі слоти фікстур.
    static let now = Date(timeIntervalSince1970: 0)

    private static func makeViewModel(
        _ getReservations: GetReservationsUseCaseStub,
        cancel: CancelReservationUseCaseStub = CancelReservationUseCaseStub(outcome: .failure(.unavailable)),
        router: ReservationsRouter = ReservationsRouter(),
        onActiveCountChanged: @escaping @MainActor @Sendable (Int) -> Void = { _ in }
    ) -> ReservationListViewModel {
        ReservationListViewModel(
            getReservations: getReservations,
            cancelReservation: cancel,
            stateFactory: factory,
            dateProvider: FixedDateProvider(now),
            router: router,
            onActiveCountChanged: onActiveCountChanged
        )
    }

    private static func restaurant() throws -> Restaurant {
        try Fixtures.restaurant(
            name: "Перший",
            hours: try Fixtures.operatingHours(open: 0, close: 0),
            tables: [try Fixtures.table("T3", seats: 4)]
        )
    }

    private static func active(id seed: Int = 1, hour: Int = 5) throws -> ReservationSummary {
        try Fixtures.summary(in: try restaurant(), slot: try Fixtures.slot(fromHour: hour), id: seed)
    }

    private static func cancelled(id seed: Int = 1, hour: Int = 5) throws -> ReservationSummary {
        let slot = try Fixtures.slot(fromHour: hour)
        return try Fixtures.summary(in: try restaurant(), slot: slot, cancelledAt: slot.start, id: seed)
    }

    /// Розгортання стану окремим методом: `#require` не вміє зіставляти зі зразком.
    static func loadedValue(of state: ReservationListViewState) -> ReservationListViewState.Loaded? {
        guard case .loaded(let loaded) = state else { return nil }
        return loaded
    }
}
