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
}
