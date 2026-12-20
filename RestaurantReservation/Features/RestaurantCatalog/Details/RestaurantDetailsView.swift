import SwiftUI

/// Деталі закладу з формою бронювання — layout над готовим станом, і нічого понад те.
///
/// У `body` немає обчислень: підписи, тижневий розклад, множина гостей, текст відмови
/// й активність кнопки приходять готовими у `ViewState`
/// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)).
/// Навіть відповідь на питання «під яким полем показати повідомлення» дає стан
/// (`Content.message(for:)`), а не View: `body` тестами не покривається, тому правило,
/// залишене тут, лишилося б без перевірки.
struct RestaurantDetailsView: View {
    @State private var viewModel: RestaurantDetailsViewModel

    @Environment(\.palette) private var palette
    @Environment(\.typography) private var typography

    /// `@autoclosure` з тієї самої причини, що на списку: `State(wrappedValue:)` бере значення
    /// лише при першому створенні View, а звичайний параметр будував би ViewModel при кожній
    /// переоцінці `body` батька — разом із потоком запитів і всім завантаженим.
    init(viewModel: @autoclosure @escaping () -> RestaurantDetailsViewModel) {
        _viewModel = State(wrappedValue: viewModel())
    }

    var body: some View {
        content
            .background(palette.screenBackground)
            // Три задачі, і жодна з них не зайва.
            // Перша завантажує заклад і перезапускається кнопкою повтору.
            // Друга живе весь час екрана: це споживач потоку запитів доступності (ADR-41).
            // Третя виконує бронювання — кнопка не має права запустити `Task { }` сама,
            // бо така задача переживе екран (розділ 8).
            .task(id: viewModel.reloadToken) { await viewModel.onAppear() }
            .task { await viewModel.observeAvailability() }
            .task(id: viewModel.bookingToken) { await viewModel.performBooking() }
    }

    /// Вичерпний `switch`: новий стан неможливо додати й забути намалювати.
    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading(let message):
            LoadingView(label: message)

        case .loaded(let loaded):
            form(for: loaded)

        case .failed(let message, let retryTitle):
            ErrorStateView(message: message, retryTitle: retryTitle) {
                viewModel.didTapRetry()
            }
        }
    }

    /// `Form`, а не картки зі `ScrollView`: секції, підписи полів і поведінка `DatePicker`
    /// усередині рядка — те, що система вже робить правильно, включно з Dynamic Type,
    /// і власна розкладка тут відтворювала б її гірше.
    private func form(for loaded: RestaurantDetailsViewState.Content) -> some View {
        // `@Bindable` дає біндинги до полів форми, не роблячи стан екрана записуваним:
        // `state` лишається `private(set)`, а View пише лише в те, що є формою.
        @Bindable var viewModel = viewModel

        return Form {
            Section {
                RestaurantHeader(name: loaded.name, address: loaded.address)
            }

            Section {
                ForEach(loaded.schedule) { row in
                    ScheduleRowView(row: row)
                }
            } header: {
                sectionHeader(loaded.scheduleTitle)
            }

            Section {
                DatePicker(
                    loaded.form.dateTitle,
                    selection: $viewModel.date,
                    displayedComponents: .date
                )
                message(loaded.message(for: .date))

                DatePicker(
                    loaded.form.timeTitle,
                    selection: $viewModel.time,
                    displayedComponents: .hourAndMinute
                )
                message(loaded.message(for: .time))

                Picker(loaded.form.durationTitle, selection: $viewModel.durationMinutes) {
                    ForEach(loaded.form.durationOptions) { option in
                        Text(verbatim: option.title).tag(option.id)
                    }
                }

                Stepper(value: $viewModel.guestCount, in: loaded.form.guestRange) {
                    LabeledValue(title: loaded.form.guestsTitle, value: loaded.form.guestsValue)
                }
                message(loaded.message(for: .guests))
            }
            // Пікери дати, часу й тривалості малюють значення кольором tint, а індиго на
            // світлому тлі рядка не проходить contrast audit (на iOS 26 — і `DatePicker`).
            // Основний колір тексту проходить в обох схемах; шеврони й капсули пікерів
            // і далі показують, що значення можна змінити.
            .tint(palette.primaryText)

            Section {
                AvailabilityView(availability: loaded.availability)
                message(loaded.message(for: .request))
                // Ідентифікатор стоїть тут, а не в трьох гілках `action(_:)`: він називає
                // місце дії, і воно те саме, хоч кнопка активна, хоч вимкнена, хоч показує
                // індикатор. UI-тест саме на цьому й тримається — він чекає, поки кнопка
                // **стане** натискною ([ADR-50](../../../../docs/03-Architecture.md)).
                action(loaded.action)
                    .accessibilityIdentifier(AccessibilityID.book)
            } header: {
                sectionHeader(loaded.form.title)
            }
        }
        // Обидва `DatePicker` показують і читають стінний час **закладу**: користувач обирає
        // час там, де стоїть заклад, і в цьому ж поясі домен перевіряє робочі години.
        .environment(\.timeZone, loaded.form.timeZone)
        .scrollContentBackground(.hidden)
        .navigationTitle(loaded.name)
        .navigationBarTitleDisplayMode(.inline)
        // Зміна доступності анімується, бо рядок під формою з'являється й зникає: без анімації
        // висота секції стрибає, і користувач не бачить, що саме змінилося.
        .animation(.easeOut(duration: 0.2), value: loaded.availability)
    }

    /// Власний заголовок секції, бо системний бере `secondaryLabel`, який не проходить
    /// contrast audit для дрібного тексту; тут — токен із уже перевіреним контрастом.
    private func sectionHeader(_ title: String) -> some View {
        Text(verbatim: title)
            .font(typography.caption)
            .foregroundStyle(palette.secondaryText)
            .textCase(nil)
    }

    @ViewBuilder
    private func message(_ text: String?) -> some View {
        if let text {
            FieldMessage(text: text)
        }
    }

    @ViewBuilder
    private func action(_ action: RestaurantDetailsViewState.Action) -> some View {
        switch action {
        case .enabled(let title):
            Button(title) { viewModel.didTapBook() }
                .buttonStyle(.primary)

        case .disabled(let title):
            Button(title) { viewModel.didTapBook() }
                .buttonStyle(.primary)
                .disabled(true)

        case .inProgress(let title):
            // Порожня дія, бо кнопка вимкнена: натиснути її неможливо, і другої команди
            // на той самий слот не буде.
            Button(action: {}, label: {
                HStack {
                    ProgressView()
                    Text(verbatim: title)
                }
            })
            .buttonStyle(.primary)
            .disabled(true)
        }
    }
}

/// Ідентифікатор єдиного елемента цього екрана, який адресує наскрізний UI-тест
/// ([ADR-50](../../../../docs/03-Architecture.md)).
///
/// Поля форми лишаються без ідентифікаторів свідомо: сценарій приймає їхні значення
/// за замовчуванням, а ідентифікатор на елементі, якого ніхто не адресує, — це
/// контракт без другої сторони.
private enum AccessibilityID {
    static let book = "catalog.details.book"
}

/// Назва й адреса закладу.
private struct RestaurantHeader: View {
    let name: String
    let address: String

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.extraSmall) {
            Text(verbatim: name)
                .font(typography.rowTitle)
                .foregroundStyle(palette.primaryText)

            Text(verbatim: address)
                .font(typography.rowDetail)
                .foregroundStyle(palette.secondaryText)
        }
        // Назва й адреса озвучуються як один елемент: поокремо VoiceOver змусив би
        // свайпати двічі заради однієї думки.
        .accessibilityElement(children: .combine)
    }
}

/// Рядок тижневого розкладу.
private struct ScheduleRowView: View {
    let row: RestaurantDetailsViewState.ScheduleRow

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        LabeledContent {
            Text(verbatim: row.hours)
                .font(typography.rowDetail)
                .foregroundStyle(row.isToday ? palette.primaryText : palette.secondaryText)
        } label: {
            Text(verbatim: row.day)
                .font(typography.body)
                // Сьогоднішній рядок виділяється накресленням, а не кольором: колір не може
                // бути єдиним каналом інформації, а знімок у відтінках сірого забирає рівно його.
                .fontWeight(row.isToday ? .semibold : .regular)
                .foregroundStyle(palette.primaryText)
        }
    }
}

/// Підпис і значення в одному рядку — для степера кількості гостей.
private struct LabeledValue: View {
    let title: String
    let value: String

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        LabeledContent {
            Text(verbatim: value)
                .font(typography.rowDetail)
                .foregroundStyle(palette.secondaryText)
        } label: {
            Text(verbatim: title)
                .font(typography.body)
                .foregroundStyle(palette.primaryText)
        }
    }
}

/// Результат перевірки доступності.
///
/// Відмова тут не малюється: її текст показується біля свого поля — [ADR-43](../../../../docs/03-Architecture.md).
private struct AvailabilityView: View {
    let availability: RestaurantDetailsViewState.Availability

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        switch availability {
        case .evaluating(let message):
            HStack(spacing: spacing.small) {
                ProgressView()
                Text(verbatim: message)
                    .font(typography.rowDetail)
                    .foregroundStyle(palette.secondaryText)
            }

        case .available(let title, let detail):
            HStack(spacing: spacing.small) {
                StatusChip(title: title, tone: .positive)
                Text(verbatim: detail)
                    .font(typography.rowDetail)
                    .foregroundStyle(palette.secondaryText)
            }
            .accessibilityElement(children: .combine)

        case .rejected:
            EmptyView()
        }
    }
}

/// Інлайнове повідомлення про відмову під своїм полем.
private struct FieldMessage: View {
    let text: String

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        let style = palette.style(for: .critical)

        return HStack(alignment: .firstTextBaseline, spacing: spacing.small) {
            Image(systemName: style.symbolName)
                // Символ декоративний: те саме вже сказано текстом поруч, і VoiceOver
                // не має читати його двічі.
                .accessibilityHidden(true)

            Text(verbatim: text)
                .font(typography.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(style.tint)
    }
}

#if DEBUG
/// Стаби превʼю живуть тут, а не в `TestSupport`: та тека лінкується лише тестовим таргетом
/// ([ADR-36](../../../../docs/03-Architecture.md)).
private struct PreviewGetRestaurantUseCase: GetRestaurantUseCase {
    let restaurant: Restaurant?

    func execute(id: RestaurantID) async throws -> Restaurant {
        guard let restaurant else { throw RestaurantRepositoryError.notFound }
        return restaurant
    }
}

private struct PreviewGetAvailabilityUseCase: GetRestaurantAvailabilityUseCase {
    enum Outcome: Sendable {
        case available(DiningTable)
        case unavailable(ReservationError)
        case neverAnswers
    }

    let outcome: Outcome

    func execute(
        restaurantID: RestaurantID,
        party: PartySize,
        slot: TimeSlot
    ) async throws -> AvailabilityResult {
        switch outcome {
        case .available(let table):
            return .available(table)
        case .unavailable(let error):
            return .unavailable(error)
        case .neverAnswers:
            // Інакше стан перевірки не побачити: відповідь приходить швидше,
            // ніж превʼю встигає намалювати індикатор.
            try await Task.sleep(for: .seconds(3_600))
            return .unavailable(.noTableAvailable)
        }
    }
}

private struct PreviewBookTableUseCase: BookTableUseCase {
    func execute(_ command: BookTableCommand) async throws -> Reservation {
        // Превʼю не створює бронювань: сюди натискання доходить лише в застосунку.
        throw ReservationRepositoryError.tableAlreadyBooked
    }
}

private struct PreviewDateProvider: DateProvider {
    let now: Date
}

/// `@MainActor` — бо збирає View й ViewModel, а обидва ізольовані до головного актора.
@MainActor
private enum RestaurantDetailsPreview {
    /// 9 червня 2026 року, 13:13 за київським часом — та сама мить, що в превʼю списку,
    /// щоб обидва екрани показували один і той самий день.
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    /// Пояс пристрою збігається з поясом закладу фікстури — з тієї ж причини, що в превʼю
    /// списку: позначку поясу показує лише екран бронювань.
    static let formatting = FormattingContext(
        locale: Locale(identifier: "uk_UA"),
        calendar: Calendar(identifier: .gregorian),
        deviceTimeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt
    )

    static func view(_ outcome: PreviewGetAvailabilityUseCase.Outcome) -> some View {
        NavigationStack {
            RestaurantDetailsView(viewModel: viewModel(outcome: outcome, restaurant: restaurant))
        }
    }

    static func failedView() -> some View {
        NavigationStack {
            RestaurantDetailsView(viewModel: viewModel(outcome: .neverAnswers, restaurant: nil))
        }
    }

    /// Побудова агрегату кидає, а превʼю не має де показати помилку фікстури: невдача
    /// перетворюється на стан «заклад не знайдено», який теж намальований.
    static var restaurant: Restaurant? {
        try? sample()
    }

    static var table: DiningTable? {
        restaurant?.tables.first
    }

    private static func viewModel(
        outcome: PreviewGetAvailabilityUseCase.Outcome,
        restaurant: Restaurant?
    ) -> RestaurantDetailsViewModel {
        RestaurantDetailsViewModel(
            restaurantID: RestaurantID(uuid(1)),
            getRestaurant: PreviewGetRestaurantUseCase(restaurant: restaurant),
            getAvailability: PreviewGetAvailabilityUseCase(outcome: outcome),
            bookTable: PreviewBookTableUseCase(),
            stateFactory: RestaurantDetailsViewStateFactory(formatting: formatting),
            dateProvider: PreviewDateProvider(now: now),
            formatting: formatting,
            debounceInterval: .milliseconds(300),
            onReservationCreated: { _ in }
        )
    }

    private static func sample() throws -> Restaurant {
        let day = DayHours(
            open: try TimeOfDay(hour: 10, minute: 0),
            close: try TimeOfDay(hour: 22, minute: 0)
        )
        let weekend = DayHours(
            open: try TimeOfDay(hour: 12, minute: 0),
            close: try TimeOfDay(hour: 2, minute: 0)
        )
        let days: [Weekday: DayHours?] = [
            .monday: nil,
            .tuesday: day,
            .wednesday: day,
            .thursday: day,
            .friday: weekend,
            .saturday: weekend,
            .sunday: day
        ]

        return try Restaurant(
            id: RestaurantID(uuid(1)),
            name: "Osteria Verde",
            address: Address(street: "вул. Городоцька, 12", city: "Львів"),
            timeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt,
            operatingHours: OperatingHours(days: days),
            tables: [DiningTable(id: DiningTableID(uuid(2)), label: "T3", seats: try Seats(4))],
            maxPartySize: try PartySize(10)
        )
    }

    /// Ідентифікатор із номера, а не з `UUID()`: генерація існує в застосунку рівно
    /// в одному місці, і вартовий валить збірку на кожній наступній.
    private static func uuid(_ seed: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, seed))
    }
}

#Preview("Деталі — столик вільний") {
    RestaurantDetailsPreview.view(
        RestaurantDetailsPreview.table.map { .available($0) } ?? .unavailable(.noTableAvailable)
    )
}

#Preview("Деталі — столик вільний, темна тема") {
    RestaurantDetailsPreview.view(
        RestaurantDetailsPreview.table.map { .available($0) } ?? .unavailable(.noTableAvailable)
    )
    .preferredColorScheme(.dark)
}

#Preview("Деталі — столик вільний, accessibility3") {
    RestaurantDetailsPreview.view(
        RestaurantDetailsPreview.table.map { .available($0) } ?? .unavailable(.noTableAvailable)
    )
    .dynamicTypeSize(.accessibility3)
}

#Preview("Деталі — завелика компанія") {
    RestaurantDetailsPreview.view(.unavailable(.partyTooLarge(max: 10)))
}

#Preview("Деталі — зачинено") {
    RestaurantDetailsPreview.view(.unavailable(.restaurantClosed))
}

#Preview("Деталі — столика немає") {
    RestaurantDetailsPreview.view(.unavailable(.noTableAvailable))
}

#Preview("Деталі — перевірка триває") {
    RestaurantDetailsPreview.view(.neverAnswers)
}

#Preview("Деталі — заклад не завантажився") {
    RestaurantDetailsPreview.failedView()
}
#endif
