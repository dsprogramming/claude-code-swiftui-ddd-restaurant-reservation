import Foundation

/// Усі бронювання користувача для екрана списку.
protocol GetReservationsUseCase: Sendable {
    /// - Returns: зведення в порядку показу: спершу активні за зростанням часу,
    ///   далі історія за спаданням.
    /// - Throws: помилку сховища; `ReadModelError`, якщо бронювання й каталог розійшлися.
    func execute() async throws -> [ReservationSummary]
}

/// Робить join двох агрегатів і впорядковує результат.
///
/// **Чому тут сортування є, хоча `DefaultGetRestaurantsUseCase` свідомо не сортує.**
/// Порядок каталогу — вибір екрана, і use case, який почав би його змінювати, мовчки
/// став би місцем прийняття рішення про вигляд списку. Порядок бронювань — навпаки,
/// частина контракту запиту ([Стратегія тестування, розділ 4](../../../docs/04-Testing.md)),
/// бо він похідний від статусу, а статус обчислюється з часу. Віддати його presentation
/// означало б віддати туди й `now`, і правило «активні попереду» — тобто зробити
/// сортування функцією від доменного стану, обчисленого в шарі, який домену не бачить.
///
/// Каталог читається **одним** запитом і індексується, а не запитується по закладу
/// на кожне бронювання: на списку з двадцяти записів різниця непомітна, але реалізація
/// на API перетворила б це на двадцять один мережевий виклик, і виправляти довелося б
/// саме тут — сховище зробити з цього один запит не може.
struct DefaultGetReservationsUseCase: GetReservationsUseCase {
    private let reservations: any ReservationRepository
    private let restaurants: any RestaurantRepository
    private let dateProvider: any DateProvider

    init(
        reservations: any ReservationRepository,
        restaurants: any RestaurantRepository,
        dateProvider: any DateProvider
    ) {
        self.reservations = reservations
        self.restaurants = restaurants
        self.dateProvider = dateProvider
    }

    func execute() async throws -> [ReservationSummary] {
        let stored = try await reservations.allReservations()
        let catalog = try await restaurants.allRestaurants()
        // Дублікат ідентифікатора в каталозі розв'язується на користь першого — так само,
        // як це вже робить `JSONRestaurantRepository.restaurant(with:)` через `first(where:)`.
        // Нового рішення тут не приймається: збіг із наявною семантикою навмисний, бо інакше
        // той самий каталог давав би різні відповіді залежно від того, хто його читає.
        // Альтернатива `Dictionary(uniqueKeysWithValues:)` відкинута тому, що вона не кидає,
        // а падає: цілий екран замінився б крашем.
        //
        // Це не суперечить [ADR-23](../../../docs/03-Architecture.md): там ідеться про
        // бронювання, яке **посилається** на неіснуючий заклад, тобто про розбіжність між
        // двома сховищами, яку більше нікому помітити. Дублікат же лежить в одному сховищі,
        // і місце для його перевірки — контракт `RestaurantRepository`, а не цей join.
        let byID = Dictionary(catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let summaries = try stored.map { reservation in
            guard let restaurant = byID[reservation.restaurantID] else {
                throw ReadModelError.unknownRestaurant(reservation.restaurantID)
            }
            return try ReservationSummary(reservation: reservation, restaurant: restaurant)
        }

        return Self.ordered(summaries, at: dateProvider.now)
    }

    /// Активні за зростанням часу, далі історія за спаданням.
    ///
    /// Поділ іде за доменним `status(at:)`, а не за власним порівнянням із `now`:
    /// інакше «активне» тут і «активне» на екрані визначалися б різними правилами,
    /// і скасоване бронювання майбутнього потрапило б у початок списку.
    ///
    /// Обидва напрямки — спадання для історії теж — це показ у порядку «найближче першим»:
    /// зверху те, що от-от настане, і те, що щойно минуло.
    private static func ordered(_ summaries: [ReservationSummary], at now: Date) -> [ReservationSummary] {
        let active = summaries.filter { $0.reservation.status(at: now) == .active }
        let history = summaries.filter { $0.reservation.status(at: now) != .active }

        return active.sorted { precedes($0, $1, ascending: true) }
            + history.sorted { precedes($0, $1, ascending: false) }
    }

    /// Порівняння з тай-брейком: два бронювання можуть починатися одночасно
    /// за різними столиками, а `sorted(by:)` у Swift не стабільний, тож без другого
    /// ключа їхній взаємний порядок залежав би від того, як сховище віддало словник —
    /// тобто змінювався б від прогону до прогону. Та сама пастка, що й у tie-break
    /// політики вибору столика на кроці 6.
    ///
    /// Другий ключ навмисно зростає в обох напрямках: він не має сенсу для користувача
    /// й існує лише щоб зробити порядок повним, а дзеркалення додало б видимість змісту.
    private static func precedes(
        _ lhs: ReservationSummary,
        _ rhs: ReservationSummary,
        ascending: Bool
    ) -> Bool {
        let left = lhs.reservation.slot.start
        let right = rhs.reservation.slot.start
        guard left == right else { return ascending ? left < right : left > right }
        return lhs.id.value.uuidString < rhs.id.value.uuidString
    }
}
