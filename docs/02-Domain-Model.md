# Доменна модель

Розташування: папка `Domain/`.
Залежності: тільки `Foundation`.
Жодного `SwiftUI`, `SwiftData`, мережі, `UserDefaults`, `print`, синглтонів і глобального стану.

Проєкт складається з одного таргету ([ADR-12](03-Architecture.md#adr-12--один-таргет-на-кроках-019-обовязкова-міграція-на-spm-на-кроці-21)), тому межу шару тримає дисципліна, а не компілятор.
Практична перевірка: якщо файл із `Domain/` згадує будь-що поза `Foundation` і поза самим `Domain/` — межу порушено.

Головний принцип шару: **домен — чиста функція своїх аргументів**.
Він не читає годинник, не генерує UUID, не ходить у репозиторій.
Поточний час і нові ідентифікатори передаються ззовні як параметри.
Саме тому кожен доменний тест детермінований і не потребує моків.

---

## 1. Агрегати

Визначено два агрегати.
Це найважливіше архітектурне рішення в моделі.

### Агрегат `Restaurant`

```
Restaurant (root)
└── DiningTable  (сутність з локальною ідентичністю)
```

`DiningTable` не існує поза рестораном і ніколи не завантажується окремо.
Його `DiningTableID` унікальний **у межах ресторану**, а не глобально.
Глобальне посилання на столик — завжди пара `(RestaurantID, DiningTableID)`.

Агрегат захищає інваріанти: у ресторану щонайменше один столик, мітки столиків унікальні, місткість додатна.

### Агрегат `Reservation`

Окремий корінь.
Посилається на інший агрегат **тільки за ідентифікатором** — тримає `restaurantID` і `tableID`, а не об'єкти.
Це канонічне правило DDD: агрегат не володіє посиланням на інший агрегат.

### Чому не один агрегат

Спокуслива альтернатива — зробити `Restaurant` коренем, що володіє й столиками, і бронюваннями.
Тоді правило BR-7 (без перетинів) захищається природно, бо всі записи йдуть через один корінь.

Відхилено з двох причин:

1. Агрегат ріс би необмежено — усі бронювання ресторану за всю історію в одному об'єкті, що завантажується цілком.
2. Список «моїх бронювань» — це запит через усі ресторани, і при такій моделі він вимагав би завантаження всіх агрегатів.

Наслідок цього рішення описаний у розділі 6: правило BR-7 перетинає межу агрегату, тому потребує окремого механізму захисту.

---

## 2. Value Objects

Усі VO — `struct`, `Hashable`, `Sendable`, immutable.
Усі мають failable або throwing ініціалізатор, що не дає створити невалідний екземпляр.
Валідний стан — єдиний можливий стан.

### Ідентифікатори

`RestaurantID`, `DiningTableID`, `ReservationID`.

Кожен — обгортка над `UUID` з окремим типом, а не typealias.
Окремий тип не дає передати `RestaurantID` туди, де очікується `ReservationID` — компілятор ловить це замість runtime.

### `PartySize`

Ціле число.
Інваріант: `value >= 1`.

Верхня межа **не є** інваріантом VO.
«Не більше 10» — це політика конкретного ресторану, а не властивість самого поняття «кількість гостей».
Тому ліміт живе в `Restaurant.maxPartySize`, а VO гарантує лише додатність.
Це різниця між «неможливий стан» і «заборонений бізнесом стан», і вона тут навмисна.

### `Seats`

Місткість столика.
Інваріант: `value >= 1`.

Окремий тип від `PartySize`, попри однакове представлення.
Порівняння відбувається через доменний метод `DiningTable.canSeat(_:)`, а не через голе `>=` у випадковому місці коду.

### `ReservationDuration`

Тривалість у хвилинах.
Інваріанти: `30 <= minutes <= 240`, `minutes % 15 == 0`.

Помилки: `tooShort`, `tooLong`, `notAligned`.

### `TimeSlot`

```
start: Date
duration: ReservationDuration
end: Date   // обчислюване: start + duration
```

Семантика — **напіввідкритий інтервал** `[start, end)`.

```
func overlaps(_ other: TimeSlot) -> Bool {
    start < other.end && other.start < end
}
```

Наслідок: бронювання 18:00–20:00 і 20:00–22:00 **не** перетинаються.
Це найчастіше джерело off-by-one-багів у системах бронювання, тому семантика зафіксована в документації, в докстрінгу типу і в окремому тесті.

### `TimeOfDay`

Година й хвилина без дати.
Інваріанти: `0...23`, `0...59`.
Потрібен, бо робочі години — це не `Date`.

### `DayHours`

Інтервал роботи в межах одного календарного дня: `open: TimeOfDay`, `close: TimeOfDay`.

Якщо `close <= open`, інтервал вважається таким, що переходить через північ.
`isOvernight` — обчислювана властивість.

### `OperatingHours`

Тижневий розклад: відображення `Weekday -> DayHours?`.
`nil` означає вихідний.

Ключова операція:

```
func covers(_ slot: TimeSlot, in timeZone: TimeZone, calendar: Calendar) -> Bool
```

Алгоритм: для дня початку слота й попереднього дня (через overnight-інтервали) будуються конкретні `Date`-інтервали роботи, і перевіряється, чи існує серед них хоча б один, що повністю накриває `[start, end)`.
Перевірка попереднього дня обов'язкова: слот о 00:30 накривається інтервалом «вчора 18:00 – сьогодні 02:00».

### `Address`

`street`, `city`.
Плоский VO без поведінки — тримається як тип, а не як `String`, щоб форматування адреси мало одне місце.

---

## 3. Сутності

### `DiningTable`

```
id: DiningTableID
label: String        // "T1", "Тераса 3" — те, що бачить гість
seats: Seats
```

Поведінка:

- `canSeat(_ party: PartySize) -> Bool`

### `Restaurant` — корінь агрегату

```
id: RestaurantID
name: String
address: Address
timeZone: TimeZone
operatingHours: OperatingHours
tables: [DiningTable]        // непорожній, мітки унікальні
maxPartySize: PartySize      // політика, за замовчуванням 10
```

Поведінка:

- `isOpen(at date: Date, calendar: Calendar) -> Bool` — для бейджа «відчинено зараз»
- `table(with id: DiningTableID) -> DiningTable?`
- `reserve(...)` — фабричний метод, розділ 5

### `Reservation` — корінь агрегату

```
id: ReservationID
restaurantID: RestaurantID
tableID: DiningTableID
partySize: PartySize
slot: TimeSlot
cancelledAt: Date?
```

Поведінка:

- `status(at now: Date) -> ReservationStatus`
- `cancel(at now: Date) throws(CancellationError) -> Reservation`

`cancel` повертає **нове** значення, а не мутує себе.
`Reservation` — незмінна структура, тому «зміна стану» — це створення нового значення й запис його в репозиторій.
Для навчального проєкту це важливо: value semantics прибирають цілий клас багів зі спільним станом і роблять тип `Sendable` безкоштовно.

Створити `Reservation` можна лише через `Restaurant.reserve`, бо тільки ресторан знає правила.
Це і є сенс фабричного методу на корені агрегату: неможливо обійти інваріанти, викликавши конструктор напряму.

Оскільки проєкт складається з одного таргету, `internal` тут нічого не захищає.
Тому ініціалізатор вимагає **capability token** `TableGrant`, чий власний ініціалізатор `fileprivate` для `Restaurant.swift`:

```
init(id: ReservationID, grant: TableGrant, party: PartySize, slot: TimeSlot)
```

Жоден код поза `Restaurant.swift` не може створити `TableGrant`, отже не може створити й `Reservation`.
Інваріант захищений компілятором навіть без модулів.
Деталі — [Архітектура, розділ 2](03-Architecture.md#ціна-відмови-від-модулів-і-чим-її-компенсувати).

---

## 4. Статус як похідна величина

```
enum ReservationStatus: Sendable {
    case active      // ще не завершилось і не скасоване
    case completed   // час минув
    case cancelled
}
```

```
func status(at now: Date) -> ReservationStatus {
    if cancelledAt != nil { return .cancelled }
    if slot.end <= now    { return .completed }
    return .active
}
```

Статус **не зберігається**.
Зберігається лише `cancelledAt`.

Обґрунтування: збережений статус потребує когось, хто переводить `active -> completed`.
Планувальника в застосунку немає, тож збережене поле неминуче б розсинхронізувалося з реальністю — «активні» бронювання минулого тижня.
Похідний статус не може застаріти за визначенням.

Ціна рішення: статус залежить від `now`, тому будь-який код, що його показує, мусить отримати поточний час.
У Presentation це робить `ViewStateFactory`, якому час передається явно.

---

## 5. Створення бронювання: фабрика на корені агрегату

```
extension Restaurant {
    /// Перевіряє всі правила бронювання і повертає столик, який буде виділено.
    /// Нічого не створює — використовується екраном деталей для прев'ю доступності.
    func checkAvailability(
        party: PartySize,
        slot: TimeSlot,
        blockedBy existingReservations: [Reservation],
        using allocation: some TableAllocation,
        now: Date,
        calendar: Calendar
    ) throws(ReservationError) -> DiningTable

    /// `checkAvailability` + побудова бронювання.
    func reserve(
        id: ReservationID,
        party: PartySize,
        slot: TimeSlot,
        blockedBy existingReservations: [Reservation],
        using allocation: some TableAllocation,
        now: Date,
        calendar: Calendar
    ) throws(ReservationError) -> Reservation
}
```

Два методи, одні правила: `reserve` реалізований через `checkAvailability`, тому перевірка доступності на екрані й фактичне створення не можуть розійтися.

Порядок перевірок у `checkAvailability` фіксований, бо від нього залежить, яку помилку побачить користувач:

1. `slot.start >= now`, інакше `.slotInThePast` — BR-3
2. `party <= maxPartySize`, інакше `.partyTooLarge(max:)` — BR-2
3. `operatingHours.covers(slot, in: timeZone, calendar:)`, інакше `.restaurantClosed` — BR-5
4. `allocation.allocate(...)` серед `tables`, інакше `.noTableAvailable` — BR-6, BR-7, BR-9, BR-10

`reserve` додає п'ятим кроком побудову `Reservation` із виділеним столиком.

Три речі, що передаються ззовні, і чому:

| Параметр | Причина |
|---|---|
| `id` | Домен не викликає `UUID()`. Ідентифікатор генерує Application-шар, тож тест може підставити фіксований і перевірити рівність. |
| `now` | Домен не читає годинник. Тест «бронювання в минулому» стає тривіальним і не флакі. |
| `existingReservations` | Дані іншого агрегату. Агрегат ніколи не тягне дані сам — їх подає use case, який має доступ до репозиторію. |

Останній рядок таблиці — суть правила «aggregate boundary».
Якщо `Restaurant` мав би посилання на `ReservationRepository`, домен став би залежним від інфраструктури, а тест — від моків.

---

## 6. BR-7 перетинає межу агрегату

Правило «бронювання одного столика не перетинаються» стосується множини екземплярів агрегату `Reservation`.
Жоден окремий агрегат його не бачить, отже жоден не може його захистити.

Наївна послідовність у use case:

```
1. read   -> існуючі бронювання на цей слот
2. decide -> вільний столик T3
3. write  -> зберегти бронювання на T3
```

Між кроками 1 і 3 є вікно, у якому інше виконання може записати конфліктне бронювання.
Це класичний **check-then-act (TOCTOU)**.
На однопотоковому in-memory сховищі це непомітно, але архітектурно дефект є вже зараз, і саме він проявиться першим при переході на API.

### Рішення

Межа консистентності проходить по **репозиторію**, а не по агрегату.

```
protocol ReservationRepository: Sendable {
    /// Атомарно перевіряє BR-7 і додає бронювання.
    /// - Throws: `.tableAlreadyBooked`, якщо між читанням і записом слот зайняли.
    func add(_ reservation: Reservation) async throws(ReservationRepositoryError)
}
```

Доменна перевірка на кроці 2 залишається — вона дає користувачу нормальну помилку й правильний вибір столика.
Перевірка в `add` — це остання лінія оборони, і вона обов'язкова.

Реалізації:

| Сховище | Механізм |
|---|---|
| `InMemoryReservationRepository` | `actor` — серіалізує перевірку й запис |
| Файлове сховище | `actor` + атомарний запис файлу |
| REST API | unique constraint на `(table_id, tstzrange)` у БД, сервер повертає 409 |
| SwiftData / Core Data | окремий контекст + унікальний індекс, `save` кидає при конфлікті |

У всіх випадках протокол не змінюється — змінюється лише те, хто саме гарантує атомарність.
Це і є практична цінність абстракції репозиторію, а не «щоб можна було підмінити на мок».

---

## 7. Доменні сервіси

Доменний сервіс виправданий лише тоді, коли логіка не належить жодній сутності.
У моделі такий сервіс один.

### `TableAllocation`

```
protocol TableAllocation: Sendable {
    func allocate(
        party: PartySize,
        slot: TimeSlot,
        among tables: [DiningTable],
        blockedBy reservations: [Reservation]
    ) -> DiningTableID?
}
```

Реалізація `SmallestSufficientTableAllocation`:

1. відкинути столики, що не вміщують компанію — BR-6;
2. відкинути столики, зайняті бронюванням, що перетинається зі слотом — BR-7, BR-8;
3. серед решти взяти з мінімальним `seats`;
4. при однаковій місткості — з лексикографічно меншою міткою — BR-9.

Це **політика**, винесена за протокол свідомо.
Правило «найменший достатній» — бізнес-рішення, яке зміниться першим («найближчий до вікна», «максимізувати щільність посадки»).
Протокол дозволяє додати альтернативну політику, не торкаючись `Restaurant`.

### Чого в моделі немає

**`ReservationStateMachine` видалено.**
Переходи станів бронювання — це інваріант самого `Reservation`, і йому там і місце: `cancel(at:)` кидає `.alreadyCancelled` або `.alreadyCompleted`.
Окремий сервіс станів перетворив би `Reservation` на структуру даних із публічним сеттером статусу — анемічна модель, тобто DDD навпаки.

**`TableAvailabilityService` розділено.**
Він робив дві незалежні речі.
Перевірка зайнятості — це `TimeSlot.overlaps`, тобто операція VO.
Вибір столика — це `TableAllocation`.

---

## 8. Помилки

Один загальний `ReservationError` на всі випадки — антипатерн: він змушує обробляти кейси, які на цьому рівні неможливі.
Помилки розділені за фазами, і всі вони використовуються з typed throws Swift 6.

```
enum PartySizeError: Error, Sendable { case notPositive }

enum DurationError: Error, Sendable { case tooShort, tooLong, notAligned }

enum TimeOfDayError: Error, Sendable { case invalidHour, invalidMinute }

/// Помилки процесу створення бронювання.
enum ReservationError: Error, Sendable {
    case slotInThePast
    case partyTooLarge(max: Int)
    case restaurantClosed
    case noTableAvailable
}

/// Помилки переходу стану.
enum CancellationError: Error, Sendable {
    case alreadyCancelled
    case alreadyCompleted
}

/// Помилки межі консистентності. Не доменні, живуть поруч із протоколом репозиторію.
enum ReservationRepositoryError: Error, Sendable {
    case tableAlreadyBooked
    case notFound
}
```

Жодна з них не містить готового тексту для UI.
Переклад помилки в рядок — робота `ViewStateFactory`, бо саме там відомі локаль і контекст екрана.

---

## 9. Протоколи репозиторіїв

Живуть у `ReservationDomain` — це dependency inversion: домен оголошує потребу, інфраструктура її задовольняє.

```
protocol RestaurantRepository: Sendable {
    func allRestaurants() async throws -> [Restaurant]
    func restaurant(with id: RestaurantID) async throws -> Restaurant
}

protocol ReservationRepository: Sendable {
    func allReservations() async throws -> [Reservation]
    func reservation(with id: ReservationID) async throws -> Reservation

    /// Бронювання, що блокують столики цього ресторану на заданому проміжку.
    /// Скасовані не повертаються — BR-8.
    func blockingReservations(
        for restaurantID: RestaurantID,
        overlapping slot: TimeSlot
    ) async throws -> [Reservation]

    func add(_ reservation: Reservation) async throws
    func update(_ reservation: Reservation) async throws
}
```

Три навмисні рішення:

- **`blockingReservations`, а не `all` + фільтрація в use case.** Назва описує доменний намір, а не механіку вибірки. Реалізація на API перетворить це на один запит із параметрами замість вивантаження всієї таблиці.
- **`restaurant(with:)` кидає, а не повертає `Optional`.** Виклик іде після навігації по вже відомому ID; відсутність — це помилка узгодженості, а не очікуваний результат.
- **Немає `save`, є `add` і `update`.** `add` несе перевірку BR-7 і може кинути `.tableAlreadyBooked`; `update` — ні. Один метод `save` приховав би цю різницю. `add` також відхиляє вже відомий ідентифікатор (`.duplicateIdentifier`), а `update` — невідомий (`.notFound`): без цієї пари перевірок «нове» й «наявне» лишалися б домовленістю, а не станом, який хтось перевіряє — [ADR-17](03-Architecture.md#adr-17--add-відмовляє-на-вже-відомому-ідентифікаторі).

---

## 10. Concurrency-контракт шару

- Усі доменні типи — value types, `Sendable` автоматично.
- Домен не має жодної асинхронної функції — усі його операції синхронні й чисті.
- `async` починається рівно на межі протоколів репозиторіїв.
- Протоколи репозиторіїв `Sendable`, бо перетинають ізоляційні межі; реалізації — `actor`.

Наслідок: доменні тести не потребують `await`, і жоден із них не може стати флакі через час чи гонки.
