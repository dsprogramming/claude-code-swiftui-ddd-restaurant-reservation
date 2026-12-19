# CLAUDE.md — RestaurantReservation

Правила для всіх агентів живуть у [AGENTS.md](AGENTS.md), який імпортується нижче.
Claude Code читає його разом із цим файлом; тут лише те, що існує тільки в Claude Code.

@AGENTS.md

## Робочий простір Claude Code

- **Команда** [`/next-step`](.claude/commands/next-step.md) — головний робочий цикл кроку, десять стадій.
- **Субагент** [`dod-check`](.claude/agents/dod-check.md) — read-only рецензент, який у чистому контексті перевіряє всі 11 пунктів Definition of Done і повертає `pass`/`fail` із посиланнями на файли.
- **Скіли** — [`decision-log`](.claude/skills/decision-log/SKILL.md), який оформлює рішення як ADR або рядок реєстру боргу до написання коду, і [`screen`](.claude/skills/screen/SKILL.md), рецепт екрана в цьому проєкті.
- **Хуки** — [`guard-bash.py`](.claude/hooks/guard-bash.py) на `PreToolUse` з matcher `Bash` перевіряє весь командний рядок, [`swiftlint-changed-file.sh`](.claude/hooks/swiftlint-changed-file.sh) на `PostToolUse` для `Write`/`Edit` лінтує щойно змінений Swift-файл, а [`check-layers-on-stop.sh`](.claude/hooks/check-layers-on-stop.sh) на `Stop` проганяє вартовий меж шарів.
- **Дозволи** — політика лежить у [`.claude/settings.json`](.claude/settings.json); `.claude/settings.local.json` належить одній людині й ігнорується git.
