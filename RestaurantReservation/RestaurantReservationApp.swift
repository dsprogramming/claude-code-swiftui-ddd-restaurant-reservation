import SwiftUI

/// Точка входу.
///
/// Тут немає нічого, крім створення Composition Root: увесь граф залежностей збирається
/// в ньому, і саме тому цей файл не змінюється від кроку до кроку
/// ([Архітектура, розділ 6](../docs/03-Architecture.md)).
///
/// `@State`, а не обчислення в `body`: `body` переоцінюється, і граф — разом із ним
/// і сховищем бронювань у пам'яті — перестворювався б, стираючи все, що користувач зробив.
@main
struct RestaurantReservationApp: App {
    @State private var root = CompositionRoot()

    var body: some Scene {
        WindowGroup {
            root.makeAppView()
        }
    }
}
