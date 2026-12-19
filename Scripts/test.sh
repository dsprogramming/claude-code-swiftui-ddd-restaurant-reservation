#!/bin/bash
#
# Прогін тестів із фіксованим призначенням.
#
# Симулятор задано тут, а не в кожній команді: інакше «на чому проганялись тести»
# стає властивістю того, хто їх запускав, і зелений результат на одній машині
# нічого не каже про іншу. Мінімальна версія iOS зафіксована ADR-01 і захищена
# тестом BuildConfigurationTests — вибір симулятора має триматись так само явно.
#
# Паралельне виконання вимкнене свідомо. Набір виконується за частки секунди,
# а клони симулятора коштують десятки секунд і дають найчастішу причину
# несправжніх падінь: «Failed to clone device» при двох одночасних прогонах.
#
# Вивід іде у файл, а не в термінал, з єдиної причини: щоб той самий прогін
# не доводилось повторювати заради іншого grep. Шлях друкується наприкінці —
# незалежна перевірка Definition of Done читає результат звідти, а не з переказу.
#
# Використання:
#   Scripts/test.sh                                    повний набір
#   Scripts/test.sh --clean                            з попереднім clean (для перевірки попереджень)
#   Scripts/test.sh --log <шлях>                       інший файл логу
#   Scripts/test.sh -only-testing:Target/Suite ...     будь-які аргументи xcodebuild далі
#   TEST_DEVICE="iPhone 16" Scripts/test.sh            інший симулятор, коли iPhone 17 немає на runner

set -uo pipefail

ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
PROJECT="$ROOT/RestaurantReservation.xcodeproj"
SCHEME="RestaurantReservation"
SIMULATOR="${TEST_DEVICE:-iPhone 17}"

CLEAN=0
LOG="${TMPDIR:-/tmp}/RestaurantReservation-tests.log"
ARGS=()

while [ $# -gt 0 ]; do
	case "$1" in
		--clean) CLEAN=1; shift ;;
		--log)   LOG="$2"; shift 2 ;;
		*)       ARGS+=("$1"); shift ;;
	esac
done

# Відсутній симулятор інакше дав би помилку xcodebuild на сотні рядків нижче,
# у якій справжня причина губиться серед виводу системи збірки.
if ! xcrun simctl list devices available | grep -qE "^[[:space:]]+${SIMULATOR} \("; then
	echo "error: симулятор «${SIMULATOR}» недоступний."
	echo "note: наявні iPhone —"
	xcrun simctl list devices available | grep -E '^[[:space:]]+iPhone' | sed 's/^ */  /'
	exit 1
fi

actions=(test)
[ "$CLEAN" -eq 1 ] && actions=(clean test)

xcodebuild \
	-project "$PROJECT" \
	-scheme "$SCHEME" \
	-destination "platform=iOS Simulator,name=${SIMULATOR}" \
	-parallel-testing-enabled NO \
	"${actions[@]}" \
	${ARGS[@]+"${ARGS[@]}"} \
	> "$LOG" 2>&1
status=$?

grep -E '^\*\* TEST (SUCCEEDED|FAILED) \*\*' "$LOG" | tail -1
# Без якоря на початок рядка: Swift Testing починає підсумок із «✔», а це три байти,
# і `^.` у локалі C зловив би лише перший із них.
grep -E 'Test run with [0-9]+ tests' "$LOG" | tail -1

# `appintentsmetadataprocessor` друкує «warning:» про відсутній AppIntents.framework —
# це повідомлення інструмента, а не діагностика вихідного коду, і на нуль попереджень
# у Definition of Done воно не впливає.
warnings=$(grep -E 'warning:' "$LOG" | grep -v 'appintentsmetadataprocessor' | sort -u)
if [ -n "$warnings" ]; then
	echo "ПОПЕРЕДЖЕННЯ КОМПІЛЯТОРА:"
	printf '%s\n' "$warnings"
else
	echo "попереджень компілятора: 0"
fi

if [ "$status" -ne 0 ]; then
	echo "ЩО ВПАЛО:"
	grep -E 'Test "[^"]+" (with [0-9]+ test cases? )?failed' "$LOG" | sort -u | head -20
	grep -E "Test Case '.*' failed" "$LOG" | sort -u | head -20
	# Падіння симулятора не є падінням тесту, і плутати їх не можна:
	# перше лікується повторним прогоном, друге — правкою коду.
	grep -A4 '^Testing failed:' "$LOG" | grep -iE 'simulator|clone|launch|runner' | head -5
fi

echo "лог: $LOG"
exit "$status"
