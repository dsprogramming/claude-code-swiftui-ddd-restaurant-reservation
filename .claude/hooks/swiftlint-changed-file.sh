#!/bin/bash
#
# PostToolUse-хук: SwiftLint по одному щойно записаному файлу.
#
# Чому саме PostToolUse, а не PreToolUse: правку вже застосовано, тож лінтеру є що
# читати з диска. За документацією Claude Code exit 2 на PostToolUse показує stderr
# агенту й **не відкочує** інструмент — тобто хук повідомляє про порушення, але не
# ламає незавершений стан посеред кроку.
#
# Конфіг один на весь проєкт (.swiftlint.yml), тому тут немає жодного власного
# правила: набір правил і severity живуть у конфізі, а не в хуку.
#
# Повний прогін по проєкту лишається за build phase і Definition of Done —
# цей хук лише скорочує час до виявлення з «наступна збірка» до «наступний запис».

set -uo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
CONFIG="$PROJECT_DIR/.swiftlint.yml"

payload=$(cat)
file=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty')

# Не файлова правка, або інструмент без file_path — не наша справа.
[ -n "$file" ] || exit 0
[[ "$file" == *.swift ]] || exit 0
# Шлях очікується абсолютним, але відносний не має тихо провалювати перевірку:
# нижче він порівнюється з теками проєкту, і невідповідність формату виглядала б
# як «файл поза проєктом», тобто як успіх.
[[ "$file" == /* ]] || file="$PWD/$file"
# Файл могли видалити або перейменувати — лінтувати нічого.
[ -f "$file" ] || exit 0

# `included:` у конфізі ігнорується, коли шлях переданий аргументом, тож межу
# «що входить у проєкт» доводиться повторити тут. Три теки — рівно ті, що в конфізі.
case "$file" in
	"$PROJECT_DIR"/RestaurantReservation/*) ;;
	"$PROJECT_DIR"/RestaurantReservationTests/*) ;;
	"$PROJECT_DIR"/RestaurantReservationUITests/*) ;;
	*) exit 0 ;;
esac

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v swiftlint >/dev/null; then
	echo "SwiftLint не встановлений — brew install swiftlint. Перевірка пропущена." >&2
	exit 1
fi

output=$(swiftlint lint --strict --config "$CONFIG" "$file" 2>&1)
status=$?

[ "$status" -eq 0 ] && exit 0

{
	printf 'SwiftLint --strict знайшов порушення у %s:\n\n' "${file#"$PROJECT_DIR"/}"
	# Рядки «Linting …» і «Done linting!» — шум прогресу, не результат.
	printf '%s\n' "$output" | grep -vE '^(Linting|Done linting)'
	printf '\nПравила задані .swiftlint.yml. Definition of Done вимагає чистого --strict.\n'
} >&2

exit 2
