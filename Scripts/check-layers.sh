#!/bin/bash
#
# Вартовий меж шарів.
#
# Поки проєкт живе в одному таргеті (ADR-12), компілятор не забороняє звернення
# через шар — цей скрипт є єдиним автоматичним захистом меж, тому він обов'язковий,
# а не опційний, і падає збіркою.
#
# Правила дослівно повторюють таблицю залежностей з docs/03-Architecture.md, розділ 2.
# Після міграції на SPM (крок 21) більшість перевірок стануть надлишковими —
# їх зніме компілятор, і скрипт скоротиться.
#
# Використання:
#   Scripts/check-layers.sh              перевірити проєкт
#   Scripts/check-layers.sh --self-test  перевірити, що сам вартовий працює

set -uo pipefail

ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
SRC="$ROOT/RestaurantReservation"
TESTS="$ROOT/RestaurantReservationTests"
STATUS=0

DOMAIN="$SRC/Domain"
APPLICATION="$SRC/Application"
ENVIRONMENT="$APPLICATION/Environment"
APP="$SRC/App"
INFRASTRUCTURE="$SRC/Infrastructure"
DESIGN_SYSTEM="$SRC/DesignSystem"
FEATURES="$SRC/Features"
CATALOG="$FEATURES/RestaurantCatalog"
RESERVATIONS="$FEATURES/Reservations"

# Формат повідомлення — «файл:рядок: error: текст», щоб Xcode показав його інлайново.
report() {
	echo "$1: error: $2"
	STATUS=1
}

# scan <тека> <ERE> <повідомлення> [винятки, по одному на рядок]
#
# Виняток — тека або конкретний файл. Файл потрібен там, де дозвіл виданий одному місцю,
# а не шару: винятком на теку правило «оточення читається лише в Composition Root» стало б
# правилом «будь-де в App/», і повідомлення обіцяло б суворість, якої немає.
#
# Винятки розділені переносом рядка, а не пробілом: шлях проєкту може містити пробіл,
# і поділ по пробілах мовчки перестав би збігатися — вартовий почав би звітувати
# про власні дозволені файли, а причина була б неочевидною.
# `absent` описує правило виду «якщо є A, то в тому самому рядку мусить бути й B».
# Окремий аргумент, а не хитрий шаблон: ERE не вміє заперечувати підрядок, і спроба
# виразити «немає locale:» через альтернації дала б регулярку, яку ніхто не перечитає.
scan() {
	local dir="$1" pattern="$2" message="$3" excludes="${4:-}" absent="${5:-}"
	[ -d "$dir" ] || return 0
	local hits
	hits=$(grep -rnE --include='*.swift' -- "$pattern" "$dir" 2>/dev/null) || return 0
	if [ -n "$absent" ]; then
		hits=$(grep -vE -- "$absent" <<< "$hits") || return 0
	fi
	while IFS= read -r hit; do
		[ -n "$hit" ] || continue
		local file="${hit%%:*}"
		local rest="${hit#*:}"
		local line="${rest%%:*}"
		local code="${rest#*:}"
		local skipped=0
		local exclude
		while IFS= read -r exclude; do
			[ -n "$exclude" ] || continue
			{ [[ "$file" == "$exclude" ]] || [[ "$file" == "$exclude"/* ]]; } && skipped=1 && break
		done <<< "$excludes"
		[ "$skipped" -eq 1 ] && continue
		# Згадка в коментарі порушенням не є: докстрінг має право пояснювати,
		# чому саме цей тип тут не використовується.
		[[ "$code" =~ ^[[:space:]]*(//|\*|/\*) ]] && continue
		report "$file:$line" "$message"
	done <<< "$hits"
}

# Імена типів, оголошених у теці, — основа перевірок «шар X не згадує типи шару Y».
types_in() {
	local dir="$1"
	[ -d "$dir" ] || return 0
	grep -rhoE --include='*.swift' \
		'\b(struct|enum|class|actor|protocol|typealias) [A-Z][A-Za-z0-9_]*' "$dir" 2>/dev/null \
		| awk '{ print $NF }' | sort -u
}

# forbid_types <тека> <список типів> <повідомлення>
#
# Перевірка текстова, тому свідомо консервативна: краще пропустити порушення,
# ніж зупинити роботу хибним спрацюванням. Компілятор усе одно перевірить це
# на кроці 21 — вартовий лише скорочує час до виявлення.
#
# Імена, які перевірювана тека оголошує сама, не рахуються згадкою чужого типу:
# вкладений `RestaurantListViewState.Row` — власний тип фічі, а не той `Row`,
# що лежить в Infrastructure. Двох top-level типів з одним іменем в одному
# таргеті бути не може, тож справжнє порушення цей фільтр не ховає.
forbid_types() {
	local dir="$1" types="$2" message="$3"
	[ -d "$dir" ] || return 0
	[ -n "$types" ] || return 0
	local own
	own=$(types_in "$dir")
	while IFS= read -r type; do
		[ -n "$type" ] || continue
		grep -qxF -- "$type" <<< "$own" && continue
		scan "$dir" "\\b${type}\\b" "$message: $type"
	done <<< "$types"
}

# --- Інфраструктура локалізації -----------------------------------------------
#
# Порожній каталог не потрапляє в бандл, тому перевірити його наявність тестом
# неможливо — інваріант репозиторію перевіряється тут.

if [ ! -f "$SRC/Localizable.xcstrings" ]; then
	report "$SRC/Localizable.xcstrings:1" \
		"String Catalog відсутній: усі показувані рядки живуть у ньому, не в коді"
fi

# --- Domain: тільки Foundation ------------------------------------------------

if [ -d "$DOMAIN" ]; then
	imports=$(grep -rnE --include='*.swift' '^import ' "$DOMAIN" 2>/dev/null \
		| grep -vE ':import Foundation$') || true
	while IFS= read -r hit; do
		[ -n "$hit" ] || continue
		file="${hit%%:*}"
		rest="${hit#*:}"
		line="${rest%%:*}"
		report "$file:$line" "Domain імпортує лише Foundation (Архітектура, розділ 2)"
	done <<< "$imports"
fi

scan "$DOMAIN" '\bDate\(\)' "Domain не читає системний час: now передається параметром (ADR-07)"
scan "$DOMAIN" '\bUUID\(\)' "Domain не генерує ідентифікатори: id передається параметром"
scan "$DOMAIN" '\b(URLSession|UserDefaults|FileManager|NotificationCenter)\b' \
	"Domain не має побічних ефектів"

# async у домені припустимий лише в протоколах репозиторіїв (крок 8).
scan "$DOMAIN" '\basync\b' \
	"Domain синхронний; async дозволений лише в Domain/Repositories" \
	"$DOMAIN/Repositories"

# --- Джерела недетермінізму ---------------------------------------------------
#
# Крок 11 вводить `DateProvider` і `ReservationIDGenerator`, і вся їхня користь
# тримається на тому, що системний час та генерація ідентифікаторів існують у таргеті
# рівно по одному разу. Перевірка пошуком, зроблена один раз руками, цього не гарантує:
# наступний `Date()` з'явиться в іншому кроці й не буде помічений. Тому правило живе тут.
#
# Domain винесений у виняток не як дозвіл, а тому що на нього діють окремі правила
# нижче: вони називають доменну причину заборони, і подвійне повідомлення про той самий
# рядок лише зашумило б вивід.

scan "$SRC" '\b(Date|UUID)\(\)' \
	"Системний час і генерація ідентифікаторів живуть лише в Application/Environment (крок 11)" \
	"$ENVIRONMENT
$DOMAIN"

# Календар, локаль і часовий пояс пристрою — таке саме джерело недетермінізму, як `Date()`:
# календар несе пояс і перший день тижня з налаштувань, тож `OperatingHours.covers(_:in:calendar:)`
# дає на різних календарях різну відповідь для того самого слота. Різниця лише в тому, що
# `DateProvider` існує (бо `Date()` — виклик), а над `Calendar` абстракції немає й не треба:
# це значення, і воно передається параметром від Composition Root (ADR-32, крок 15).
#
# Правило коштувало двох знайдених помилок — на кроках 4 і 13, обидва рази фікстура брала
# пояс машини автора, і тест лишався зеленим із неправильної причини. Разова перевірка
# пошуком їх не спіймала б: другий випадок з'явився через дев'ять кроків після першого.

scan "$SRC" '\b(Calendar|Locale|TimeZone)\.(current|autoupdatingCurrent)\b' \
	"Оточення пристрою читається лише в App/CompositionRoot.swift; далі Calendar і Locale йдуть параметром (ADR-32)" \
	"$APP/CompositionRoot.swift"

# --- Application --------------------------------------------------------------

scan "$APPLICATION" '^import SwiftUI' "Application не знає про UI"
forbid_types "$APPLICATION" "$(types_in "$INFRASTRUCTURE")" \
	"Application не залежить від Infrastructure — залежність інвертована протоколом"
forbid_types "$APPLICATION" "$(types_in "$FEATURES")" "Application не знає про фічі"

# --- Infrastructure -----------------------------------------------------------

scan "$INFRASTRUCTURE" '^import SwiftUI' "Infrastructure не знає про UI"
forbid_types "$INFRASTRUCTURE" "$(types_in "$APPLICATION")" \
	"Infrastructure реалізує протоколи Domain, а не залежить від Application"

# --- DesignSystem -------------------------------------------------------------

forbid_types "$DESIGN_SYSTEM" "$(types_in "$DOMAIN")" \
	"DesignSystem не знає доменних типів: компонент приймає tone, а не ReservationStatus"
forbid_types "$DESIGN_SYSTEM" "$(types_in "$APPLICATION")" "DesignSystem не знає про Application"

# ADR-25: компонент не володіє жодним показуваним рядком — усі приходять параметрами
# й виводяться через `Text(verbatim:)`.
#
# Правило живе тут, а не в домовленості, з тієї ж причини, що й попередні два: воно
# ламається безшумно. `Text("Спробувати ще")` компілюється, виглядає правильно й забирає
# в екрана можливість сказати «Оновити» — а сам рядок при цьому мовчки стає ключем
# локалізації, тобто локалізація дістає другого господаря поруч із ViewStateFactory.
#
# `Text(verbatim:)` під шаблон не підпадає: перевіряється саме літерал одразу за дужкою.
#
# Перелік ініціалізаторів явний, а не «будь-який літерал у теці»: `Image(systemName: "tray")`
# і `#Preview("Картка — темна тема")` — рядки, яких користувач не читає, і заборона на них
# зробила б правило шумним рівно там, де воно нічого не захищає.
# Ціна явного переліку — він неповний за побудовою: SwiftUI-ініціалізаторів із текстом
# більше, ніж тут названо, і наступний доведеться дописати. Це та сама свідома звуженість,
# що й у рядку 6 реєстру технічного боргу: після кроку 21 правило замінює компілятор,
# бо `DesignSystem` стане модулем без доступу до каталогу застосунку.
scan "$DESIGN_SYSTEM" \
	'(Text|Label|Button|Toggle|Link|TextField|Stepper|Picker|Section)\("|\.(navigationTitle|accessibilityLabel|accessibilityHint|help)\("|\bLocalizedStringKey\b|String\(localized:' \
	"DesignSystem не володіє показуваними рядками: рядок приходить параметром і виводиться через Text(verbatim:) — ADR-25"

# --- Features -----------------------------------------------------------------

forbid_types "$FEATURES" "$(types_in "$INFRASTRUCTURE")" \
	"Фіча не інстанціює інфраструктуру — це робота Composition Root"

# Фіча не бачить рівня застосунку: ані `AppRouter`, ані `AppTab`, ані Composition Root.
# Правило записане в розділі 7 з кроку 0, але захисту не мало — а ламається воно найлегше
# з усіх, бо порушення виглядає як зручність: щоб після бронювання відкрити другу вкладку,
# найкоротший шлях — попросити `AppRouter` у залежностях. Тоді каталог починає знати, що
# вкладки взагалі існують, і разом із ним про це дізнається кожен його тест і кожне превʼю.
# Дозволений шлях один — вузьке замикання `@MainActor (ReservationID) -> Void`, у яке
# Composition Root підставляє `appRouter.showReservation` (крок 17).
forbid_types "$FEATURES" "$(types_in "$APP")" \
	"Фіча не знає про рівень застосунку: міжфічний перехід — замикання із залежностей, не AppRouter"
forbid_types "$CATALOG" "$(types_in "$RESERVATIONS")" \
	"Фічі не бачать одна одну: перехід між ними — замикання із залежностей"

# Показуваний рядок у фічі приходить від `ViewStateFactory`, а не з літерала у View.
#
# Це двійник правила ADR-25 для DesignSystem, і ламається він так само безшумно:
# `Text("Ресторани")` компілюється, виглядає правильно й мовчки заводить другий ключ
# локалізації повз String Catalog — тобто рівно те, що ADR-38 називає своєю причиною.
# Різниця з правилом DesignSystem одна: `String(localized:)` тут дозволений, бо фабрика
# стану — саме те місце, якому належить локалізація.
#
# Перелік ініціалізаторів явний і неповний за побудовою — див. пояснення в правилі
# DesignSystem вище; після кроку 21 обидва замінює компілятор.
scan "$FEATURES" \
	'(Text|Label|Button|Toggle|Link|TextField|Stepper|Picker|Section)\("|\.(navigationTitle|accessibilityLabel|accessibilityHint|help)\("|\bLocalizedStringKey\b' \
	"Показуваний рядок у фічі складає ViewStateFactory через String(localized:), а не літерал у View — ADR-38"

# Локалізація бере ін'єктовану локаль, а не локаль пристрою.
#
# Крок 16 знайшов це порушення вже після коду: заглушка деталей кликала `String(localized:)`
# без `locale:` і мовчки брала налаштування пристрою — тобто обходила `FormattingContext`,
# чию обіцянку сам же ADR-35 і декларує. Різниці на екрані немає, доки Composition Root
# віддає `.autoupdatingCurrent`, тому тестом це не ловиться взагалі: обидві реалізації
# дають той самий текст. Ловиться лише читанням коду — отже, має ловитись інструментом.
#
# Правило рядкове, тому бачить лише однорядкову форму виклику; багаторядкові з іменованими
# аргументами воно пропускає — і їх зараз більшість. Записано рядком 15 реєстру технічного
# боргу, зі своїм погашенням: на відміну від сусіднього правила ADR-25, крок 21 цей клас
# не закриває, бо модульна межа не бачить пропущеного аргументу.
scan "$FEATURES" 'String\(localized:' \
	"Локалізація у фічі бере ін'єктовану локаль: String(localized:…, locale: formatting.locale) — ADR-35" \
	"" 'locale:'
forbid_types "$RESERVATIONS" "$(types_in "$CATALOG")" \
	"Фічі не бачать одна одну: перехід між ними — замикання із залежностей"

# --- Тести Application: справжнє сховище, а не стаб ----------------------------
#
# `StubReservationRepository` контрактного набору кроку 10 не проходить: ані BR-7,
# ані `.duplicateIdentifier` він не перевіряє. Тест оркестрації проти нього лишався б
# зеленим і для use case, що ігнорує конфлікт бронювань, — тобто правило, заради якого
# існує весь крок 10, у тестах Application не було б захищене (рядок 8 реєстру боргу).
#
# Правило живе тут, а не в домовленості, з тієї ж причини, що й перевірка джерел
# недетермінізму на кроці 11: кроки 13–14 писатимуть через сховище, і разова
# дисципліна їх не переживе.

scan "$TESTS/Application" '\bStubReservationRepository\b' \
	"Тести Application беруть справжній InMemoryReservationRepository (за потреби в RecordingReservationRepository), бо стаб не проходить контракт сховища"

# --- Самоперевірка ------------------------------------------------------------
#
# На порожньому проєкті вартовий не має що ловити, тож «скрипт пройшов» ще нічого
# не доводить. Самоперевірка підкладає завідомі порушення й вимагає, щоб вони впали.

if [ "${1:-}" = "--self-test" ]; then
	probe_domain="$DOMAIN/ValueObjects/__LayerGuardProbe.swift"
	probe_feature="$CATALOG/List/__LayerGuardProbe.swift"
	probe_app="$APP/__LayerGuardProbe.swift"
	probe_infra="$INFRASTRUCTURE/InMemory/__LayerGuardProbe.swift"
	probe_tests="$TESTS/Application/__LayerGuardProbe.swift"
	probe_design="$DESIGN_SYSTEM/Components/__LayerGuardProbe.swift"
	probe_strings="$DESIGN_SYSTEM/Components/__LayerGuardStringProbe.swift"
	probe_calendar="$CATALOG/List/__LayerGuardCalendarProbe.swift"
	probe_approuter="$RESERVATIONS/List/__LayerGuardAppRouterProbe.swift"
	probe_app_calendar="$APP/__LayerGuardAppCalendarProbe.swift"
	probe_feature_strings="$CATALOG/List/__LayerGuardFeatureStringProbe.swift"
	probe_feature_locale="$CATALOG/List/__LayerGuardFeatureLocaleProbe.swift"
	probe_sibling_feature="$RESERVATIONS/List/__LayerGuardSiblingFeatureProbe.swift"
	trap 'rm -f "$probe_domain" "$probe_feature" "$probe_app" "$probe_infra" "$probe_tests" "$probe_design" "$probe_strings" "$probe_calendar" "$probe_approuter" "$probe_app_calendar" "$probe_feature_strings" "$probe_feature_locale" "$probe_sibling_feature"' EXIT

	mkdir -p "$(dirname "$probe_domain")" "$(dirname "$probe_feature")" \
		"$(dirname "$probe_app")" "$(dirname "$probe_infra")" "$(dirname "$probe_tests")" \
		"$(dirname "$probe_design")" "$(dirname "$probe_strings")" \
		"$(dirname "$probe_calendar")" "$(dirname "$probe_approuter")" \
		"$(dirname "$probe_app_calendar")" "$(dirname "$probe_feature_strings")" \
		"$(dirname "$probe_feature_locale")" "$(dirname "$probe_sibling_feature")"
	printf 'import SwiftUI\n\nstruct Probe {\n\tlet at = Date()\n}\n' > "$probe_domain"
	printf 'struct FeatureProbe {\n\tlet repo = InMemoryReservationRepositoryProbe()\n}\n' > "$probe_feature"
	# Джерело недетермінізму поза Application/Environment — крок 11.
	printf 'struct AppProbe {\n\tlet id = UUID()\n}\n' > "$probe_app"
	# Тип, який фіча не має права згадувати, оголошується в Infrastructure.
	printf 'struct InMemoryReservationRepositoryProbe {}\n' > "$probe_infra"
	# Стаб сховища в тестах Application — рядок 8 реєстру боргу, крок 12.
	printf 'struct TestProbe {\n\tlet repo = StubReservationRepository()\n}\n' > "$probe_tests"
	# Доменний тип у DesignSystem — крок 14. Правила для цієї теки існують із кроку 0,
	# але доводили лише те, що `forbid_types` виходить із порожньої теки: до кроку 14
	# у DesignSystem не було жодного .swift-файлу, тож ловити було нічого.
	printf 'struct DesignSystemProbe {\n\tlet status: ReservationStatus? = nil\n}\n' > "$probe_design"
	# Показуваний рядок усередині компонента — ADR-25, крок 14.
	printf 'struct StringProbe {\n\tlet label = Text("Спробувати ще")\n}\n' > "$probe_strings"
	# Оточення пристрою поза Composition Root — ADR-32, крок 15.
	printf 'struct CalendarProbe {\n\tlet calendar = Calendar.current\n}\n' > "$probe_calendar"
	# Рівень застосунку, видимий фічі, — розділ 7, крок 15.
	printf 'struct AppRouterProbe {\n\tlet router: AppRouter? = nil\n}\n' > "$probe_approuter"
	# Виняток для оточення виданий одному файлу, а не теці App/: підкладка лежить поруч
	# із CompositionRoot і має бути спіймана. Без неї «виняток на теку» виглядав би так само.
	printf 'struct AppCalendarProbe {\n\tlet locale = Locale.current\n}\n' > "$probe_app_calendar"
	# Показуваний літерал у фічі повз ViewStateFactory — ADR-38, крок 16.
	printf 'struct FeatureStringProbe {\n\tlet title = Text("Ресторани")\n}\n' > "$probe_feature_strings"
	# Локалізація повз ін'єктовану локаль — ADR-35, крок 17.
	printf 'struct FeatureLocaleProbe {\n\tlet title = String(localized: "catalog.details.book")\n}\n' > "$probe_feature_locale"
	# Сусідня фіча, видима зсередини цієї, — розділ 2, крок 18. Дзеркальне правило
	# (каталог не бачить бронювань) уже довело себе на реальному коді: воно спіймало
	# вкладений тип з іменем `Section`. Цей же напрямок до кроку 18 не мав ані підкладки,
	# ані жодного .swift-файлу в теці, тобто доводив лише те, що `forbid_types` виходить
	# із порожньої теки — та сама прогалина, що знайшлась у DesignSystem на кроці 14.
	printf 'struct SiblingFeatureProbe {\n\tlet other: RestaurantListViewModel? = nil\n}\n' > "$probe_sibling_feature"

	output=$("$0" 2>&1)
	if [ -z "$output" ]; then
		echo "САМОПЕРЕВІРКА ПРОВАЛЕНА: вартовий не побачив жодного підкладеного порушення"
		exit 1
	fi

	# Ненульовий код виходу довів би лише те, що спрацювало хоч одне правило.
	# Кожна підкладка перевіряється окремо: інакше правило, що мовчки перестало
	# працювати, ховається за сусіднім, яке працює.
	for probe in "$probe_domain" "$probe_feature" "$probe_app" "$probe_tests" "$probe_design" \
		"$probe_strings" "$probe_calendar" "$probe_approuter" "$probe_app_calendar" \
		"$probe_feature_strings" "$probe_feature_locale" "$probe_sibling_feature"; do
		if ! grep -qF -- "$probe" <<< "$output"; then
			echo "САМОПЕРЕВІРКА ПРОВАЛЕНА: порушення в $probe не виявлене"
			exit 1
		fi
	done

	echo "Самоперевірка пройдена: порушення в Domain, DesignSystem, Features, App і тестах Application виявлені."
	exit 0
fi

if [ "$STATUS" -ne 0 ]; then
	echo "note: межі шарів — docs/03-Architecture.md, розділ 2"
fi

exit "$STATUS"
