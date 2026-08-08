import SwiftUI

/// Розкладка «символ над текстом» для станів, коли показувати нічого: порожньо або помилка.
///
/// Оформлено як `LabelStyle`, а не як спільна View, бо різниця між порожнім станом і станом
/// помилки — не в розкладці, а лише у вмісті й тоні.
/// `LabelStyle` — рівно той механізм, який SwiftUI дає для «той самий вміст, інша подача»:
/// `EmptyStateView` і `ErrorStateView` віддають йому свої символ і текст, і жоден із них
/// не знає, що символ стоїть саме над текстом. Коли з'явиться компактний варіант для
/// вбудованого стану, він буде другим стилем, а не другою копією обох екранів.
struct StatePlaceholderLabelStyle: LabelStyle {
    /// Тон, у якому фарбується символ.
    let tone: Tone

    @Environment(\.spacing) private var spacing
    @Environment(\.typography) private var typography
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: spacing.large) {
            configuration.icon
                .font(typography.stateIcon)
                .foregroundStyle(palette.style(for: tone).tint)
                // Символ дублює те, що вже сказано текстом, тому для VoiceOver він шум:
                // «трикутник з окликом, не вдалося завантажити» довше й гірше за самий текст.
                .accessibilityHidden(true)

            configuration.title
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

extension LabelStyle where Self == StatePlaceholderLabelStyle {
    /// Символ над текстом, символ пофарбований у заданий тон.
    static func statePlaceholder(tone: Tone) -> Self {
        StatePlaceholderLabelStyle(tone: tone)
    }
}
