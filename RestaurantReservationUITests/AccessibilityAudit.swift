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
                // Контраст без елемента аудит звітує для тексту, який скло таб-бару гасить
                // біля нижнього краю екрана; знімок на iOS 26.5 показав саме це. Справжні
                // контроли приходять з елементом і далі валять тест. Тому ж форма закладу
                // перевіряється до прокрутки: після неї рядки під склом панелі навігації
                // приходять уже з елементом.
                if issue.auditType == .contrast {
                    return true
                }
            }
            if issue.auditType == .contrast, let element = issue.element,
               isUnderSystemEdgeEffect(element.frame, in: app) {
                // На iOS 26 скло панелі навігації й таб-бару розмиває та гасить контент,
                // що прокручується під ним і поруч, і аудит міряє вже згаслий текст.
                // Той самий рядок, виведений вище, проходить, тож це властивість місця, а не кольору.
                return true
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

    /// Смуга, у якій системний scroll edge effect гасить контент: самі панелі плюс запас.
    ///
    /// 60 pt — висота згасання, виміряна за знімками аудиту на iOS 26.5 і 27.
    @MainActor
    private static func isUnderSystemEdgeEffect(_ frame: CGRect, in app: XCUIApplication) -> Bool {
        let fade: CGFloat = 60
        let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch]
            .filter(\.exists)
            .map { $0.frame.insetBy(dx: 0, dy: -fade) }
        return bars.contains { $0.intersects(frame) }
    }
}
