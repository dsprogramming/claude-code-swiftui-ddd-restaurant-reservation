import SwiftUI
import Testing
@testable import RestaurantReservation

/// Токени перевіряються там, де вони перестають бути видимими оком.
///
/// Layout компонентів тестами не покривається — це робота превʼю
/// ([ADR-27](../../docs/03-Architecture.md), [04-Testing, розділ 9](../../docs/04-Testing.md)).
/// Тут перевіряється єдине, що превʼю не покаже: що токен справді живе в оточенні
/// й справді перевизначається.
@Suite("EnvironmentValues+DesignSystem")
struct DesignSystemTokensTests {
    @Test("токени доступні з оточення зі значеннями standard")
    func defaultsAreStandardValues() {
        let environment = EnvironmentValues()

        #expect(environment.spacing.medium == Spacing.standard.medium)
        #expect(environment.cornerRadius.large == CornerRadius.standard.large)
        #expect(environment.typography.rowTitle == Typography.standard.rowTitle)
        #expect(environment.palette.surface == Palette.standard.surface)
    }

    /// Правило, яке цей тест захищає: токен мусить бути **перевизначуваним**.
    ///
    /// Перевизначуваність — єдина причина, з якої токени живуть в `EnvironmentValues`,
    /// а не глобальними константами, і водночас та властивість, яку найлегше втратити
    /// непомітно: `@Entry var spacing = Spacing.standard`, замінене на обчислювану
    /// властивість `var spacing: Spacing { .standard }`, компілюється, дає ті самі превʼю
    /// й мовчки ігнорує кожне `.environment(\.spacing, …)` у застосунку.
    ///
    /// Перевіряються всі чотири токени, а не один: властивість належить кожному окремо,
    /// і зіпсувати її можна в одному, не зачепивши решти.
    @Test("кожен токен перевизначається й не зачіпає інших")
    func eachTokenIsIndependentlyOverridable() {
        var environment = EnvironmentValues()
        environment.spacing = Spacing(extraSmall: 1, small: 2, medium: 3, large: 4, extraLarge: 5)

        #expect(environment.spacing.medium == 3)
        #expect(environment.cornerRadius.large == CornerRadius.standard.large)

        environment = EnvironmentValues()
        environment.cornerRadius = CornerRadius(small: 1, medium: 2, large: 3)

        #expect(environment.cornerRadius.large == 3)
        #expect(environment.spacing.medium == Spacing.standard.medium)

        environment = EnvironmentValues()
        environment.typography = Typography(
            screenTitle: .system(.caption2),
            rowTitle: .system(.caption2),
            rowDetail: .system(.caption2),
            body: .system(.caption2),
            caption: .system(.caption2),
            chip: .system(.caption2),
            buttonTitle: .system(.caption2),
            stateIcon: .system(.caption2)
        )

        #expect(environment.typography.rowTitle == .system(.caption2))
        #expect(environment.palette.surface == Palette.standard.surface)

        environment = EnvironmentValues()
        environment.palette = Palette.standard.withSurface(.pink)

        #expect(environment.palette.surface == .pink)
        #expect(environment.typography.rowTitle == Typography.standard.rowTitle)
    }
}

private extension Palette {
    /// Копія палітри з іншим тлом картки.
    ///
    /// Локальний хелпер тесту, а не член `Palette`: продакшн-коду він не потрібен, а `Palette`
    /// із набором `with…`-методів на кожну роль перетворився б на конструктор теми, якої немає.
    func withSurface(_ color: Color) -> Palette {
        Palette(
            screenBackground: screenBackground,
            surface: color,
            primaryText: primaryText,
            secondaryText: secondaryText,
            destructiveText: destructiveText,
            separator: separator,
            accent: accent,
            onAccent: onAccent,
            positive: positive,
            neutral: neutral,
            attention: attention,
            critical: critical
        )
    }
}
