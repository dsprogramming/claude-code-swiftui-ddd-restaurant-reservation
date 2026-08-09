import SwiftUI

/// Тимчасовий вміст екрана деталей бронювання, доки його не написав крок 19.
///
/// Існує рівно для того, щоб маршрут `ReservationsRoute.details` мав куди вести:
/// [ТЗ, розділ 3.4](../../../../docs/01-Specification.md) вимагає переходу зі списку,
/// а [крок 17](../../../../docs/05-Development-Plan.md) уже надсилає сюди користувача
/// після успішного бронювання — без цього екрана обидва шляхи вели б у порожній стек.
///
/// **Тип видаляється, а не доростає.**
/// [Крок 19](../../../../docs/05-Development-Plan.md) замінює його справжнім екраном
/// із чотирьох типів, після чого файл зникає разом зі своїми двома ключами каталогу.
/// Точний повтор того, що [крок 16](../../../../docs/05-Development-Plan.md) зробив
/// із заглушкою деталей закладу, а [крок 17](../../../../docs/05-Development-Plan.md) прибрав.
///
/// Рядки приходять готовими, а не ключами: `EmptyStateView` не володіє показуваним текстом
/// ([ADR-25](../../../../docs/03-Architecture.md)), тому локалізація робиться у фабриці,
/// яка має ін'єктовану локаль.
struct ReservationDetailsPlaceholderView: View {
    private let title: String
    private let message: String

    @Environment(\.palette) private var palette

    init(title: String, message: String) {
        self.title = title
        self.message = message
    }

    var body: some View {
        EmptyStateView(title: title, message: message)
            .background(palette.screenBackground)
    }
}

#if DEBUG
// Показувані рядки в превʼю задаються літералами — [ADR-28](../../../../docs/03-Architecture.md).
#Preview("Заглушка деталей бронювання — світла тема") {
    ReservationDetailsPlaceholderView(
        title: "Деталі бронювання",
        message: "Екран ще не готовий: тут буде повна інформація про бронювання й адреса закладу."
    )
}

#Preview("Заглушка деталей бронювання — темна тема") {
    ReservationDetailsPlaceholderView(
        title: "Деталі бронювання",
        message: "Екран ще не готовий: тут буде повна інформація про бронювання й адреса закладу."
    )
    .preferredColorScheme(.dark)
}

#Preview("Заглушка деталей бронювання — accessibility3") {
    ReservationDetailsPlaceholderView(
        title: "Деталі бронювання",
        message: "Екран ще не готовий: тут буде повна інформація про бронювання й адреса закладу."
    )
    .dynamicTypeSize(.accessibility3)
}
#endif
