import SwiftUI

/// Поверхня картки: внутрішній відступ, тло й заокруглення одним рішенням.
///
/// Існує окремо від `Card` тому, що поверхня потрібна не лише контейнеру: секція форми
/// на [кроці 17](../../../docs/05-Development-Plan.md) — той самий візуальний матеріал
/// у геометрії, яку `Card` не задає.
/// Без модифікатора цей ланцюжок копіювався б, і перше ж уточнення радіуса розійшлося б
/// між копіями — не зламавши нічого, лише зробивши екран трохи неохайним у місці,
/// куди ніхто не додумається подивитись.
struct CardSurfaceModifier: ViewModifier {
    @Environment(\.spacing) private var spacing
    @Environment(\.palette) private var palette
    @Environment(\.cornerRadius) private var cornerRadius

    func body(content: Content) -> some View {
        content
            .padding(spacing.large)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: cornerRadius.large))
    }
}

extension View {
    /// Розміщує вміст на поверхні картки.
    func cardSurface() -> some View {
        modifier(CardSurfaceModifier())
    }
}
