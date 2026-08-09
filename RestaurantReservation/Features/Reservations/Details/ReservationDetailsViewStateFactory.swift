import Foundation

/// Перетворює деталі бронювання на стан екрана: чиста функція без стану й без async.
///
/// Єдиний власник показуваних рядків цього екрана — і тих, що залежать від даних, і тих,
/// що ні: заголовок панелі, підписи полів, тексти діалогу підтвердження й алерта про відмову.
/// Через це переклад на другу мову зводиться до заповнення каталогу, а не до пошуку рядків
/// по View.
///
/// Рядки цього екрана мають **власні** ключі, а не спільні зі списком, попри однаковий зміст
/// частини з них: ключ іменується `<область>.<екран>.<елемент>` ([ADR-38](../../../../docs/03-Architecture.md)),
/// і спільний ключ на два екрани означав би, що переклад одного з них неможливо змінити,
/// не змінивши другого. Спільним лишається те, що словами не є, — `RestaurantTimeStyle`.
///
/// `now` — параметр, а не поле: статус бронювання похідний від часу (BR-12), тому фабрика,
/// яка запам'ятала б мить у собі, показувала б учорашній статус і вчорашню наявність дії.
/// `formatting` — поле, бо локаль, календар і пояс пристрою за час життя екрана не змінюються
/// ([ADR-35](../../../../docs/03-Architecture.md)).
struct ReservationDetailsViewStateFactory: Sendable {
    let formatting: FormattingContext

    /// Пояс закладу й правило позначки — спільні зі списком бронювань
    /// ([ADR-46](../../../../docs/03-Architecture.md) в одному екземплярі, а не в двох).
    private let timeStyle: RestaurantTimeStyle

    init(formatting: FormattingContext) {
        self.formatting = formatting
        timeStyle = RestaurantTimeStyle(formatting: formatting)
    }

    // MARK: - Стани екрана

    /// Стан до першої відповіді сховища.
    func makeLoading() -> ReservationDetailsViewState {
        .loading(title: title, message: localized("reservations.details.loading"))
    }

    /// Причина відмови до користувача не доходить — так само, як на трьох попередніх екранах:
    /// технічний текст користувач не бачить ніколи
    /// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)), а розрізняти збої
    /// немає для чого, бо доступна дія в усіх випадках одна й названа в `retryTitle`.
    func makeFailure() -> ReservationDetailsViewState {
        .failed(
            title: title,
            message: localized("reservations.details.failed.message"),
            retryTitle: localized("reservations.details.failed.retry")
        )
    }

    /// - Parameters:
    ///   - cancelling: чи триває саме зараз робота скасування. Дія при цьому не зникає,
    ///     а стає `.inProgress`: зникла кнопка читалась би як «скасовано», хоча відповіді
    ///     сховища ще немає.
    ///   - alert: повідомлення про невдале скасування, якщо воно було
    ///     ([ADR-45](../../../../docs/03-Architecture.md)). Приходить ззовні, бо переживає
    ///     перебудову стану.
    func makeContent(
        for details: ReservationDetails,
        now: Date,
        cancelling: Bool,
        alert: ReservationDetailsViewState.Alert?
    ) -> ReservationDetailsViewState {
        let summary = details.summary
        let reservation = summary.reservation
        let status = reservation.status(at: now)
        let zone = summary.restaurantTimeZone

        return .loaded(
            title: title,
            content: ReservationDetailsViewState.Content(
                statusTitle: statusTitle(for: status),
                statusTone: tone(for: status),
                fields: fields(of: details, in: zone),
                timeZoneNote: timeZoneNote(for: zone, at: reservation.slot.start),
                cancelAction: cancelAction(for: status, cancelling: cancelling),
                confirmation: makeConfirmation(),
                alert: alert
            )
        )
    }

    /// Тексти діалогу підтвердження скасування.
    ///
    /// Від конкретного бронювання не залежать: екран уже показує, про яке бронювання
    /// йдеться, і повторювати назву закладу в питанні означало б відповідати на запитання,
    /// якого користувач не має.
    func makeConfirmation() -> ReservationDetailsViewState.Confirmation {
        ReservationDetailsViewState.Confirmation(
            title: localized("reservations.details.cancel.confirm.title"),
            message: localized("reservations.details.cancel.confirm.message"),
            confirmTitle: localized("reservations.details.cancel.confirm.action"),
            cancelTitle: localized("reservations.details.cancel.confirm.dismiss")
        )
    }

    /// Скасування не вдалося.
    ///
    /// Причина не розрізняється: `.alreadyCancelled` і `.alreadyCompleted` означають, що
    /// бронювання змінилось в іншому місці, а збій сховища — що воно не змінилось узагалі.
    /// Дія користувача в обох випадках одна — спробувати ще раз.
    ///
    /// **Показане при цьому лишається таким, яким було.** Екран не перечитує сховище після
    /// відмови, і повідомлення не має права натякати на протилежне: оновлені дані під словами
    /// «не вдалося скасувати» сказали б, що щось усе-таки сталося.
    func makeCancellationFailure() -> ReservationDetailsViewState.Alert {
        ReservationDetailsViewState.Alert(
            title: localized("reservations.details.cancel.failed.title"),
            message: localized("reservations.details.cancel.failed.message"),
            dismissTitle: localized("reservations.details.cancel.failed.dismiss")
        )
    }

    // MARK: - Поля

    /// Порядок полів — від закладу до подробиць запиту: спершу «де», потім «коли»,
    /// і лише потім «як саме». Порядок є питанням верстки, тому тести шукають поле
    /// за видом, а не за індексом.
    private func fields(
        of details: ReservationDetails,
        in zone: TimeZone
    ) -> [ReservationDetailsViewState.Field] {
        let summary = details.summary
        let slot = summary.reservation.slot

        return [
            field(.restaurant, title: "reservations.details.field.restaurant", value: summary.restaurantName),
            field(.address, title: "reservations.details.field.address", value: address(details.address)),
            field(.date, title: "reservations.details.field.date", value: date(of: slot, in: zone)),
            field(.time, title: "reservations.details.field.time", value: hours(of: slot, in: zone)),
            field(.table, title: "reservations.details.field.table", value: summary.tableLabel),
            field(.guests, title: "reservations.details.field.guests", value: guests(summary.reservation.partySize))
        ]
    }

    private func field(
        _ kind: ReservationDetailsViewState.FieldKind,
        title key: String.LocalizationValue,
        value: String
    ) -> ReservationDetailsViewState.Field {
        ReservationDetailsViewState.Field(id: kind, title: localized(key), value: value)
    }

    private func address(_ address: Address) -> String {
        String(
            localized: "reservations.details.address",
            defaultValue: "\(address.street), \(address.city)",
            locale: formatting.locale
        )
    }

    /// Дата з роком і днем тижня, прочитана в поясі **закладу**.
    ///
    /// Повніша за рядок списку навмисно: у списку сусідні рядки самі дають контекст,
    /// а тут бронювання одне, і «9 червня» без року в історії відповідає на питання
    /// «коли» лише наполовину.
    private func date(of slot: TimeSlot, in zone: TimeZone) -> String {
        slot.start.formatted(timeStyle.style(in: zone).weekday(.wide).day().month(.wide).year())
    }

    /// Межі слота: «18:00 – 20:00», обидві в поясі закладу.
    ///
    /// Ручної конкатенації немає: порядок частин і 12-годинний формат задає локаль
    /// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)), а тире між ними
    /// лежить у каталозі, бо в іншій мові воно може бути іншим словом або іншим знаком.
    private func hours(of slot: TimeSlot, in zone: TimeZone) -> String {
        let style = timeStyle.style(in: zone).hour().minute()

        return String(
            localized: "reservations.details.field.time.value",
            defaultValue: "\(slot.start.formatted(style)) – \(slot.end.formatted(style))",
            locale: formatting.locale
        )
    }

    private func guests(_ party: PartySize) -> String {
        String(
            localized: "reservations.details.guests",
            defaultValue: "\(party.value) гостей",
            locale: formatting.locale
        )
    }

    /// Позначка «за часом закладу» — лише коли показане розходиться з тим, що користувач
    /// побачив би на власному годиннику ([ADR-46](../../../../docs/03-Architecture.md)).
    ///
    /// Саме правило розбіжності живе в `RestaurantTimeStyle`, спільному зі списком;
    /// цьому екрану належать лише слова, якими воно вимовлене.
    private func timeZoneNote(for zone: TimeZone, at instant: Date) -> String? {
        guard timeStyle.differsFromDevice(zone, at: instant) else { return nil }

        return localized("reservations.details.timeZoneNote")
    }

    // MARK: - Статус і дія

    private func statusTitle(for status: ReservationStatus) -> String {
        switch status {
        case .active:
            localized("reservations.details.status.active")
        case .completed:
            localized("reservations.details.status.completed")
        case .cancelled:
            localized("reservations.details.status.cancelled")
        }
    }

    /// Мапінг доменного статусу в семантичний тон робить фабрика, бо тільки вона знає обидві
    /// мови: `DesignSystem` доменних типів не бачить ([ADR-26](../../../../docs/03-Architecture.md)).
    ///
    /// Скасоване — `.attention`, а не `.critical`: скасування зробив сам користувач, і червоний
    /// колір повідомляв би про помилку там, де сталося саме те, чого він хотів.
    private func tone(for status: ReservationStatus) -> Tone {
        switch status {
        case .active:
            .positive
        case .completed:
            .neutral
        case .cancelled:
            .attention
        }
    }

    /// BR-11 на рівні екрана: скасувати можна лише активне.
    ///
    /// `nil`, а не задизейблена дія — [ТЗ, розділ 3.5](../../../../docs/01-Specification.md)
    /// вимагає саме відсутності: кнопка, яка є, але не працює, обіцяє дію, якої правило
    /// не дозволить ніколи, і користувач шукатиме умову, за якої вона ввімкнеться.
    private func cancelAction(
        for status: ReservationStatus,
        cancelling: Bool
    ) -> ReservationDetailsViewState.CancelAction? {
        guard status == .active else { return nil }

        return cancelling
            ? .inProgress(title: localized("reservations.details.cancel.inProgress"))
            : .enabled(title: localized("reservations.details.cancel"))
    }

    private var title: String {
        localized("reservations.details.title")
    }

    private func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, locale: formatting.locale)
    }
}
