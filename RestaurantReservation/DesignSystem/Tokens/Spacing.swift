import SwiftUI

/// Крок сітки відступів.
///
/// Значення названі за розміром, а не за вжитком: `medium`, а не `betweenCardAndTitle`.
/// Ім'я за вжитком звучить точніше, але живе доти, доки не з'явиться другий такий проміжок
/// із іншим значенням, — і тоді або з'являється майже-однаковий токен, або сітка ламається
/// в одному місці.
///
/// Шкала множиться на 4: усі значення кратні одному кроку, тому будь-які два елементи
/// вирівнюються, а «трохи посунути» неможливо зробити довільним числом.
struct Spacing: Sendable {
    let extraSmall: CGFloat
    let small: CGFloat
    let medium: CGFloat
    let large: CGFloat
    let extraLarge: CGFloat

    static let standard = Spacing(
        extraSmall: 4,
        small: 8,
        medium: 12,
        large: 16,
        extraLarge: 24
    )
}
