import Foundation
import Testing
@testable import RestaurantReservation

/// Перевіряється оркестрація: прочитати, дати домену вирішити, записати рішення.
///
/// Правило «скасувати можна лише активне» покрите доменними тестами кроку 5.
/// Тут важливо інше: що відмова домену **не доходить** до сховища, і що мить скасування
/// прийшла з `DateProvider`, а не з системного годинника.
@Suite("DefaultCancelReservationUseCase")
struct CancelReservationUseCaseTests {
    @Test("активне бронювання скасовується й записується")
    func cancelsActiveReservation() async throws {
        let context = try await Self.context()
        let cancellationTime = context.slot.start.addingTimeInterval(-600)
        let useCase = Self.useCase(reservations: context.recording, now: cancellationTime)

        let cancelled = try await useCase.execute(reservationID: context.reservation.id)

        #expect(cancelled.id == context.reservation.id)
        #expect(cancelled.cancelledAt == cancellationTime)
        #expect(cancelled.status(at: cancellationTime) == .cancelled)

        let updated = await context.recording.updated
        #expect(updated.count == 1)

        // Записане, а не лише повернене: use case, який забув би `update`,
        // повернув би правильне значення й лишив сховище незмінним.
        let stored = try await context.storage.reservation(with: context.reservation.id)
        #expect(stored.cancelledAt == cancellationTime)
    }

    /// Мить скасування зберігається в бронюванні й далі визначає його статус,
    /// тому системний годинник тут зробив би невідтворюваним саме значення, а не лише тест.
    @Test("мить скасування береться з DateProvider")
    func cancellationTimeComesFromDateProvider() async throws {
        let context = try await Self.context()
        let early = context.slot.start.addingTimeInterval(-3_600)
        let late = context.slot.start.addingTimeInterval(-60)

        let first = try await Self.useCase(reservations: context.storage, now: early)
            .execute(reservationID: context.reservation.id)
        // Друге скасування того самого бронювання домен уже не пропустить, тому
        // друга мить перевіряється на окремому бронюванні того самого сховища.
        let second = try await Self.useCase(reservations: context.storage, now: late)
            .execute(reservationID: context.other.id)

        #expect(first.cancelledAt == early)
        #expect(second.cancelledAt == late)
    }

    /// «`update` не викликано» неможливо довести станом сховища: повторний запис
    /// поклав би туди те саме значення, і сховище виглядало б однаково в обох випадках.
    /// Тому тут потрібен саме запис звернень.
    @Test("вже скасоване бронювання не доходить до сховища")
    func alreadyCancelledIsRejected() async throws {
        let context = try await Self.context()
        let cancellationTime = context.slot.start.addingTimeInterval(-600)
        _ = try await Self.useCase(reservations: context.recording, now: cancellationTime)
            .execute(reservationID: context.reservation.id)

        let repeated = Self.useCase(reservations: context.recording, now: cancellationTime)
        await #expect(throws: CancellationError.alreadyCancelled) {
            try await repeated.execute(reservationID: context.reservation.id)
        }

        let updated = await context.recording.updated
        #expect(updated.count == 1)
    }

    @Test("завершене бронювання не скасовується")
    func completedIsRejected() async throws {
        let context = try await Self.context()
        let afterSlot = context.slot.end.addingTimeInterval(1)
        let useCase = Self.useCase(reservations: context.recording, now: afterSlot)

        await #expect(throws: CancellationError.alreadyCompleted) {
            try await useCase.execute(reservationID: context.reservation.id)
        }

        let updated = await context.recording.updated
        #expect(updated.isEmpty)
    }

    @Test("невідоме бронювання дає помилку свого сховища")
    func unknownReservationThrows() async throws {
        let context = try await Self.context()
        let useCase = Self.useCase(reservations: context.recording, now: context.slot.start)

        await #expect(throws: ReservationRepositoryError.notFound) {
            try await useCase.execute(reservationID: Fixtures.reservationID(999))
        }

        let updated = await context.recording.updated
        #expect(updated.isEmpty)
    }

    // MARK: - Фікстури

    /// Сховище з двома збереженими бронюваннями й декоратор над ним.
    ///
    /// Друге потрібне тестам, яким треба скасувати двічі: домен пропускає скасування
    /// одного бронювання рівно раз, і без другого запису перевірку другої миті
    /// довелося б робити на іншому сховищі — тобто перевіряти вже інший сценарій.
    private struct Context {
        let storage: InMemoryReservationRepository
        let recording: RecordingReservationRepository
        let slot: TimeSlot
        let reservation: Reservation
        let other: Reservation
    }

    private static func context() async throws -> Context {
        let restaurant = try Fixtures.restaurant(tables: [
            Fixtures.table("T1", seats: 4, id: 11),
            Fixtures.table("T2", seats: 4, id: 12)
        ])
        let slot = try Fixtures.slot(fromHour: 18)
        let reservation = try Fixtures.reservation(
            in: restaurant, tableID: restaurant.tables[0].id, slot: slot, id: 101
        )
        let other = try Fixtures.reservation(
            in: restaurant, tableID: restaurant.tables[1].id, slot: slot, id: 102
        )

        let storage = InMemoryReservationRepository()
        try await storage.add(reservation)
        try await storage.add(other)

        return Context(
            storage: storage,
            recording: RecordingReservationRepository(wrapping: storage),
            slot: slot,
            reservation: reservation,
            other: other
        )
    }

    private static func useCase(
        reservations: any ReservationRepository,
        now: Date
    ) -> DefaultCancelReservationUseCase {
        DefaultCancelReservationUseCase(
            reservations: reservations,
            dateProvider: FixedDateProvider(now)
        )
    }
}
