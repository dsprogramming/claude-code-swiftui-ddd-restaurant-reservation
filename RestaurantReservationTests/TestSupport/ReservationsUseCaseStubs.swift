import Foundation
import Synchronization
@testable import RestaurantReservation

/// Список бронювань із наперед заданою відповіддю, лічильником звернень і гачком «доки триває».
///
/// Стаб, а не справжній use case: тести ViewModel-а перевіряють переходи станів, тому їм
/// потрібні саме «порожньо», «помилка» й «ось цей список». Заборона з рядка 8 реєстру боргу
/// сюди не поширюється — вона стосується стаба **сховища бронювань**, який мовчки не виконує
/// BR-7; тут же підміняється запит, який жодного правила не несе, а лише читає й впорядковує.
///
/// Відповідь **змінна**: після успішного скасування екран перечитує список, і без другої,
/// іншої відповіді неможливо перевірити, що бронювання переїхало в історію. Змінює її стаб
/// скасування — так само, як у застосунку це робить сховище.
///
/// Стан тримає `Mutex`, а не `actor`: він читається з тіла тесту синхронно, і асинхронне
/// читання зробило б кожну перевірку `await`-ом заради вже обчисленого значення
/// ([ADR-19](../../docs/03-Architecture.md)).
final class GetReservationsUseCaseStub: GetReservationsUseCase {
    /// Помилка, яку кидає стаб. Власний тип, а не доменний: тест перевіряє **реакцію**
    /// на збій, а конкретний тип до `ViewState` не доходить за побудовою фабрики.
    enum StubError: Error, Equatable {
        case unavailable
    }

    private let summaries: Mutex<[ReservationSummary]>
    private let error: Mutex<StubError?>
    private let calls = Mutex(0)
    private let observer: (@MainActor @Sendable (Int) -> Void)?

    /// Скільки разів запит виконали. Половина перевірки повтору: без неї «стан повернувся
    /// в `.loaded`» був би зелений і для екрана, що просто показав кеш.
    var callCount: Int { calls.withLock { $0 } }

    /// - Parameter observer: що зробити, **доки** запит у польоті; аргумент — номер виклику
    ///   від одиниці. Єдиний спосіб перевірити правила, які діють після `await`: скасування
    ///   задачі існує саме для миті, коли світ змінився під час запиту. Гачок виконується
    ///   на головному акторі, і це не гонка — `execute()` неізольований, тому в цю мить
    ///   ViewModel призупинений і актор вільний.
    init(
        summaries: [ReservationSummary] = [],
        failingWith error: StubError? = nil,
        whileExecuting observer: (@MainActor @Sendable (Int) -> Void)? = nil
    ) {
        self.summaries = Mutex(summaries)
        self.error = Mutex(error)
        self.observer = observer
    }

    /// Підмінити відповідь на наступні виклики — як це робить сховище після запису.
    func replace(with summaries: [ReservationSummary]) {
        self.summaries.withLock { $0 = summaries }
    }

    func fail(with error: StubError?) {
        self.error.withLock { $0 = error }
    }

    func execute() async throws -> [ReservationSummary] {
        let call = calls.withLock { count in
            count += 1
            return count
        }

        if let observer {
            await MainActor.run { observer(call) }
        }
        if let error = error.withLock({ $0 }) {
            throw error
        }

        return summaries.withLock { $0 }
    }
}

/// Деталі одного бронювання з наперед заданою відповіддю й лічильником звернень.
///
/// Відповідь **змінна** з тієї ж причини, що й у списку: після успішного скасування екран
/// перечитує деталі, і без другої, іншої відповіді неможливо перевірити, що показане
/// оновилось. Змінює її стаб скасування — так само, як у застосунку це робить сховище.
///
/// Журнал запитаних ідентифікаторів доводить, що екран питає **своє** бронювання: без нього
/// реалізація, яка читає перше-ліпше, лишалась би зеленою.
final class GetReservationDetailsUseCaseStub: GetReservationDetailsUseCase {
    enum StubError: Error, Equatable {
        case unavailable
    }

    private let details: Mutex<ReservationDetails?>
    private let error: Mutex<StubError?>
    private let ids = Mutex<[ReservationID]>([])

    /// Кого запитували, у порядку звернень. Довжина — половина перевірки повтору:
    /// без неї «стан повернувся в `.loaded`» був би зелений і для екрана, що показав кеш.
    var requestedIDs: [ReservationID] { ids.withLock { $0 } }

    var callCount: Int { requestedIDs.count }

    init(details: ReservationDetails? = nil, failingWith error: StubError? = nil) {
        self.details = Mutex(details)
        self.error = Mutex(error)
    }

    func replace(with details: ReservationDetails) {
        self.details.withLock { $0 = details }
    }

    func fail(with error: StubError?) {
        self.error.withLock { $0 = error }
    }

    func execute(reservationID: ReservationID) async throws -> ReservationDetails {
        ids.withLock { $0.append(reservationID) }

        if let error = error.withLock({ $0 }) {
            throw error
        }
        guard let details = details.withLock({ $0 }) else {
            throw StubError.unavailable
        }

        return details
    }
}

/// Скасування з наперед заданим результатом, журналом запитів і побічною дією.
///
/// Журнал ідентифікаторів — не надмірність: він єдиний доводить, що діалог підтвердження
/// назвав **те саме** бронювання, по якому свайпнули. Стан сховища цього не показує,
/// бо в тесті сховища немає взагалі.
final class CancelReservationUseCaseStub: CancelReservationUseCase {
    enum StubError: Error, Equatable {
        case unavailable
    }

    /// Чим закінчується виклик. Enum, а не пара «значення + помилка»: комбінації
    /// «скасовано й одночасно збій» не існує.
    enum Outcome: Sendable {
        case cancelled(Reservation)
        case failure(StubError)
    }

    private let outcome: Outcome
    private let ids = Mutex<[ReservationID]>([])
    private let sideEffect: (@Sendable (ReservationID) -> Void)?

    /// Кого просили скасувати, у порядку звернень.
    var cancelledIDs: [ReservationID] { ids.withLock { $0 } }

    /// - Parameter sideEffect: що змінити у світі після успішного скасування — зазвичай
    ///   підміну відповіді `GetReservationsUseCaseStub`. Без неї перезавантаження списку
    ///   повертало б ті самі рядки, і «бронювання переїхало в історію» неможливо було б
    ///   ані підтвердити, ані спростувати.
    init(outcome: Outcome, sideEffect: (@Sendable (ReservationID) -> Void)? = nil) {
        self.outcome = outcome
        self.sideEffect = sideEffect
    }

    func execute(reservationID: ReservationID) async throws -> Reservation {
        ids.withLock { $0.append(reservationID) }

        switch outcome {
        case .cancelled(let reservation):
            sideEffect?(reservationID)
            return reservation
        case .failure(let error):
            throw error
        }
    }
}
