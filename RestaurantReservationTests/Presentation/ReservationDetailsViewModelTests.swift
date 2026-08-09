import Foundation
import Testing
@testable import RestaurantReservation

/// Переходи станів екрана деталей бронювання — без View і без SwiftUI.
///
/// `ViewState` — `Equatable`, тому більшість перевірок зводиться до порівняння значень.
/// Саме заради цього стан несе готові рядки, а не доменні об'єкти
/// ([Архітектура, розділ 4](../../docs/03-Architecture.md)).
///
/// Головна відмінність від списку — те, чого екран **не** робить після скасування:
/// не закривається й не перечитує сховище після відмови.
@MainActor
@Suite("ReservationDetailsViewModel")
struct ReservationDetailsViewModelTests {
    // MARK: - Життєвий цикл

    /// В `init` немає роботи: сховище не опитується, доки екран не з'явився.
    /// Інакше кожна переоцінка `body` батьківської View тягла б за собою запит.
    @Test("на старті — завантаження, жодного звернення до сховища")
    func initialStateIsLoading() throws {
        let stub = GetReservationDetailsUseCaseStub(details: try Self.details())

        let viewModel = Self.makeViewModel(stub)

        #expect(viewModel.state == Self.factory.makeLoading())
        #expect(stub.callCount == 0)
    }

    /// Екран питає **своє** бронювання: без журналу ідентифікаторів реалізація, що читає
    /// перше-ліпше, лишалась би зеленою.
    @Test("успішне завантаження показує деталі саме запитаного бронювання")
    func successfulLoadShowsRequestedReservation() async throws {
        let stub = GetReservationDetailsUseCaseStub(details: try Self.details())
        let viewModel = Self.makeViewModel(stub)

        await viewModel.onAppear()

        let content = try #require(Self.loadedValue(of: viewModel.state))
        #expect(content.field(.restaurant)?.value == "Перший")
        #expect(stub.requestedIDs == [Self.reservationID])
    }

    @Test("помилка сховища дає стан із дією повтору")
    func failureShowsRetry() async {
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(failingWith: .unavailable))

        await viewModel.onAppear()

        #expect(viewModel.state == Self.factory.makeFailure())
    }

    /// Повтор проходить через `.loading` **синхронно**, у тому ж кадрі, у якому натиснуто
    /// кнопку: інакше другий тап виглядав би як відсутність реакції на перший.
    @Test("повтор повертає стан у завантаження й перезапитує сховище")
    func retryReturnsToLoadingAndReloads() async throws {
        let stub = GetReservationDetailsUseCaseStub(failingWith: .unavailable)
        let viewModel = Self.makeViewModel(stub)
        await viewModel.onAppear()
        let tokenBeforeRetry = viewModel.reloadToken

        viewModel.didTapRetry()

        #expect(viewModel.state == Self.factory.makeLoading())
        #expect(viewModel.reloadToken != tokenBeforeRetry)

        stub.fail(with: nil)
        stub.replace(with: try Self.details())
        await viewModel.onAppear()

        #expect(stub.callCount == 2)
        #expect(Self.loadedValue(of: viewModel.state) != nil)
    }

    // MARK: - Підтвердження

    /// Кнопка в панелі не скасовує, а питає: скасування незворотне
    /// ([ТЗ, розділ 3.5](../../docs/01-Specification.md)).
    @Test("дія в панелі просить підтвердження, а не скасовує")
    func toolbarActionAsksConfirmation() async throws {
        let router = ReservationsRouter()
        let cancel = CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: cancel,
            router: router
        )
        await viewModel.onAppear()

        viewModel.didRequestCancellation()

        #expect(router.sheet == .cancellationConfirmation(Self.reservationID, from: .details))
        #expect(cancel.cancelledIDs.isEmpty)
    }

    /// Підтвердження, відкрите цим екраном, позначене його джерелом
    /// ([ADR-47](../../docs/03-Architecture.md)): список живе в стеку під ним і не має
    /// побачити діалог своїм.
    @Test("чуже підтвердження цей екран не бачить і не закриває")
    func foreignConfirmationIsInvisible() async throws {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(details: try Self.details()), router: router)
        router.showConfirmation(Self.reservationID, from: .list)

        #expect(viewModel.pendingConfirmation == nil)

        viewModel.pendingConfirmation = nil

        #expect(router.confirmation(from: .list) == Self.reservationID)
    }

    /// `pendingConfirmation` — не гетер без логіки, а єдине джерело правди про те,
    /// чи відкрито діалог: воно читає стан роутера, а не власне поле.
    @Test("властивість підтвердження показує бронювання з роутера")
    func pendingConfirmationReadsRouter() async throws {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(details: try Self.details()), router: router)

        #expect(viewModel.pendingConfirmation == nil)
        viewModel.didRequestCancellation()

        #expect(viewModel.pendingConfirmation == Self.reservationID)
    }

    /// Запис `nil` — це те, як SwiftUI повідомляє, що користувач закрив діалог, не обравши
    /// нічого: свайпом або тапом повз нього. Без цього шляху роутер лишався б із відкритим
    /// діалогом назавжди, і наступний тап по кнопці не показав би нічого.
    @Test("закриття діалога повз кнопки очищає стан роутера")
    func dismissingConfirmationClearsRouter() async throws {
        let router = ReservationsRouter()
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(details: try Self.details()), router: router)
        viewModel.didRequestCancellation()

        viewModel.pendingConfirmation = nil

        #expect(router.sheet == nil)
        #expect(viewModel.pendingConfirmation == nil)
    }

    // MARK: - Скасування

    /// Повний шлях: підтвердження → скасування → перечитування → статус змінився,
    /// дія зникла, екран лишився на місці.
    @Test("підтвердження скасовує бронювання й оновлює екран, не закриваючи його")
    func confirmingCancellationUpdatesScreenWithoutPop() async throws {
        let router = ReservationsRouter()
        router.show(.details(Self.reservationID))
        let details = GetReservationDetailsUseCaseStub(details: try Self.details())
        let cancelled = try Self.details(cancelled: true)
        // Побічна дія повторює те, що в застосунку робить сховище: наступне читання
        // повертає вже скасоване бронювання.
        let cancel = CancelReservationUseCaseStub(outcome: .cancelled(cancelled.summary.reservation)) { _ in
            details.replace(with: cancelled)
        }
        let viewModel = Self.makeViewModel(details, cancel: cancel, router: router)
        await viewModel.onAppear()
        // Діалог справді відкритий до підтвердження: без цього рядка перевірка «діалог
        // закрився» була б зелена й для реалізації, що його не закриває, — роутер і так
        // починає життя з порожнім `sheet`.
        viewModel.didRequestCancellation()
        #expect(router.sheet != nil)

        viewModel.didConfirmCancellation()
        await viewModel.performCancellation()

        #expect(cancel.cancelledIDs == [Self.reservationID])
        #expect(router.sheet == nil)
        // Екран лишився в стеку: `pop` після скасування сховав би результат дії.
        #expect(router.path == [.details(Self.reservationID)])

        let content = try #require(Self.loadedValue(of: viewModel.state))
        #expect(content.cancelAction == nil)
        #expect(content.alert == nil)
        #expect(details.callCount == 2)
    }

    /// Успіх дає відгук рівно один раз — і лише успіх.
    @Test("успішне скасування зсуває лічильник відгуку, невдале — ні")
    func successfulCancellationTriggersFeedback() async throws {
        let details = GetReservationDetailsUseCaseStub(details: try Self.details())
        let cancel = CancelReservationUseCaseStub(
            outcome: .cancelled(try Self.details(cancelled: true).summary.reservation)
        )
        let viewModel = Self.makeViewModel(details, cancel: cancel)
        await viewModel.onAppear()
        #expect(viewModel.completedCancellations == 0)

        viewModel.didConfirmCancellation()
        await viewModel.performCancellation()

        #expect(viewModel.completedCancellations == 1)

        let failing = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await failing.onAppear()
        failing.didConfirmCancellation()
        await failing.performCancellation()

        #expect(failing.completedCancellations == 0)
    }

    /// Доки триває робота, дія лишається видимою, але натиснути її вдруге неможливо.
    ///
    /// Спостерігач заглядає в стан у мить, коли запит ще триває: без нього обидві реалізації
    /// лишають після себе однаковий кінцевий стан, і правило було б неперевірним.
    @Test("під час скасування дія показує поступ")
    func actionShowsProgressWhileCancelling() async throws {
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()

        viewModel.didConfirmCancellation()

        let content = try #require(Self.loadedValue(of: viewModel.state))
        guard case .inProgress = try #require(content.cancelAction) else {
            Issue.record("очікувався індикатор, отримано \(String(describing: content.cancelAction))")
            return
        }
    }

    /// [04-Testing, розділ 7](../../docs/04-Testing.md): показано алерт, **показане не змінилось**.
    ///
    /// Друга половина важливіша за першу: перечитування після відмови приховало б від
    /// користувача те, що його дія не подіяла, — екран виглядав би оновленим.
    @Test("невдале скасування показує алерт і лишає екран недоторканим")
    func failedCancellationShowsAlertAndKeepsContent() async throws {
        let details = GetReservationDetailsUseCaseStub(details: try Self.details())
        let cancel = CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        let viewModel = Self.makeViewModel(details, cancel: cancel)
        await viewModel.onAppear()
        let fieldsBefore = try #require(Self.loadedValue(of: viewModel.state)).fields

        viewModel.didConfirmCancellation()
        await viewModel.performCancellation()

        let content = try #require(Self.loadedValue(of: viewModel.state))
        #expect(content.alert == Self.factory.makeCancellationFailure())
        #expect(content.fields == fieldsBefore)
        // Дія повертається в натискний стан: відмова означає, що скасування не почалось.
        #expect(content.cancelAction == .enabled(title: Self.cancelTitle))
        #expect(details.callCount == 1)
    }

    @Test("закриття алерта прибирає його зі стану, не чіпаючи полів")
    func dismissingAlertClearsItOnly() async throws {
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()
        let fieldsBefore = try #require(Self.loadedValue(of: viewModel.state)).fields
        viewModel.didConfirmCancellation()
        await viewModel.performCancellation()

        viewModel.didDismissAlert()

        let content = try #require(Self.loadedValue(of: viewModel.state))
        #expect(content.alert == nil)
        #expect(content.fields == fieldsBefore)
    }

    /// `isShowingAlert` перекладає опційний текст у булеве «показано», якого вимагає `.alert`.
    /// Запис `true` ігнорується навмисно: показати алерт без тексту неможливо, і мовчазне
    /// «показано» дало б порожнє вікно замість повідомлення.
    @Test("закриття алерта через біндинг прибирає його, а спроба показати без тексту — ні")
    func alertBindingOnlyDismisses() async throws {
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()

        #expect(viewModel.isShowingAlert == false)
        viewModel.isShowingAlert = true
        #expect(viewModel.isShowingAlert == false)

        viewModel.didConfirmCancellation()
        await viewModel.performCancellation()
        #expect(viewModel.isShowingAlert)

        viewModel.isShowingAlert = false

        #expect(viewModel.isShowingAlert == false)
        #expect(try #require(Self.loadedValue(of: viewModel.state)).alert == nil)
    }

    /// `.task(id:)` виконується вже при появі екрана, з нульовим токеном і без наміру
    /// скасовувати. Без цієї перевірки перший же показ деталей скасовував би бронювання.
    @Test("робота скасування без підтвердження не починається")
    func cancellationWithoutConfirmationDoesNothing() async throws {
        let cancel = CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: cancel
        )
        await viewModel.onAppear()

        await viewModel.performCancellation()

        #expect(cancel.cancelledIDs.isEmpty)
        #expect(try #require(Self.loadedValue(of: viewModel.state)).alert == nil)
    }

    // MARK: - Скасування задачі

    /// Відповідь, що прийшла після зникнення екрана, нікуди не записується.
    ///
    /// Задача створюється й скасовується без жодного `await` між цими рядками, тому її тіло
    /// гарантовано ще не починалось: воно потребує головного актора, який тест не відпускав.
    @Test("скасована задача стан не змінює")
    func cancelledTaskDoesNotWriteState() async throws {
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(details: try Self.details()))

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
        let viewModel = Self.makeViewModel(GetReservationDetailsUseCaseStub(failingWith: .unavailable))

        let task = Task { await viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(viewModel.state == Self.factory.makeLoading())
    }

    /// Успішна гілка скасування має **власну** перевірку, і це не симетрія заради симетрії.
    ///
    /// Тест нижче ставить стаб, що кидає, тому гілки успіху не торкається взагалі: мутація
    /// «зняти `Task.isCancelled` після успішного скасування» вижила перший прогін саме тому.
    /// Тут скасування вдається, і зниклий екран не має права ані перебудувати стан, ані дати
    /// тактильний відгук про подію, якої користувач уже не побачить.
    @Test("скасована задача не пише навіть успішного скасування")
    func cancelledTaskDoesNotWriteSuccessfulCancellation() async throws {
        let details = GetReservationDetailsUseCaseStub(details: try Self.details())
        let cancelled = try Self.details(cancelled: true)
        let cancel = CancelReservationUseCaseStub(outcome: .cancelled(cancelled.summary.reservation)) { _ in
            details.replace(with: cancelled)
        }
        let viewModel = Self.makeViewModel(details, cancel: cancel)
        await viewModel.onAppear()
        viewModel.didConfirmCancellation()
        let stateBefore = viewModel.state

        let task = Task { await viewModel.performCancellation() }
        task.cancel()
        await task.value

        #expect(viewModel.state == stateBefore)
        #expect(viewModel.completedCancellations == 0)
    }

    /// Те саме правило в роботі скасування: після зникнення екрана ані алерт, ані
    /// перечитані деталі нікуди не пишуться.
    @Test("скасована задача скасування стан не змінює")
    func cancelledCancellationTaskDoesNotWriteState() async throws {
        let viewModel = Self.makeViewModel(
            GetReservationDetailsUseCaseStub(details: try Self.details()),
            cancel: CancelReservationUseCaseStub(outcome: .failure(.unavailable))
        )
        await viewModel.onAppear()
        viewModel.didConfirmCancellation()
        let stateBefore = viewModel.state

        let task = Task { await viewModel.performCancellation() }
        task.cancel()
        await task.value

        #expect(viewModel.state == stateBefore)
    }

    // MARK: - Побудова

    static let reservationID = Fixtures.reservationID(1)

    /// Пояс закладу у фікстурах — `.gmt`, пояс пристрою — третій, тож позначка
    /// «за часом закладу» в цих тестах присутня. Перевіряють її тести фабрики;
    /// тут важливо лише, щоб пояс не збігався з поясом машини.
    static let factory = ReservationDetailsViewStateFactory(
        formatting: FormattingContext(
            locale: Locale(identifier: "uk_UA"),
            calendar: Fixtures.calendar,
            deviceTimeZone: Fixtures.deviceTimeZone
        )
    )

    static let cancelTitle = String(
        localized: "reservations.details.cancel",
        locale: Locale(identifier: "uk_UA")
    )

    /// Мить, від якої рахуються статуси: раніша за слот фікстури.
    static let now = Date(timeIntervalSince1970: 0)

    private static func makeViewModel(
        _ getDetails: GetReservationDetailsUseCaseStub,
        cancel: CancelReservationUseCaseStub = CancelReservationUseCaseStub(outcome: .failure(.unavailable)),
        router: ReservationsRouter = ReservationsRouter()
    ) -> ReservationDetailsViewModel {
        ReservationDetailsViewModel(
            reservationID: reservationID,
            getReservationDetails: getDetails,
            cancelReservation: cancel,
            stateFactory: factory,
            dateProvider: FixedDateProvider(now),
            router: router
        )
    }

    static func details(cancelled: Bool = false) throws -> ReservationDetails {
        let restaurant = try Fixtures.restaurant(
            name: "Перший",
            hours: try Fixtures.operatingHours(open: 0, close: 0),
            tables: [try Fixtures.table("T3", seats: 4)]
        )
        let slot = try Fixtures.slot(fromHour: 5)

        return try Fixtures.details(
            in: restaurant,
            slot: slot,
            cancelledAt: cancelled ? now : nil,
            id: 1
        )
    }

    /// Розгортання стану окремим методом: `#require` не вміє зіставляти зі зразком.
    static func loadedValue(of state: ReservationDetailsViewState) -> ReservationDetailsViewState.Content? {
        guard case .loaded(_, let content) = state else { return nil }
        return content
    }
}
