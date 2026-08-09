/// Усе, що потрібно екрану деталей бронювання для рендеру, і нічого понад те.
///
/// Enum із тих самих причин, що й на трьох попередніх екранах: комбінація «завантажується
/// й одночасно помилка» не існує як значення, а `switch` у View лишається вичерпним
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// Заголовок несе **кожен** стан, а не лише завантажений: панель навігації існує з першого
/// кадру, і стан, який її не описує, змусив би View домальовувати рядок від себе — тобто
/// завести другого господаря локалізації поруч із фабрикою ([ADR-38](../../../../docs/03-Architecture.md)).
///
/// **Усередині лише готові рядки.** Жодного `Date`, `TimeSlot` чи `ReservationStatus`:
/// доти, доки їх тут немає, форматування фізично не може розповзтися по `body`
/// ([ADR-39](../../../../docs/03-Architecture.md)).
enum ReservationDetailsViewState: Sendable, Equatable {
    case loading(title: String, message: String)
    case loaded(title: String, content: Content)
    case failed(title: String, message: String, retryTitle: String)
}

extension ReservationDetailsViewState {
    /// Заголовок панелі навігації — однаковий у всіх трьох станах.
    ///
    /// Назва закладу заголовком не стає свідомо: вона відома лише в завантаженому стані,
    /// і панель, що змінює підпис після відповіді сховища, читається як перехід на інший
    /// екран замість появи даних на тому самому.
    var title: String {
        switch self {
        case .loading(let title, _), .loaded(let title, _), .failed(let title, _, _):
            title
        }
    }

    /// Підписане поле картки: «Адреса», «Столик», «Гості».
    ///
    /// Список полів, а не набір іменованих властивостей: View малює їх однаковим циклом,
    /// а тест знаходить потрібне за `id`, не залежачи від порядку — той є питанням верстки
    /// й може змінитись без жодної зміни правил.
    struct Field: Sendable, Equatable, Identifiable {
        let id: FieldKind
        let title: String
        let value: String
    }

    /// Що саме за поле — за змістом, а не за підписом.
    ///
    /// Окремий тип, а не порівняння локалізованого заголовка: тест, який шукав би поле
    /// за словом «Адреса», падав би від перекладу застосунку. Те саме рішення, що
    /// й `RowGroupKind` на сусідньому екрані.
    enum FieldKind: Sendable, Equatable {
        case restaurant
        case address
        case date
        case time
        case table
        case guests
    }

    /// Дія скасування у панелі навігації; `nil` у `Content` — дії немає взагалі.
    ///
    /// Enum замість пари «заголовок + `isEnabled`»: стан «дію видно, вона активна й водночас
    /// триває» не існує, а вимога [ТЗ, розділ 3.5](../../../../docs/01-Specification.md)
    /// «для завершеного або скасованого кнопка **відсутня**, а не задизейблена» виражена
    /// опціоналом навколо цього типу, тобто відсутністю значення, а не його варіантом.
    enum CancelAction: Sendable, Equatable {
        case enabled(title: String)
        case inProgress(title: String)
    }

    struct Content: Sendable, Equatable {
        let statusTitle: String

        /// Семантичний тон `DesignSystem`, а не колір і не доменний статус: мапінг робить
        /// фабрика, бо тільки вона знає обидві мови ([ADR-26](../../../../docs/03-Architecture.md)).
        let statusTone: Tone

        let fields: [Field]

        /// «за часом закладу» — лише коли пояс закладу відрізняється від поясу пристрою
        /// ([ADR-46](../../../../docs/03-Architecture.md)). `nil` у звичайному випадку,
        /// коли гість і заклад в одному поясі.
        let timeZoneNote: String?

        /// `nil` — скасувати не можна, і дії на екрані немає.
        let cancelAction: CancelAction?

        /// Тексти діалогу підтвердження.
        ///
        /// Живуть у стані, хоч сам факт показу тримає роутер ([ADR-45](../../../../docs/03-Architecture.md),
        /// [ADR-47](../../../../docs/03-Architecture.md)): діалог питає користувача словами,
        /// а показувані слова належать `ViewStateFactory`.
        let confirmation: Confirmation

        /// `nil` — відмови не було. Окремого прапорця «показати алерт» немає свідомо:
        /// два поля дали б стан «показано, але нема чого показувати».
        let alert: Alert?

        /// Поле за змістом, а не за місцем у масиві.
        func field(_ kind: FieldKind) -> Field? {
            fields.first { $0.id == kind }
        }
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
