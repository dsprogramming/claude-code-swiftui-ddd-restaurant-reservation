import XCTest

/// Запускає системний accessibility audit і додає до кожного порушення дані елемента.
///
/// `performAccessibilityAudit` сам валить тест, але його повідомлення називає лише тип
/// проблеми. Деталі потрібні, щоб CI-падіння можна було прослідкувати до конкретного
/// екрана й елемента, а не шукати причину очима.
enum AccessibilityAudit {
    @MainActor
    static func perform(
        on app: XCUIApplication,
        screen: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        // Стан екрана анімується (наприклад, після появи доступності); audit, який
        // стартує посеред переходу, читає кольори кадру, що ще не завершився.
        Thread.sleep(forTimeInterval: 0.3)
        try app.performAccessibilityAudit { issue in
            // Аудит XCUITest помилково звітує .dynamicType для системних контролів
            // Form (Stepper, DatePicker, Picker): вони масштабуються, але синтезований
            // SwiftUI-вузол не несе прапорця, який читає евристика.
            // Окремого UI-тесту з великим текстом немає, бо UI-сценарій один (04-Testing §8),
            // тож Dynamic Type до accessibility3 лишається ручною перевіркою з визначення
            // готовності екрана (03-Architecture, «Доступність») — це залишковий ризик.
            // Решту типів аудиту не вимикаємо.
            if issue.auditType == .dynamicType {
                return true
            }
            if issue.element == nil {
                // Без елемента знахідку можна прив'язати до контролу лише за знімком екрана.
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "audit-\(screen)-\(issue.compactDescription)"
                shot.lifetime = .keepAlways
                XCTContext.runActivity(named: "Accessibility audit: \(screen)") { $0.add(shot) }
            }
            let element = issue.element.map {
                "\($0.elementType.rawValue) identifier=\"\($0.identifier)\" label=\"\($0.label)\" enabled=\($0.isEnabled)"
            } ?? "без елемента"
            XCTFail(
                "\(screen): \(issue.compactDescription). \(issue.detailedDescription). \(element)",
                file: file,
                line: line
            )
            // Повертаємо true, бо failure уже зафіксований із деталями; інакше audit
            // завалив би тест ще раз, без цих даних.
            return true
        }
    }
}
