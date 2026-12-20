import XCTest

/// Димовий тест запуску.
///
/// На кроці 0 перевіряє єдине, що вже існує: процес стартує й тримається на екрані.
/// Це прямий критерій кроку — «проєкт збирається й запускається з порожнім екраном».
///
/// Повний сценарій із ТЗ (ресторан → бронювання → скасування → історія) додається на кроці 20.
/// XCTest тут, а не Swift Testing, бо UI-тести ним поки не покриваються (ADR-11).
final class LaunchSmokeTests: XCTestCase {
    @MainActor
    func testApplicationLaunchesAndStaysInForeground() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertEqual(app.state, .runningForeground)

        let firstCard = app.buttons["catalog.list.row"].firstMatch
        XCTAssertTrue(
            firstCard.waitForExistence(timeout: 5),
            "застосунок не показав список закладів"
        )
        try AccessibilityAudit.perform(on: app, screen: "список закладів")
    }
}
