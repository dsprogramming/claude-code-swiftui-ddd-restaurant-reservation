import Foundation

/// Кількість гостей у бронюванні.
///
/// Інваріант: `value >= 1`.
/// Верхньої межі немає — «не більше десяти» є політикою конкретного закладу,
/// тому живе в `Restaurant.maxPartySize` і перевіряється при бронюванні, а не тут.
/// Це різниця між неможливим станом і забороненим бізнесом станом.
struct PartySize: Hashable, Sendable {
    let value: Int

    init(_ value: Int) throws(PartySizeError) {
        guard value >= 1 else { throw .notPositive }
        self.value = value
    }
}
