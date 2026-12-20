import Foundation
import Observation

/// Стан і життєвий цикл екрана деталей бронювання.
///
/// Не імпортує `SwiftUI` — лише `Observation` і `Foundation`. Межа не декоративна:
/// тип View, який просочився б сюди, зробив би цей набір тестів залежним від рендеру
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// Форматуванням не займається взагалі: будь-який рядок, який побачить користувач,
/// приходить від `ReservationDetailsViewStateFactory`.
///
/// Від списку відрізняється двома речами. Перша — екран тримає одне бронювання, тому
/// підтвердження не має мішені серед рядків, і саме тому воно позначене джерелом
/// ([ADR-47](../../../../docs/03-Architecture.md)), а не ідентифікатором рядка.
/// Друга — після успішного скасування екран **лишається на місці** й перечитує себе:
/// автоматичний `pop` забрав би в користувача можливість побачити результат дії, яку
/// він щойно підтвердив.
@MainActor
@Observable
final class ReservationDetailsViewModel {
    private(set) var state: ReservationDetailsViewState

    /// Змінюється, коли користувач попросив повторити невдале завантаження.
    ///
    /// View тримає завантаження в `.task(id: reloadToken)`, тому повтор перезапускає
    /// **структуровану** задачу: вона вмирає разом з екраном. Альтернатива — `Task { }`
    /// у замиканні кнопки — пережила б екран, і саме її забороняє
    /// [розділ 8](../../../../docs/03-Architecture.md).
    private(set) var reloadToken = 0

    /// Змінюється, коли користувач підтвердив скасування.
    private(set) var cancellationToken = 0

    /// Скільки скасувань завершилось успіхом — тригер `.sensoryFeedback` у View.
    ///
    /// Лічильник, а не прапорець: `.sensoryFeedback(trigger:)` спрацьовує на **зміну**
    /// значення, і прапорець довелося б скидати вручну, тобто мати стан «відгук уже дано,
    /// але значення ще true». Живе тут, а не у `ViewState`: стан описує, що намалювати,
    /// а не скільки разів це вже сталося.
    private(set) var completedCancellations = 0

    private let reservationID: ReservationID
    private let getReservationDetails: any GetReservationDetailsUseCase
    private let cancelReservation: any CancelReservationUseCase
    private let stateFactory: ReservationDetailsViewStateFactory
    private let dateProvider: any DateProvider
    private let router: ReservationsRouter

    /// Останні прочитані деталі.
    ///
    /// Потрібні, щоб перебудувати стан **без** повторного читання: після невдалого
    /// скасування показане має лишитись тим самим, і перечитування сховища заради показу
    /// алерта виглядало б для користувача як оновлений екран, на якому нічого не змінилось.
    private var details: ReservationDetails?

    private var alert: ReservationDetailsViewState.Alert?

    /// Чи триває робота скасування. `false` при появі екрана — і саме тому `.task(id:)`,
    /// яка виконується вже з нульовим токеном, нічого не скасовує.
    private var isCancelling = false

    /// Лише присвоєння: сховище не опитується, бо `init` викликається при кожній переоцінці
    /// `body` батьківської View. Виклик фабрики тут — чиста функція без вводу-виводу.
    init(
        reservationID: ReservationID,
        getReservationDetails: any GetReservationDetailsUseCase,
        cancelReservation: any CancelReservationUseCase,
        stateFactory: ReservationDetailsViewStateFactory,
        dateProvider: any DateProvider,
        router: ReservationsRouter
    ) {
        self.reservationID = reservationID
        self.getReservationDetails = getReservationDetails
        self.cancelReservation = cancelReservation
        self.stateFactory = stateFactory
        self.dateProvider = dateProvider
        self.router = router
        state = stateFactory.makeLoading()
    }

    // MARK: - Життєвий цикл

    /// Екран з'явився — зокрема при поверненні з іншої вкладки.
    ///
    /// Перезавантаження при кожній появі навмисне: статус бронювання похідний від часу
    /// (BR-12), тому екран, показаний годину тому, помиляється і в статусі, і в наявності
    /// дії скасування.
    func onAppear() async {
        await load()
    }

    /// Робота скасування, запущена підтвердженням і підхоплена `.task(id: cancellationToken)`.
    ///
    /// Успіх тягне перечитування деталей, а не підстановку відповіді use case: та знає лише
    /// саме бронювання, тоді як екран показує його разом із закладом, і зібрати з неї
    /// `ReservationDetails` означало б повторити join, який належить Application
    /// ([ADR-22](../../../../docs/03-Architecture.md)).
    ///
    /// Екран при цьому лишається відкритим: `pop` після скасування сховав би результат
    /// дії — користувач побачив би список і мусив би шукати в ньому доказ того, що спрацювало.
    ///
    /// Відмова показаного **не** чіпає з тієї ж причини, що й на списку: користувач має
    /// побачити, що його дія не подіяла.
    func performCancellation() async {
        guard isCancelling else { return }

        do {
            _ = try await cancelReservation.execute(reservationID: reservationID)
            guard Task.isCancelled == false else { return }

            isCancelling = false
            alert = nil
            completedCancellations += 1
            await load()
        } catch {
            guard Task.isCancelled == false else { return }

            isCancelling = false
            alert = stateFactory.makeCancellationFailure()
            rebuildState()
        }
    }

    // MARK: - Інтенти

    /// Повтор після невдалого завантаження: єдиний випадок, коли екран свідомо повертається
    /// в `.loading`. Синхронний, щоб стан змінився в тому ж кадрі, у якому натиснуто кнопку
    /// ([ADR-37](../../../../docs/03-Architecture.md)).
    func didTapRetry() {
        state = stateFactory.makeLoading()
        reloadToken += 1
    }

    /// Кнопка скасування не скасовує, а питає: скасування незворотне
    /// ([ТЗ, розділ 3.5](../../../../docs/01-Specification.md)).
    ///
    /// Стан діалогу тримає роутер ([ADR-30](../../../../docs/03-Architecture.md)) і позначає
    /// його джерелом: список живе в стеку під цим екраном, і без позначки він побачив би
    /// підтвердження своїм ([ADR-47](../../../../docs/03-Architecture.md)).
    func didRequestCancellation() {
        router.showConfirmation(reservationID, from: .details)
    }

    /// Користувач підтвердив скасування.
    ///
    /// Ідентифікатор не приходить параметром, на відміну від списку: екран від початку
    /// відкритий для одного бронювання, і другого джерела правди про те, кого скасовують,
    /// тут просто немає.
    func didConfirmCancellation() {
        router.dismissConfirmation(from: .details)
        isCancelling = true
        rebuildState()
        cancellationToken += 1
    }

    /// Чи відкрито діалог підтвердження **цього** екрана; `nil` — закритий.
    ///
    /// Обчислювана властивість над станом роутера, а не власне поле: два джерела правди
    /// дали б стан «діалог показано, а мішені немає». Запис потрібен тому, що
    /// `.confirmationDialog` вимагає біндингу й сам скидає його при закритті свайпом чи
    /// тапом повз діалог — це і є єдиний спосіб дізнатись, що користувач передумав.
    ///
    /// Тип — `ReservationID?`, а не `Bool`, щоб біндинг ішов тим самим шляхом, що й на
    /// списку: значення в роутері одне, і читає його той екран, який його поклав.
    var pendingConfirmation: ReservationID? {
        get { router.confirmation(from: .details) }
        set {
            guard let newValue else {
                router.dismissConfirmation(from: .details)
                return
            }

            router.showConfirmation(newValue, from: .details)
        }
    }

    /// Чи показувати алерт про невдале скасування.
    ///
    /// Обчислювана: сам текст лежить у стані, і окремий булевий прапорець поруч із ним
    /// дав би стан «показати нічого». Запис у `false` дорівнює закриттю алерта користувачем;
    /// запис у `true` ігнорується, бо показати алерт без тексту неможливо.
    var isShowingAlert: Bool {
        get { alert != nil }
        set {
            guard newValue == false else { return }
            didDismissAlert()
        }
    }

    /// Закриття алерта прибирає повідомлення й не чіпає показаного.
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
            let loaded = try await getReservationDetails.execute(reservationID: reservationID)
            guard Task.isCancelled == false else { return }

            details = loaded
            rebuildState()
        } catch {
            guard Task.isCancelled == false else { return }

            state = stateFactory.makeFailure()
        }
    }

    private func rebuildState() {
        guard let details else { return }

        state = stateFactory.makeContent(
            for: details,
            now: dateProvider.now,
            cancelling: isCancelling,
            alert: alert
        )
    }
}
