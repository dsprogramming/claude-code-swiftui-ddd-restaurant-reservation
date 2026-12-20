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

    /// Фічі приходять готовими фабриками, а не збираються тут: `RootTabView` не знає ані їхніх
    /// ViewModel-ів, ані use cases — лише те, що вкладка має корінь.
    let catalog: RestaurantCatalogFactory
    let reservations: ReservationsFactory

    @Environment(\.palette) private var palette

    /// Число на бейджі. Приходить окремим об'єктом, бо пише в нього фіча, а читає ця View,
    /// і зустрічаються вони в Composition Root ([ADR-44](../../docs/03-Architecture.md)).
    let badge: ReservationsBadge

    var body: some View {
        // Дочірні роутери оголошені в `AppRouter` як `let` — навмисно: замінити роутер
        // вкладки означало б викинути її стек, а він має пережити весь час роботи застосунку.
        // Тому біндинг до їхнього `path` не можна взяти проєкцією `$router.catalog.path`:
        // `@Bindable` проходить лише крізь властивості, у які можна писати. Локальний
        // `@Bindable` бере кожен роутер окремо — і межа лишається там, де вона потрібна:
        // сам об'єкт незамінний, його шлях відкритий на запис, бо `NavigationStack` пише
        // в нього сам при поверненні свайпом.
        @Bindable var catalogRouter = router.catalog
        @Bindable var reservationsRouter = router.reservations

        return TabView(selection: tabSelection) {
            Tab("tab.catalog", systemImage: "fork.knife", value: AppTab.catalog) {
                NavigationStack(path: $catalogRouter.path) {
                    // Заголовок кореневого екрана вкладки ставиться тут, а не у фічі:
                    // він дослівно дорівнює назві вкладки, тобто є хромом застосунку,
                    // і два незалежні джерела того самого слова розійшлися б при першій
                    // же правці тексту (ADR-31). Заголовки власних екранів фіча ставить сама.
                    self.catalog.makeRootView()
                        .navigationTitle(Text("tab.catalog"))
                }
            }

            Tab("tab.reservations", systemImage: "calendar", value: AppTab.reservations) {
                NavigationStack(path: $reservationsRouter.path) {
                    self.reservations.makeRootView()
                        .navigationTitle(Text("tab.reservations"))
                }
            }
            // Нуль SwiftUI не малює взагалі, і це рівно та поведінка, яка потрібна:
            // порожній кружечок над вкладкою повідомляв би про відсутність новин.
            .badge(badge.activeCount)
        }
        // Той самий контрастний акцент, що й у головної кнопки: системний accentColor
        // не проходить contrast audit для дрібного тексту на світлому тлі.
        .tint(palette.accent)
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
// Превʼю збирає справжній граф застосунку, а не власний: `RootTabView` тепер приймає
// фабрику фічі, і зібрана вручну «майже така сама» фабрика перевіряла б розкладку
// над даними, яких у застосунку немає.
#Preview("Кореневий екран — світла тема") {
    CompositionRoot().makeAppView()
}

#Preview("Кореневий екран — темна тема") {
    CompositionRoot().makeAppView()
        .preferredColorScheme(.dark)
}

#Preview("Кореневий екран — accessibility3") {
    CompositionRoot().makeAppView()
        .dynamicTypeSize(.accessibility3)
}
#endif
