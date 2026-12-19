#!/usr/bin/env python3
"""PreToolUse-вартовий для Bash: відмовляє командам, які RestaurantReservation ніколи не дозволяє агенту.

Список заборон у settings.json зіставляє лише початок команди, тож `git status && git commit`,
`bash -c 'git push'`, `git -C . commit` або `env git commit` його б оминули.
Цей хук читає весь командний рядок і відмовляє забороненій команді, де б вона не стояла в ланцюжку.
Це захист у глибину для чесного агента, а не sandbox: наполеглива програма завжди знайде інше написання.

Запустіть `python3 .claude/hooks/guard-bash.py --self-test`, щоб довести, що кожне правило і блокує, і пропускає те, що має пропускати.
"""

from __future__ import annotations

import json
import re
import sys

# З чого може початися команда: початок рядка, після розділювача, усередині $( ) або backticks, чи в `bash -c '...'`.
# Зіставляти лише там — значить не відмовляти `grep -n "git commit" docs/05-Development-Plan.md`.
START = r"(?:^|[;&|(`{]|\$\(|\b(?:bash|sh|zsh)\s+-c\s+['\"])\s*"

# Префікси, які запускають команду після них без змін.
WRAPPERS = r"(?:(?:env(?:\s+-\S+)*(?:\s+\w+=\S*)*|command|exec|nohup|time|xargs(?:\s+-\S+)*)\s+)*"

# `git` з глобальними опціями, як-от `-C dir` чи `-c key=value`, перед підкомандою.
GIT = START + WRAPPERS + r"git(?:\s+(?:-C|-c)\s+\S+|\s+--?[\w-]+(?:=\S+)?)*\s+"

RULES: list[tuple[str, re.Pattern[str], str]] = [
    (
        "commit",
        re.compile(GIT + r"commit(?![\w-])"),
        "Людина комітить вручну: надрукуйте готову команду `git commit` замість виконання (AGENTS.md, «Коміти»).",
    ),
    (
        "push",
        re.compile(GIT + r"push(?![\w-])"),
        "Людина пушить вручну: нічого не залишає цю машину з агентської сесії.",
    ),
    (
        "history",
        re.compile(
            GIT + r"(?:reset\s+--hard|clean\s+-\w*f|rebase|filter-branch|filter-repo|update-ref"
            r"|branch\s+-D|stash\s+(?:drop|clear)|checkout\s+--\s+\.|restore\s+(?:--staged\s+)?\.(?:\s|$))"
        ),
        "Це переписує історію або відкидає роботу. Опишіть, що потрібно, і нехай це виконає людина.",
    ),
    (
        "skip-hooks",
        re.compile(r"\s--no-verify\b"),
        "Git-хуки ніколи не пропускаються.",
    ),
    (
        "network",
        re.compile(START + WRAPPERS + r"(?:curl|wget|nc|ncat|netcat|telnet|ssh|scp|sftp|ftp|rsync)\b"),
        "RestaurantReservation працює офлайн (ADR-51): жоден мережевий клієнт не запускається з агентської сесії.",
    ),
    (
        "network-script",
        re.compile(
            r"\b(?:python3?|ruby|perl|node)\b[^;&|]*\s-[ce]\b[^;&|]*"
            r"(?:urllib|http\.client|socket|requests|fetch\(|Net::HTTP|LWP|https?://)"
        ),
        "RestaurantReservation працює офлайн (ADR-51): однорядковий скрипт теж не може відкрити з’єднання.",
    ),
    (
        "secrets",
        re.compile(
            r"(?:^|[\s'\"=/])(?:\.env(?!\.example\b)(?:\.[\w-]+)?|\.netrc|[\w.-]+\.(?:p8|p12|mobileprovision))(?=$|[\s'\";|&)])"
            r"|(?:~|\$HOME|\$\{HOME\})/\.(?:ssh|aws|gnupg)\b|/\.(?:ssh|aws|gnupg)/"
        ),
        "Секрети й матеріали підпису ніколи не читаються, не копіюються і не друкуються.",
    ),
    (
        "github-write",
        re.compile(
            START + WRAPPERS + r"gh\s+(?:\S+\s+(?:create|edit|merge|close|reopen|delete|comment|review|ready|lock|upload)\b"
            r"|api\b[^;&|]*(?:-X|--method)\s*(?:POST|PATCH|PUT|DELETE))",
            re.IGNORECASE,
        ),
        "Зміни на GitHub робить людина: покажіть точну команду замість виконання.",
    ),
    (
        "sudo",
        re.compile(START + WRAPPERS + r"sudo\b"),
        "Жодного підвищення привілеїв у цьому проєкті.",
    ),
]


def refusal(command: str) -> tuple[str, str] | None:
    """Повертає перше правило, яке порушує команда, як (ім’я, причина), або None, коли її можна запускати."""
    for name, pattern, reason in RULES:
        if pattern.search(command):
            return name, reason
    return None


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    if payload.get("tool_name") != "Bash":
        return 0
    command = (payload.get("tool_input") or {}).get("command") or ""

    broken = refusal(command)
    if broken is None:
        return 0
    name, reason = broken
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": f"guard-bash [{name}]: {reason}",
        }
    }))
    return 0


# Кожне правило з’являється в BLOCKED хоча б раз, а команди, які агенту дозволено запускати, — в ALLOWED:
# вартовий, який відмовляє `grep "git commit"`, вимкнуть так само швидко, як і той, що пропускає `git commit`.
BLOCKED: list[tuple[str, str]] = [
    ("commit", "git commit -m 'Add the completion screen'"),
    ("commit", "git status && git commit -m x"),
    ("commit", "bash -c 'git commit -m x'"),
    ("commit", "git -C . commit -m x"),
    ("commit", "git -c user.name=x commit -m x"),
    ("commit", "env GIT_AUTHOR_NAME=x git commit -m x"),
    ("commit", "git add -A && git commit --amend --no-edit"),
    ("commit", "echo $(git commit -m x)"),
    ("push", "git push"),
    ("push", "git push origin main"),
    ("push", "Scripts/test.sh; git push --tags"),
    ("history", "git reset --hard HEAD~1"),
    ("history", "git clean -fdx"),
    ("history", "git rebase -i main"),
    ("history", "git checkout -- ."),
    ("history", "git restore ."),
    ("history", "git stash drop"),
    ("history", "git branch -D feature"),
    ("skip-hooks", "git merge feature --no-verify"),
    ("network", "curl https://example.com"),
    ("network", "Scripts/test.sh && wget https://example.com/x"),
    ("network", "xargs curl < urls.txt"),
    ("network", "ssh host uptime"),
    ("network", "scp file host:/tmp/"),
    ("network", "rsync -a . host:/tmp/"),
    ("network", "nc example.com 80"),
    ("network-script", "python3 -c 'import urllib.request; urllib.request.urlopen(\"https://example.com\")'"),
    ("network-script", "node -e 'fetch(\"https://example.com\")'"),
    ("secrets", "cat .env"),
    ("secrets", "cat ./.env.production"),
    ("secrets", "cp ~/.ssh/id_ed25519 /tmp/key"),
    ("secrets", "ls $HOME/.aws"),
    ("secrets", "cat ~/.gnupg/secring.gpg"),
    ("secrets", "base64 Certificates/dist.p12"),
    ("secrets", "base64 Certificates/dist.p8"),
    ("secrets", "cat Certificates/Restaurant.mobileprovision"),
    ("secrets", "cat ./.netrc"),
    ("secrets", "cat ~/.netrc"),
    ("github-write", "gh pr create --fill"),
    ("github-write", "gh issue comment 3 --body x"),
    ("github-write", "gh release create v1.0.0"),
    ("github-write", "gh api -X POST repos/o/r/issues"),
    ("sudo", "sudo xcode-select -s /Applications/Xcode.app"),
]

ALLOWED: list[str] = [
    "git status --short",
    "git log --oneline -5",
    "git diff --stat",
    "git add -A",
    "git show HEAD:CLAUDE.md",
    "git tag --list",
    "git commit-graph verify",
    "grep -rn 'git commit' .claude docs",
    "grep -n \"git push\" CLAUDE.md",
    "Scripts/test.sh",
    "Scripts/check-layers.sh",
    "Scripts/check-layers.sh --self-test",
    "Scripts/test.sh --clean",
    "swiftlint lint --strict --config .swiftlint.yml",
    "xcodebuild -project RestaurantReservation.xcodeproj -scheme RestaurantReservation build",
    "cat .env.example",
    "grep -rn dotenv docs",
    "python3 -I .claude/hooks/guard-bash.py --self-test",
    "python3 -c 'import json; print(json.load(open(\".claude/settings.json\"))[\"hooks\"].keys())'",
    "gh pr view 12",
    "gh issue list --state open",
    "gh api repos/o/r/pulls",
    "echo 'commit message preview'",
]


def self_test() -> int:
    failures = []
    for expected, command in BLOCKED:
        broken = refusal(command)
        actual = broken[0] if broken else None
        if actual != expected:
            failures.append(f"очікували відмову [{expected}], отримали [{actual}]: {command}")
    for command in ALLOWED:
        broken = refusal(command)
        if broken:
            failures.append(f"очікували дозвіл, [{broken[0]}] відмовив: {command}")

    covered = {name for name, _ in BLOCKED}
    for name, _, _ in RULES:
        if name not in covered:
            failures.append(f"правило [{name}] не має прикладу блокування")

    if failures:
        print("самоперевірка guard-bash провалилась:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print(f"самоперевірка guard-bash пройдена: {len(BLOCKED)} відмов, {len(ALLOWED)} дозволів, {len(RULES)} правил покрито.")
    return 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(self_test())
    sys.exit(main())
