import Foundation

/// Перетворює каталог закладів на стан екрана: чиста функція без стану й без async.
///
/// Єдиний власник показуваних рядків цього екрана — і тих, що залежать від даних,
/// і тих, що ні. Через це переклад на другу мову зводиться до заповнення каталогу,
/// а не до пошуку рядків по View.
///
/// `now` — параметр, а не поле: «відчинено зараз» похідне від часу, тому фабрика,
/// яка запам'ятала б мить у собі, показувала б застарілий бейдж після кожного оновлення.
/// `formatting` — поле, бо локаль і календар за час життя екрана не змінюються
/// ([ADR-35](../../../../docs/03-Architecture.md)).
struct RestaurantListViewStateFactory: Sendable {
    let formatting: FormattingContext

    /// Стан до першої відповіді сховища.
    ///
    /// Підпис індикатора складає фабрика, хоч він і не залежить від даних: інакше цей
    /// один рядок жив би у View, і локалізація екрана мала б двох господарів.
    func makeLoading() -> RestaurantListViewState {
        .loading(message: String(localized: "catalog.list.loading", locale: formatting.locale))
    }

    /// Порядок закладів зберігається тим, який дало сховище.
    ///
    /// Це не недогляд: правила сортування каталогу [ТЗ](../../../../docs/01-Specification.md)
    /// не задає, а вигадана тут «за абеткою» стала б продуктовим рішенням, прийнятим мовчки
    /// у presentation-шарі.
    func makeState(from restaurants: [Restaurant], now: Date) -> RestaurantListViewState {
        guard restaurants.isEmpty == false else {
            return .empty(
                RestaurantListViewState.EmptyState(
                    title: String(localized: "catalog.list.empty.title", locale: formatting.locale),
                    message: String(localized: "catalog.list.empty.message", locale: formatting.locale)
                )
            )
        }

        return .loaded(restaurants.map { row(for: $0, now: now) })
    }

    /// Причина відмови до користувача не доходить.
    ///
    /// Метод не приймає помилку саме тому, що показати її нічим: технічний текст
    /// користувач не бачить ніколи ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)),
    /// а розрізняти «файл не знайдено» й «формат зіпсовано» немає для чого — дія в обох
    /// випадках одна, і вона названа в `retryTitle`.
    func makeFailure() -> RestaurantListViewState {
        .failed(
            message: String(localized: "catalog.list.failed.message", locale: formatting.locale),
            retryTitle: String(localized: "catalog.list.failed.retry", locale: formatting.locale)
        )
    }

    private func row(for restaurant: Restaurant, now: Date) -> RestaurantListViewState.Row {
        let isOpen = restaurant.isOpen(at: now, calendar: formatting.calendar)
        let openTitle = isOpen
            ? String(localized: "catalog.list.status.open", locale: formatting.locale)
            : String(localized: "catalog.list.status.closed", locale: formatting.locale)

        return RestaurantListViewState.Row(
            id: restaurant.id,
            name: restaurant.name,
            address: text(for: restaurant.address),
            hours: text(for: restaurant.hours(on: now, calendar: formatting.calendar)),
            openTitle: openTitle,
            openTone: isOpen ? .positive : .neutral
        )
    }

    private func text(for address: Address) -> String {
        String(
            localized: "catalog.list.address",
            defaultValue: "\(address.street), \(address.city)",
            locale: formatting.locale
        )
    }

    /// Рядок розкладу на сьогодні.
    ///
    /// Три випадки, а не два. `nil` — вихідний; рівні межі — цілодобова робота, бо саме так
    /// їх трактує [`DayHours`](../../../../docs/02-Domain-Model.md), і показати замість цього
    /// «18:00 – 18:00» означало б написати «нуль годин» там, де заклад працює завжди.
    private func text(for hours: DayHours?) -> String {
        guard let hours else {
            return String(localized: "catalog.list.hours.closed", locale: formatting.locale)
        }
        guard hours.open != hours.close else {
            return String(localized: "catalog.list.hours.allDay", locale: formatting.locale)
        }

        return String(
            localized: "catalog.list.hours.range",
            defaultValue: "\(text(for: hours.open)) – \(text(for: hours.close))",
            locale: formatting.locale
        )
    }

    /// `TimeOfDay` не має ані дати, ані поясу — так записано в самому типі, — тому й
    /// форматується без них: мить береться від початку епохи, а пояс форматера фіксований
    /// у GMT, щоб стінний час збігся з годиною й хвилиною значення.
    ///
    /// Ручної конкатенації тут немає свідомо: 12-годинний формат, роздільник і порядок
    /// частин задає локаль ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)),
    /// і саме тому вона ін'єктована, а не взята з пристрою.
    private func text(for time: TimeOfDay) -> String {
        Date(timeIntervalSince1970: TimeInterval(time.minutesSinceMidnight * 60))
            .formatted(
                Date.FormatStyle(
                    date: .omitted,
                    time: .shortened,
                    locale: formatting.locale,
                    calendar: formatting.calendar,
                    timeZone: .gmt
                )
            )
    }
}
