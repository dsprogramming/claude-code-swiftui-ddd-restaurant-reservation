import SwiftUI

/// Контейнер для логічно однієї порції вмісту.
///
/// Задає лише поверхню й вертикальний ритм; що саме всередині — справа виклику.
/// Вміст вирівнюється по лівому краю й розтягується на всю ширину: картка, чия ширина
/// залежить від довжини найдовшого рядка, дає список із «драбинкою» різних за шириною
/// карток, і помітно це стає лише на реальних даних.
struct Card<Content: View>: View {
    @Environment(\.spacing) private var spacing

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.small) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

#if DEBUG
/// Взірець для превʼю.
///
/// Рядки тут літеральні, і це не порушення правила про String Catalog, а
/// [ADR-28](../../../docs/03-Architecture.md): межа проходить по `#if DEBUG`, бо текст
/// взірця не потрапляє до користувача, а в каталозі лише заважав би перекладачеві
/// відрізнити справжні рядки застосунку від декорацій.
/// Сам `DesignSystem` за [ADR-25](../../../docs/03-Architecture.md) не володіє жодним
/// показуваним рядком — усі вони приходять параметрами від `ViewStateFactory`.
///
/// Взірець навмисно реалістичний: превʼю заміняє тут тести на layout, і перевірити
/// переповнення при `accessibility3` можна лише на тексті, який справді довгий.
private struct CardPreviewSample: View {
    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    var body: some View {
        Card {
            Text(verbatim: "Osteria Verde")
                .font(typography.rowTitle)
            Text(verbatim: "вул. Городоцька, 12 · Львів")
                .font(typography.rowDetail)
                .foregroundStyle(palette.secondaryText)
        }
        .padding(spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.screenBackground)
    }
}

#Preview("Картка — світла тема") {
    CardPreviewSample()
}

#Preview("Картка — темна тема") {
    CardPreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Картка — accessibility3") {
    CardPreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
