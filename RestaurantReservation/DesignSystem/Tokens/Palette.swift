import SwiftUI

/// Кольори за роллю в інтерфейсі.
///
/// Значеннями беруться системні динамічні кольори, власних color set-ів проєкт не заводить
/// ([ADR-24](../../../docs/03-Architecture.md)).
/// Причина не в економії: вимога «контраст перевірений у light і dark» стала б
/// непідтверджуваною, бо перевірити власну пару HEX-значень нічим, окрім погляду на екран,
/// а системні кольори вже несуть гарантії контрасту й реагують на dark mode,
/// Increase Contrast і Reduce Transparency.
///
/// Роль-індирекція лишається саме для того, щоб зміна значень колись торкнулася одного файлу:
/// компонент звертається до `palette.surface`, а не до `Color(.secondarySystemGroupedBackground)`.
struct Palette: Sendable {
    /// Тло екрана під картками.
    let screenBackground: Color

    /// Тло картки — на тон світліше або темніше за екран, залежно від схеми.
    let surface: Color

    /// Основний текст.
    let primaryText: Color

    /// Другорядний текст: підписи, пояснення.
    let secondaryText: Color

    /// Розділювачі.
    let separator: Color

    /// Акцент — заливка головної кнопки.
    let accent: Color

    /// Текст поверх акцентної заливки.
    ///
    /// Навмисно **не** адаптивний, і це єдиний відступ від правила «лише системні
    /// семантичні кольори» ([ADR-24](../../../docs/03-Architecture.md)).
    /// Акцентна заливка темна в обох схемах, тому `Color(.systemBackground)` дав би чорний
    /// текст на синьому в темній схемі — тобто адаптивність зіпсувала б рівно те, заради
    /// чого існує. Відступ живе тут, а не в кнопці, щоб залишався одним.
    let onAccent: Color

    let positive: ToneStyle
    let neutral: ToneStyle
    let attention: ToneStyle
    let critical: ToneStyle

    /// Вигляд семантичного тону: відтінок і символ.
    ///
    /// Пара, а не окремі властивості, — щоб новий випадок `Tone` неможливо було додати,
    /// давши йому колір і забувши символ: обидва носії інформації з'являються разом.
    struct ToneStyle: Sendable {
        /// Колір символа й тла чипа (тло — той самий відтінок зі зниженою прозорістю).
        let tint: Color

        /// Ім'я SF Symbol.
        ///
        /// Не показуваний рядок і не ключ локалізації, тому в String Catalog не потрапляє:
        /// ім'я символа однакове в усіх мовах.
        let symbolName: String
    }

    /// Вигляд для тону.
    ///
    /// Вичерпний `switch`, а не словник: словник компілюється й з пропущеним випадком,
    /// а потім віддає `nil` там, де кольору бути не може.
    func style(for tone: Tone) -> ToneStyle {
        switch tone {
        case .positive: positive
        case .neutral: neutral
        case .attention: attention
        case .critical: critical
        }
    }

    static let standard = Palette(
        screenBackground: Color(.systemGroupedBackground),
        surface: Color(.secondarySystemGroupedBackground),
        primaryText: Color(.label),
        secondaryText: Color(.secondaryLabel),
        separator: Color(.separator),
        accent: .accentColor,
        onAccent: .white,
        // Символи різняться формою, а не лише кольором: два тони, розрізнені тільки відтінком,
        // зливаються у відтінках сірого й при дальтонізмі — ADR-26.
        positive: ToneStyle(tint: Color(.systemGreen), symbolName: "checkmark.circle.fill"),
        neutral: ToneStyle(tint: Color(.secondaryLabel), symbolName: "minus.circle.fill"),
        attention: ToneStyle(tint: Color(.systemOrange), symbolName: "exclamationmark.triangle.fill"),
        critical: ToneStyle(tint: Color(.systemRed), symbolName: "xmark.circle.fill")
    )
}
