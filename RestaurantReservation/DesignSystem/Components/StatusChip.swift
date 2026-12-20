import SwiftUI

/// Компактна позначка стану: символ і заголовок у капсулі, пофарбованій за тоном.
///
/// Приймає `tone`, а не доменний статус ([Архітектура, розділ 9](../../../docs/03-Architecture.md)):
/// мапінг статусу бронювання в тон робить `ViewStateFactory`, і `DesignSystem` про існування
/// такого статусу не знає.
///
/// Заголовок фарбується основним кольором тексту, а тон несуть символ і тло.
/// Це не оформлення: текст тону — єдине, що користувач читає, і фарбувати його у зелений
/// чи оранжевий означає віддати контрастність заголовка кольору, обраному за змістом,
/// а не за читабельністю.
struct StatusChip: View {
    private let title: String
    private let tone: Tone

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    init(title: String, tone: Tone) {
        self.title = title
        self.tone = tone
    }

    var body: some View {
        let style = palette.style(for: tone)

        return Label {
            Text(verbatim: title)
                .foregroundStyle(palette.primaryText)
        } icon: {
            Image(systemName: style.symbolName)
                .foregroundStyle(palette.primaryText)
                // Символ підсилює заголовок, а не додає до нього: озвучувати обидва означає
                // прочитати той самий факт двічі.
                .accessibilityHidden(true)
        }
        .labelStyle(.titleAndIcon)
        .font(typography.chip)
        .padding(.horizontal, spacing.small)
        .padding(.vertical, spacing.extraSmall)
        .background(palette.surface, in: Capsule())
        .overlay(Capsule().stroke(style.tint, lineWidth: 1))
    }
}

#if DEBUG
/// Взірець для превʼю: усі тони поруч.
///
/// Поруч, а не по одному: сенс тону в тому, щоб відрізнятися від інших, і побачити
/// збіг двох тонів можна лише порівнянням.
/// Рядки літеральні — див. пояснення в `Card.swift`.
private struct StatusChipPreviewSample: View {
    @Environment(\.spacing) private var spacing
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: spacing.medium) {
            StatusChip(title: "Активне", tone: .positive)
            StatusChip(title: "Завершене", tone: .neutral)
            StatusChip(title: "Скасоване", tone: .attention)
            StatusChip(title: "Столиків немає", tone: .critical)
        }
        .padding(spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.screenBackground)
    }
}

#Preview("Чипи — світла тема") {
    StatusChipPreviewSample()
}

#Preview("Чипи — темна тема") {
    StatusChipPreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Чипи — accessibility3") {
    StatusChipPreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
