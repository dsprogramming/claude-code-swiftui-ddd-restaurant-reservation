import Foundation

/// Причини, з яких `TimeOfDay` неможливо створити.
enum TimeOfDayError: Error, Sendable {
    case invalidHour
    case invalidMinute
}
