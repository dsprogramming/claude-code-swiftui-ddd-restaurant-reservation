import Foundation
import Testing
@testable import RestaurantReservation

/// Use case без жодної логіки все одно має тести — вони фіксують саме її відсутність.
///
/// Тестується оркестрація, не правила ([Стратегія тестування, розділ 4](../../docs/04-Testing.md)):
/// що заклад доходить до викликача незміненим і що «такого закладу немає» лишається
/// типізованою помилкою, а не перетворюється на порожню відповідь.
@Suite("GetRestaurantUseCase")
struct GetRestaurantUseCaseTests {
    @Test("заклад повертається за своїм ідентифікатором")
    func returnsRestaurantByIdentifier() async throws {
        let catalog = try Self.catalog()
        let useCase = DefaultGetRestaurantUseCase(
            restaurants: StubRestaurantRepository(restaurants: catalog)
        )

        let loaded = try await useCase.execute(id: Fixtures.restaurantID(2))

        #expect(loaded.id == Fixtures.restaurantID(2))
        #expect(loaded.name == "Заклад 2")
    }

    /// Екран деталей відкривається з маршруту, тобто з ідентифікатора, який міг застаріти:
    /// заклад міг зникнути з каталогу, доки користувач дивився на список.
    /// Помилка мусить дійти до ViewModel, інакше екран показав би форму бронювання
    /// для закладу, якого немає.
    @Test("невідомий ідентифікатор дає помилку сховища")
    func unknownIdentifierThrows() async throws {
        let useCase = DefaultGetRestaurantUseCase(
            restaurants: StubRestaurantRepository(restaurants: try Self.catalog())
        )

        await #expect(throws: RestaurantRepositoryError.notFound) {
            try await useCase.execute(id: Fixtures.restaurantID(99))
        }
    }

    @Test("помилка сховища проходить крізь use case")
    func storageFailurePropagates() async {
        let useCase = DefaultGetRestaurantUseCase(
            restaurants: StubRestaurantRepository(restaurants: [], failing: .unavailable)
        )

        await #expect(throws: StubRepositoryFailure.unavailable) {
            try await useCase.execute(id: Fixtures.restaurantID(1))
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
