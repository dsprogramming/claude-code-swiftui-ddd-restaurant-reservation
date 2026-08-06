import Foundation
import Testing
@testable import RestaurantReservation

@Suite("UUIDReservationIDGenerator")
struct UUIDReservationIDGeneratorTests {
    /// Правило реалізації одне — «щоразу новий ідентифікатор», — і воно перевіряється
    /// на наборі, а не на двох викликах: генератор, що закешував значення в полі,
    /// на двох викликах ще міг би виглядати правдоподібно.
    @Test("кожен виклик дає новий ідентифікатор")
    func neverRepeatsIdentifier() {
        let generator = UUIDReservationIDGenerator()

        let issued = Set((0..<1_000).map { _ in generator.next() })

        #expect(issued.count == 1_000)
    }

    /// Два генератори — незалежні джерела, а не спільний лічильник: `UUID()` дає
    /// унікальність сам, тому реалізації нема чого пам'ятати між викликами.
    @Test("різні генератори не повторюють ідентифікатори один одного")
    func generatorsDoNotCollide() {
        let first = Set((0..<100).map { _ in UUIDReservationIDGenerator().next() })
        let second = Set((0..<100).map { _ in UUIDReservationIDGenerator().next() })

        #expect(first.isDisjoint(with: second))
    }
}

@Suite("SequentialReservationIDGenerator")
struct SequentialReservationIDGeneratorTests {
    @Test("видає ідентифікатори підряд, починаючи з першого")
    func issuesConsecutiveIdentifiers() {
        let generator = SequentialReservationIDGenerator()

        #expect(generator.next() == Fixtures.reservationID(1))
        #expect(generator.next() == Fixtures.reservationID(2))
        #expect(generator.next() == Fixtures.reservationID(3))
    }

    /// Заради цього дубль і існує: тест, що впав, має відтворюватись, а для цього
    /// послідовність не може залежати ані від попередніх тестів, ані від порядку прогону.
    @Test("свіжий генератор починає послідовність спочатку")
    func startsOverForEachInstance() {
        #expect(SequentialReservationIDGenerator().next() == SequentialReservationIDGenerator().next())
    }

    /// Кодування номера в `UUID` не має вичерпуватись на 255: генератор видає ідентифікатори
    /// підряд, і повтор на 256-му виглядав би як помилка того тесту, що його спіймав,
    /// а не як обмеження фікстури.
    @Test("послідовність не повторюється після 255 ідентифікаторів")
    func doesNotWrapAroundAfterSingleByte() {
        let generator = SequentialReservationIDGenerator()

        let issued = Set((0..<300).map { _ in generator.next() })

        #expect(issued.count == 300)
    }

    /// Дубль є `Sendable`, тому мусить витримувати паралельні виклики: інакше перший же
    /// use case, який працює в task group, отримав би два бронювання з одним ідентифікатором.
    ///
    /// Перевіряється саме кількість **різних** значень: реалізація без синхронізації
    /// втрачає інкременти на гонці, і два виклики повертають однакове.
    @Test("паралельні виклики дають рівно стільки різних ідентифікаторів, скільки було викликів")
    func remainsUniqueUnderConcurrentUse() async {
        let generator = SequentialReservationIDGenerator()
        let callCount = 200

        let issued = await withTaskGroup(of: ReservationID.self) { group in
            for _ in 0..<callCount {
                group.addTask { generator.next() }
            }
            return await group.reduce(into: Set<ReservationID>()) { $0.insert($1) }
        }

        #expect(issued.count == callCount)
    }
}
