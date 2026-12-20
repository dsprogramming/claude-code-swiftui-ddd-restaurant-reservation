import SwiftUI

/// Деталі бронювання — layout над готовим станом, і нічого понад те.
///
/// У `body` немає обчислень: статус, тон чипа, час у поясі закладу, підписи полів
/// і — головне — сама **наявність** дії скасування приходять готовими у `ViewState`
/// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)).
/// Правило [ТЗ, розділ 3.5](../../../../docs/01-Specification.md) «для завершеного або
/// скасованого кнопка відсутня, а не задизейблена» тут виражене опціоналом у стані, тому
/// воно перевіряється тестом фабрики, а не оком на симуляторі.
///
/// `Form`, а не картки зі `ScrollView`: екран є списком підписаних полів, а секції,
/// вирівнювання підписів і поведінка при `accessibility3` — те, що система вже робить
/// правильно.
struct ReservationDetailsView: View {
    @State private var viewModel: ReservationDetailsViewModel

    @Environment(\.spacing) private var spacing
    @Environment(\.palette) private var palette
    @Environment(\.typography) private var typography

    /// `@autoclosure` з тієї самої причини, що на трьох попередніх екранах:
    /// `State(wrappedValue:)` бере значення лише при першому створенні View, а звичайний
    /// параметр будував би ViewModel при кожній переоцінці `body` батька й одразу викидав
    /// разом із усім, що той устиг завантажити.
    init(viewModel: @autoclosure @escaping () -> ReservationDetailsViewModel) {
        _viewModel = State(wrappedValue: viewModel())
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        return content
            .background(palette.screenBackground)
            .navigationTitle(self.viewModel.state.title)
            .navigationBarTitleDisplayMode(.inline)
            // Перша задача завантажує деталі й перезапускається кнопкою повтору.
            // Друга виконує скасування: кнопка діалогу не має права створити `Task { }` сама,
            // бо така задача переживе екран (розділ 8), тому вона лише зсуває токен.
            .task(id: self.viewModel.reloadToken) { await self.viewModel.onAppear() }
            .task(id: self.viewModel.cancellationToken) { await self.viewModel.performCancellation() }
            .confirmationDialog(
                Text(verbatim: confirmation?.title ?? ""),
                isPresented: $viewModel.pendingConfirmation.isPresent,
                titleVisibility: .visible
            ) {
                if let confirmation {
                    Button(confirmation.confirmTitle, role: .destructive) {
                        self.viewModel.didConfirmCancellation()
                    }
                    .accessibilityIdentifier(AccessibilityID.confirmCancellation)

                    Button(confirmation.cancelTitle, role: .cancel) {}
                }
            } message: {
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
            // Відгук дає система, а не екран: успішне скасування нічим більше не помітне,
            // бо екран лишається на місці й змінює лише статус. Тригер — лічильник успіхів,
            // тож перший кадр екрана (нуль) відгуку не дає.
            .sensoryFeedback(.success, trigger: self.viewModel.completedCancellations)
    }

    /// Вичерпний `switch`: новий стан неможливо додати й забути намалювати.
    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading(_, let message):
            LoadingView(label: message)

        case .loaded(_, let loaded):
            details(of: loaded)

        case .failed(_, let message, let retryTitle):
            ErrorStateView(message: message, retryTitle: retryTitle) {
                viewModel.didTapRetry()
            }
        }
    }

    private func details(of loaded: ReservationDetailsViewState.Content) -> some View {
        Form {
            Section {
                StatusChip(title: loaded.statusTitle, tone: loaded.statusTone)
                    .padding(.vertical, spacing.extraSmall)
            }

            Section {
                ForEach(loaded.fields) { field in
                    FieldRow(field: field)
                }

                // Позначка поясу стоїть під полями часу, а не поруч із ними: вона пояснює
                // саме час, і при найбільшому Dynamic Type рядок поруч обрізав би одне з двох.
                if let note = loaded.timeZoneNote {
                    TimeZoneNote(text: note)
                }
            }

            if let cancelAction = loaded.cancelAction {
                Section {
                    cancelButton(for: cancelAction)
                }
            }
        }
        .scrollContentBackground(.hidden)
        // Зміна статусу анімується, бо разом із ним зникає кнопка скасування: без анімації
        // скасування виглядає як миттєва підміна екрана.
        .animation(.easeOut(duration: 0.2), value: loaded)
    }

    /// Дії немає взагалі, якщо бронювання неактивне — а не задизейбленої кнопки:
    /// та обіцяла б дію, якої правило BR-11 не дозволить ніколи.
    @ViewBuilder
    private func cancelButton(for action: ReservationDetailsViewState.CancelAction) -> some View {
        switch action {
        case .enabled(let title):
            Button(role: .destructive) {
                viewModel.didRequestCancellation()
            } label: {
                Text(verbatim: title)
                    .font(typography.buttonTitle)
                    .foregroundStyle(palette.destructiveText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, spacing.medium)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(AccessibilityID.cancel)

        case .inProgress(let title):
            // Кнопка замінюється індикатором, а не лишається натискною: друга команда
            // на те саме бронювання дала б відмову «вже скасоване» замість результату.
            // Підпис не малюється, але озвучується: голий індикатор VoiceOver читає
            // як «виконується» й не каже, що саме, — а зникла кнопка вже змінила екран.
            ProgressView()
                .accessibilityLabel(Text(verbatim: title))
                .frame(maxWidth: .infinity)
        }
    }

    private var confirmation: ReservationDetailsViewState.Confirmation? {
        loadedContent?.confirmation
    }

    private var alert: ReservationDetailsViewState.Alert? {
        loadedContent?.alert
    }

    private var loadedContent: ReservationDetailsViewState.Content? {
        guard case .loaded(_, let loaded) = viewModel.state else { return nil }
        return loaded
    }
}

/// Ідентифікатори елементів, які адресує наскрізний UI-тест
/// ([ADR-50](../../../../docs/03-Architecture.md)).
///
/// Ідентифікатор має лише **активна** дія скасування: індикатор на час роботи й
/// відсутність дії для неактивного бронювання — це різні стани екрана, і сценарій
/// перевіряє саме те, що після скасування адресувати більше нічого.
private enum AccessibilityID {
    static let cancel = "reservations.details.cancel"
    static let confirmCancellation = "reservations.details.confirmCancellation"
}

/// Підписане поле: «Адреса» ліворуч, значення праворуч.
///
/// Приватний тип у файлі свого екрана: власного сенсу поза цим списком він не має,
/// а винесений у `DesignSystem` він приніс би туди назви полів `ViewState`
/// ([ADR-26](../../../../docs/03-Architecture.md)).
private struct FieldRow: View {
    let field: ReservationDetailsViewState.Field

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        LabeledContent {
            Text(verbatim: field.value)
                .font(typography.rowDetail)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(verbatim: field.title)
                .font(typography.body)
                .foregroundStyle(palette.primaryText)
        }
        // Підпис і значення озвучуються разом: поокремо VoiceOver прочитав би «Столик»
        // і «T3» двома свайпами, розірвавши одну думку.
        .accessibilityElement(children: .combine)
    }
}

/// Позначка «за часом закладу».
private struct TimeZoneNote: View {
    let text: String

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        Text(verbatim: text)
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
    ///
    /// `guard shown == false` не косметичний: без нього діалог закривається в мить показу,
    /// бо SwiftUI пише `true` у біндинг одразу після відкриття. Друга копія того самого
    /// розширення, що на списку, — воно приватне для файлу свого екрана, бо винесене
    /// спільним місцем стало б розширенням `Binding` на весь застосунок заради двох викликів.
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
private struct PreviewGetReservationDetailsUseCase: GetReservationDetailsUseCase {
    enum Outcome: Sendable {
        case details(ReservationDetails)
        case failure
        case neverAnswers
    }

    let outcome: Outcome

    func execute(reservationID: ReservationID) async throws -> ReservationDetails {
        switch outcome {
        case .details(let details):
            return details
        case .failure:
            throw ReservationRepositoryError.notFound
        case .neverAnswers:
            // Стан завантаження інакше не побачити: справжня відповідь приходить швидше,
            // ніж превʼю встигає намалювати індикатор.
            try await Task.sleep(for: .seconds(3_600))
            throw ReservationRepositoryError.notFound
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
private enum ReservationDetailsPreview {
    /// 9 червня 2026 року, 13:13 за київським часом — та сама мить, що в превʼю списку.
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    /// Пояс пристрою — київський: заклад у превʼю стоїть у Токіо, тож позначка «за часом
    /// закладу» на знімку присутня.
    static let formatting = FormattingContext(
        locale: Locale(identifier: "uk_UA"),
        calendar: Calendar(identifier: .gregorian),
        deviceTimeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt
    )

    static func view(_ outcome: PreviewGetReservationDetailsUseCase.Outcome) -> some View {
        NavigationStack {
            ReservationDetailsView(
                viewModel: ReservationDetailsViewModel(
                    reservationID: ReservationID(uuid(1)),
                    getReservationDetails: PreviewGetReservationDetailsUseCase(outcome: outcome),
                    cancelReservation: PreviewCancelReservationUseCase(),
                    stateFactory: ReservationDetailsViewStateFactory(formatting: formatting),
                    dateProvider: PreviewDateProvider(now: now),
                    router: ReservationsRouter()
                )
            )
        }
    }

    /// Активне бронювання: єдиний стан, у якому на екрані є дія скасування.
    static var active: PreviewGetReservationDetailsUseCase.Outcome {
        outcome(cancelled: false)
    }

    /// Скасоване: той самий екран без кнопки скасування — саме та різниця, заради якої
    /// вимога [ТЗ, розділ 3.5](../../../../docs/01-Specification.md) написана окремим рядком.
    static var cancelled: PreviewGetReservationDetailsUseCase.Outcome {
        outcome(cancelled: true)
    }

    /// Побудова агрегату кидає, а превʼю не має де показати помилку фікстури: невдача
    /// перетворюється на стан відмови, який теж є намальованим станом, а не в краш.
    private static func outcome(cancelled: Bool) -> PreviewGetReservationDetailsUseCase.Outcome {
        guard let details = try? sample(cancelled: cancelled) else { return .failure }
        return .details(details)
    }

    private static func sample(cancelled: Bool) throws -> ReservationDetails {
        let restaurant = try restaurant()
        let reservation = try restaurant.reserve(
            id: ReservationID(uuid(1)),
            party: try PartySize(2),
            slot: TimeSlot(
                start: now.addingTimeInterval(30 * 3_600),
                duration: try ReservationDuration(minutes: 120)
            ),
            blockedBy: [],
            using: SmallestSufficientTableAllocation(),
            now: now,
            calendar: formatting.calendar
        )

        return try ReservationDetails(
            reservation: cancelled ? try reservation.cancel(at: now) : reservation,
            restaurant: restaurant
        )
    }

    private static func restaurant() throws -> Restaurant {
        let day = DayHours(open: try TimeOfDay(hour: 0, minute: 0), close: try TimeOfDay(hour: 0, minute: 0))

        return try Restaurant(
            id: RestaurantID(uuid(1)),
            name: "Нічна кухня",
            address: Address(street: "вул. Городоцька, 12", city: "Львів"),
            timeZone: TimeZone(identifier: "Asia/Tokyo") ?? .gmt,
            operatingHours: OperatingHours(
                days: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, day as DayHours?) })
            ),
            tables: [DiningTable(id: DiningTableID(uuid(1)), label: "T3", seats: try Seats(4))],
            maxPartySize: try PartySize(10)
        )
    }

    /// Ідентифікатор із номера, а не з `UUID()`: генерація існує в застосунку рівно
    /// в одному місці, і вартовий валить збірку на кожній наступній.
    private static func uuid(_ seed: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, seed))
    }
}

#Preview("Деталі бронювання — активне, світла тема") {
    ReservationDetailsPreview.view(ReservationDetailsPreview.active)
}

#Preview("Деталі бронювання — активне, темна тема") {
    ReservationDetailsPreview.view(ReservationDetailsPreview.active)
        .preferredColorScheme(.dark)
}

#Preview("Деталі бронювання — активне, accessibility3") {
    ReservationDetailsPreview.view(ReservationDetailsPreview.active)
        .dynamicTypeSize(.accessibility3)
}

#Preview("Деталі бронювання — скасоване, без дії") {
    ReservationDetailsPreview.view(ReservationDetailsPreview.cancelled)
}

#Preview("Деталі бронювання — помилка") {
    ReservationDetailsPreview.view(.failure)
}

#Preview("Деталі бронювання — завантаження") {
    ReservationDetailsPreview.view(.neverAnswers)
}
#endif
