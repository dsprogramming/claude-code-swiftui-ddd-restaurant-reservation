import Foundation

/// Перетворює заклад і результат перевірки доступності на стан екрана: чиста функція без стану.
///
/// Єдиний власник показуваних рядків цього екрана — включно з тими, що не залежать від даних,
/// і з текстами всіх відмов. Користувач ніколи не бачить технічного тексту помилки
/// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)), тому `ReservationError`
/// перетворюється на речення саме тут, а не у ViewModel і не у View.
///
/// `now` — параметр, а не поле: позначка «сьогодні» в тижневому розкладі похідна від часу.
/// `formatting` — поле, бо локаль і календар за час життя екрана не змінюються
/// ([ADR-35](../../../../docs/03-Architecture.md)).
struct RestaurantDetailsViewStateFactory: Sendable {
    let formatting: FormattingContext

    private let time: TimeOfDayText
    private let durationOptions: [RestaurantDetailsViewState.DurationOption]

    init(formatting: FormattingContext) {
        self.formatting = formatting
        time = TimeOfDayText(formatting: formatting)
        durationOptions = Self.makeDurationOptions(locale: formatting.locale)
    }

    // MARK: - Стани екрана

    func makeLoading() -> RestaurantDetailsViewState {
        .loading(message: localized("catalog.details.loading"))
    }

    /// Причина відмови до користувача не доходить — з тих самих міркувань, що на списку:
    /// різниця між відсутнім ресурсом і битим JSON не змінює доступної дії, а вона названа
    /// в `retryTitle`.
    func makeFailure() -> RestaurantDetailsViewState {
        .failed(
            message: localized("catalog.details.failed.message"),
            retryTitle: localized("catalog.details.failed.retry")
        )
    }

    func makeContent(
        for restaurant: Restaurant,
        guests: Int,
        availability: RestaurantDetailsViewState.Availability,
        booking: Bool,
        now: Date
    ) -> RestaurantDetailsViewState {
        .loaded(
            RestaurantDetailsViewState.Content(
                name: restaurant.name,
                address: text(for: restaurant.address),
                scheduleTitle: localized("catalog.details.schedule.title"),
                schedule: schedule(of: restaurant, now: now),
                form: form(for: restaurant, guests: guests),
                availability: availability,
                action: action(for: availability, booking: booking)
            )
        )
    }

    // MARK: - Доступність

    func makeEvaluating() -> RestaurantDetailsViewState.Availability {
        .evaluating(message: localized("catalog.details.availability.evaluating"))
    }

    /// Мітка й місткість — двома рядками, як того вимагає [ТЗ, розділ 3.2](../../../../docs/01-Specification.md).
    func makeAvailable(_ table: DiningTable) -> RestaurantDetailsViewState.Availability {
        .available(
            title: String(
                localized: "catalog.details.availability.table",
                defaultValue: "Столик \(table.label)",
                locale: formatting.locale
            ),
            detail: String(
                localized: "catalog.details.availability.seats",
                defaultValue: "\(table.seats.value) місць",
                locale: formatting.locale
            )
        )
    }

    /// Мапінг доменної відмови на текст і поле — [ADR-43](../../../../docs/03-Architecture.md).
    ///
    /// Вичерпний `switch` навмисно: новий випадок `ReservationError` не можна додати,
    /// не вирішивши, під яким полем його показувати.
    func makeRejection(_ error: ReservationError) -> RestaurantDetailsViewState.Availability {
        switch error {
        case .slotInThePast:
            .rejected(field: .date, message: localized("catalog.details.error.slotInThePast"))

        case .restaurantClosed:
            .rejected(field: .time, message: localized("catalog.details.error.restaurantClosed"))

        case .partyTooLarge(let max):
            .rejected(
                field: .guests,
                message: String(
                    localized: "catalog.details.error.partyTooLarge",
                    defaultValue: "Заклад приймає щонайбільше \(max) гостей",
                    locale: formatting.locale
                )
            )

        case .noTableAvailable:
            .rejected(field: .request, message: localized("catalog.details.error.noTableAvailable"))
        }
    }

    /// Час, якого календар не може скласти з обраного дня й обраної години.
    ///
    /// Єдина причина, з якої запит може не зібратися ([ADR-42](../../../../docs/03-Architecture.md)):
    /// у ніч переходу на літній час обраної години в цьому поясі не існує.
    func makeInvalidTime() -> RestaurantDetailsViewState.Availability {
        .rejected(field: .time, message: localized("catalog.details.error.invalidTime"))
    }

    func makeAvailabilityFailure() -> RestaurantDetailsViewState.Availability {
        .rejected(field: .request, message: localized("catalog.details.error.availabilityFailed"))
    }

    /// Столик зайняли між перевіркою і записом — вікно check-then-act, яке остаточно
    /// закриває сховище. Повідомлення каже саме це, а не «спробуйте ще раз»: параметри
    /// треба міняти, бо доступність уже перерахована й показує нову правду.
    func makeBookingConflict() -> RestaurantDetailsViewState.Availability {
        .rejected(field: .request, message: localized("catalog.details.error.tableAlreadyBooked"))
    }

    func makeBookingFailure() -> RestaurantDetailsViewState.Availability {
        .rejected(field: .request, message: localized("catalog.details.error.bookingFailed"))
    }

    // MARK: - Складові вмісту

    private func action(
        for availability: RestaurantDetailsViewState.Availability,
        booking: Bool
    ) -> RestaurantDetailsViewState.Action {
        guard booking == false else {
            return .inProgress(title: localized("catalog.details.booking"))
        }

        let title = localized("catalog.details.book")
        guard case .available = availability else { return .disabled(title: title) }
        return .enabled(title: title)
    }

    private func form(for restaurant: Restaurant, guests: Int) -> RestaurantDetailsViewState.BookingForm {
        RestaurantDetailsViewState.BookingForm(
            title: localized("catalog.details.form.title"),
            dateTitle: localized("catalog.details.form.date"),
            timeTitle: localized("catalog.details.form.time"),
            durationTitle: localized("catalog.details.form.duration"),
            guestsTitle: localized("catalog.details.form.guests"),
            guestsValue: String(
                localized: "catalog.details.form.guests.value",
                defaultValue: "\(guests) гостей",
                locale: formatting.locale
            ),
            durationOptions: durationOptions,
            guestRange: 1...(restaurant.maxPartySize.value + 1),
            timeZone: restaurant.timeZone
        )
    }

    /// Тижневий розклад, починаючи з першого дня тижня календаря.
    ///
    /// Порядок днів і їхні назви беруться з ін'єктованих календаря й локалі, а не з констант:
    /// у частині регіонів тиждень починається з неділі, і зашитий понеділок був би
    /// продуктовим рішенням, прийнятим мовчки у presentation.
    private func schedule(of restaurant: Restaurant, now: Date) -> [RestaurantDetailsViewState.ScheduleRow] {
        var calendar = formatting.calendar
        calendar.locale = formatting.locale

        let today = restaurant.weekday(on: now, calendar: formatting.calendar)
        let symbols = calendar.weekdaySymbols

        return (0..<Weekday.allCases.count).compactMap { offset in
            let number = (calendar.firstWeekday - 1 + offset) % Weekday.allCases.count + 1
            guard let weekday = Weekday(rawValue: number) else { return nil }

            return RestaurantDetailsViewState.ScheduleRow(
                id: number,
                day: symbols[number - 1].localizedCapitalized,
                hours: text(for: restaurant.operatingHours.hours(for: weekday)),
                isToday: weekday == today
            )
        }
    }

    /// Три випадки, а не два: рівні межі означають цілодобову роботу за контрактом
    /// [`DayHours`](../../../../docs/02-Domain-Model.md), і «18:00 – 18:00» на екрані
    /// читалося б як протилежне.
    private func text(for hours: DayHours?) -> String {
        guard let hours else { return localized("catalog.details.schedule.dayOff") }
        guard hours.open != hours.close else { return localized("catalog.details.schedule.allDay") }

        return String(
            localized: "catalog.details.schedule.range",
            defaultValue: "\(time(hours.open)) – \(time(hours.close))",
            locale: formatting.locale
        )
    }

    private func text(for address: Address) -> String {
        String(
            localized: "catalog.details.address",
            defaultValue: "\(address.street), \(address.city)",
            locale: formatting.locale
        )
    }

    private func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, locale: formatting.locale)
    }

    /// Вибірка тривалостей будується з констант домену, а не з власного списку:
    /// зміна кроку чи меж `ReservationDuration` мусить дійти до екрана сама.
    ///
    /// Тривалість форматується `Duration.UnitsFormatStyle`, а не конкатенацією: слова
    /// «год» і «хв», їхній порядок і потреба в них узагалі належать локалі.
    private static func makeDurationOptions(locale: Locale) -> [RestaurantDetailsViewState.DurationOption] {
        let style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes], width: .abbreviated)
            .locale(locale)

        return stride(
            from: ReservationDuration.minimumMinutes,
            through: ReservationDuration.maximumMinutes,
            by: ReservationDuration.stepMinutes
        ).map { minutes in
            RestaurantDetailsViewState.DurationOption(
                id: minutes,
                title: Duration.seconds(minutes * 60).formatted(style)
            )
        }
    }
}
