import Foundation

/// Причини, з яких `ReservationDuration` неможливо створити.
///
/// Три окремі випадки замість одного `invalid`: кожен веде до різної підказки користувачу,
/// і форма підказки — рішення presentation-шару, а не домену.
enum DurationError: Error, Sendable {
    case tooShort
    case tooLong
    case notAligned
}
