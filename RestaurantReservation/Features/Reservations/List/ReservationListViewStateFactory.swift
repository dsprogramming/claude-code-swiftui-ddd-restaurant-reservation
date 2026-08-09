import Foundation

/// Перетворює зведення про бронювання на стан екрана: чиста функція без стану й без async.
///
/// Єдиний власник показуваних рядків цього екрана — і тих, що залежать від даних, і тих,
/// що ні: підпис індикатора, тексти порожнього стану, заголовки секцій, тексти діалогу
/// підтвердження й алерта про відмову. Через це переклад на другу мову зводиться до
/// заповнення каталогу, а не до пошуку рядків по View.
///
/// `now` — параметр, а не поле: статус бронювання похідний від часу (BR-12), тому фабрика,
/// яка запам'ятала б мить у собі, показувала б учорашній поділ на секції.
/// `formatting` — поле, бо локаль, календар і пояс пристрою за час життя екрана не змінюються
/// ([ADR-35](../../../../docs/03-Architecture.md)).
struct ReservationListViewStateFactory: Sendable {
    let formatting: FormattingContext

    // MARK: - Стани екрана

    /// Стан до першої відповіді сховища.
    func makeLoading() -> ReservationListViewState {
        .loading(message: localized("reservations.list.loading"))
    }

    /// Причина відмови до користувача не доходить — так само, як на обох екранах каталогу:
    /// технічний текст користувач не бачить ніколи
    /// ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)), а розрізняти збої
    /// немає для чого, бо доступна дія в усіх випадках одна й названа в `retryTitle`.
    func makeFailure() -> ReservationListViewState {
        .failed(
            message: localized("reservations.list.failed.message"),
            retryTitle: localized("reservations.list.failed.retry")
        )
    }

    /// Порядок усередині секцій зберігається тим, який дав `GetReservationsUseCase`.
    ///
    /// Сортування є частиною контракту запиту, а не рішенням presentation: воно похідне
    /// від доменного статусу, а статус обчислюється з часу. Пересортувати тут означало б
    /// завести друге правило порядку поруч із першим.
    ///
    /// - Parameter alert: повідомлення про невдале скасування, якщо воно було
    ///   ([ADR-45](../../../../docs/03-Architecture.md)). Приходить ззовні, бо переживає
    ///   перебудову стану: список після відмови перезавантажується, і алерт не має зникнути
    ///   разом зі старими рядками.
    func makeState(
        from summaries: [ReservationSummary],
        now: Date,
        alert: ReservationListViewState.Alert?
    ) -> ReservationListViewState {
        guard summaries.isEmpty == false else {
            return .empty(
                ReservationListViewState.EmptyState(
                    title: localized("reservations.list.empty.title"),
                    message: localized("reservations.list.empty.message")
                )
            )
        }

        return .loaded(
            ReservationListViewState.Loaded(
                sections: sections(from: summaries, now: now),
                confirmation: makeConfirmation(),
                alert: alert
            )
        )
    }

    /// Тексти діалогу підтвердження скасування.
    ///
    /// Від конкретного бронювання не залежать: діалог питає «скасувати це бронювання?»,
    /// і підставляти в нього назву закладу означало б, що те саме питання звучить по-різному
    /// залежно від рядка, з якого його викликали.
    func makeConfirmation() -> ReservationListViewState.Confirmation {
        ReservationListViewState.Confirmation(
            title: localized("reservations.list.cancel.confirm.title"),
            message: localized("reservations.list.cancel.confirm.message"),
            confirmTitle: localized("reservations.list.cancel.confirm.action"),
            cancelTitle: localized("reservations.list.cancel.confirm.dismiss")
        )
    }

    /// Скасування не вдалося.
    ///
    /// Причина не розрізняється: `.alreadyCancelled` і `.alreadyCompleted` означають,
    /// що бронювання змінилось в іншому місці, а збій сховища — що воно не змінилось узагалі.
    /// Дія користувача в обох випадках одна — спробувати ще раз.
    ///
    /// **Список при цьому лишається таким, яким був.** Екран його не перечитує
    /// ([ADR-45](../../../../docs/03-Architecture.md)), і повідомлення не має права
    /// натякати на протилежне: оновлений список під словами «не вдалося скасувати»
    /// сказав би, що щось усе-таки сталося, — тобто сховав би від користувача рівно те,
    /// заради показу чого алерт існує.
    func makeCancellationFailure() -> ReservationListViewState.Alert {
        ReservationListViewState.Alert(
            title: localized("reservations.list.cancel.failed.title"),
            message: localized("reservations.list.cancel.failed.message"),
            dismissTitle: localized("reservations.list.cancel.failed.dismiss")
        )
    }

    // MARK: - Секції

    /// Поділ іде за доменним `status(at:)`, а не за власним порівнянням часу з `now`.
    ///
    /// Інакше «активне» тут і «активне» в `DefaultGetReservationsUseCase` визначалися б
    /// різними правилами, і скасоване бронювання майбутнього стояло б серед активних —
    /// рівно та мутація, що вижила перший прогін на кроці 13.
    ///
    /// Порожня секція не з'являється: заголовок «Активні» над порожнечею читається як збій
    /// завантаження, а не як відсутність активних бронювань.
    private func sections(
        from summaries: [ReservationSummary],
        now: Date
    ) -> [ReservationListViewState.RowGroup] {
        let active = summaries.filter { $0.reservation.status(at: now) == .active }
        let history = summaries.filter { $0.reservation.status(at: now) != .active }

        return [
            section(kind: .active, key: "reservations.list.section.active", summaries: active, now: now),
            section(kind: .history, key: "reservations.list.section.history", summaries: history, now: now)
        ].compactMap { $0 }
    }

    private func section(
        kind: ReservationListViewState.RowGroupKind,
        key: String.LocalizationValue,
        summaries: [ReservationSummary],
        now: Date
    ) -> ReservationListViewState.RowGroup? {
        guard summaries.isEmpty == false else { return nil }

        return ReservationListViewState.RowGroup(
            kind: kind,
            title: localized(key),
            rows: summaries.map { row(for: $0, now: now) }
        )
    }

    // MARK: - Рядок

    private func row(for summary: ReservationSummary, now: Date) -> ReservationListViewState.Row {
        let reservation = summary.reservation
        let status = reservation.status(at: now)
        let zone = summary.restaurantTimeZone

        return ReservationListViewState.Row(
            id: summary.id,
            restaurantName: summary.restaurantName,
            tableLabel: String(
                localized: "reservations.list.row.table",
                defaultValue: "Столик \(summary.tableLabel)",
                locale: formatting.locale
            ),
            schedule: schedule(for: reservation.slot, in: zone),
            timeZoneNote: timeZoneNote(for: zone, at: reservation.slot.start),
            guests: String(
                localized: "reservations.list.row.guests",
                defaultValue: "\(reservation.partySize.value) гостей",
                locale: formatting.locale
            ),
            statusTitle: title(for: status),
            statusTone: tone(for: status),
            // BR-11 на рівні екрана: скасувати можна лише активне. Саме `nil`, а не
            // задизейблена дія — [ТЗ, розділ 3.5](../../../../docs/01-Specification.md).
            cancelTitle: status == .active ? localized("reservations.list.row.cancel") : nil
        )
    }

    /// Дата й час одним рядком, прочитані в поясі **закладу**.
    ///
    /// Пояс закладу тут не «один із варіантів», а єдиний правильний: бронювання на 19:00
    /// у Львові лишається бронюванням на 19:00 у Львові, з якого міста на нього не дивись.
    ///
    /// Стиль будується на кожен рядок, бо пояс у кожного закладу свій; це фабрика, а не
    /// цикл рендеру, тож ціна платиться раз на побудову стану, а не раз на кадр.
    /// Ручної конкатенації немає: порядок частин, роздільник і 12-годинний формат задає
    /// локаль ([Архітектура, розділ 11](../../../../docs/03-Architecture.md)).
    private func schedule(for slot: TimeSlot, in zone: TimeZone) -> String {
        let base = Date.FormatStyle(
            date: .omitted,
            time: .omitted,
            locale: formatting.locale,
            calendar: formatting.calendar,
            timeZone: zone
        )
        let day = base.day().month(.wide)
        let time = base.hour().minute()

        return String(
            localized: "reservations.list.row.schedule",
            defaultValue: """
                \(slot.start.formatted(day)), \
                \(slot.start.formatted(time)) – \(slot.end.formatted(time))
                """,
            locale: formatting.locale
        )
    }

    /// Позначка «за часом закладу» — лише коли показане розходиться з тим, що користувач
    /// побачив би на власному годиннику ([ADR-46](../../../../docs/03-Architecture.md)).
    ///
    /// Порівнюються **зсуви на мить бронювання**, а не самі пояси. Дві причини, і обидві
    /// практичні: `TimeZone.autoupdatingCurrent` не дорівнює жодному поясу, створеному за
    /// ідентифікатором, тож пряме порівняння давало б позначку завжди; а два різні пояси
    /// з однаковим зсувом показують однаковий стінний час, і позначка над ним була б
    /// правдою про пояси й неправдою про те, заради чого вона існує.
    private func timeZoneNote(for zone: TimeZone, at instant: Date) -> String? {
        guard zone.secondsFromGMT(for: instant) != formatting.deviceTimeZone.secondsFromGMT(for: instant) else {
            return nil
        }

        return localized("reservations.list.row.timeZoneNote")
    }

    // MARK: - Статус

    private func title(for status: ReservationStatus) -> String {
        switch status {
        case .active:
            localized("reservations.list.status.active")
        case .completed:
            localized("reservations.list.status.completed")
        case .cancelled:
            localized("reservations.list.status.cancelled")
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

    private func localized(_ key: String.LocalizationValue) -> String {
        String(localized: key, locale: formatting.locale)
    }
}
