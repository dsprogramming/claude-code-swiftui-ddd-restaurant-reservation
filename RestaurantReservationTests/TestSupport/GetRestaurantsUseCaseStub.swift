import Foundation
import Synchronization
@testable import RestaurantReservation

/// Каталог закладів із наперед заданою відповіддю та лічильником звернень.
///
/// Стаб, а не справжній use case: тести ViewModel-а перевіряють переходи станів, тому їм
/// потрібні саме «порожньо», «помилка» й «ось цей список» — умови, які на справжньому
/// каталозі задаються лише підміною JSON-ресурсу.
///
/// Заборона з рядка 8 реєстру боргу сюди не поширюється: вона стосується стаба **сховища
/// бронювань**, який мовчки не виконує BR-7. У `GetRestaurantsUseCase` виконувати нічого —
/// [він передає каталог далі, не змінюючи його](../../RestaurantReservation/Application/UseCases/GetRestaurantsUseCase.swift),
/// тож стаб не може розійтися з реалізацією в правилах, яких немає.
///
/// Лічильник тримає `Mutex`, а не `actor`: `callCount` читається з тіла тесту синхронно,
/// і асинхронне читання зробило б кожну перевірку `await`-ом заради значення, яке вже
/// обчислене ([ADR-19](../../docs/03-Architecture.md)).
final class GetRestaurantsUseCaseStub: GetRestaurantsUseCase {
    /// Помилка, яку кидає стаб. Власний тип, а не доменний: тест перевіряє **реакцію** на
    /// збій, а конкретний тип помилки до `ViewState` не доходить за побудовою фабрики.
    enum StubError: Error, Equatable {
        case unavailable
    }

    private let restaurants: [Restaurant]
    private let error: StubError?
    private let observer: (@MainActor @Sendable () -> Void)?
    private let calls = Mutex(0)

    /// Скільки разів use case викликали. Половина перевірки повтору: без неї «стан
    /// повернувся в `.loaded`» був би зелений і для екрана, що просто показав кеш.
    var callCount: Int { calls.withLock { $0 } }

    /// `observer` викликається, доки запит **триває**.
    ///
    /// Це єдиний спосіб побачити проміжний стан екрана без гонки: `execute()` неізольований,
    /// тому в мить його виконання головний актор вільний — ViewModel призупинений на `await`.
    /// Без цього гачка правило «оновлення жестом не прибирає список з-під пальця»
    /// неможливо ані підтвердити, ані спростувати: після повернення обидві реалізації
    /// лишають той самий кінцевий стан.
    init(
        restaurants: [Restaurant] = [],
        failingWith error: StubError? = nil,
        whileExecuting observer: (@MainActor @Sendable () -> Void)? = nil
    ) {
        self.restaurants = restaurants
        self.error = error
        self.observer = observer
    }

    func execute() async throws -> [Restaurant] {
        calls.withLock { $0 += 1 }
        if let observer {
            await MainActor.run { observer() }
        }
        if let error { throw error }
        return restaurants
    }
}
