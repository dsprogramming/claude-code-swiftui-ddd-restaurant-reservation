import XCTest

/// Наскрізний сценарій із [ТЗ, розділ 8](../docs/01-Specification.md):
/// заклад → бронювання → вкладка бронювань → скасування → історія.
///
/// Один сценарій, і більше UI-тестів не буде ([04-Testing §8](../docs/04-Testing.md)):
/// уся логіка вже покрита нижче, а UI-тести повільні й крихкі. Цінність саме цього
/// одного в тому, що він єдиний проходить **зібраний застосунок** — з тим самим
/// Composition Root, тим самим сховищем і тією самою навігацією, які отримає користувач.
///
/// XCTest, а не Swift Testing: UI-тести Swift Testing не покриваються ([ADR-11](../docs/03-Architecture.md)).
final class ReservationFlowUITests: XCTestCase {
    /// Дублікат константи з `CompositionRoot.uiTestingArgument`.
    ///
    /// Спільній константі тут узятися нізвідки: UI-тест керує **окремим процесом** і модуля
    /// застосунку не лінкує ([ADR-49](../docs/03-Architecture.md)).
    ///
    /// Механічного зв'язку між цим рядком і `CompositionRoot.uiTestingArgument` немає й бути
    /// не може — зв'язок дає тест: `CompositionRootTests.uiTestingArgumentSelectsFixedClock`
    /// подає той самий літерал і вимагає зупиненого годинника, тому зміна константи
    /// в застосунку червонить unit-тест раніше, ніж цей файл почне мовчки міряти
    /// системний час.
    private static let uiTestingArgument = "-uiTesting"

    /// Час очікування одного кроку сценарію.
    ///
    /// Секунда була б замалою для холодного старту симулятора, десять — приховали б
    /// зависання: крок, що не стався за п'ять секунд, не станеться взагалі.
    private static let timeout: TimeInterval = 5

    @MainActor
    func testBookingAndCancellationFlow() throws {
        let app = XCUIApplication()
        // Без цього аргументу застосунок бере системний час, і сценарій ламався б залежно
        // від дати запуску: слот за замовчуванням опинявся б поза розкладом закладу.
        app.launchArguments = [Self.uiTestingArgument]
        app.launch()

        try openFirstRestaurant(in: app)
        try bookDefaultSlot(in: app)
        try cancelReservationFromDetails(in: app)
        try assertReservationMovedToHistory(in: app)
    }

    // MARK: - Кроки сценарію

    @MainActor
    private func openFirstRestaurant(in app: XCUIApplication) throws {
        let card = app.buttons["catalog.list.row"].firstMatch

        XCTAssertTrue(
            card.waitForExistence(timeout: Self.timeout),
            "список закладів не показав жодної картки"
        )
        try AccessibilityAudit.perform(on: app, screen: "список закладів")
        card.tap()
    }

    /// Поля форми лишаються як є: значення за замовчуванням підібрані під зупинений
    /// годинник ([ADR-49](../docs/03-Architecture.md)), і слот 17:00–18:30 у першому закладі вільний.
    ///
    /// Чекання на `isEnabled` — не страховка від повільності, а сама перевірка: кнопка
    /// активна лише при `.available`, тобто після того, як доступність порахована
    /// з паузою debounce.
    @MainActor
    private func bookDefaultSlot(in app: XCUIApplication) throws {
        let book = app.buttons["catalog.details.book"]

        // Аудит до прокрутки: після неї рядки розкладу заходять під скляну панель навігації,
        // і аудит звітує контраст розмитого тексту за склом без елемента — це хибна знахідка.
        XCTAssertTrue(
            app.navigationBars.firstMatch.waitForExistence(timeout: Self.timeout),
            "деталі закладу не відкрились"
        )
        try AccessibilityAudit.perform(on: app, screen: "форма закладу")

        XCTAssertTrue(
            scrollUntilHittable(book, in: app),
            "форма бронювання не показала кнопки"
        )
        wait(
            for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: book)],
            timeout: Self.timeout
        )
        book.tap()
    }

    @MainActor
    private func cancelReservationFromDetails(in app: XCUIApplication) throws {
        let cancel = app.buttons["reservations.details.cancel"]

        XCTAssertTrue(
            cancel.waitForExistence(timeout: Self.timeout),
            "після бронювання не відкрились деталі з дією скасування"
        )
        try AccessibilityAudit.perform(on: app, screen: "деталі бронювання")
        cancel.tap()

        // `.firstMatch`, бо діалог підтвердження дає два входження однієї кнопки:
        // системний контейнер `Sheet` показує її і як власний елемент, і всередині
        // своєї ієрархії. Без цього запит падає з «Multiple matching elements found».
        let confirm = app.buttons["reservations.details.confirmCancellation"].firstMatch
        XCTAssertTrue(
            confirm.waitForExistence(timeout: Self.timeout),
            "скасування не спитало підтвердження"
        )
        confirm.tap()

        // Дія зникає, а не блокується: BR-11 не дозволить скасувати вже скасоване,
        // і задизейблена кнопка обіцяла б дію, якої не буде ніколи.
        XCTAssertTrue(
            cancel.waitForNonExistence(timeout: Self.timeout),
            "дія скасування лишилась на екрані скасованого бронювання"
        )
    }

    @MainActor
    private func assertReservationMovedToHistory(in app: XCUIApplication) throws {
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let history = app.staticTexts["reservations.list.section.history"]
        XCTAssertTrue(
            history.waitForExistence(timeout: Self.timeout),
            "скасоване бронювання не потрапило в історію"
        )
        XCTAssertFalse(
            app.staticTexts["reservations.list.section.active"].exists,
            "секція активних лишилась, хоча активних бронювань більше немає"
        )
        try AccessibilityAudit.perform(on: app, screen: "список бронювань")
    }

    // MARK: - Допоміжне

    /// Прокрутка до елемента, який лежить нижче згину.
    ///
    /// SwiftUI не рендерить того, що поза екраном, тому для кнопки під згином хибні
    /// **обидва** — і `isHittable`, і `exists`: чекати на існування, не прокрутивши,
    /// означає чекати на те, чого ще не намальовано. Рівно на цьому спіткнулись ручні
    /// прогони [кроків 18 і 19](../docs/05-Development-Plan.md), і тут це коштувало б
    /// падіння з повідомленням «форма не показала кнопки» на формі, яка її показує.
    ///
    /// П'ять свайпів, а не «доки не знайдеться»: форма деталей коротша за п'ять екранів,
    /// тож нескінченний цикл ховав би зниклий елемент за таймаутом усього тесту.
    @MainActor
    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<5 {
            if element.exists, element.isHittable {
                return true
            }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }
}
