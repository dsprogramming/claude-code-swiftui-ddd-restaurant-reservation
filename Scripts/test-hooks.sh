#!/bin/bash
#
# Доводить, що кожен хук Claude Code у .claude/ робить те, що про нього сказано в документації.
#
# Кожен хук отримує той самий JSON, що надіслав би Claude Code, і працює в тимчасовому дереві,
# де результат відомий. Так хук, який непомітно перестав блокувати, валить цей тест,
# а не сесію, у якій ніхто не дивиться.
#
# Використання: Scripts/test-hooks.sh

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOKS="$ROOT/.claude/hooks"
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

FAILURES=0
CHECKS=0

expect() {
	local description="$1" expected="$2" actual="$3"
	CHECKS=$((CHECKS + 1))
	if [[ "$actual" != "$expected" ]]; then
		echo "FAIL: $description (очікували $expected, отримали $actual)"
		FAILURES=$((FAILURES + 1))
	fi
}

expect_contains() {
	local description="$1" needle="$2" haystack="$3"
	CHECKS=$((CHECKS + 1))
	if [[ "$haystack" != *"$needle"* ]]; then
		echo "FAIL: $description (у виводі немає «${needle}»)"
		FAILURES=$((FAILURES + 1))
	fi
}

edit_payload() {
	printf '{"tool_name":"Write","tool_input":{"file_path":"%s"}}' "$1"
}

# --- PreToolUse: Bash-вартовий доводить власні правила.
if ! python3 -I "$HOOKS/guard-bash.py" --self-test; then
	FAILURES=$((FAILURES + 1))
fi
CHECKS=$((CHECKS + 1))

guard_output=$(printf '{"tool_name":"Bash","tool_input":{"command":"git status && git commit -m x"}}' | python3 -I "$HOOKS/guard-bash.py")
expect_contains "вартовий відмовляє ланцюжку з git commit" '"permissionDecision": "deny"' "$guard_output"

guard_output=$(printf '{"tool_name":"Bash","tool_input":{"command":"Scripts/test.sh"}}' | python3 -I "$HOOKS/guard-bash.py")
expect "вартовий пропускає дозволену команду" "" "$guard_output"

guard_output=$(printf '{"tool_name":"Read","tool_input":{"file_path":"CLAUDE.md"}}' | python3 -I "$HOOKS/guard-bash.py")
expect "вартовий не чіпає інструменти, крім Bash" "" "$guard_output"

# --- Settings: політика посилається лише на наявні виконувані файли хуків.
settings_problems=$(python3 -I - "$ROOT/.claude/settings.json" "$ROOT" <<'PY'
import json
import os
import re
import sys
from pathlib import Path

settings_path = Path(sys.argv[1])
root = Path(sys.argv[2])
try:
    settings = json.loads(settings_path.read_text(encoding="utf-8"))
except (OSError, json.JSONDecodeError) as error:
    print(f"settings.json не читається: {error}")
    raise SystemExit

problems = []
referenced = set()
commands = 0
for event, groups in settings.get("hooks", {}).items():
    for group in groups:
        for hook in group.get("hooks", []):
            if hook.get("type") != "command":
                continue
            commands += 1
            command = hook.get("command", "")
            matches = re.findall(r"\.claude/hooks/[A-Za-z0-9_./-]+", command)
            if not matches:
                problems.append(f"{event}: команда не вказує на файл у .claude/hooks/: {command}")
            for match in matches:
                referenced.add(match)
                path = root / match
                if not path.is_file():
                    problems.append(f"{event}: файл хука відсутній: {match}")
                elif not os.access(path, os.X_OK):
                    problems.append(f"{event}: файл хука не виконуваний: {match}")

for name in ("guard-bash.py", "swiftlint-changed-file.sh", "check-layers-on-stop.sh"):
    if f".claude/hooks/{name}" not in referenced:
        problems.append(f"settings.json не підключає .claude/hooks/{name}")
if commands == 0:
    problems.append("settings.json не має жодної команди хука")

sandbox = settings.get("sandbox", {})
network = sandbox.get("network", {})
allow_write = sandbox.get("filesystem", {}).get("allowWrite", [])
deny = settings.get("permissions", {}).get("deny", [])
required = {
    "sandbox.enabled має бути true": sandbox.get("enabled") is True,
    "sandbox.allowUnsandboxedCommands має бути false": sandbox.get("allowUnsandboxedCommands") is False,
    "sandbox.failIfUnavailable має бути true": sandbox.get("failIfUnavailable") is True,
    "sandbox.network.allowedDomains має бути порожнім": network.get("allowedDomains") == [],
    "sandbox.network.strictAllowlist має бути true": network.get("strictAllowlist") is True,
    "CoreSimulator XPC має бути дозволений": "com.apple.CoreSimulator.*" in network.get("allowMachLookup", []),
    "єдиний виняток sandbox — Scripts/test.sh *": sandbox.get("excludedCommands") == ["Scripts/test.sh *"],
    "Bash(rsync *) має бути заборонений": "Bash(rsync *)" in deny,
    "Read(./**/*.pem) має бути заборонений": "Read(./**/*.pem)" in deny,
    "Read(./**/*.key) має бути заборонений": "Read(./**/*.key)" in deny,
    "sandbox.filesystem.allowWrite має містити рівно теки Xcode, SwiftLint і SwiftPM": allow_write == [
        "~/Library/Developer",
        "~/Library/Caches/SwiftLint",
        "~/Library/Caches/org.swift.swiftpm",
        "~/Library/org.swift.swiftpm",
    ],
}

for description, ok in required.items():
    if not ok:
        problems.append(description)

for problem in problems:
    print(problem)
PY
)
expect "settings.json посилається лише на наявні виконувані хуки й тримає політику sandbox" "" "$settings_problems"

# --- PostToolUse: SwiftLint-хук у тимчасовому проєкті зі справжньою конфігурацією.
lint_root="$SCRATCH/lint"
mkdir -p "$lint_root/RestaurantReservation"
cp "$ROOT/.swiftlint.yml" "$lint_root/"
printf 'let value: Int? = 1\nlet forced = value!\n' >"$lint_root/RestaurantReservation/Violating.swift"
printf 'let value = 1\n' >"$lint_root/RestaurantReservation/Clean.swift"
printf 'not swift\n' >"$lint_root/RestaurantReservation/notes.md"

if command -v swiftlint >/dev/null 2>&1; then
	edit_payload "$lint_root/RestaurantReservation/Violating.swift" | CLAUDE_PROJECT_DIR="$lint_root" "$HOOKS/swiftlint-changed-file.sh" >/dev/null 2>&1
	expect "хук SwiftLint блокує файл із порушенням" 2 $?

	edit_payload "$lint_root/RestaurantReservation/Clean.swift" | CLAUDE_PROJECT_DIR="$lint_root" "$HOOKS/swiftlint-changed-file.sh" >/dev/null 2>&1
	expect "хук SwiftLint пропускає чистий файл" 0 $?
else
	CHECKS=$((CHECKS + 1))
	FAILURES=$((FAILURES + 1))
	echo "FAIL: SwiftLint не встановлено, тому позитивну частину перевірки хука довести неможливо"
fi

edit_payload "$lint_root/RestaurantReservation/notes.md" | CLAUDE_PROJECT_DIR="$lint_root" "$HOOKS/swiftlint-changed-file.sh" >/dev/null 2>&1
expect "хук SwiftLint ігнорує не-Swift файл" 0 $?

# Хук додає /opt/homebrew/bin наперед PATH, тож вузький PATH не приховає встановлений SwiftLint.
# Замість цього дочірній Bash отримує функцію `command`, яка відповідає на пошук SwiftLint «немає»,
# і хук проходить саме гілку, у якій інструмента не знайдено.
missing_output=$(
	PAYLOAD="$(edit_payload "$lint_root/RestaurantReservation/Violating.swift")" \
	bash -c '
		command() {
			if [[ "${1:-}" == "-v" && "${2:-}" == "swiftlint" ]]; then
				return 1
			fi
			builtin command "$@"
		}
		export -f command
		printf "%s" "$PAYLOAD" | CLAUDE_PROJECT_DIR="$1" "$2"
	' _ "$lint_root" "$HOOKS/swiftlint-changed-file.sh" 2>&1
)
missing_status=$?
expect "хук SwiftLint без SwiftLint падає, а не пропускає перевірку" 1 "$missing_status"
expect_contains "хук SwiftLint каже, що SwiftLint не встановлено" "SwiftLint не встановлений" "$missing_output"

# --- Stop: вартовий меж шарів проти заглушок, чий вердикт відомий.
stop_root="$SCRATCH/stop"
mkdir -p "$stop_root/Scripts" "$SCRATCH/tmp"
printf '#!/bin/bash\necho "RestaurantReservation/Domain/Broken.swift:1: error: Domain не знає про UI"\nexit 1\n' >"$stop_root/Scripts/check-layers.sh"
chmod +x "$stop_root/Scripts/check-layers.sh"

stop_output=$(printf '{"session_id":"stop-violation"}' | CLAUDE_PROJECT_DIR="$stop_root" TMPDIR="$SCRATCH/tmp" "$HOOKS/check-layers-on-stop.sh" 2>&1)
expect "порушення шару блокує зупинку" 2 $?
expect_contains "повідомлення називає порушення шару" "Domain не знає про UI" "$stop_output"

printf '#!/bin/bash\nexit 0\n' >"$stop_root/Scripts/check-layers.sh"
chmod +x "$stop_root/Scripts/check-layers.sh"
printf '{"session_id":"stop-clean"}' | CLAUDE_PROJECT_DIR="$stop_root" TMPDIR="$SCRATCH/tmp" "$HOOKS/check-layers-on-stop.sh" >/dev/null 2>&1
expect "чисте дерево пропускає зупинку" 0 $?

printf '#!/bin/bash\necho "RestaurantReservation/Domain/Broken.swift:1: error: шар порушено"\nexit 1\n' >"$stop_root/Scripts/check-layers.sh"
chmod +x "$stop_root/Scripts/check-layers.sh"

printf '{"session_id":"stop-limit"}' | CLAUDE_PROJECT_DIR="$stop_root" TMPDIR="$SCRATCH/tmp" "$HOOKS/check-layers-on-stop.sh" >/dev/null 2>&1
expect "перша невдала спроба блокує зупинку" 2 $?

printf '{"session_id":"stop-limit"}' | CLAUDE_PROJECT_DIR="$stop_root" TMPDIR="$SCRATCH/tmp" "$HOOKS/check-layers-on-stop.sh" >/dev/null 2>&1
expect "друга невдала спроба блокує зупинку" 2 $?

limit_output=$(printf '{"session_id":"stop-limit"}' | CLAUDE_PROJECT_DIR="$stop_root" TMPDIR="$SCRATCH/tmp" "$HOOKS/check-layers-on-stop.sh" 2>&1)
expect "після ліміту спроб хук перестає блокувати" 0 $?
expect_contains "після ліміту хук передає справу людині" "перестав блокувати" "$limit_output"

if [[ $FAILURES -eq 0 ]]; then
	echo "Самоперевірка хуків пройдена: виконано перевірок: $CHECKS."
	exit 0
fi
echo "Самоперевірка хуків провалилась: невдалих перевірок $FAILURES з $CHECKS."
exit 1
