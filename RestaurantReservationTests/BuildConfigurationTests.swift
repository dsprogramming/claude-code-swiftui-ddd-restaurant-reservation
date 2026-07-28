import Foundation
import Testing

/// Захищає налаштування збірки, прийняті на кроці 0.
///
/// Ці рішення не мають представлення в коді, тому єдиний спосіб не втратити їх мовчки —
/// перевіряти зібраний бандл: помилкове значення в `project.pbxproj` інакше помічається
/// лише тоді, коли застосунок перестає ставитись на пристрій користувача.
@Suite("Конфігурація збірки")
struct BuildConfigurationTests {
    /// ADR-01: мінімальна версія — 18.0.
    /// Шаблон Xcode 26 створює проєкт із поточною версією SDK, тож регресія тут імовірна
    /// при кожному оновленні інструментів.
    @Test("мінімальна версія iOS — 18.0")
    func minimumOSVersion() throws {
        let value = try #require(Bundle.main.infoDictionary?["MinimumOSVersion"] as? String)
        #expect(value == "18.0")
    }
}
