/// Усе, що потрібно екрану списку бронювань для рендеру, і нічого понад те.
///
/// Enum із тих самих причин, що на обох екранах каталогу: комбінація «завантажується
/// й одночасно помилка» тут не існує як значення, а `switch` у View лишається вичерпним
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// **Усередині лише готові рядки.** Жодного `Date`, `TimeSlot` чи `ReservationStatus`:
/// доти, доки їх тут немає, форматування фізично не може розповзтися по `body`.
/// Єдиний доменний тип — `ReservationID` у ролі ідентифікатора рядка, і допущений він
/// саме як ідентифікатор: прочитати з нього дані бронювання неможливо
/// ([ADR-39](../../../../docs/03-Architecture.md)).
enum ReservationListViewState: Sendable, Equatable {
    case loading(message: String)
    case empty(EmptyState)
    case loaded(Loaded)
    case failed(message: String, retryTitle: String)
}

extension ReservationListViewState {
    /// Скільки активних бронювань показує екран **зараз**.
    ///
    /// `nil` означає «стан не знає числа», і це не те саме, що нуль: під час завантаження
    /// і при відмові список не бачив сховища, тож обнуляти бейдж вкладки він не має права
    /// ([ADR-44](../../../../docs/03-Architecture.md)). Невдале оновлення інакше стирало б
    /// бейдж, і користувач бачив би вкладку без бронювань замість вкладки з невідомим числом.
    ///
    /// Число береться з уже побудованого стану, а не рахується поруч із ним: так бейдж
    /// і екран не можуть розійтися навіть теоретично.
    var activeCount: Int? {
        switch self {
        case .loading, .failed:
            nil
        case .empty:
            0
        case .loaded(let loaded):
            loaded.sections.first { $0.kind == .active }?.rows.count ?? 0
        }
    }

    /// Порожній стан несе два рядки: заголовок називає факт, пояснення підказує вихід.
    /// Без другого рядка порожній екран не відрізняється від збою завантаження.
    struct EmptyState: Sendable, Equatable {
        let title: String
        let message: String
    }

    /// Завантажений екран: секції, тексти підтвердження й, можливо, повідомлення про відмову.
    ///
    /// Алерт лежить **тут**, поруч із рядками, а не в роутері
    /// ([ADR-45](../../../../docs/03-Architecture.md)). Практичний наслідок — правило
    /// «після невдалого скасування список не змінився» перевіряється одним порівнянням
    /// значень, а не звіркою двох незалежних об'єктів.
    struct Loaded: Sendable, Equatable {
        let sections: [RowGroup]

        /// Тексти діалогу підтвердження.
        ///
        /// Живуть у стані, хоч сам факт показу тримає роутер: діалог питає користувача
        /// словами, а показувані слова належать `ViewStateFactory`
        /// ([ADR-38](../../../../docs/03-Architecture.md)). Від даних вони не залежать,
        /// тому лежать на екрані цілком, а не в кожному рядку окремо.
        let confirmation: Confirmation

        /// `nil` — відмови не було. Окремого прапорця «показати алерт» немає свідомо:
        /// два поля дали б стан «показано, але нема чого показувати».
        let alert: Alert?
    }

    /// Яка це секція — не за заголовком, а за змістом.
    ///
    /// Окремий тип, а не порівняння локалізованого заголовка: тест, який відрізняв би
    /// секції за рядком «Активні», падав би від перекладу застосунку.
    enum RowGroupKind: Sendable, Equatable {
        case active
        case history
    }

    struct RowGroup: Sendable, Equatable, Identifiable {
        let kind: RowGroupKind
        let title: String
        let rows: [Row]

        /// Ідентичність секції — її вид: секцій рівно дві, і жодна не може повторитись.
        var id: RowGroupKind { kind }
    }

    /// Рядок списку.
    ///
    /// `cancelTitle` — `nil`, якщо скасувати не можна. Саме `nil`, а не прапорець
    /// `isCancellable` поруч із заголовком: правило [ТЗ, розділ 3.5](../../../../docs/01-Specification.md)
    /// вимагає **відсутності** дії, а не задизейбленої, і опціонал робить неможливим
    /// стан «дії немає, але підпис до неї є».
    struct Row: Sendable, Equatable, Identifiable {
        let id: ReservationID
        let restaurantName: String
        let tableLabel: String

        /// Дата й час одним рядком, уже в поясі закладу.
        let schedule: String

        /// «за часом закладу» — лише коли пояс закладу відрізняється від поясу пристрою
        /// ([ADR-46](../../../../docs/03-Architecture.md)). `nil` у звичайному випадку,
        /// коли гість і заклад в одному поясі, бо позначка в кожному рядку була б шумом,
        /// який навчає її не читати.
        let timeZoneNote: String?

        /// Кількість гостей словами: «1 гість», «2 гостя», «5 гостей».
        /// Множину складає String Catalog, а не `if count == 1`.
        let guests: String

        let statusTitle: String

        /// Семантичний тон `DesignSystem`, а не колір і не доменний статус: мапінг робить
        /// фабрика, бо тільки вона знає обидві мови ([ADR-26](../../../../docs/03-Architecture.md)).
        let statusTone: Tone

        /// Підпис дії скасування; `nil` — дії немає.
        let cancelTitle: String?
    }

    /// Тексти діалогу підтвердження скасування.
    struct Confirmation: Sendable, Equatable {
        let title: String
        let message: String
        let confirmTitle: String
        let cancelTitle: String
    }

    /// Повідомлення про невдале скасування.
    struct Alert: Sendable, Equatable {
        let title: String
        let message: String
        let dismissTitle: String
    }
}
