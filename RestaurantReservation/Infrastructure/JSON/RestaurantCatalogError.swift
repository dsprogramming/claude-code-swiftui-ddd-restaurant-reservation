import Foundation

/// Помилки читання каталогу закладів із JSON.
///
/// Описують невідповідність **формату**, а не порушення бізнес-правил: порушення правил
/// кидають самі доменні ініціалізатори, і ці помилки проходять крізь мапінг без перепакування.
/// Змішувати їх не можна — «0 столиків» є порушенням інваріанта агрегату незалежно від того,
/// прийшли дані з JSON, з API чи з бази.
enum RestaurantCatalogError: Error, Equatable, Sendable {
    case resourceMissing(name: String)
    case invalidIdentifier(String)
    case unknownTimeZone(String)
    case unknownWeekday(String)
    case invalidTimeOfDay(String)
}
