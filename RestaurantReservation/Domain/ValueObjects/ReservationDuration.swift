import Foundation

/// Тривалість бронювання у хвилинах.
///
/// Інваріанти: `30 <= minutes <= 240` і кратність 15.
///
/// Порядок перевірок значущий і є частиною контракту: діапазон перевіряється раніше
/// за кратність, тому 20 хвилин дають `.tooShort`, а не `.notAligned`.
/// Причина в корисності підказки — «занадто коротко» пояснює, що робити далі,
/// а «не кратно 15» на такому значенні лише збиває.
struct ReservationDuration: Hashable, Sendable {
    static let minimumMinutes = 30
    static let maximumMinutes = 240
    static let stepMinutes = 15

    let minutes: Int

    init(minutes: Int) throws(DurationError) {
        guard minutes >= Self.minimumMinutes else { throw .tooShort }
        guard minutes <= Self.maximumMinutes else { throw .tooLong }
        guard minutes.isMultiple(of: Self.stepMinutes) else { throw .notAligned }
        self.minutes = minutes
    }
}
