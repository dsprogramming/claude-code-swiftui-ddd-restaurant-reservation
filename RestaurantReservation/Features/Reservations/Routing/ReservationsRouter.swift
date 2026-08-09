import Observation

/// Стек вкладки «Бронювання».
///
/// Форма й обґрунтування ті самі, що в `CatalogRouter`; відмінність одна — модальний стан.
///
/// `sheet` живе тут, а не як `@State` у View: підтвердження скасування є станом навігації,
/// і [розділ 5](../../../../docs/03-Architecture.md) відносить модальні екрани до роутера
/// нарівні зі стеком. Локальний прапорець у View був би непомітно гіршим у двох місцях —
/// він не переживає перебудови ієрархії й недосяжний для тесту, тому правило «показали діалог
/// саме для цього бронювання» перевірялося б лише очима.
@MainActor
@Observable
final class ReservationsRouter {
    var path: [ReservationsRoute] = []

    /// `nil` означає «нічого не показано»; сам факт показу окремим прапорцем не дублюється,
    /// бо два поля дали б стан «показано, але нема чого показувати».
    var sheet: ReservationsSheet?

    init() {}

    func show(_ route: ReservationsRoute) {
        path.append(route)
    }

    func pop() {
        _ = path.popLast()
    }

    func popToRoot() {
        path.removeAll()
    }

    // MARK: - Підтвердження скасування

    /// Підтвердження, відкрите саме цим екраном; `nil` — його відкрив інший або ніхто.
    ///
    /// Правило належності живе тут, а не в кожній ViewModel окремо
    /// ([ADR-47](../../../../docs/03-Architecture.md)): модальний стан належить **вкладці**,
    /// тому питання «чий він» має одну відповідь на обидва екрани, а не дві однакові.
    func confirmation(from source: ReservationsSheet.Source) -> ReservationID? {
        guard case .cancellationConfirmation(let id, source) = sheet else { return nil }
        return id
    }

    func showConfirmation(_ id: ReservationID, from source: ReservationsSheet.Source) {
        sheet = .cancellationConfirmation(id, from: source)
    }

    /// Закриває підтвердження, лише якщо воно належить цьому екрану.
    ///
    /// Перевірка не зайва: біндинг показу є в обох екранів стека, і безумовне присвоєння
    /// `nil` дало б екрану право закрити діалог, якого він не відкривав.
    func dismissConfirmation(from source: ReservationsSheet.Source) {
        guard confirmation(from: source) != nil else { return }

        sheet = nil
    }
}
