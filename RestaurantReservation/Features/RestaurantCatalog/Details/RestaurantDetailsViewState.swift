import Foundation

/// Усе, що потрібно екрану деталей закладу для рендеру, і нічого понад те.
///
/// Enum із тих самих причин, що й на списку: комбінація «завантажується й одночасно помилка»
/// не існує як значення, а `switch` у View лишається вичерпним
/// ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// Полів форми тут немає навмисно. `state` — `private(set)`, а `@Bindable` вимагає полів,
/// у які View пише напряму, тож дата, час, тривалість і кількість гостей живуть у ViewModel
/// ([ADR-42](../../../../docs/03-Architecture.md)). Сюди приходить лише те, що з них **виведено**:
/// підписи, вибірки, межі й результат перевірки доступності.
enum RestaurantDetailsViewState: Sendable, Equatable {
    case loading(message: String)
    case loaded(Content)
    case failed(message: String, retryTitle: String)
}

extension RestaurantDetailsViewState {
    /// Поле форми, якого стосується повідомлення про відмову.
    ///
    /// `request` — не поле, а весь запит: `noTableAvailable` не має винного серед чотирьох
    /// параметрів, бо столика немає саме для їхньої комбінації ([ADR-43](../../../../docs/03-Architecture.md)).
    enum Field: Sendable, Equatable, CaseIterable {
        case date
        case time
        case guests
        case request
    }

    /// Результат перевірки доступності — рівно три взаємовиключні стани.
    ///
    /// Відмова несе адресу поля й один текст, а не набір повідомлень по полях:
    /// `Restaurant.checkAvailability` повертає **перше** порушене правило, тому більшої
    /// кількості відмов одночасно не буває ([ADR-43](../../../../docs/03-Architecture.md)).
    enum Availability: Sendable, Equatable {
        case evaluating(message: String)
        case available(title: String, detail: String)
        case rejected(field: Field, message: String)
    }

    /// Стан головної дії екрана.
    ///
    /// Enum, а не `title` + `isEnabled`: комбінації «йде бронювання, і кнопка активна»
    /// не існує, а вимога «кнопка активна лише при `.available`» стає видимою в типі,
    /// а не захованою в булевому виразі.
    enum Action: Sendable, Equatable {
        case enabled(title: String)
        case disabled(title: String)
        case inProgress(title: String)
    }

    /// Рядок тижневого розкладу.
    ///
    /// `id` — порядковий номер дня, а не доменний `Weekday`: [ADR-39](../../../../docs/03-Architecture.md)
    /// допускає у `ViewState` лише ідентифікатор, з якого нічого не можна прочитати,
    /// а `Weekday` — доменне значення, з якого presentation почав би виводити назву дня.
    struct ScheduleRow: Sendable, Equatable, Identifiable {
        let id: Int
        let day: String
        let hours: String

        /// Сьогоднішній день **закладу**, а не пристрою: обчислює його домен
        /// (`Restaurant.weekday(on:calendar:)`), якому належить пояс.
        let isToday: Bool
    }

    /// Варіант тривалості у вибірці.
    ///
    /// `id` — тривалість у хвилинах: те саме значення, що біндиться у ViewModel,
    /// тож тег `Picker` і поле форми не можуть розійтися.
    struct DurationOption: Sendable, Equatable, Identifiable {
        let id: Int
        let title: String
    }

    /// Підписи й межі елементів керування формою.
    ///
    /// Ім'я з префіксом, а не просто `Form`: тип-однойменець `SwiftUI.Form` читається
    /// двозначно всередині View й у сусідній фічі — те саме, що вже коштувало
    /// [кроку 18](../../../../docs/05-Development-Plan.md) перейменування `Section`.
    struct BookingForm: Sendable, Equatable {
        let title: String
        let dateTitle: String
        let timeTitle: String
        let durationTitle: String
        let guestsTitle: String

        /// Кількість гостей словами: «1 гість», «2 гостя», «5 гостей».
        /// Множину складає String Catalog, а не `if count == 1`.
        let guestsValue: String

        let durationOptions: [DurationOption]

        /// Верхня межа на одиницю більша за політику закладу — [ADR-42](../../../../docs/03-Architecture.md).
        /// Затиснути її політикою означало б сховати BR-2: користувач упирався б у кнопку,
        /// яка не рухається, замість прочитати, скільки гостей заклад приймає.
        let guestRange: ClosedRange<Int>

        /// Пояс, у якому показуються й читаються обидва `DatePicker`.
        ///
        /// Пояс **закладу**: користувач обирає стінний час там, де стоїть заклад, і саме
        /// в цьому поясі домен потім перевіряє робочі години. Без нього гість із Києва,
        /// обираючи 19:00 у токійському закладі, отримав би 01:00 за місцем закладу
        /// й незрозумілу відмову «зачинено».
        /// Доменним типом `TimeZone` не є, даних закладу з нього не прочитати — межа
        /// [ADR-39](../../../../docs/03-Architecture.md) проходить саме тут.
        let timeZone: TimeZone
    }

    struct Content: Sendable, Equatable {
        let name: String
        let address: String
        let scheduleTitle: String
        let schedule: [ScheduleRow]
        let form: BookingForm
        let availability: Availability
        let action: Action

        /// Повідомлення про відмову, якщо воно стосується саме цього поля.
        ///
        /// Живе на стані, а не у `body`: View лише запитує рядок біля кожного поля,
        /// і правило «повідомлення показується під своїм полем» лишається під тестом,
        /// тоді як `body` тестами не покривається.
        func message(for field: Field) -> String? {
            guard case .rejected(let rejectedField, let message) = availability,
                  rejectedField == field
            else {
                return nil
            }
            return message
        }
    }
}
