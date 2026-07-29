import Foundation

/// Єдина причина, з якої `Seats` неможливо створити.
enum SeatsError: Error, Sendable {
    case notPositive
}
