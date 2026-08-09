import Foundation

/// Час доби у вигляді, який показують користувачу: `"18:00"`.
///
/// Спільний для обох екранів фічі, бо обидва показують робочі години: список — на сьогодні,
/// деталі — на весь тиждень. Показуваного рядка тип не має жодного, тому [ADR-38](../../../docs/03-Architecture.md)
/// його не стосується: слова навколо часу лишаються за фабрикою свого екрана, і саме тому
/// «Сьогодні зачинено» в списку не стало «Вихідним» на деталях.
///
/// Спільним є рівно те, що неочевидне. `TimeOfDay` не має ані дати, ані поясу — так записано
/// в самому типі, — тож мить береться від початку епохи, а пояс форматера фіксований у GMT,
/// щоб стінний час збігся з годиною й хвилиною значення.
/// Скопійований удруге, цей трюк розійшовся б із першим при першій же правці.
///
/// Ручної конкатенації немає свідомо: 12-годинний формат, роздільник і порядок частин задає
/// локаль ([Архітектура, розділ 11](../../../docs/03-Architecture.md)), і саме тому вона
/// ін'єктована, а не взята з пристрою.
struct TimeOfDayText: Sendable {
    private let style: Date.FormatStyle

    init(formatting: FormattingContext) {
        style = Date.FormatStyle(
            date: .omitted,
            time: .shortened,
            locale: formatting.locale,
            calendar: formatting.calendar,
            timeZone: .gmt
        )
    }

    func callAsFunction(_ time: TimeOfDay) -> String {
        Date(timeIntervalSince1970: TimeInterval(time.minutesSinceMidnight * 60)).formatted(style)
    }
}
