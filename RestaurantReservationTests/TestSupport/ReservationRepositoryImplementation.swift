import Foundation
import Testing
@testable import RestaurantReservation

/// Перелік усіх реалізацій `ReservationRepository`, до яких застосовується контракт.
///
/// Існує заради того, щоб контрактний набір параметризувався **фабрикою**, а не типом:
/// суміш `@Test(arguments:)` і цього enum дає ефект, якого Swift Testing не дає прямо —
/// generic-тип як suite не приймається, тож інакше контракт довелося б дублювати
/// делегатами на кожну реалізацію, і забутий рядок нічим не був би помітний.
///
/// Друга реалізація сховища додається сюди одним кейсом, після чого **всі** перевірки
/// контракту проганяються по ній автоматично.
///
/// Стаби з `StubRepositories` сюди свідомо не входять: вони навмисно не реалізують BR-7
/// і потрібні для перевірки самих сигнатур, а не поведінки.
enum ReservationRepositoryImplementation: CaseIterable, Sendable, CustomTestStringConvertible {
    case inMemory

    /// Порожнє сховище. Фабрика, а не готовий екземпляр: кожна перевірка контракту
    /// має починатися з чистого стану, інакше порядок тестів впливав би на результат.
    func makeRepository() -> any ReservationRepository {
        switch self {
        case .inMemory: InMemoryReservationRepository()
        }
    }

    /// Ім'я реалізації в звіті тестів: інакше в списку стоятиме `.inMemory`,
    /// і з падіння не видно, яке саме сховище порушило контракт.
    var testDescription: String {
        switch self {
        case .inMemory: "InMemoryReservationRepository"
        }
    }
}
