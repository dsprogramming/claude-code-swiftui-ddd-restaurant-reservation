import SwiftUI

/// Тимчасовий вміст екрана деталей закладу.
///
/// Існує рівно для критерію [кроку 16](../../../../docs/05-Development-Plan.md) — «тап
/// відкриває заглушку деталей»: без вмісту перехід неможливо відрізнити від зламаної
/// навігації, бо порожній екран виглядає однаково в обох випадках.
///
/// **Тип видаляється, а не доростає.** [Крок 17](../../../../docs/05-Development-Plan.md)
/// замінює його справжнім екраном із формою бронювання, і файл зникає — так само, як
/// `TabPlaceholderView` зникає з першої вкладки цим кроком.
/// Ідентифікатора закладу він навмисно не приймає: усе, що можна було б із ним зробити,
/// належить `ViewState` майбутнього екрана, і зроблене тут довелося б переписувати.
/// Рядки приходять готовими, а не локалізуються тут: локаль ін'єктована
/// ([ADR-35](../../../../docs/03-Architecture.md)), і View, яка сама кличе `String(localized:)`,
/// мовчки бере локаль пристрою в обхід неї. Той самий розподіл, що й у `TabPlaceholderView`.
struct RestaurantDetailsPlaceholderView: View {
    private let title: String
    private let message: String
    private let navigationTitle: String

    @Environment(\.palette) private var palette

    init(title: String, message: String, navigationTitle: String) {
        self.title = title
        self.message = message
        self.navigationTitle = navigationTitle
    }

    var body: some View {
        EmptyStateView(title: title, message: message)
            .background(palette.screenBackground)
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
/// Літеральні рядки у превʼю — [ADR-28](../../../../docs/03-Architecture.md).
/// `@MainActor` — бо збирає View, а вона ізольована до головного актора.
@MainActor
private func placeholderPreview() -> some View {
    NavigationStack {
        RestaurantDetailsPlaceholderView(
            title: "Екран ще не готовий",
            message: "Тут з'являться повний розклад закладу й форма бронювання столика.",
            navigationTitle: "Заклад"
        )
    }
}

#Preview("Деталі — заглушка, світла тема") {
    placeholderPreview()
}

#Preview("Деталі — заглушка, темна тема") {
    placeholderPreview()
        .preferredColorScheme(.dark)
}

#Preview("Деталі — заглушка, accessibility3") {
    placeholderPreview()
        .dynamicTypeSize(.accessibility3)
}
#endif
