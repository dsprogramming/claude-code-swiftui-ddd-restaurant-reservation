import Foundation
import Testing
@testable import RestaurantReservation

/// Перевіряється **оркестрація**: що use case прочитав правильні дані, передав у домен
/// значення з ін'єктованих джерел і записав результат рівно один раз.
///
/// Правила бронювання тут не перевіряються — вони покриті доменними тестами кроків 6 і 7
/// ([Стратегія тестування, розділ 4](../../docs/04-Testing.md)). Тому «домен відмовив»
/// перевіряється в одному представнику: важливо не те, з якої причини відмовлено,
/// а те, що відмова зупинила запис.
///
/// Сховище бронювань — **справжнє** `InMemoryReservationRepository`, за потреби в декораторі:
/// стаб із власною копією перевірки BR-7 лишав би тест зеленим і для use case,
/// що ігнорує конфлікт бронювань (рядок 8 реєстру технічного боргу).
@Suite("DefaultBookTableUseCase")
struct BookTableUseCaseTests {
    @Test("успішне бронювання зберігається рівно один раз")
    func storesReservationOnce() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let storage = InMemoryReservationRepository()
        let recording = RecordingReservationRepository(wrapping: storage)
        let useCase = Self.useCase(catalog: [restaurant], reservations: recording, now: slot.start)

        let reservation = try await useCase.execute(try Self.command(for: restaurant, slot: slot))

        let added = await recording.added
        #expect(added.count == 1)
        #expect(added.first?.id == reservation.id)

        // Звірка за полями, а не значенням цілком: `Reservation` рівне собі за `id`
        // ([ADR-15]), тож `stored == reservation` було б зелене й для сховища,
        // яке зберегло чужий столик під правильним ключем.
        let stored = try await storage.reservation(with: reservation.id)
        #expect(stored.restaurantID == restaurant.id)
        #expect(stored.tableID == restaurant.tables[1].id)
        #expect(stored.partySize.value == 3)
        #expect(stored.slot == slot)
        #expect(stored.cancelledAt == nil)
    }

    /// Найважливіша половина цього тесту — друга: сховище лишилось порожнім.
    /// Use case, який записував би спершу, а перевіряв потім, пройшов би першу.
    @Test("відмова домену зупиняє запис")
    func domainRefusalSkipsStorage() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let storage = InMemoryReservationRepository()
        let recording = RecordingReservationRepository(wrapping: storage)
        let useCase = Self.useCase(
            catalog: [restaurant],
            reservations: recording,
            allocation: FixedTableAllocation(tableID: nil),
            now: slot.start
        )

        await #expect(throws: ReservationError.noTableAvailable) {
            try await useCase.execute(try Self.command(for: restaurant, slot: slot))
        }

        let added = await recording.added
        let stored = try await storage.allReservations()
        #expect(added.isEmpty)
        #expect(stored.isEmpty)
    }

    /// Вікно check-then-act, відтворене навмисно.
    ///
    /// Політика з наперед заданою відповіддю ігнорує зайнятість столика, тому домен
    /// пропускає запит — рівно так, як пропустив би його при паралельному бронюванні,
    /// що встигло записатись після читання. Відмовляє сховище, і саме її повідомлення
    /// має дійти до викликача незміненим: підміна на `.noTableAvailable` сказала б
    /// користувачу «столиків немає» там, де столик щойно зайняли.
    @Test("конфлікт, помічений лише сховищем, доходить до викликача")
    func storageConflictPropagates() async throws {
        let restaurant = try Self.restaurant()
        let table = restaurant.tables[0]
        let slot = try Fixtures.slot(fromHour: 18)

        let storage = InMemoryReservationRepository()
        let existing = try Fixtures.reservation(in: restaurant, tableID: table.id, slot: slot, id: 101)
        try await storage.add(existing)

        let recording = RecordingReservationRepository(wrapping: storage)
        let useCase = Self.useCase(
            catalog: [restaurant],
            reservations: recording,
            allocation: FixedTableAllocation(tableID: table.id),
            now: slot.start
        )

        await #expect(throws: ReservationRepositoryError.tableAlreadyBooked) {
            try await useCase.execute(try Self.command(for: restaurant, slot: slot))
        }

        // Спроба запису була, а стан не змінився: сховище відхилило її цілком.
        let added = await recording.added
        let stored = try await storage.allReservations()
        #expect(added.count == 1)
        #expect(stored.map(\.id) == [existing.id])
    }

    /// Один і той самий запит дає протилежні відповіді залежно **виключно** від провайдера,
    /// тому use case, що взяв би `Date()`, не може пройти обидві половини: реальний
    /// годинник не буває водночас раніше й пізніше фіксованої миті.
    @Test("мить береться з DateProvider, а не з системного годинника")
    func nowComesFromDateProvider() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let command = try Self.command(for: restaurant, slot: slot)

        let beforeSlot = Self.useCase(catalog: [restaurant], now: slot.start.addingTimeInterval(-1))
        let afterSlot = Self.useCase(catalog: [restaurant], now: slot.start.addingTimeInterval(1))

        _ = try await beforeSlot.execute(command)
        await #expect(throws: ReservationError.slotInThePast) {
            try await afterSlot.execute(command)
        }
    }

    /// Критерій кроку: ідентифікатор приходить від генератора, а не з `UUID()`.
    ///
    /// Перевіряється й кількість звернень: use case, який запитав би ідентифікатор двічі,
    /// дав би той самий результат у всьому, крім неї, — а на справжньому генераторі
    /// це означало б втрачений ідентифікатор на кожне бронювання.
    @Test("ідентифікатор береться з генератора рівно один раз")
    func identifierComesFromGenerator() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let generator = RecordingReservationIDGenerator()
        let useCase = Self.useCase(catalog: [restaurant], idGenerator: generator, now: slot.start)

        let reservation = try await useCase.execute(try Self.command(for: restaurant, slot: slot))

        #expect(generator.issued == [Fixtures.reservationID(1)])
        #expect(reservation.id == Fixtures.reservationID(1))
    }

    @Test("блокувальні бронювання запитуються за закладом і слотом команди")
    func queriesBlockingReservationsFromCommand() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let recording = RecordingReservationRepository(wrapping: InMemoryReservationRepository())
        let useCase = Self.useCase(catalog: [restaurant], reservations: recording, now: slot.start)

        _ = try await useCase.execute(try Self.command(for: restaurant, slot: slot))

        let queries = await recording.blockingQueries
        #expect(queries == [.init(restaurantID: restaurant.id, slot: slot)])
    }

    /// Відсутній заклад — не відмова в бронюванні, а порушення узгодженості даних,
    /// тому помилка зберігає тип свого сховища ([ADR-20]) і не стає `ReservationError`.
    @Test("невідомий заклад лишається помилкою каталогу")
    func unknownRestaurantThrowsCatalogError() async throws {
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let useCase = Self.useCase(catalog: [], now: slot.start)

        await #expect(throws: RestaurantRepositoryError.notFound) {
            try await useCase.execute(try Self.command(for: restaurant, slot: slot))
        }
    }

    // MARK: - Фікстури

    /// Три столики різної місткості: запит на трьох має однозначну правильну відповідь,
    /// тому тест ловить і помилку в передачі списку столиків, і мовчазну підміну політики.
    private static func restaurant() throws -> Restaurant {
        try Fixtures.restaurant(tables: [
            Fixtures.table("T1", seats: 2, id: 11),
            Fixtures.table("T2", seats: 4, id: 12),
            Fixtures.table("T3", seats: 6, id: 13)
        ])
    }

    /// Компанія з трьох: серед столиків на 2, 4 і 6 місць правильна відповідь одна — T2.
    private static func command(for restaurant: Restaurant, slot: TimeSlot) throws -> BookTableCommand {
        BookTableCommand(restaurantID: restaurant.id, partySize: try PartySize(3), slot: slot)
    }

    private static func useCase(
        catalog: [Restaurant],
        reservations: any ReservationRepository = InMemoryReservationRepository(),
        allocation: any TableAllocation = SmallestSufficientTableAllocation(),
        idGenerator: any ReservationIDGenerator = SequentialReservationIDGenerator(),
        now: Date
    ) -> DefaultBookTableUseCase {
        DefaultBookTableUseCase(
            restaurants: StubRestaurantRepository(restaurants: catalog),
            reservations: reservations,
            allocation: allocation,
            dateProvider: FixedDateProvider(now),
            idGenerator: idGenerator,
            calendar: Fixtures.calendar
        )
    }
}
