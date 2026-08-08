/// Усе, що потрібно екрану списку ресторанів для рендеру, і нічого понад те.
///
/// Enum, а не структура з `isLoading` + `items` + `error`: комбінація «завантажується
/// й одночасно помилка» тут не існує як значення, а `switch` у View стає вичерпним —
/// новий стан не можна додати й забути намалювати ([Архітектура, розділ 4](../../../../docs/03-Architecture.md)).
///
/// **Усередині лише готові рядки.** Жодного `Date`, `TimeOfDay` чи `Restaurant`:
/// доти, доки їх тут немає, форматування фізично не може розповзтися по `body`.
/// Побічний наслідок — `Equatable`, тому тест ViewModel-а зводиться до одного порівняння,
/// а SwiftUI має право пропустити перемальовування.
///
/// Рядки складає `RestaurantListViewStateFactory` — включно з тими, що не залежать від даних
/// (підпис індикатора, тексти порожнього стану й помилки). Локалізація має рівно одного
/// господаря на екран, інакше половина текстів опинилася б у View, а половина у фабриці.
enum RestaurantListViewState: Sendable, Equatable {
    case loading(message: String)
    case empty(EmptyState)
    case loaded([Row])
    case failed(message: String, retryTitle: String)
}

extension RestaurantListViewState {
    /// Порожній стан несе два рядки, а не один: заголовок називає факт, пояснення підказує
    /// вихід. Без другого рядка порожній екран не відрізняється від збою завантаження.
    struct EmptyState: Sendable, Equatable {
        let title: String
        let message: String
    }

    /// Рядок списку.
    ///
    /// `id` — доменний ідентифікатор, а не позиція в масиві: ідентичність рядка має пережити
    /// оновлення списку ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)),
    /// і саме він потім їде в маршрут. Це єдиний доменний тип, допущений у `ViewState`,
    /// і допущений він як **ідентифікатор**, а не як модель: жодного поля `Restaurant`
    /// прочитати з нього не можна.
    ///
    /// `openTone` — семантичний тон `DesignSystem`, а не колір і не доменний статус:
    /// мапінг «відчинено → тон» робить фабрика, бо тільки вона знає обидві мови
    /// ([ADR-26](../../../../docs/03-Architecture.md)).
    struct Row: Sendable, Equatable, Identifiable {
        let id: RestaurantID
        let name: String
        let address: String
        let hours: String
        let openTitle: String
        let openTone: Tone
    }
}
