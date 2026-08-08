import SwiftUI

/// Головна дія екрана: заливка акцентним кольором, текст на всю ширину.
///
/// Стиль, а не готова кнопка, бо кнопка складається з дії й підпису, які знає лише фіча,
/// а вигляд — те єдине, що однакове в усіх.
///
/// Неактивний стан приглушується цілим блоком, а не сірою заливкою: [крок 17](../../../docs/05-Development-Plan.md)
/// тримає «Забронювати» неактивною доти, доки запит невалідний, і кнопка мусить читатися
/// як «та сама, поки що недоступна», а не як інша кнопка.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration)
    }

    /// Вкладена View існує через обмеження `ButtonStyle`: `makeBody` — не View, тому
    /// `@Environment` у самому стилі не оновлювався б, і `isEnabled` завжди читався б як `true`.
    /// Єдиний спосіб дістати оточення — віддати рендер справжній View, чим вона й є.
    ///
    /// Ім'я не `Body`: так називається вимога протоколу `ButtonStyle`, і вкладений тип із таким
    /// іменем компілятор приймає за її реалізацію, вимагаючи від нього доступності всього стилю.
    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.spacing) private var spacing
        @Environment(\.typography) private var typography
        @Environment(\.palette) private var palette
        @Environment(\.cornerRadius) private var cornerRadius

        /// Мінімальна площа дотику з Human Interface Guidelines.
        ///
        /// Не токен: це вимога платформи до всіх застосунків, а не рішення про вигляд цього.
        /// Без неї при найдрібнішому Dynamic Type висота кнопки падає нижче 44 пунктів.
        private let minimumTouchTarget: CGFloat = 44

        var body: some View {
            configuration.label
                .font(typography.buttonTitle)
                .foregroundStyle(palette.onAccent)
                .padding(.vertical, spacing.medium)
                .padding(.horizontal, spacing.large)
                .frame(maxWidth: .infinity, minHeight: minimumTouchTarget)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: cornerRadius.medium))
                .opacity(opacity)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }

        private var opacity: Double {
            if !isEnabled {
                0.4
            } else if configuration.isPressed {
                0.85
            } else {
                1
            }
        }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// Головна дія екрана.
    static var primary: Self {
        PrimaryButtonStyle()
    }
}

#if DEBUG
/// Взірець для превʼю: активна й неактивна кнопки поруч.
///
/// Рядки літеральні — див. пояснення в `Card.swift`.
private struct PrimaryButtonPreviewSample: View {
    @Environment(\.spacing) private var spacing
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: spacing.medium) {
            Button {
                // Превʼю не виконує дію: перевіряється вигляд, а не поведінка.
            } label: {
                Text(verbatim: "Забронювати")
            }
            .buttonStyle(.primary)

            Button {
                // Те саме: кнопка тут неактивна й натиснути її неможливо.
            } label: {
                Text(verbatim: "Забронювати")
            }
            .buttonStyle(.primary)
            .disabled(true)
        }
        .padding(spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.screenBackground)
    }
}

#Preview("Головна кнопка — світла тема") {
    PrimaryButtonPreviewSample()
}

#Preview("Головна кнопка — темна тема") {
    PrimaryButtonPreviewSample()
        .preferredColorScheme(.dark)
}

#Preview("Головна кнопка — accessibility3") {
    PrimaryButtonPreviewSample()
        .dynamicTypeSize(.accessibility3)
}
#endif
