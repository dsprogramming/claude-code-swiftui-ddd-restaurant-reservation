import SwiftUI

/// Список закладів — layout над готовим станом, і нічого понад те.
///
/// У `body` немає обчислень: «відчинено зараз», рядок розкладу й тон бейджа приходять
/// готовими у `ViewState` ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)).
/// Обчислення тут виглядало б безпечно й коштувало б двічі: воно виконується на кожній
/// перемальовці й не має тесту, бо `body` тестами не покривається.
struct RestaurantListView: View {
    @State private var viewModel: RestaurantListViewModel

    @Environment(\.spacing) private var spacing
    @Environment(\.palette) private var palette

    /// `@autoclosure`, бо `State(wrappedValue:)` бере значення лише при першому створенні
    /// View: звичайний параметр обчислювався б при кожній переоцінці `body` батька
    /// й одразу викидався разом із усім, що ViewModel устиг завантажити.
    init(viewModel: @autoclosure @escaping () -> RestaurantListViewModel) {
        _viewModel = State(wrappedValue: viewModel())
    }

    var body: some View {
        content
            .background(palette.screenBackground)
            // `.task`, а не `Task { }` в `onAppear`: SwiftUI скасовує її при зникненні
            // екрана, тому відповідь, що прийшла запізно, нікуди не запишеться.
            // `id:` дає кнопці повтору перезапустити рівно цю задачу замість того,
            // щоб заводити власну, яка переживе екран.
            .task(id: viewModel.reloadToken) { await viewModel.onAppear() }
            .refreshable { await viewModel.refresh() }
    }

    /// Вичерпний `switch`: новий стан неможливо додати й забути намалювати.
    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading(let message):
            LoadingView(label: message)

        case .empty(let empty):
            EmptyStateView(title: empty.title, message: empty.message)

        case .loaded(let rows):
            list(of: rows)

        case .failed(let message, let retryTitle):
            ErrorStateView(message: message, retryTitle: retryTitle) {
                viewModel.didTapRetry()
            }
        }
    }

    /// `ScrollView` + `LazyVStack`, а не `List`: рядок уже має власну поверхню від `Card`,
    /// і системна комірка додала б до неї другий фон із власними відступами.
    private func list(of rows: [RestaurantListViewState.Row]) -> some View {
        ScrollView {
            LazyVStack(spacing: spacing.medium) {
                // Ідентичність рядка — доменний ідентифікатор із `Row.id`, не позиція:
                // інакше після оновлення списку SwiftUI анімував би підміну вмісту
                // однієї й тієї самої комірки замість появи нового закладу.
                ForEach(rows) { row in
                    Button {
                        viewModel.didSelectRestaurant(row.id)
                    } label: {
                        RestaurantRow(row: row)
                    }
                    // Без цього кнопка пофарбувала б увесь вміст картки в акцентний колір.
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(AccessibilityID.row)
                }
            }
            .padding(spacing.large)
        }
    }
}

/// Ідентифікатори елементів, які адресує наскрізний UI-тест
/// ([ADR-50](../../../../docs/03-Architecture.md)).
///
/// Не локалізуються й не виводяться з показуваного тексту: пошук за написом прив'язав би
/// тест до рядків, які вичитуються й перекладаються, а пошук за позицією двічі влучав
/// у кнопку таб-бару замість картки закладу.
///
/// Ідентифікатор один на всі картки: сценарій заходить у **перший** заклад каталогу,
/// і нумерувати решту означало б завести імена, яких ніхто не адресує.
private enum AccessibilityID {
    static let row = "catalog.list.row"
}

/// Одна картка списку.
///
/// Приватний тип у файлі свого екрана: власного сенсу поза цим списком він не має,
/// а винесений у `DesignSystem` він приніс би туди назви полів `ViewState` — тобто
/// знання про домен, від якого `DesignSystem` відгороджений
/// ([ADR-26](../../../../docs/03-Architecture.md)).
private struct RestaurantRow: View {
    let row: RestaurantListViewState.Row

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Card {
            Text(verbatim: row.name)
                .font(typography.rowTitle)
                .foregroundStyle(palette.primaryText)

            Text(verbatim: row.address)
                .font(typography.rowDetail)
                .foregroundStyle(palette.secondaryText)

            // Годинник і бейдж стоять поруч на звичайних розмірах і одне під одним на
            // accessibility-розмірах: там горизонтальний варіант обрізав би або розклад,
            // або бейдж. Перемикаємось за `dynamicTypeSize`, а не через `ViewThatFits`:
            // accessibility audit XCUITest позначає дітей `ViewThatFits` як такі, що
            // підтримують Dynamic Type лише частково, навіть коли шрифт — системний стиль.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: spacing.small) {
                    hours
                    StatusChip(title: row.openTitle, tone: row.openTone)
                }
            } else {
                HStack(spacing: spacing.small) {
                    hours
                    Spacer(minLength: spacing.small)
                    StatusChip(title: row.openTitle, tone: row.openTone)
                }
            }
        }
        // Рядок озвучується як один елемент: назва, адреса, розклад, стан. Поокремо
        // VoiceOver змусив би свайпати чотири рази, щоб зрозуміти одну картку.
        .accessibilityElement(children: .combine)
    }

    private var hours: some View {
        Text(verbatim: row.hours)
            .font(typography.rowDetail)
            .foregroundStyle(palette.secondaryText)
    }
}

#if DEBUG
/// Стаби превʼю живуть тут, а не в `TestSupport`: та тека лінкується лише тестовим
/// таргетом і превʼю її не бачать, а перенесення її в основний таргет поклало б фейки
/// в бандл користувача ([ADR-36](../../../../docs/03-Architecture.md)).
private struct PreviewGetRestaurantsUseCase: GetRestaurantsUseCase {
    enum Outcome: Sendable {
        case restaurants([Restaurant])
        case failure
        case neverAnswers
    }

    let outcome: Outcome

    func execute() async throws -> [Restaurant] {
        switch outcome {
        case .restaurants(let restaurants):
            return restaurants
        case .failure:
            throw RestaurantRepositoryError.notFound
        case .neverAnswers:
            // Стан завантаження інакше не побачити: справжня відповідь приходить швидше,
            // ніж превʼю встигає намалювати індикатор.
            try await Task.sleep(for: .seconds(3_600))
            return []
        }
    }
}

private struct PreviewDateProvider: DateProvider {
    let now: Date
}

/// `@MainActor` — бо збирає View й ViewModel, а обидва ізольовані до головного актора.
/// Без анотації тип лишався б `nonisolated`, і кожен виклик перетинав би межу ізоляції.
@MainActor
private enum RestaurantListPreview {
    /// 9 червня 2026 року, 13:13 за київським часом: перший заклад (10:00–22:00) уже
    /// відчинений, другий (18:00–02:00) ще ні. Мить фіксована, щоб на одному знімку були
    /// обидва тони бейджа — на живому годиннику превʼю показувало б то один, то обидва.
    static let now = Date(timeIntervalSince1970: 1_781_000_000)

    /// Пояс пристрою збігається з поясом закладів фікстури: цей екран позначки поясу
    /// не показує, і розбіжність тут лише вигадала б умову, якої превʼю не ілюструє.
    static let formatting = FormattingContext(
        locale: Locale(identifier: "uk_UA"),
        calendar: Calendar(identifier: .gregorian),
        deviceTimeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt
    )

    /// Побудова агрегату кидає, а превʼю не має де показати помилку фікстури: порожній
    /// список теж є намальованим станом, тож невдача перетворюється на нього, а не в краш.
    static var restaurants: [Restaurant] {
        (try? sample()) ?? []
    }

    static func view(_ outcome: PreviewGetRestaurantsUseCase.Outcome) -> some View {
        NavigationStack {
            RestaurantListView(
                viewModel: RestaurantListViewModel(
                    getRestaurants: PreviewGetRestaurantsUseCase(outcome: outcome),
                    stateFactory: RestaurantListViewStateFactory(formatting: formatting),
                    dateProvider: PreviewDateProvider(now: now),
                    router: CatalogRouter()
                )
            )
        }
    }

    private static func sample() throws -> [Restaurant] {
        [
            try restaurant(seed: 1, name: "Osteria Verde", street: "вул. Городоцька, 12", city: "Львів",
                           open: 10, close: 22),
            try restaurant(seed: 2, name: "Нічна кухня", street: "просп. Науки, 3", city: "Харків",
                           open: 18, close: 2)
        ]
    }

    private static func restaurant(
        seed: UInt8,
        name: String,
        street: String,
        city: String,
        open: Int,
        close: Int
    ) throws -> Restaurant {
        let day = DayHours(
            open: try TimeOfDay(hour: open, minute: 0),
            close: try TimeOfDay(hour: close, minute: 0)
        )

        return try Restaurant(
            id: RestaurantID(uuid(seed)),
            name: name,
            address: Address(street: street, city: city),
            timeZone: TimeZone(identifier: "Europe/Kyiv") ?? .gmt,
            operatingHours: OperatingHours(
                days: Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0, day as DayHours?) })
            ),
            tables: [DiningTable(id: DiningTableID(uuid(seed)), label: "T1", seats: try Seats(4))],
            maxPartySize: try PartySize(10)
        )
    }

    /// Ідентифікатор із номера, а не з `UUID()`: генерація існує в застосунку рівно
    /// в одному місці, і вартовий валить збірку на кожній наступній.
    private static func uuid(_ seed: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, seed))
    }
}

#Preview("Список — завантажено, світла тема") {
    RestaurantListPreview.view(.restaurants(RestaurantListPreview.restaurants))
}

#Preview("Список — завантажено, темна тема") {
    RestaurantListPreview.view(.restaurants(RestaurantListPreview.restaurants))
        .preferredColorScheme(.dark)
}

#Preview("Список — завантажено, accessibility3") {
    RestaurantListPreview.view(.restaurants(RestaurantListPreview.restaurants))
        .dynamicTypeSize(.accessibility3)
}

#Preview("Список — порожньо") {
    RestaurantListPreview.view(.restaurants([]))
}

#Preview("Список — помилка") {
    RestaurantListPreview.view(.failure)
}

#Preview("Список — завантаження") {
    RestaurantListPreview.view(.neverAnswers)
}
#endif
