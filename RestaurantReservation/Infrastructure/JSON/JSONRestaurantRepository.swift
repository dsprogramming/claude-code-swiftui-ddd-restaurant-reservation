import Foundation

/// Каталог закладів із JSON-файлу в бандлі.
///
/// `actor`, бо кешує розібраний результат: без ізоляції два одночасні виклики
/// розібрали б файл двічі й записали кеш наввипередки.
///
/// Джерело даних передається замиканням, а не шляхом до файлу. Це не заради тестів
/// у першу чергу: так реалізація не знає, звідки байти — з бандла, з диска чи з мережі, —
/// і заміна джерела не зачіпає ані мапінг, ані кешування.
actor JSONRestaurantRepository: RestaurantRepository {
    static let bundledResourceName = "restaurants"

    private let source: @Sendable () throws -> Data
    private var cached: [Restaurant]?

    init(source: @escaping @Sendable () throws -> Data) {
        self.source = source
    }

    /// Каталог із файлу `restaurants.json`, що лежить у бандлі.
    ///
    /// Відсутність файлу — помилка, а не падіння: ресурс може зникнути через помилку
    /// конфігурації таргету, і краш на старті сховав би причину за стеком `fatalError`.
    static func bundled(in bundle: Bundle = .main) -> JSONRestaurantRepository {
        JSONRestaurantRepository {
            guard let url = bundle.url(forResource: bundledResourceName, withExtension: "json") else {
                throw RestaurantCatalogError.resourceMissing(name: "\(bundledResourceName).json")
            }
            return try Data(contentsOf: url)
        }
    }

    func allRestaurants() async throws -> [Restaurant] {
        try loadIfNeeded()
    }

    func restaurant(with id: RestaurantID) async throws -> Restaurant {
        let all = try loadIfNeeded()
        guard let found = all.first(where: { $0.id == id }) else {
            throw ReservationRepositoryError.notFound
        }
        return found
    }

    /// Розбирає файл один раз.
    ///
    /// Синхронна: усередині актора немає жодної точки призупинення, тому кеш
    /// не може бути записаний двічі. Якби тут стояв `await`, два виклики встигли б
    /// увійти обидва — та сама реентрантність, що й у BR-7.
    private func loadIfNeeded() throws -> [Restaurant] {
        if let cached { return cached }

        let dtos = try JSONDecoder().decode([RestaurantDTO].self, from: source())
        let restaurants = try dtos.map { try $0.makeRestaurant() }
        cached = restaurants
        return restaurants
    }
}
