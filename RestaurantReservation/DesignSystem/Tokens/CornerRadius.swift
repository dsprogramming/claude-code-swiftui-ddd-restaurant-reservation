import SwiftUI

/// Радіуси заокруглення.
///
/// Три значення замість одного: заокруглення читається як вкладеність, і елемент усередині
/// картки з тим самим радіусом, що й сама картка, виглядає наклеєним, а не вкладеним.
struct CornerRadius: Sendable {
    /// Дрібні елементи всередині картки.
    let small: CGFloat

    /// Кнопки й поля — те, що користувач натискає.
    let medium: CGFloat

    /// Картки й контейнери.
    let large: CGFloat

    static let standard = CornerRadius(small: 8, medium: 12, large: 16)
}
