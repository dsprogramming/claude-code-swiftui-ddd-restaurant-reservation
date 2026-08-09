import Foundation
import Testing
@testable import RestaurantReservation

/// Переходи станів екрана деталей — без View і без SwiftUI.
///
/// Перевірка доступності йде через `AsyncStream` із паузою ([ADR-41](../../docs/03-Architecture.md)),
/// тому кожен тест, який її стосується, працює всередині `run`: той запускає споживача потоку
/// й чекає на **сигнал стаба**, а не на час. Інтервал тут нульовий, але детермінованість дає
/// не він, а ізоляція: цикл живе на головному акторі разом із ViewModel, тому він не може
/// вклинитися між синхронними присвоєннями полів у тілі тесту.
/// Обмеження часу — не перестраховка, а вимога до самих тестів цього набору.
/// Вони чекають на сигнал стаба, тож правило, зламане так, що перевірка не запускається
/// взагалі, підвішує тест замість того, щоб його завалити. Без ліміту різниця між
/// «мутація не спіймана» і «прогін зупинили руками» лишалась би невидимою в CI.
@MainActor
@Suite("RestaurantDetailsViewModel", .timeLimit(.minutes(1)))
struct RestaurantDetailsViewModelTests {
    // MARK: - Життєвий цикл

    /// В `init` немає роботи: сховище не опитується, доки екран не з'явився.
    @Test("на старті — завантаження, жодного звернення до сховища")
    func initialStateIsLoading() throws {
        let scene = try Scene()

        #expect(scene.viewModel.state == Scene.factory.makeLoading())
        #expect(scene.getRestaurant.callCount == 0)
    }

    @Test("успішне завантаження показує заклад і його розклад")
    func successfulLoadShowsRestaurant() async throws {
        let scene = try Scene()

        try await scene.run { await scene.viewModel.onAppear() }

        let content = try scene.content()
        #expect(content.name == "Osteria Verde")
        #expect(content.schedule.count == 7)
    }

    /// Заклад міг зникнути з каталогу, доки користувач дивився на список: маршрут несе
    /// ідентифікатор, і застаріти він може між екранами.
    @Test("невідомий заклад дає стан із дією повтору")
    func missingRestaurantShowsFailure() async throws {
        let scene = try Scene(restaurantExists: false)

        await scene.viewModel.onAppear()

        #expect(scene.viewModel.state == Scene.factory.makeFailure())
    }

    @Test("повтор повертає стан у завантаження й зсуває токен")
    func retryReturnsToLoading() async throws {
        let scene = try Scene(restaurantExists: false)
        await scene.viewModel.onAppear()
        let tokenBeforeRetry = scene.viewModel.reloadToken

        scene.viewModel.didTapRetry()

        #expect(scene.viewModel.state == Scene.factory.makeLoading())
        #expect(scene.viewModel.reloadToken == tokenBeforeRetry + 1)
    }

    /// Скасована задача не пише в стан: інакше екран, якого вже немає, отримав би стан
    /// помилки — той, що чекав би на користувача при поверненні.
    @Test("скасована задача не показує помилку")
    func cancelledFailedLoadDoesNotWriteState() async throws {
        let scene = try Scene(restaurantExists: false)

        let task = Task { await scene.viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(scene.viewModel.state == Scene.factory.makeLoading())
    }

    /// Друга перевірка скасування — в успішній гілці, і вона не є копією першої.
    ///
    /// Тест на самий лише збій лишав би `guard` після вдалого читання без жодного покриття:
    /// його видалення нічого не валило б, хоча наслідок протилежний — зниклий екран
    /// побудував би форму й запустив перевірку доступності для закладу, який уже нікому
    /// не потрібен. Прогалину знайшла мутація, а не міркування.
    @Test("скасована задача не показує завантажений заклад")
    func cancelledSuccessfulLoadDoesNotWriteState() async throws {
        let scene = try Scene()

        let task = Task { await scene.viewModel.onAppear() }
        task.cancel()
        await task.value

        #expect(scene.viewModel.state == Scene.factory.makeLoading())
        #expect(scene.availability.callCount == 0)
    }

    // MARK: - Перерахунок доступності

    /// Перевірка йде з параметрами, зібраними з форми, і слот читається в поясі **закладу**:
    /// користувач обирає стінний час там, де стоїть заклад.
    @Test("після появи доступність перевіряється параметрами форми")
    func availabilityIsEvaluatedOnAppear() async throws {
        let scene = try Scene()

        try await scene.run { await scene.viewModel.onAppear() }

        let query = try #require(scene.availability.recordedQueries.first)
        #expect(query.restaurantID == Fixtures.restaurantID(1))
        #expect(query.party.value == 2)
        #expect(query.slot.duration.minutes == 90)
        #expect(query.slot.start >= Scene.now)

        guard case .available(let title, _) = try scene.content().availability else {
            Issue.record("очікувався вільний столик")
            return
        }
        #expect(title == "Столик T3")
    }

    /// Головне правило [ADR-41](../../docs/03-Architecture.md): проміжні значення не доходять
    /// до сховища. Три зміни підряд — один запит, і саме з останніми параметрами.
    @Test("швидка серія змін дає один запит з останніми параметрами")
    func rapidChangesCollapseIntoSingleRequest() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }
        let callsAfterAppear = scene.availability.callCount

        try await scene.run {
            scene.viewModel.guestCount = 3
            scene.viewModel.guestCount = 4
            scene.viewModel.durationMinutes = 120
        }

        #expect(scene.availability.callCount == callsAfterAppear + 1)
        let query = try #require(scene.availability.recordedQueries.last)
        #expect(query.party.value == 4)
        #expect(query.slot.duration.minutes == 120)
    }

    /// Доки триває перевірка, екран каже саме це, а не показує стару доступність:
    /// інакше «Столик T3 вільний» стосувався б параметрів, яких на екрані вже немає.
    @Test("зміна параметра одразу показує, що перевірка триває")
    func changingParameterShowsEvaluating() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }

        scene.viewModel.guestCount = 3

        let availability = try scene.content().availability
        guard case .evaluating = availability else {
            Issue.record("очікувався стан перевірки, отримано \(availability)")
            return
        }
    }

    /// Однакове значення приходить із `Binding` при кожному кадрі перетягування `DatePicker`.
    /// Без порівняння зі старим значенням кожен такий кадр перезапускав би перевірку.
    @Test("запис того самого значення не запускає перевірку")
    func writingSameValueDoesNotReevaluate() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }
        let callsAfterAppear = scene.availability.callCount

        scene.viewModel.guestCount = scene.viewModel.guestCount

        let availability = try scene.content().availability
        guard case .available = availability else {
            Issue.record("очікувався незмінений стан доступності, отримано \(availability)")
            return
        }
        #expect(scene.availability.callCount == callsAfterAppear)
    }

    /// Обрана година читається в поясі **закладу**, а не пристрою.
    ///
    /// Мить обрана так, щоб пояси розійшлися добою: 22:30 UTC — це вже 01:30 наступного дня
    /// в Києві. Отже слот має початися о 01:30 київського **обраного** дня, тобто 8 червня
    /// о 22:30 UTC. Реалізація, що взяла б пояс пристрою, дала б іншу добу — і користувач,
    /// обравши 01:30, отримав би відмову «зачинено» за час, у який заклад працює.
    @Test("година читається в поясі закладу, а не пристрою")
    func slotIsBuiltInRestaurantTimeZone() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }

        try await scene.run {
            scene.viewModel.time = Date(timeIntervalSince1970: 1_781_044_200)
        }

        let query = try #require(scene.availability.recordedQueries.last)
        #expect(query.slot.start == Date(timeIntervalSince1970: 1_780_957_800))
    }

    /// Скасування під час перевірки: екрана вже немає, і відповідь нікуди не пишеться.
    ///
    /// Перевірка стоїть після `await` в успішній гілці `evaluate`, і без цього тесту вона
    /// не мала покриття взагалі — жоден інший тест не скасовує задачу, доки запит у польоті.
    @Test("скасування під час перевірки не показує доступність")
    func cancelledEvaluationDoesNotWriteAvailability() async throws {
        let scene = try Scene(interruption: .cancelConsumer)

        await scene.viewModel.onAppear()
        await scene.runConsumerToCompletion()

        let availability = try scene.content().availability
        guard case .evaluating = availability else {
            Issue.record("очікувався стан перевірки, отримано \(availability)")
            return
        }
    }

    /// Те саме, але в гілці збою: скасування приходить сюди або значенням, або помилкою,
    /// і друга гілка не є копією першої — наслідок у неї протилежний за змістом.
    @Test("скасування під час невдалої перевірки не показує помилку")
    func cancelledFailingEvaluationDoesNotWriteFailure() async throws {
        let scene = try Scene(availabilityFailure: .unavailable, interruption: .cancelConsumer)

        await scene.viewModel.onAppear()
        await scene.runConsumerToCompletion()

        let availability = try scene.content().availability
        guard case .evaluating = availability else {
            Issue.record("очікувався стан перевірки, отримано \(availability)")
            return
        }
    }

    /// Відповідь на питання, якого на екрані вже немає, не має права стати відповіддю
    /// на те, яке є.
    ///
    /// Форма змінюється **під час** першого запиту, тому його відповідь приходить застарілою.
    /// Другий запит стаб навмисно лишає без відповіді: саме в цю мить видно різницю —
    /// екран мусить показувати перевірку, а не доступність, обчислену для двох гостей,
    /// коли у формі вже сім.
    @Test("застаріла відповідь не підмінює поточний стан")
    func staleAnswerIsDiscarded() async throws {
        let scene = try Scene(interruption: .changeForm, stallingFromCall: 2)

        try await scene.run { await scene.viewModel.onAppear() }
        try await scene.run {}

        #expect(scene.availability.recordedQueries.map(\.party.value) == [2, 7])
        let availability = try scene.content().availability
        guard case .evaluating = availability else {
            Issue.record("очікувався стан перевірки, отримано \(availability)")
            return
        }
    }

    /// Скасування під час невдалого бронювання: повідомлення про конфлікт нікуди не пишеться,
    /// бо екрана вже немає. Дзеркало перевірки в успішній гілці, і теж не її копія.
    @Test("скасована невдала спроба бронювання не показує відмову")
    func cancelledFailedBookingDoesNotWriteRejection() async throws {
        let scene = try Scene(bookingFailure: ReservationRepositoryError.tableAlreadyBooked)
        try await scene.run { await scene.viewModel.onAppear() }
        scene.viewModel.didTapBook()

        let task = Task { await scene.viewModel.performBooking() }
        task.cancel()
        await task.value

        #expect(try scene.content().message(for: .request) == nil)
    }

    @Test("відмова домену показується біля свого поля й гасить кнопку")
    func rejectionDisablesAction() async throws {
        let scene = try Scene(availability: .unavailable(.partyTooLarge(max: 10)))

        try await scene.run { await scene.viewModel.onAppear() }

        let content = try scene.content()
        #expect(content.message(for: .guests) != nil)
        guard case .disabled = content.action else {
            Issue.record("очікувалась неактивна дія, отримано \(content.action)")
            return
        }
    }

    @Test("збій сховища при перевірці показується під формою")
    func availabilityFailureIsShown() async throws {
        let scene = try Scene(availabilityFailure: .unavailable)

        try await scene.run { await scene.viewModel.onAppear() }

        #expect(try scene.content().message(for: .request) != nil)
    }

    // MARK: - Бронювання

    @Test("успішне бронювання повідомляє ідентифікатор назовні")
    func successfulBookingReportsIdentifier() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }

        scene.viewModel.didTapBook()
        await scene.viewModel.performBooking()

        #expect(scene.created.identifiers == [scene.reservation.id])
        let command = try #require(scene.bookTable.recordedCommands.first)
        #expect(command.restaurantID == Fixtures.restaurantID(1))
        #expect(command.partySize.value == 2)
    }

    /// Кнопка неактивна, коли столика немає, — але правило живе не в її вигляді.
    /// `disabled` у View тестами не покривається, тому намір мусить бути безпечним сам.
    @Test("бронювання не починається без підтвердженої доступності")
    func bookingRequiresAvailability() async throws {
        let scene = try Scene(availability: .unavailable(.noTableAvailable))
        try await scene.run { await scene.viewModel.onAppear() }

        scene.viewModel.didTapBook()
        await scene.viewModel.performBooking()

        #expect(scene.bookTable.callCount == 0)
    }

    /// Вікно check-then-act: столик зайняли між перевіркою і командою.
    /// Показане застаріло, тому доступність перераховується — без цього під червоним
    /// «столик щойно зайняли» лишався б зелений «Столик T3 вільний»
    /// ([ADR-43](../../docs/03-Architecture.md)).
    @Test("конфлікт при бронюванні показується під формою й перепитує доступність")
    func bookingConflictRefreshesAvailability() async throws {
        let scene = try Scene(bookingFailure: ReservationRepositoryError.tableAlreadyBooked)
        try await scene.run { await scene.viewModel.onAppear() }
        let callsBeforeBooking = scene.availability.callCount
        scene.availability.setResult(.unavailable(.noTableAvailable))

        scene.viewModel.didTapBook()
        await scene.viewModel.performBooking()

        // Спершу — сам конфлікт. Споживач потоку не може вклинитися сюди: він живе
        // на головному акторі, який тіло тесту не відпускало від самого натискання.
        #expect(try scene.content().availability == Scene.factory.makeBookingConflict())

        try await scene.run {}

        #expect(scene.availability.callCount == callsBeforeBooking + 1)
        let content = try scene.content()
        #expect(content.message(for: .request) != nil)
        guard case .disabled = content.action else {
            Issue.record("очікувалась неактивна дія, отримано \(content.action)")
            return
        }
    }

    /// Правило порушилося між перевіркою і командою — найчастіше слот устиг стати минулим.
    /// Відповідь та сама, що й у прев'ю доступності, і стоїть вона біля свого поля.
    @Test("доменна відмова при бронюванні адресується своєму полю")
    func bookingDomainRejectionAddressesField() async throws {
        let scene = try Scene(bookingFailure: ReservationError.slotInThePast)
        try await scene.run { await scene.viewModel.onAppear() }

        scene.viewModel.didTapBook()
        await scene.viewModel.performBooking()

        let content = try scene.content()
        #expect(content.message(for: .date) != nil)
        #expect(content.availability == Scene.factory.makeRejection(.slotInThePast))
    }

    /// Скасування під час бронювання не переносить користувача на іншу вкладку:
    /// екрана вже немає, і перехід виглядав би як стрибок нізвідки.
    @Test("скасована задача бронювання не повідомляє назовні")
    func cancelledBookingDoesNotNavigate() async throws {
        let scene = try Scene()
        try await scene.run { await scene.viewModel.onAppear() }
        scene.viewModel.didTapBook()

        let task = Task { await scene.viewModel.performBooking() }
        task.cancel()
        await task.value

        #expect(scene.created.identifiers.isEmpty)
    }
}

/// Зібраний екран разом зі своїми стабами.
///
/// Один тип замість кортежів із чотирьох значень: тіло тесту читається як послідовність дій,
/// а не як розпакування того, що повернула фабрика.
///
/// Клас, а не структура, рівно через одне: споживач потоку запитів мусить пережити всі
/// виклики `run` у межах тесту, і тримати його треба десь.
@MainActor
private final class Scene {
    /// Мить, від якої відлічуються значення форми за замовчуванням.
    /// 9 червня 2026 року, 13:13 за київським часом — та сама, що в превʼю обох екранів.
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    /// Календар із **чужим** поясом і явним першим днем тижня.
    ///
    /// Пояс свідомо не київський: заклад у тесті стоїть у Києві, і календар, що взяв би пояс
    /// машини, збігся б із ним на машині автора. Тоді підміна «пояс закладу → пояс пристрою»
    /// у складанні слота лишалася б невидимою — тест був би зеленим із неправильної причини
    /// й червонів би лише в колеги з іншого поясу. Мутаційна перевірка показала це прямо:
    /// зняте `calendar.timeZone = restaurant.timeZone` не валило жодного тесту.
    ///
    /// Перший день тижня — з тієї ж родини: `Calendar(identifier:)` бере його з налаштувань
    /// регіону, і без явного значення порядок днів у розкладі залежав би від того, хто
    /// запустив тести.
    static let formatting = FormattingContext(
        locale: Locale(identifier: "uk_UA"),
        calendar: {
            var calendar = Fixtures.calendar
            calendar.firstWeekday = 2
            return calendar
        }(),
        deviceTimeZone: Fixtures.deviceTimeZone
    )

    static let factory = RestaurantDetailsViewStateFactory(formatting: formatting)

    let viewModel: RestaurantDetailsViewModel
    let getRestaurant: GetRestaurantUseCaseStub
    let availability: GetRestaurantAvailabilityUseCaseStub
    let bookTable: BookTableUseCaseStub
    let created: Spy
    let reservation: Reservation

    /// Споживач потоку запитів доступності; у застосунку його роль виконує `.task` у View.
    private var consumer: Task<Void, Never>?

    /// Тримає сцену для гачка, який створюється раніше за неї.
    private let box: SceneBox

    @MainActor
    final class SceneBox {
        weak var scene: Scene?
    }

    /// Задача тримає ViewModel сильно, тому без скасування вона пережила б тест
    /// і лишилася б висіти на `for await` до кінця прогону.
    deinit {
        consumer?.cancel()
    }

    /// Записує виклики міжфічного замикання.
    ///
    /// Клас, а не локальна змінна: замикання ViewModel-а `@escaping`, і захопити ним змінну
    /// тесту неможливо. `@MainActor` — бо і замикання, і тест ізольовані до головного актора,
    /// тож синхронізація тут була б від нікого.
    @MainActor
    final class Spy {
        private(set) var identifiers: [ReservationID] = []

        func record(_ id: ReservationID) {
            identifiers.append(id)
        }
    }

    /// Що зробити, доки перша перевірка доступності в польоті.
    ///
    /// Правила, які діють **після** `await`, інакше не перевірити: вони існують рівно для
    /// миті, коли світ змінився під час запиту, і без втручання ця мить не настає.
    enum Interruption: Sendable {
        /// Екран зник: задача скасована.
        case cancelConsumer
        /// Користувач змінив форму, і відповідь на попередній запит приходить застарілою.
        case changeForm
    }

    init(
        restaurantExists: Bool = true,
        availability result: AvailabilityResult? = nil,
        availabilityFailure: GetRestaurantAvailabilityUseCaseStub.StubError? = nil,
        bookingFailure: (any Error & Sendable)? = nil,
        interruption: Interruption? = nil,
        stallingFromCall: Int? = nil
    ) throws {
        let restaurant = try Self.makeRestaurant()
        let table = try #require(restaurant.tables.first)

        // Гачок бере сцену з коробки, бо на цей момент її ще не існує: стаб потрібен
        // ініціалізатору ViewModel-а, а сцена стає собою лише після нього.
        let box = SceneBox()
        self.box = box
        var observer: (@MainActor @Sendable (Int) -> Void)?
        if let interruption {
            observer = { call in
                guard call == 1 else { return }
                switch interruption {
                case .cancelConsumer:
                    box.scene?.cancelConsumer()
                case .changeForm:
                    box.scene?.viewModel.guestCount = 7
                }
            }
        }

        getRestaurant = GetRestaurantUseCaseStub(restaurant: restaurantExists ? restaurant : nil)
        availability = availabilityFailure
            .map { GetRestaurantAvailabilityUseCaseStub(failure: $0, whileExecuting: observer) }
            ?? GetRestaurantAvailabilityUseCaseStub(
                result: result ?? .available(table),
                whileExecuting: observer,
                stallingFromCall: stallingFromCall
            )
        reservation = try Fixtures.reservation(
            in: restaurant,
            tableID: table.id,
            slot: try Fixtures.slot(fromHour: 500_000)
        )
        bookTable = bookingFailure.map(BookTableUseCaseStub.init(failingWith:))
            ?? BookTableUseCaseStub(reservation: reservation)

        let created = Spy()
        self.created = created

        viewModel = RestaurantDetailsViewModel(
            restaurantID: Fixtures.restaurantID(1),
            getRestaurant: getRestaurant,
            getAvailability: availability,
            bookTable: bookTable,
            stateFactory: Self.factory,
            dateProvider: FixedDateProvider(Self.now),
            formatting: Self.formatting,
            debounceInterval: .zero,
            onReservationCreated: { created.record($0) }
        )
        box.scene = self
    }

    /// Виконує дію з живим споживачем потоку запитів і повертається, коли перевірка
    /// доступності справді відбулася.
    ///
    /// Чекання йде на сигнал стаба, а не на час: `sleep` тут дав би тест, який червоніє
    /// на завантаженій машині й нічого не доводить на швидкій.
    ///
    /// Споживач запускається один раз на весь тест і **не** скасовується між викликами.
    /// Це не оптимізація: скасування задачі, що чекає на `AsyncStream`, завершує сам потік,
    /// а не лише її ітерацію, тож наступний `run` не отримав би жодного запиту й завис би
    /// назавжди. Та сама властивість стосується й екрана: `observeAvailability()`
    /// запускається рівно одним `.task`, який живе стільки ж, скільки View.
    func run(_ body: () async -> Void) async throws {
        var calls = availability.calls.makeAsyncIterator()

        if consumer == nil {
            consumer = Task { await viewModel.observeAvailability() }
        }
        await body()
        _ = await calls.next()
    }

    /// Запускає споживача й чекає, доки він **завершиться**.
    ///
    /// Потрібен там, де завершення і є перевіркою: скасована задача виходить із циклу,
    /// і саме її вихід означає, що правило спрацювало. Чекання на сигнал стаба тут
    /// не годиться — сигнал приходить раніше за скасування, яке гачок і робить.
    func runConsumerToCompletion() async {
        let consumer = Task { await viewModel.observeAvailability() }
        self.consumer = consumer
        await consumer.value
    }

    func cancelConsumer() {
        consumer?.cancel()
    }

    func content() throws -> RestaurantDetailsViewState.Content {
        guard case .loaded(let content) = viewModel.state else {
            throw FixtureError.notFound
        }
        return content
    }

    /// Заклад працює цілодобово: тест перевіряє переходи станів екрана, а не бізнес-правила,
    /// тому розклад не має права відмовляти в бронюванні першим.
    private static func makeRestaurant() throws -> Restaurant {
        try Fixtures.restaurant(
            name: "Osteria Verde",
            timeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt,
            hours: try Fixtures.operatingHours(open: 0, close: 0),
            tables: [try Fixtures.table("T3", seats: 4)]
        )
    }
}
