import SwiftUI

/// Список бронювань — layout над готовим станом, і нічого понад те.
///
/// У `body` немає обчислень: поділ на секції, статус, час у поясі закладу й доступність
/// дії скасування приходять готовими у `ViewState`
/// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)).
///
/// `List`, а не `ScrollView` зі стеком, як на списку закладів: `.swipeActions` існує лише
/// в комірці `List`, і відтворювати свайп жестами вручну означало б написати свою версію
/// того, що система вже вміє робити доступним для VoiceOver і Switch Control.
struct ReservationListView: View {
    @State private var viewModel: ReservationListViewModel

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    /// `@autoclosure`, бо `State(wrappedValue:)` бере значення лише при першому створенні
    /// View: звичайний параметр обчислювався б при кожній переоцінці `body` батька
    /// й одразу викидався разом із усім, що ViewModel устиг завантажити.
    init(viewModel: @autoclosure @escaping () -> ReservationListViewModel) {
        _viewModel = State(wrappedValue: viewModel())
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        return content
            .background(palette.screenBackground)
            // `.task`, а не `Task { }` в `onAppear`: SwiftUI скасовує її при зникненні
            // екрана, тому відповідь, що прийшла запізно, нікуди не запишеться.
            // Вона ж дає перезавантаження при поверненні на вкладку: `TabView` знімає
            // вміст неактивної вкладки, і повернення запускає задачу заново.
            .task(id: viewModel.reloadToken) { await self.viewModel.onAppear() }
            // Друга задача — робота скасування. Окрема, бо в неї власний привід
            // перезапуску: кнопка діалогу не має права створити задачу сама
            // (розділ 8), тому вона зсуває токен, а роботу підхоплює SwiftUI.
            .task(id: viewModel.cancellationToken) { await self.viewModel.performCancellation() }
            .refreshable { await self.viewModel.refresh() }
            .confirmationDialog(
                Text(verbatim: confirmation?.title ?? ""),
                isPresented: $viewModel.pendingConfirmation.isPresent,
                titleVisibility: .visible,
                presenting: viewModel.pendingConfirmation
            ) { id in
                if let confirmation {
                    Button(confirmation.confirmTitle, role: .destructive) {
                        self.viewModel.didConfirmCancellation(of: id)
                    }
                    Button(confirmation.cancelTitle, role: .cancel) {}
                }
            } message: { _ in
                if let confirmation {
                    Text(verbatim: confirmation.message)
                }
            }
            .alert(
                Text(verbatim: alert?.title ?? ""),
                isPresented: $viewModel.isShowingAlert,
                presenting: alert
            ) { alert in
                Button(alert.dismissTitle) { self.viewModel.didDismissAlert() }
            } message: { alert in
                Text(verbatim: alert.message)
            }
    }

    /// Вичерпний `switch`: новий стан неможливо додати й забути намалювати.
    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading(let message):
            LoadingView(label: message)

        case .empty(let empty):
            EmptyStateView(title: empty.title, message: empty.message)

        case .loaded(let loaded):
            list(of: loaded.sections)

        case .failed(let message, let retryTitle):
            ErrorStateView(message: message, retryTitle: retryTitle) {
                viewModel.didTapRetry()
            }
        }
    }

    private func list(of sections: [ReservationListViewState.RowGroup]) -> some View {
        List {
            // Ідентичність секції — її вид, рядка — доменний ідентифікатор бронювання.
            // Саме на ній тримається анімований переїзд рядка в історію: за позицією
            // SwiftUI побачив би не переміщення, а підміну вмісту двох комірок.
            ForEach(sections) { section in
                Section {
                    ForEach(section.rows) { row in
                        Button {
                            viewModel.didSelectReservation(row.id)
                        } label: {
                            ReservationRow(row: row)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            // Дії немає взагалі, якщо бронювання неактивне: задизейблена
                            // кнопка обіцяла б дію, якої правило BR-11 не дозволяє.
                            if let cancelTitle = row.cancelTitle {
                                Button(cancelTitle, role: .destructive) {
                                    viewModel.didRequestCancellation(row.id)
                                }
                            }
                        }
                    }
                } header: {
                    Text(verbatim: section.title)
                        .font(typography.caption)
                        .foregroundStyle(palette.secondaryText)
                        .accessibilityIdentifier(AccessibilityID.section(section.kind))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        // Анімація живе тут, а не у ViewModel: той не імпортує SwiftUI, і переїзд рядка
        // в історію є подією рендеру, а не рішенням про стан.
        .animation(.default, value: viewModel.state)
    }

    private var confirmation: ReservationListViewState.Confirmation? {
        guard case .loaded(let loaded) = viewModel.state else { return nil }
        return loaded.confirmation
    }

    private var alert: ReservationListViewState.Alert? {
        guard case .loaded(let loaded) = viewModel.state else { return nil }
        return loaded.alert
    }
}

/// Ідентифікатори елементів, які адресує наскрізний UI-тест
/// ([ADR-50](../../../../docs/03-Architecture.md)).
///
/// Ідентифікатор секції виводиться з її **виду**, а не з заголовка: заголовок
/// локалізований і вичитується, а вид — доменний поділ на активні й історію, тобто
/// рівно те, що сценарій і перевіряє, коли шукає скасоване бронювання в історії.
private enum AccessibilityID {
    static func section(_ kind: ReservationListViewState.RowGroupKind) -> String {
        switch kind {
        case .active: "reservations.list.section.active"
        case .history: "reservations.list.section.history"
        }
    }
}

/// Один рядок списку.
///
/// Приватний тип у файлі свого екрана: власного сенсу поза цим списком він не має,
/// а винесений у `DesignSystem` він приніс би туди назви полів `ViewState`
/// ([ADR-26](../../../../docs/03-Architecture.md)).
private struct ReservationRow: View {
    let row: ReservationListViewState.Row

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.small) {
            Text(verbatim: row.restaurantName)
                .font(typography.rowTitle)
                .foregroundStyle(palette.primaryText)

            Text(verbatim: row.schedule)
                .font(typography.rowDetail)
                .foregroundStyle(palette.primaryText)

            // Позначка поясу стоїть під часом, а не поруч: вона пояснює саме час,
            // і при найбільшому Dynamic Type рядок поруч обрізав би одне з двох.
            if let note = row.timeZoneNote {
                Text(verbatim: note)
                    .font(typography.rowDetail)
                    .foregroundStyle(palette.secondaryText)
            }

            // Столик, гості й стан вміщаються в рядок на звичайних розмірах і стають
            // стовпчиком на accessibility-розмірах. Перемикаємось за `dynamicTypeSize`,
            // а не через `ViewThatFits`: accessibility audit XCUITest позначає дітей
            // `ViewThatFits` як такі, що підтримують Dynamic Type лише частково.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: spacing.small) {
                    details
                    StatusChip(title: row.statusTitle, tone: row.statusTone)
                }
            } else {
                HStack(spacing: spacing.small) {
                    details
                    Spacer(minLength: spacing.small)
                    StatusChip(title: row.statusTitle, tone: row.statusTone)
                }
            }
        }
        .padding(.vertical, spacing.small)
        // Рядок озвучується як один елемент: заклад, час, столик, гості, стан.
        // Поокремо VoiceOver змусив би свайпати п'ять разів заради однієї комірки.
        .accessibilityElement(children: .combine)
    }

    /// Проміжок `medium`, а не `small`, як у решті рядка: обидва тексти закінчуються
    /// й починаються цифрою («Столик T1» і «2 гості»), і при `accessibility3` вузький
    /// проміжок зливає їх у «T1 2» — прохід по знімках на кроці 20 показав саме це.
    private var details: some View {
        HStack(spacing: spacing.medium) {
            Text(verbatim: row.tableLabel)
            Text(verbatim: row.guests)
        }
        .font(typography.rowDetail)
        .foregroundStyle(palette.secondaryText)
    }
}

private extension Binding where Value == ReservationID? {
    /// Біндинг «показано / закрито» над опційним значенням.
    ///
    /// `.confirmationDialog` вимагає окремого `isPresented`, а мішень діалогу — опціонал:
    /// без цього переходу в екрана з'явилося б друге поле «чи показано», і стало б можливим
    /// розходження між ним і самою мішенню.
    var isPresent: Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue != nil },
            set: { shown in
                guard shown == false else { return }
                wrappedValue = nil
            }
        )
    }
}

#if DEBUG
/// Стаби превʼю живуть тут, а не в `TestSupport`: та тека лінкується лише тестовим таргетом
/// і превʼю її не бачать, а перенесення її в основний таргет поклало б фейки в бандл
/// користувача ([ADR-36](../../../../docs/03-Architecture.md)).
private struct PreviewGetReservationsUseCase: GetReservationsUseCase {
    enum Outcome: Sendable {
        case summaries([ReservationSummary])
        case failure
        case neverAnswers
    }

    let outcome: Outcome

    func execute() async throws -> [ReservationSummary] {
        switch outcome {
        case .summaries(let summaries):
            return summaries
        case .failure:
            throw ReservationRepositoryError.notFound
        case .neverAnswers:
            // Стан завантаження інакше не побачити: справжня відповідь приходить швидше,
            // ніж превʼю встигає намалювати індикатор.
            try await Task.sleep(for: .seconds(3_600))
            return []
        }
    }
}

/// Скасування у превʼю нічого не робить: канвас не малює наслідків, а справжня відповідь
/// підмінила б показаний стан рівно тоді, коли на нього дивляться.
private struct PreviewCancelReservationUseCase: CancelReservationUseCase {
    func execute(reservationID: ReservationID) async throws -> Reservation {
        throw ReservationRepositoryError.notFound
    }
}

private struct PreviewDateProvider: DateProvider {
    let now: Date
}

/// `@MainActor` — бо збирає View й ViewModel, а обидва ізольовані до головного актора.
@MainActor
private enum ReservationListPreview {
    /// 9 червня 2026 року, 13:13 за київським часом — та сама мить, що в превʼю каталогу.
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    /// Пояс пристрою — київський, пояс другого закладу — токійський: на одному знімку
    /// видно і рядок без позначки поясу, і рядок із нею.
    static let formatting = FormattingContext(
        locale: Locale(identifier: "uk_UA"),
        calendar: Calendar(identifier: .gregorian),
        deviceTimeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt
    )

    /// Побудова агрегату кидає, а превʼю не має де показати помилку фікстури: порожній
    /// список теж є намальованим станом, тож невдача перетворюється на нього, а не в краш.
    static var summaries: [ReservationSummary] {
        (try? sample()) ?? []
    }

    static func view(_ outcome: PreviewGetReservationsUseCase.Outcome) -> some View {
        NavigationStack {
            ReservationListView(
                viewModel: ReservationListViewModel(
                    getReservations: PreviewGetReservationsUseCase(outcome: outcome),
                    cancelReservation: PreviewCancelReservationUseCase(),
                    stateFactory: ReservationListViewStateFactory(formatting: formatting),
                    dateProvider: PreviewDateProvider(now: now),
                    router: ReservationsRouter(),
                    onActiveCountChanged: { _ in }
                )
            )
        }
    }

    /// Три рядки: активне сьогодні, активне в чужому поясі й скасоване.
    /// Разом вони дають обидві секції, усі три тони чипа й обидва стани позначки поясу.
    private static func sample() throws -> [ReservationSummary] {
        let kyiv = try restaurant(seed: 1, name: "Osteria Verde", timeZone: "Europe/Kyiv")
        let tokyo = try restaurant(seed: 2, name: "Нічна кухня", timeZone: "Asia/Tokyo")

        return [
            try summary(in: kyiv, startingIn: 3 * 3_600, seed: 1),
            try summary(in: tokyo, startingIn: 30 * 3_600, seed: 2),
            try summary(in: kyiv, startingIn: 5 * 3_600, seed: 3, cancelled: true)
        ]
    }

    private static func summary(
        in restaurant: Restaurant,
        startingIn offset: TimeInterval,
        seed: UInt8,
        cancelled: Bool = false
    ) throws -> ReservationSummary {
        let reservation = try restaurant.reserve(
            id: ReservationID(uuid(seed)),
            party: try PartySize(Int(seed) + 1),
            slot: TimeSlot(start: now.addingTimeInterval(offset), duration: try ReservationDuration(minutes: 120)),
            blockedBy: [],
            using: SmallestSufficientTableAllocation(),
            now: now,
            calendar: formatting.calendar
        )

        return try ReservationSummary(
            reservation: cancelled ? try reservation.cancel(at: now) : reservation,
            restaurant: restaurant
        )
    }

    private static func restaurant(seed: UInt8, name: String, timeZone: String) throws -> Restaurant {
        let day = DayHours(open: try TimeOfDay(hour: 0, minute: 0), close: try TimeOfDay(hour: 0, minute: 0))

        return try Restaurant(
            id: RestaurantID(uuid(seed)),
            name: name,
            address: Address(street: "вул. Городоцька, 12", city: "Львів"),
            timeZone: TimeZone(identifier: timeZone) ?? .gmt,
            operatingHours: OperatingHours(
                days: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, day as DayHours?) })
            ),
            tables: [DiningTable(id: DiningTableID(uuid(seed)), label: "T\(seed)", seats: try Seats(6))],
            maxPartySize: try PartySize(10)
        )
    }

    /// Ідентифікатор із номера, а не з `UUID()`: генерація існує в застосунку рівно
    /// в одному місці, і вартовий валить збірку на кожній наступній.
    private static func uuid(_ seed: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, seed))
    }
}

#Preview("Бронювання — завантажено, світла тема") {
    ReservationListPreview.view(.summaries(ReservationListPreview.summaries))
}

#Preview("Бронювання — завантажено, темна тема") {
    ReservationListPreview.view(.summaries(ReservationListPreview.summaries))
        .preferredColorScheme(.dark)
}

#Preview("Бронювання — завантажено, accessibility3") {
    ReservationListPreview.view(.summaries(ReservationListPreview.summaries))
        .dynamicTypeSize(.accessibility3)
}

#Preview("Бронювання — порожньо") {
    ReservationListPreview.view(.summaries([]))
}

#Preview("Бронювання — помилка") {
    ReservationListPreview.view(.failure)
}

#Preview("Бронювання — завантаження") {
    ReservationListPreview.view(.neverAnswers)
}
#endif
