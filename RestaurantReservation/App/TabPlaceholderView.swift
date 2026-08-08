import SwiftUI

/// Тимчасовий вміст вкладки, доки її фіча не написана.
///
/// Існує рівно для того, щоб [крок 15](../../docs/05-Development-Plan.md) можна було
/// перевірити руками: без вмісту вкладка виглядає як помилка рендеру, і критерій кроку
/// «застосунок запускається й перемикається між вкладками» не відрізнявся б від збою.
///
/// **Тип видаляється, а не доростає.**
/// [Крок 16](../../docs/05-Development-Plan.md) забирає його з першої вкладки,
/// [крок 18](../../docs/05-Development-Plan.md) — з другої, після чого файл зникає.
/// Він навмисно не має жодного параметра, крім двох рядків: усе, що можна було б сюди
/// додати, належить `ViewState` майбутнього екрана, і додане тут довелося б переписувати.
///
/// Рядки приходять готовими, а не ключами: `EmptyStateView` не володіє показуваним текстом
/// ([ADR-25](../../docs/03-Architecture.md)), тому локалізація робиться тут.
struct TabPlaceholderView: View {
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
#Preview("Заглушка вкладки — світла тема") {
    TabPlaceholderView(
        title: "Каталог ресторанів",
        message: "Екран ще не готовий: тут буде список закладів із їхніми годинами роботи."
    )
}

#Preview("Заглушка вкладки — темна тема") {
    TabPlaceholderView(
        title: "Каталог ресторанів",
        message: "Екран ще не готовий: тут буде список закладів із їхніми годинами роботи."
    )
    .preferredColorScheme(.dark)
}

#Preview("Заглушка вкладки — accessibility3") {
    TabPlaceholderView(
        title: "Каталог ресторанів",
        message: "Екран ще не готовий: тут буде список закладів із їхніми годинами роботи."
    )
    .dynamicTypeSize(.accessibility3)
}
#endif
