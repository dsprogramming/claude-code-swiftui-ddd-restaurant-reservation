import Foundation
import Testing
@testable import RestaurantReservation

/// Use case без жодної логіки все одно має тести — вони фіксують саме її відсутність.
///
/// Тестується оркестрація, не правила ([Стратегія тестування, розділ 4](../../docs/04-Testing.md)):
/// що каталог доходить до викликача незміненим і що помилка сховища не перетворюється
/// на порожній список.
@Suite("GetRestaurantsUseCase")
struct GetRestaurantsUseCaseTests {
    @Test("каталог повертається повністю й у порядку сховища")
    func returnsCatalogInStorageOrder() async throws {
        let catalog = try Self.catalog()
        let useCase = DefaultGetRestaurantsUseCase(
            restaurants: StubRestaurantRepository(restaurants: catalog)
        )

        let loaded = try await useCase.execute()

        // Порівняння за ідентифікаторами в порядку, а не за множиною: use case, який
        // почав би сортувати список, узяв би на себе рішення про вигляд екрана.
        #expect(loaded.map(\.id) == catalog.map(\.id))
    }

    @Test("порожній каталог — порожній список, а не помилка")
    func emptyCatalogIsNotAnError() async throws {
        let useCase = DefaultGetRestaurantsUseCase(
            restaurants: StubRestaurantRepository(restaurants: [])
        )

        let loaded = try await useCase.execute()

        #expect(loaded.isEmpty)
    }

    /// Помилка сховища мусить дійти до ViewModel, щоб екран показав стан `.failed`.
    /// Use case, що повернув би тут порожній масив, дав би екран «закладів немає» —
    /// найгірший різновид збою, бо він виглядає як нормальна відповідь.
    @Test("помилка сховища проходить крізь use case")
    func storageFailurePropagates() async {
        let useCase = DefaultGetRestaurantsUseCase(
            restaurants: StubRestaurantRepository(restaurants: [], failing: .unavailable)
        )

        await #expect(throws: StubRepositoryFailure.unavailable) {
            try await useCase.execute()
        }
    }

    private static func catalog() throws -> [Restaurant] {
        try (1...3).map { number in
            try Fixtures.restaurant(
                id: number,
                name: "Заклад \(number)",
                tables: [try Fixtures.table("T1", seats: 4, id: 10 + number)]
            )
        }
    }
}
