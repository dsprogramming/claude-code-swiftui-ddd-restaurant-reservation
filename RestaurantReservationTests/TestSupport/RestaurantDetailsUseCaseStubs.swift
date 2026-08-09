import Foundation
import Synchronization
@testable import RestaurantReservation

/// Заклад із наперед заданою відповіддю та лічильником звернень.
///
/// Лічильник тримає `Mutex`, а не `actor`: він читається з тіла тесту синхронно,
/// і асинхронне читання зробило б кожну перевірку `await`-ом заради вже обчисленого
/// значення ([ADR-19](../../docs/03-Architecture.md)).
final class GetRestaurantUseCaseStub: GetRestaurantUseCase {
    enum StubError: Error, Equatable {
        case unavailable
    }

    private let restaurant: Restaurant?
    private let error: StubError?
    private let calls = Mutex(0)

    var callCount: Int { calls.withLock { $0 } }

    init(restaurant: Restaurant? = nil, failingWith error: StubError? = nil) {
        self.restaurant = restaurant
        self.error = error
    }

    func execute(id: RestaurantID) async throws -> Restaurant {
        calls.withLock { $0 += 1 }
        if let error { throw error }
        guard let restaurant else { throw RestaurantRepositoryError.notFound }
        return restaurant
    }
}

/// Перевірка доступності з наперед заданою відповіддю, журналом запитів і сигналом виклику.
///
/// **Сигнал — головне, що тут є.** Перерахунок доступності йде через `AsyncStream`
/// із паузою ([ADR-41](../../docs/03-Architecture.md)), тому тест не може перевірити
/// результат одразу після зміни поля: робота ще не почалась. Чекати «трохи» через `sleep`
/// означало б тест, який на повільній машині червоніє без причини.
/// Натомість стаб штовхає значення в потік сигналів, і тест чекає саме на нього —
/// без опитування й без залежності від швидкості машини.
final class GetRestaurantAvailabilityUseCaseStub: GetRestaurantAvailabilityUseCase {
    /// Що саме запитували: рівно ті параметри, які ViewModel зібрав із полів форми.
    struct Query: Equatable, Sendable {
        let restaurantID: RestaurantID
        let party: PartySize
        let slot: TimeSlot
    }

    enum StubError: Error, Equatable {
        case unavailable
    }

    private let outcome: Mutex<Result<AvailabilityResult, StubError>>
    private let queries = Mutex<[Query]>([])
    private let signals: AsyncStream<Query>
    private let signalsContinuation: AsyncStream<Query>.Continuation

    /// Що зробити, **доки** запит у польоті; аргумент — номер виклику, починаючи з одиниці.
    ///
    /// Єдиний спосіб перевірити правила, що діють після `await`: скасування задачі й відкидання
    /// застарілої відповіді існують саме для миті, коли світ змінився під час запиту.
    /// Гачок виконується на головному акторі, і це не гонка: `execute` неізольований,
    /// тому в цю мить ViewModel призупинений і актор вільний.
    private let observer: (@MainActor @Sendable (Int) -> Void)?

    /// Від якого виклику стаб перестає відповідати.
    ///
    /// Потрібен, щоб зафіксувати стан екрана в мить, коли наступна перевірка вже почалася,
    /// але ще не завершилась: інакше відповідь приходить швидше, ніж тест устигає подивитись.
    private let stallingFromCall: Int?

    /// Кожен виклик `execute` — одне значення в цьому потоці.
    /// Тест бере наступне й на ньому призупиняється, доки виклик не станеться.
    var calls: AsyncStream<Query> { signals }

    var recordedQueries: [Query] { queries.withLock { $0 } }
    var callCount: Int { queries.withLock { $0.count } }

    init(
        result: AvailabilityResult,
        whileExecuting observer: (@MainActor @Sendable (Int) -> Void)? = nil,
        stallingFromCall: Int? = nil
    ) {
        outcome = Mutex(.success(result))
        self.observer = observer
        self.stallingFromCall = stallingFromCall
        let stream = AsyncStream.makeStream(of: Query.self)
        signals = stream.stream
        signalsContinuation = stream.continuation
    }

    init(
        failure: StubError,
        whileExecuting observer: (@MainActor @Sendable (Int) -> Void)? = nil
    ) {
        outcome = Mutex(.failure(failure))
        self.observer = observer
        stallingFromCall = nil
        let stream = AsyncStream.makeStream(of: Query.self)
        signals = stream.stream
        signalsContinuation = stream.continuation
    }

    /// Змінює відповідь між викликами — щоб перевірити, що після відмови в бронюванні
    /// екран перепитує доступність і бачить **нову** правду, а не збережену стару.
    func setResult(_ result: AvailabilityResult) {
        outcome.withLock { $0 = .success(result) }
    }

    func execute(
        restaurantID: RestaurantID,
        party: PartySize,
        slot: TimeSlot
    ) async throws -> AvailabilityResult {
        let query = Query(restaurantID: restaurantID, party: party, slot: slot)
        let call = queries.withLock { queries -> Int in
            queries.append(query)
            return queries.count
        }
        signalsContinuation.yield(query)

        if let observer {
            await MainActor.run { observer(call) }
        }
        if let stallingFromCall, call >= stallingFromCall {
            try await Task.sleep(for: .seconds(3_600))
        }

        return try outcome.withLock { $0 }.get()
    }
}

/// Команда бронювання з журналом і наперед заданим результатом.
final class BookTableUseCaseStub: BookTableUseCase {
    private let reservation: Reservation?

    /// Помилка зберігається як `any Error & Sendable`, а не `Result` з `any Error`:
    /// стаб мусить бути `Sendable`, як і сам протокол use case-а.
    private let error: (any Error & Sendable)?
    private let commands = Mutex<[BookTableCommand]>([])

    var recordedCommands: [BookTableCommand] { commands.withLock { $0 } }
    var callCount: Int { commands.withLock { $0.count } }

    init(reservation: Reservation) {
        self.reservation = reservation
        error = nil
    }

    init(failingWith error: any Error & Sendable) {
        reservation = nil
        self.error = error
    }

    func execute(_ command: BookTableCommand) async throws -> Reservation {
        commands.withLock { $0.append(command) }
        if let error { throw error }
        guard let reservation else { throw ReservationRepositoryError.notFound }
        return reservation
    }
}
