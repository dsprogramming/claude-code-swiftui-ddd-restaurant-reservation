import SwiftUI

/// Шрифти за роллю в інтерфейсі.
///
/// Кожне значення побудоване від системного текстового стилю (`.headline`, `.body`, …),
/// а не від розміру в пунктах.
/// Це не стильова дрібниця, а виконання вимоги «Dynamic Type до `accessibility3` без
/// обрізання й накладання» ([Архітектура, розділ 11](../../../docs/03-Architecture.md)):
/// `.system(size: 17)` не масштабується взагалі, тому екран, зібраний із таких шрифтів,
/// ламається у користувача з великим текстом і виглядає бездоганно в автора.
///
/// Роль, а не розмір, в імені: `rowTitle`, а не `headline17`.
/// Компонент оголошує, чим є його текст; вирішувати, як саме він виглядає, — робота токена.
struct Typography: Sendable {
    /// Заголовок екрана або порожнього стану.
    let screenTitle: Font

    /// Головний рядок елемента списку.
    let rowTitle: Font

    /// Другорядний рядок елемента списку.
    let rowDetail: Font

    /// Основний текст абзацу.
    let body: Font

    /// Дрібні підписи.
    let caption: Font

    /// Текст чипа статусу.
    let chip: Font

    /// Заголовок кнопки.
    let buttonTitle: Font

    /// Символ порожнього стану або стану помилки.
    ///
    /// Розмір SF Symbol задається шрифтом, тому «шрифт іконки» — не оксюморон, а те саме
    /// правило: символ, заданий через `.system(size:)`, не виріс би разом із текстом поруч.
    let stateIcon: Font

    static let standard = Typography(
        screenTitle: .system(.title2, weight: .semibold),
        rowTitle: .system(.headline),
        rowDetail: .system(.subheadline),
        body: .system(.body),
        caption: .system(.footnote),
        chip: .system(.caption, weight: .semibold),
        buttonTitle: .system(.headline, weight: .semibold),
        stateIcon: .system(.largeTitle)
    )
}
