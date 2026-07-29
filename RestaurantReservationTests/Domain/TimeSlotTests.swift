import Foundation
import Testing
@testable import RestaurantReservation

@Suite("TimeSlot")
struct TimeSlotTests {
    /// Випадок із критичної таблиці [04-Testing](../../docs/04-Testing.md).
    /// Години — зміщення від довільної фіксованої точки: `overlaps` є чистою арифметикою
    /// над `Date`, тож календар і часовий пояс на результат не впливають.
    struct OverlapCase: Sendable, CustomTestStringConvertible {
        let name: String
        let firstStart: Int
        let firstMinutes: Int
        let secondStart: Int
        let secondMinutes: Int
        let expected: Bool

        var testDescription: String {
            let mark = expected ? "перетинаються" : "не перетинаються"
            return "\(name): \(firstStart):00+\(firstMinutes)хв і \(secondStart):00+\(secondMinutes)хв \(mark)"
        }
    }

    static let overlapCases: [OverlapCase] = [
        .init(name: "повний збіг", firstStart: 18, firstMinutes: 120, secondStart: 18, secondMinutes: 120, expected: true),
        .init(name: "часткове накриття", firstStart: 18, firstMinutes: 120, secondStart: 19, secondMinutes: 120, expected: true),
        .init(name: "другий усередині першого", firstStart: 18, firstMinutes: 240, secondStart: 19, secondMinutes: 60, expected: true),
        .init(name: "перший усередині другого", firstStart: 19, firstMinutes: 60, secondStart: 18, secondMinutes: 240, expected: true),
        .init(name: "дотик кінцями", firstStart: 18, firstMinutes: 120, secondStart: 20, secondMinutes: 120, expected: false),
        .init(name: "дотик початками", firstStart: 20, firstMinutes: 120, secondStart: 18, secondMinutes: 120, expected: false),
        .init(name: "розрив", firstStart: 18, firstMinutes: 120, secondStart: 21, secondMinutes: 120, expected: false),
    ]

    /// Два рядки з «дотиком» — суть BR-7.
    /// Якщо вони зламаються, застосунок відмовлятиме в бронюванні на 20:00 після бронювання до 20:00,
    /// і зробить це тихо: жодного краху, просто половина столиків стане недоступною.
    ///
    /// Симетричність перевіряється тут-таки на кожному рядку, а не окремим випадком:
    /// правило «будь-яка пара» саме про те, що воно має триматись для всіх вхідних даних.
    @Test("перетин напіввідкритих інтервалів", arguments: overlapCases)
    func overlaps(_ testCase: OverlapCase) throws {
        let first = try slot(startingAt: testCase.firstStart, minutes: testCase.firstMinutes)
        let second = try slot(startingAt: testCase.secondStart, minutes: testCase.secondMinutes)

        #expect(first.overlaps(second) == testCase.expected)
        #expect(second.overlaps(first) == first.overlaps(second), "перетин має бути симетричним")
    }

    @Test("кінець слота — початок плюс тривалість")
    func endIsDerivedFromDuration() throws {
        let slot = try slot(startingAt: 18, minutes: 90)

        #expect(slot.end == slot.start.addingTimeInterval(90 * 60))
    }

    @Test("слот перетинається сам із собою")
    func overlapsItself() throws {
        let slot = try slot(startingAt: 18, minutes: 120)

        #expect(slot.overlaps(slot))
    }

    private func slot(startingAt hour: Int, minutes: Int) throws -> TimeSlot {
        TimeSlot(
            start: Date(timeIntervalSince1970: TimeInterval(hour * 3_600)),
            duration: try ReservationDuration(minutes: minutes)
        )
    }
}
