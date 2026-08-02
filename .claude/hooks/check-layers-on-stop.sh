#!/bin/bash
#
# Stop-хук: вартовий меж шарів по всьому проєкту наприкінці відповіді.
#
# Чому Stop, а не PostToolUse: вартовий дивиться на проєкт цілком, а посеред кроку
# половини файлів ще не існує — новий тип уже згадується, а його файл ще не записаний.
# На PostToolUse це давало б хибні спрацювання на кожній другій правці. Stop — момент,
# коли агент вважає роботу завершеною, тобто єдиний, де стан проєкту має бути когерентним.
#
# Вартовий обов'язковий, а не опційний: без модулів це єдиний автоматичний захист меж
# (docs/03-Architecture.md, розділ 2), тому невдача блокує завершення відповіді.
#
# Захист від зациклення. Поточна схема Stop-події не має поля stop_hook_active, тож
# лічильник ведеться тут: після BLOCK_LIMIT невдалих спроб хук перестає блокувати
# й передає справу людині. Інакше агент, який не вміє полагодити порушення, крутився б
# у нескінченному циклі «завершити → заблоковано → спробувати ще раз».

set -uo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
GUARD="$PROJECT_DIR/Scripts/check-layers.sh"
BLOCK_LIMIT=2

payload=$(cat)
session=$(printf '%s' "$payload" | jq -r '.session_id // "unknown"')
counter="${TMPDIR:-/tmp}/claude-check-layers-$session"

[ -x "$GUARD" ] || exit 0

output=$("$GUARD" 2>&1)
status=$?

if [ "$status" -eq 0 ]; then
	rm -f "$counter"
	exit 0
fi

attempts=$(( $(cat "$counter" 2>/dev/null || echo 0) + 1 ))
printf '%s' "$attempts" > "$counter"

if [ "$attempts" -gt "$BLOCK_LIMIT" ]; then
	rm -f "$counter"
	jq -n --arg limit "$BLOCK_LIMIT" --arg out "$output" '{
		systemMessage: ("Вартовий меж шарів досі падає після \($limit) спроб виправлення. Хук перестав блокувати, щоб не зациклити сесію — розберіться вручну:\n\n\($out)")
	}'
	exit 0
fi

{
	printf 'Вартовий меж шарів не пройшов (спроба %s з %s):\n\n' "$attempts" "$BLOCK_LIMIT"
	printf '%s\n' "$output"
	printf '\nПравила меж — docs/03-Architecture.md, розділ 2. Виправте перед завершенням відповіді.\n'
} >&2

exit 2
