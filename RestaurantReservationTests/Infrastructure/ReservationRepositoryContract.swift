import Foundation
import Testing
@testable import RestaurantReservation

/// Контракт `ReservationRepository` — один набір перевірок проти **кожної** реалізації.
///
/// Реалізація сьогодні одна, але саме цей набір робить заміну сховища безпечною:
/// нова реалізація або проходить контракт, або не проходить, і третього стану немає.
/// Тому всередині тестів використовуються **тільки методи протоколу** — контракт,
/// що звертається до конкретного типу, перестає бути контрактом.
///
/// Головна перевірка тут — остання: BR-7 є межею консистентності, а межа, яку ніхто
/// не намагався перетнути одночасно, не доведена ([Доменна модель, розділ 6](../../docs/02-Domain-Model.md)).
@Suite("Контракт ReservationRepository")
struct ReservationRepositoryContract {
    // MARK: - Збереження

    @Test("збережене бронювання повертається без втрати полів", arguments: ReservationRepositoryImplementation.allCases)
    func addedReservationIsReturned(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Self.reservation(in: restaurant, table: 0, slot: slot)

        try await repository.add(reservation)
        let all = try await repository.allReservations()

        // Порівняння за полями, а не за значенням цілком: `Reservation` — сутність
        // і рівна собі за `id` (ADR-15), тож `all == [reservation]` було б зелене
        // навіть для сховища, що зберегло чужий столик під правильним ключем.
        #expect(all.count == 1)
        let stored = try #require(all.first)
        #expect(stored.id == reservation.id)
        #expect(stored.tableID == reservation.tableID)
        #expect(stored.slot == reservation.slot)
        #expect(stored.partySize == reservation.partySize)
        #expect(stored.cancelledAt == nil)
    }

    // MARK: - BR-7: перетин відхиляється, дотик — ні

    @Test("бронювання того самого столика з перетином відхиляється", arguments: ReservationRepositoryImplementation.allCases)
    func overlappingIsRejected(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        try await repository.add(try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 18)))
        let overlapping = try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 19), id: 2)

        await #expect(throws: ReservationRepositoryError.tableAlreadyBooked) {
            try await repository.add(overlapping)
        }

        let all = try await repository.allReservations()
        #expect(all.count == 1, "відхилене бронювання не має лишати сліду в сховищі")
    }

    /// Дотик кінцями перетином не є — те саме правило, що й у `TimeSlot.overlaps`.
    /// Якби сховище трактувало його інакше, застосунок відмовляв би в бронюванні
    /// на 20:00 одразу після бронювання до 20:00, і жоден доменний тест цього не побачив би.
    @Test("суміжне бронювання того самого столика приймається", arguments: ReservationRepositoryImplementation.allCases)
    func adjacentIsAccepted(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let earlier = try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 18))
        let adjacent = try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 20), id: 2)

        try await repository.add(earlier)
        try await repository.add(adjacent)

        let all = try await repository.allReservations()
        #expect(Set(all.map(\.id)) == [earlier.id, adjacent.id])
    }

    @Test("той самий слот для іншого столика приймається", arguments: ReservationRepositoryImplementation.allCases)
    func sameSlotOnAnotherTableIsAccepted(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)

        try await repository.add(try Self.reservation(in: restaurant, table: 0, slot: slot))
        try await repository.add(try Self.reservation(in: restaurant, table: 1, slot: slot, id: 2))

        let all = try await repository.allReservations()
        #expect(all.count == 2)
    }

    /// BR-8: скасування звільняє столик. Без цього правила скасоване бронювання
    /// блокувало б слот назавжди, і кнопка «Скасувати» не мала б жодного сенсу.
    @Test("той самий слот після скасування приймається", arguments: ReservationRepositoryImplementation.allCases)
    func sameSlotAfterCancellationIsAccepted(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let first = try Self.reservation(in: restaurant, table: 0, slot: slot)

        try await repository.add(first)
        try await repository.update(try first.cancel(at: Self.beforeStart(of: slot)))
        let replacement = try Self.reservation(in: restaurant, table: 0, slot: slot, id: 2)
        try await repository.add(replacement)

        let all = try await repository.allReservations()
        #expect(all.count == 2)
        #expect(all.first { $0.id == replacement.id }?.cancelledAt == nil)
    }

    // MARK: - ADR-17: `add` додає нове, а не перезаписує наявне

    /// Конфлікту BR-7 тут немає: збережене бронювання скасоване, столик вільний.
    /// Відхилити його може лише перевірка ідентифікатора — тому тест доводить
    /// саме її, а не перевірку перетину.
    @Test("вже відомий ідентифікатор відхиляється", arguments: ReservationRepositoryImplementation.allCases)
    func knownIdentifierIsRejected(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Self.reservation(in: restaurant, table: 0, slot: slot)
        let cancelled = try reservation.cancel(at: Self.beforeStart(of: slot))

        try await repository.add(reservation)
        try await repository.update(cancelled)

        await #expect(throws: ReservationRepositoryError.duplicateIdentifier) {
            try await repository.add(cancelled)
        }
    }

    /// Порядок перевірок в `add` зафіксований контрактом, а не залишений на випадок:
    /// повторне збереження того самого значення означає дефект коду, і помилка
    /// має називати саме його, а не «столик щойно зайняли».
    @Test("перевірка ідентифікатора йде поперед перевірки перетину", arguments: ReservationRepositoryImplementation.allCases)
    func identifierCheckOutranksOverlap(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let reservation = try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 18))

        try await repository.add(reservation)

        await #expect(throws: ReservationRepositoryError.duplicateIdentifier) {
            try await repository.add(reservation)
        }
    }

    // MARK: - Блокувальні бронювання

    @Test("скасовані не блокують", arguments: ReservationRepositoryImplementation.allCases)
    func cancelledDoNotBlock(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Self.reservation(in: restaurant, table: 0, slot: slot)

        try await repository.add(reservation)
        try await repository.update(try reservation.cancel(at: Self.beforeStart(of: slot)))
        let blocking = try await repository.blockingReservations(for: restaurant.id, overlapping: slot)

        #expect(blocking.isEmpty)
    }

    @Test("бронювання інших закладів не блокують", arguments: ReservationRepositoryImplementation.allCases)
    func otherRestaurantsDoNotBlock(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let other = try Self.restaurant(id: 2)
        let slot = try Fixtures.slot(fromHour: 18)
        let own = try Self.reservation(in: restaurant, table: 0, slot: slot)

        try await repository.add(own)
        try await repository.add(try Self.reservation(in: other, table: 0, slot: slot, id: 2))
        let blocking = try await repository.blockingReservations(for: restaurant.id, overlapping: slot)

        #expect(blocking.map(\.id) == [own.id])
    }

    @Test("бронювання поза проміжком не блокують", arguments: ReservationRepositoryImplementation.allCases)
    func nonOverlappingDoNotBlock(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()

        try await repository.add(try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 18)))
        let blocking = try await repository.blockingReservations(
            for: restaurant.id,
            overlapping: try Fixtures.slot(fromHour: 20)
        )

        #expect(blocking.isEmpty)
    }

    // MARK: - Пошук і зміна

    /// Позитивна гілка `reservation(with:)`. Без неї реалізація, що кидає `.notFound`
    /// безумовно, лишала б увесь набір зеленим: решта тестів працює через
    /// `allReservations` і `blockingReservations` і цього методу не торкається.
    @Test("збережене бронювання знаходиться за ідентифікатором", arguments: ReservationRepositoryImplementation.allCases)
    func storedReservationIsFoundByIdentifier(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Self.reservation(in: restaurant, table: 0, slot: slot)

        try await repository.add(reservation)
        let found = try await repository.reservation(with: reservation.id)

        #expect(found.id == reservation.id)
        #expect(found.tableID == reservation.tableID)
        #expect(found.slot == reservation.slot)
    }

    @Test("невідомий ідентифікатор не знаходиться", arguments: ReservationRepositoryImplementation.allCases)
    func unknownReservationIsNotFound(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()

        await #expect(throws: ReservationRepositoryError.notFound) {
            _ = try await repository.reservation(with: Fixtures.reservationID(99))
        }
    }

    @Test("зміна неіснуючого бронювання відхиляється", arguments: ReservationRepositoryImplementation.allCases)
    func updatingUnknownIsRejected(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let unsaved = try Self.reservation(in: restaurant, table: 0, slot: try Fixtures.slot(fromHour: 18))

        await #expect(throws: ReservationRepositoryError.notFound) {
            try await repository.update(unsaved)
        }
    }

    // MARK: - Межа консистентності

    /// Прямий тест на TOCTOU і головна перевірка всього набору.
    ///
    /// N задач одночасно намагаються зайняти той самий столик на той самий слот.
    /// Доменна перевірка тут не допомагає: кожна задача читає стан до того, як інша
    /// встигла записати, тож усі бачать столик вільним. Пройти має рівно одна —
    /// і лише тому, що перевірка й вставка в реалізації не розділені точкою призупинення.
    ///
    /// Перевіряються **обидві** сторони: скільки задач пройшло і чому не пройшли решта.
    /// Без другої половини тест був би зелений і для реалізації, що відмовляє всім підряд
    /// з будь-якої іншої причини.
    @Test("одночасні спроби зайняти той самий слот проходять рівно раз", arguments: ReservationRepositoryImplementation.allCases)
    func concurrentAddsAdmitExactlyOne(_ implementation: ReservationRepositoryImplementation) async throws {
        let repository = implementation.makeRepository()
        let restaurant = try Self.restaurant()
        let slot = try Fixtures.slot(fromHour: 18)
        let attempts = 50

        let outcomes = await withTaskGroup(of: AddOutcome.self) { group in
            for attempt in 1...attempts {
                group.addTask {
                    do {
                        try await repository.add(try Self.reservation(in: restaurant, table: 0, slot: slot, id: attempt))
                        return .accepted
                    } catch let error as ReservationRepositoryError {
                        return .rejected(error)
                    } catch {
                        return .failed(String(describing: error))
                    }
                }
            }
            return await group.reduce(into: [AddOutcome]()) { $0.append($1) }
        }

        #expect(outcomes.count(of: .accepted) == 1)
        #expect(outcomes.count(of: .rejected(.tableAlreadyBooked)) == attempts - 1)

        let all = try await repository.allReservations()
        #expect(all.count == 1)
    }

    /// Результат однієї спроби запису. Окремий тип, а не `Error?`, бо значення
    /// перетинає межу ізоляції задачі й тому має бути `Sendable`, а `any Error` ним не є.
    private enum AddOutcome: Equatable, Sendable {
        case accepted
        case rejected(ReservationRepositoryError)
        case failed(String)
    }

    // MARK: - Побудова вихідних даних

    /// Заклад із двома однаковими столиками: другий потрібен рівно для одного правила —
    /// зайнятість столика не поширюється на сусідній.
    ///
    /// Сіди ідентифікаторів рознесені за закладами, щоб столики двох закладів
    /// не збіглися: інакше тест про чужі бронювання перевіряв би не те, що написано.
    private static func restaurant(id seed: Int = 1) throws -> Restaurant {
        try Fixtures.restaurant(
            id: seed,
            tables: [
                try Fixtures.table("T1", seats: 4, id: seed * 10 + 1),
                try Fixtures.table("T2", seats: 4, id: seed * 10 + 2)
            ]
        )
    }

    private static func reservation(
        in restaurant: Restaurant,
        table index: Int,
        slot: TimeSlot,
        id seed: Int = 1
    ) throws -> Reservation {
        guard restaurant.tables.indices.contains(index) else { throw FixtureError.tableNotInRestaurant }
        return try Fixtures.reservation(
            in: restaurant,
            tableID: restaurant.tables[index].id,
            slot: slot,
            id: seed
        )
    }

    /// Мить, коли бронювання ще активне: скасувати завершене не можна,
    /// а `Fixtures` створює бронювання рівно на межі `now == slot.start`.
    private static func beforeStart(of slot: TimeSlot) -> Date {
        slot.start.addingTimeInterval(-60)
    }
}

private extension Array where Element: Equatable {
    func count(of element: Element) -> Int {
        filter { $0 == element }.count
    }
}
