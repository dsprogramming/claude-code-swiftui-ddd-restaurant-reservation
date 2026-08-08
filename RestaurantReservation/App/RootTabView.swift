import SwiftUI

/// Кореневий екран застосунку: дві вкладки, у кожної власний незалежний стек.
///
/// `NavigationStack` живе **всередині** кожної вкладки, а не навколо `TabView`.
/// Це не стилістика: спільний стек навколо `TabView` означав би, що перехід в одній вкладці
/// змінює вміст іншої, і повернення «назад» вивело б користувача не туди, звідки він прийшов
/// ([Архітектура, розділ 7](../../docs/03-Architecture.md)).
///
/// Обидва `path` прив'язані до роутерів, що живуть в `AppRouter`, а не до `@State` цієї View.
/// Тому стек кожної вкладки переживає перемикання: SwiftUI не будує вміст неактивної вкладки
/// й вільний викинути її ієрархію, але стан лишається поза нею.
struct RootTabView: View {
    let router: AppRouter

    var body: some View {
        // Дочірні роутери оголошені в `AppRouter` як `let` — навмисно: замінити роутер
        // вкладки означало б викинути її стек, а він має пережити весь час роботи застосунку.
        // Тому біндинг до їхнього `path` не можна взяти проєкцією `$router.catalog.path`:
        // `@Bindable` проходить лише крізь властивості, у які можна писати. Локальний
        // `@Bindable` бере кожен роутер окремо — і межа лишається там, де вона потрібна:
        // сам об'єкт незамінний, його шлях відкритий на запис, бо `NavigationStack` пише
        // в нього сам при поверненні свайпом.
        @Bindable var catalog = router.catalog
        @Bindable var reservations = router.reservations

        return TabView(selection: tabSelection) {
            Tab("tab.catalog", systemImage: "fork.knife", value: AppTab.catalog) {
                NavigationStack(path: $catalog.path) {
                    TabPlaceholderView(
                        title: String(localized: "placeholder.catalog.title"),
                        message: String(localized: "placeholder.catalog.message")
                    )
                    .navigationTitle(Text("tab.catalog"))
                }
            }

            Tab("tab.reservations", systemImage: "calendar", value: AppTab.reservations) {
                NavigationStack(path: $reservations.path) {
                    TabPlaceholderView(
                        title: String(localized: "placeholder.reservations.title"),
                        message: String(localized: "placeholder.reservations.message")
                    )
                    .navigationTitle(Text("tab.reservations"))
                }
            }
        }
    }

    /// Проксі-`Binding`, що пропускає вибір вкладки через `AppRouter`.
    ///
    /// `TabView` повідомляє про тап навіть тоді, коли обрана вкладка вже активна, — і саме
    /// це присвоєння «того самого значення» є єдиним сигналом про повторний тап, з якого
    /// стандартна поведінка iOS робить pop to root. Стандартний біндинг сюди не годиться:
    /// він мовчки поглинає запис однакового значення.
    ///
    /// Рішення, що з цим сигналом робити, лишається в `AppRouter.select(_:)`, а не тут:
    /// `body` тестами не покривається, а умова «та сама вкладка» — найлегша для помилки
    /// частина правила ([ADR-29](../../docs/03-Architecture.md)).
    /// Ця властивість добре показує, що `Binding` — звичайна структура з двох замикань,
    /// а не магія компілятора.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { router.selectedTab },
            set: { router.select($0) }
        )
    }
}

#if DEBUG
#Preview("Кореневий екран — світла тема") {
    RootTabView(router: AppRouter())
}

#Preview("Кореневий екран — темна тема") {
    RootTabView(router: AppRouter())
        .preferredColorScheme(.dark)
}

#Preview("Кореневий екран — accessibility3") {
    RootTabView(router: AppRouter())
        .dynamicTypeSize(.accessibility3)
}
#endif
