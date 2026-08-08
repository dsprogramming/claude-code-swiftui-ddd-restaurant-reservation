import SwiftUI

/// Стан помилки з дією повтору.
///
/// Заголовок кнопки приходить параметром, а не живе тут
/// ([ADR-25](../../../docs/03-Architecture.md)): `ViewState` фічі несе `retryTitle`, бо
/// «Спробувати ще» на екрані списку й «Оновити» на екрані деталей — різні тексти для
/// однакового вигляду, і компонент, який знає лише один із них, змушував би екран
/// заводити другий компонент замість другого рядка.
///
/// Повідомлення — те, що склала `ViewStateFactory`, ніколи не технічний текст помилки
/// ([Архітектура, розділ 11](../../../docs/03-Architecture.md)).
struct ErrorStateView: View {
    /// Винесене з тієї ж причини, що й у `EmptyStateView`: помилку в імені символа ловить
    /// лише тест ([ADR-27](../../../docs/03-Architecture.md)).
    nonisolated static let symbolName = "exclamationmark.triangle"

    private let message: String
    private let retryTitle: String
    private let retry: () -> Void

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    init(message: String, retryTitle: String, retry: @escaping () -> Void) {
        self.message = message
        self.retryTitle = retryTitle
        self.retry = retry
    }

    var body: some View {
        VStack(spacing: spacing.extraLarge) {
            Label {
                Text(verbatim: message)
                    .font(typography.body)
                    .foregroundStyle(palette.primaryText)
            } icon: {
                Image(systemName: Self.symbolName)
            }
            .labelStyle(.statePlaceholder(tone: .critical))

            Button(action: retry) {
                Text(verbatim: retryTitle)
            }
            .buttonStyle(.primary)
        }
        .padding(spacing.extraLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
/// Взірець для превʼю. Рядки літеральні — див. пояснення в `Card.swift`.
private struct ErrorStatePreviewSample: View {
    @Environment(\.palette) private var palette

    var body: some View {
        ErrorStateView(
            message: "Не вдалося завантажити список ресторанів.",
            retryTitle: "Спробувати ще"
        ) {
            // Превʼю не виконує дію: перевіряється вигляд, а не поведінка.
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.screenBackground)
    }
}

#Preview("Стан помилки — світла тема") {
    ErrorStatePreviewSample()
}

#Preview("Стан помилки — темна тема") {
    ErrorStatePreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Стан помилки — accessibility3") {
    ErrorStatePreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
