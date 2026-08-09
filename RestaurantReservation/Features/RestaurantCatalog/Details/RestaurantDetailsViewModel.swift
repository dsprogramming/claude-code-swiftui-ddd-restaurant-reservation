import Foundation
import Observation

/// Стан, форма й життєвий цикл екрана деталей закладу.
///
/// Не імпортує `SwiftUI` — лише `Observation` і `Foundation`. Арифметика дат тут є
/// (з обраного дня й обраної години складається слот), форматування немає жодного:
/// будь-який рядок, який побачить користувач, приходить від `RestaurantDetailsViewStateFactory`.
///
/// Чотири поля форми — прості значення, у які View пише напряму через `@Bindable`,
/// а доменні `PartySize`, `ReservationDuration` і `TimeSlot` збираються з них рівно
/// в одному місці ([ADR-42](../../../../docs/03-Architecture.md)).
@MainActor
@Observable
final class RestaurantDetailsViewModel {
    private(set) var state: RestaurantDetailsViewState

    /// Змінюється, коли користувач попросив повторити невдале завантаження.
    /// Та сама техніка, що на списку: роботу підхоплює `.task(id:)`, тому повтор лишається
    /// структурованою задачею, яка вмирає разом з екраном.
    private(set) var reloadToken = 0

    /// Змінюється, коли користувач натиснув «Забронювати».
    ///
    /// Кнопка не може запустити `Task { }` сама — така задача переживе екран, і це прямо
    /// заборонено [розділом 8](../../../../docs/03-Architecture.md). Тому натискання лише
    /// зсуває токен, а роботу робить `.task(id:)`, як і завантаження.
    private(set) var bookingToken = 0

    // MARK: - Поля форми

    /// Обрана дата; час доби в цьому значенні не має значення — його дає `time`.
    var date: Date {
        get { requestedDate }
        set {
            guard newValue != requestedDate else { return }
            requestedDate = newValue
            formDidChange()
        }
    }

    /// Обрана година; дата в цьому значенні не має значення — її дає `date`.
    var time: Date {
        get { requestedTime }
        set {
            guard newValue != requestedTime else { return }
            requestedTime = newValue
            formDidChange()
        }
    }

    var durationMinutes: Int {
        get { requestedDurationMinutes }
        set {
            guard newValue != requestedDurationMinutes else { return }
            requestedDurationMinutes = newValue
            formDidChange()
        }
    }

    var guestCount: Int {
        get { requestedGuests }
        set {
            guard newValue != requestedGuests else { return }
            requestedGuests = newValue
            formDidChange()
        }
    }

    // Обчислені властивості замість `didSet`: перерахунок доступності є правилом екрана,
    // і місце, де воно запускається, має бути одне на всі чотири поля. Порівняння зі старим
    // значенням тут не оптимізація — `Binding` записує однакове значення при кожному кадрі
    // перетягування `DatePicker`, і без нього кожен такий кадр перезапускав би перевірку.
    private var requestedDate: Date
    private var requestedTime: Date
    private var requestedDurationMinutes: Int
    private var requestedGuests: Int

    // MARK: - Залежності й внутрішній стан

    private let restaurantID: RestaurantID
    private let getRestaurant: any GetRestaurantUseCase
    private let getAvailability: any GetRestaurantAvailabilityUseCase
    private let bookTable: any BookTableUseCase
    private let stateFactory: RestaurantDetailsViewStateFactory
    private let dateProvider: any DateProvider
    private let formatting: FormattingContext
    private let debounceInterval: Duration
    private let onReservationCreated: @MainActor @Sendable (ReservationID) -> Void

    /// Потік запитів доступності — [ADR-41](../../../../docs/03-Architecture.md).
    ///
    /// `bufferingNewest(1)`: проміжні значення не накопичуються, доганяє завжди останнє.
    /// Інакше десяток кроків `Stepper` дав би десяток запитів, і відповіді поверталися б
    /// у довільному порядку — екран показував би доступність для параметрів, яких на ньому
    /// вже немає.
    private let requests: AsyncStream<AvailabilityRequest>
    private let requestsContinuation: AsyncStream<AvailabilityRequest>.Continuation

    private var restaurant: Restaurant?
    private var availability: RestaurantDetailsViewState.Availability
    private var isBooking = false

    /// Зібраний із форми запит: рівно те, що порівнюється при debounce
    /// ([ADR-21](../../../../docs/03-Architecture.md) — порівнюються поля форми,
    /// а не тип, заведений заради цього в Application).
    private struct AvailabilityRequest: Hashable, Sendable {
        let party: PartySize
        let slot: TimeSlot
    }

    /// Лише присвоєння: сховище не опитується, бо `init` викликається при кожній переоцінці
    /// `body` батьківської View. Виклики фабрики тут — чисті функції без вводу-виводу.
    ///
    /// Початковий час — найближча чверть години, що ще не настала. Константа замість неї
    /// (скажімо, 19:00) давала б форму, яка при відкритті о 20:00 уже порушує BR-3,
    /// тобто зустрічала б користувача помилкою, якої він не робив.
    init(
        restaurantID: RestaurantID,
        getRestaurant: any GetRestaurantUseCase,
        getAvailability: any GetRestaurantAvailabilityUseCase,
        bookTable: any BookTableUseCase,
        stateFactory: RestaurantDetailsViewStateFactory,
        dateProvider: any DateProvider,
        formatting: FormattingContext,
        debounceInterval: Duration,
        onReservationCreated: @escaping @MainActor @Sendable (ReservationID) -> Void
    ) {
        self.restaurantID = restaurantID
        self.getRestaurant = getRestaurant
        self.getAvailability = getAvailability
        self.bookTable = bookTable
        self.stateFactory = stateFactory
        self.dateProvider = dateProvider
        self.formatting = formatting
        self.debounceInterval = debounceInterval
        self.onReservationCreated = onReservationCreated

        let start = Self.nextQuarterHour(after: dateProvider.now)
        requestedDate = start
        requestedTime = start
        requestedDurationMinutes = Self.defaultDurationMinutes
        requestedGuests = Self.defaultGuests

        let stream = AsyncStream.makeStream(
            of: AvailabilityRequest.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        requests = stream.stream
        requestsContinuation = stream.continuation

        availability = stateFactory.makeEvaluating()
        state = stateFactory.makeLoading()
    }

    // MARK: - Життєвий цикл

    /// Екран з'явився — зокрема при поверненні з іншої вкладки.
    ///
    /// Перезавантаження при кожній появі навмисне: заклад міг зникнути з каталогу, а розклад —
    /// змінитися, доки користувач був деінде.
    func onAppear() async {
        await load()
    }

    /// Споживач потоку запитів; живе рівно стільки, скільки екран.
    ///
    /// Пауза стоїть **до** перевірки актуальності, а не після: сенс паузи в тому, щоб
    /// пропустити повз себе всі проміжні значення, і запит, який за цей час устиг застаріти,
    /// далі не йде.
    ///
    /// Детермінованість тестів дає не нульовий інтервал, а ізоляція: цикл живе на головному
    /// акторі разом із ViewModel, тому він не може вклинитися між синхронними присвоєннями
    /// полів ([ADR-41](../../../../docs/03-Architecture.md)).
    func observeAvailability() async {
        for await request in requests {
            try? await Task.sleep(for: debounceInterval)
            guard Task.isCancelled == false else { return }
            guard request == makeRequest() else { continue }

            await evaluate(request)
        }
    }

    /// Робота бронювання, запущена натисканням і підхоплена `.task(id: bookingToken)`.
    ///
    /// Перший виклик приходить при появі екрана, з токеном нуль і без наміру бронювати —
    /// саме тому метод починається з перевірки прапорця, а не з команди.
    func performBooking() async {
        guard isBooking else { return }
        guard let request = makeRequest() else {
            finishBooking(with: stateFactory.makeInvalidTime())
            return
        }

        do {
            let reservation = try await bookTable.execute(
                BookTableCommand(
                    restaurantID: restaurantID,
                    partySize: request.party,
                    slot: request.slot
                )
            )
            guard Task.isCancelled == false else { return }

            isBooking = false
            rebuildState()
            onReservationCreated(reservation.id)
        } catch {
            guard Task.isCancelled == false else { return }

            finishBooking(with: rejection(for: error))
            // Доступність перераховується, бо відмова означає, що показане застаріло:
            // без цього під червоним «столик щойно зайняли» лишався б зелений
            // «Столик T3 вільний» — [ADR-43](../../../../docs/03-Architecture.md).
            requestAvailability()
        }
    }

    // MARK: - Інтенти

    /// Повтор після невдалого завантаження: єдиний випадок, коли екран свідомо
    /// повертається в `.loading`. Синхронний, щоб стан змінився в тому ж кадрі,
    /// у якому натиснуто кнопку ([ADR-37](../../../../docs/03-Architecture.md)).
    func didTapRetry() {
        state = stateFactory.makeLoading()
        reloadToken += 1
    }

    /// Бронювання починається лише з підтвердженої доступності.
    ///
    /// Перевірка дублює неактивність кнопки навмисно: `disabled` у View — це вигляд,
    /// а правило «забронювати можна лише вільний столик» має жити там, де його видно тесту.
    func didTapBook() {
        guard isBooking == false, case .available = availability else { return }

        isBooking = true
        rebuildState()
        bookingToken += 1
    }

    // MARK: - Робота

    /// Після `await` стан записується лише живою задачею — перевірка в **обох** гілках,
    /// бо скасування приходить сюди або значенням, або помилкою.
    private func load() async {
        do {
            let restaurant = try await getRestaurant.execute(id: restaurantID)
            guard Task.isCancelled == false else { return }

            self.restaurant = restaurant
            availability = stateFactory.makeEvaluating()
            rebuildState()
            requestAvailability()
        } catch {
            guard Task.isCancelled == false else { return }

            state = stateFactory.makeFailure()
        }
    }

    private func evaluate(_ request: AvailabilityRequest) async {
        do {
            let result = try await getAvailability.execute(
                restaurantID: restaurantID,
                party: request.party,
                slot: request.slot
            )
            guard Task.isCancelled == false else { return }
            // Форма могла змінитися, доки тривав запит: відповідь на позавчорашнє питання
            // не має права підмінити собою те, що користувач бачить зараз.
            guard request == makeRequest() else { return }

            switch result {
            case .available(let table):
                availability = stateFactory.makeAvailable(table)
            case .unavailable(let error):
                availability = stateFactory.makeRejection(error)
            }
            rebuildState()
        } catch {
            guard Task.isCancelled == false else { return }

            availability = stateFactory.makeAvailabilityFailure()
            rebuildState()
        }
    }

    /// Зміна будь-якого поля: показати, що перевірка триває, і поставити запит у чергу.
    ///
    /// До завантаження закладу форми на екрані немає, тому й перераховувати нічого:
    /// без пояса й політики закладу запит неможливо ані скласти, ані перевірити.
    private func formDidChange() {
        guard restaurant != nil else { return }

        availability = stateFactory.makeEvaluating()
        rebuildState()
        requestAvailability()
    }

    private func requestAvailability() {
        guard let request = makeRequest() else {
            availability = stateFactory.makeInvalidTime()
            rebuildState()
            return
        }

        requestsContinuation.yield(request)
    }

    private func finishBooking(with availability: RestaurantDetailsViewState.Availability) {
        isBooking = false
        self.availability = availability
        rebuildState()
    }

    /// Невдале бронювання розкладається на три різні відповіді.
    ///
    /// `ReservationError` означає, що правило порушилося між перевіркою і командою —
    /// найчастіше слот устиг стати минулим, — і показується тим самим текстом, що й у прев'ю
    /// доступності. `tableAlreadyBooked` — вікно check-then-act, закрите сховищем.
    /// Решта — збій сховища, про який користувачу нічого сказати, крім «спробуйте ще раз».
    private func rejection(for error: any Error) -> RestaurantDetailsViewState.Availability {
        switch error {
        case let error as ReservationError:
            stateFactory.makeRejection(error)
        case let error as ReservationRepositoryError where error == .tableAlreadyBooked:
            stateFactory.makeBookingConflict()
        default:
            stateFactory.makeBookingFailure()
        }
    }

    private func rebuildState() {
        guard let restaurant else { return }

        state = stateFactory.makeContent(
            for: restaurant,
            guests: requestedGuests,
            availability: availability,
            booking: isBooking,
            now: dateProvider.now
        )
    }

    /// Єдина точка, де прості поля форми стають доменними значеннями
    /// ([ADR-42](../../../../docs/03-Architecture.md)).
    ///
    /// День береться з `date`, година — з `time`, і обидва читаються в поясі **закладу**:
    /// користувач обирає стінний час там, де стоїть заклад, і саме в цьому поясі домен
    /// потім перевіряє робочі години.
    ///
    /// `nil` можливий рівно з однієї причини — календар не може скласти дату з обраного дня
    /// й обраної години (ніч переходу на літній час). Кількість гостей і тривалість
    /// невалідними бути не можуть: діапазон `Stepper` і вибірка `Picker` не дають їх обрати.
    private func makeRequest() -> AvailabilityRequest? {
        guard let restaurant else { return nil }

        var calendar = formatting.calendar
        calendar.timeZone = restaurant.timeZone

        var components = calendar.dateComponents([.year, .month, .day], from: requestedDate)
        let clock = calendar.dateComponents([.hour, .minute], from: requestedTime)
        components.hour = clock.hour
        components.minute = clock.minute

        guard
            let start = calendar.date(from: components),
            let party = try? PartySize(requestedGuests),
            let duration = try? ReservationDuration(minutes: requestedDurationMinutes)
        else {
            return nil
        }

        return AvailabilityRequest(party: party, slot: TimeSlot(start: start, duration: duration))
    }

    private static let defaultDurationMinutes = 90
    private static let defaultGuests = 2

    /// Найближча чверть години, що ще не настала.
    ///
    /// Арифметика, а не календар: чверть години є дільником зміщення будь-якого часового
    /// поясу, тому округлення однакове в усіх поясах і не потребує знання про добу.
    private static func nextQuarterHour(after instant: Date) -> Date {
        let quarter = TimeInterval(ReservationDuration.stepMinutes * 60)
        let elapsed = instant.timeIntervalSinceReferenceDate

        return Date(timeIntervalSinceReferenceDate: (elapsed / quarter).rounded(.up) * quarter)
    }
}
