import Foundation

/// День тижня як ключ тижневого розкладу.
///
/// `rawValue` навмисно збігається з компонентом `.weekday` григоріанського календаря,
/// де 1 — неділя. Це єдине місце, де домен знає про конвенцію `Foundation`,
/// і воно ізольоване в одному ініціалізаторі замість того, щоб розповзтися
/// магічними числами по `OperatingHours`.
enum Weekday: Int, Hashable, Sendable, CaseIterable {
    case sunday = 1
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday

    /// Створює день тижня зі значення компонента `.weekday` григоріанського календаря.
    /// Повертає `nil` для значень поза `1...7`, які календар віддати не може,
    /// але тип системи про це не знає.
    init?(calendarWeekday: Int) {
        self.init(rawValue: calendarWeekday)
    }
}
