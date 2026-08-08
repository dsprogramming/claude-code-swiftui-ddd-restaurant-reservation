import SwiftUI

/// Стан завантаження: індикатор із підписом, вирівняний по центру доступної площі.
///
/// Підпис обов'язковий, а не опційний.
/// Індикатор без тексту для VoiceOver — елемент без імені: користувач чує «індикатор
/// прогресу» й не дізнається, чого саме чекає. Оскільки `DesignSystem` не володіє жодним
/// показуваним рядком ([ADR-25](../../../docs/03-Architecture.md)), придумати підпис
/// компонент не може — тому й вимагає його параметром.
struct LoadingView: View {
    private let label: String

    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    init(label: String) {
        self.label = label
    }

    var body: some View {
        ProgressView {
            Text(verbatim: label)
                .font(typography.body)
                .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
/// Взірець для превʼю. Рядки літеральні — див. пояснення в `Card.swift`.
private struct LoadingPreviewSample: View {
    @Environment(\.palette) private var palette

    var body: some View {
        LoadingView(label: "Завантажуємо ресторани…")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.screenBackground)
    }
}

#Preview("Завантаження — світла тема") {
    LoadingPreviewSample()
}

#Preview("Завантаження — темна тема") {
    LoadingPreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Завантаження — accessibility3") {
    LoadingPreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
