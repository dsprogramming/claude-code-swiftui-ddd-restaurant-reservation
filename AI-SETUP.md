# AI Configuration

English companion to the Ukrainian [README](README.md).
It describes the AI tooling this project is built with, and — more usefully — why each mechanism was chosen over the alternatives.

---

## The system

The project is built with [Claude Code](https://claude.com/claude-code), Anthropic's agentic coding CLI.
There is no other AI tooling in the repository: no Copilot configuration, no Cursor rules, no MCP servers, no external services.

The distinguishing decision is that **the entire agent configuration is committed to git alongside the source code**.
The `.claude/` directory is not developer-local scratch — it is project policy, versioned and reviewable like any other file.
The single exception is `.claude/settings.local.json`, which is deliberately git-ignored for reasons explained under [Permissions](#6-permissions).

One principle governs every choice below:

> **A rule that exists only as text is not enforced.**

So every requirement has an executor — a linter, a script, a hook, or a subagent.
Prose in a specification documents intent; the mechanism that checks it is what actually holds the line.

---

## The six mechanisms

| Mechanism | Location | Trigger | Context |
|---|---|---|---|
| **Rules** | `AGENTS.md`, imported by `CLAUDE.md` | Loaded every session | Main conversation |
| **Skills** | `.claude/skills/` | Model-initiated, matched on `description` | Main conversation |
| **Slash command** | `.claude/commands/` | Human-initiated only | Main conversation |
| **Subagent** | `.claude/agents/` | Delegated by the model | **Isolated, clean** |
| **Hooks** | `.claude/hooks/` + `settings.json` | Harness, on lifecycle events | None — plain shell |
| **Permissions** | `.claude/settings.json` | Every tool call | — |

The load-bearing distinction is between the first four and the fifth.
Rules, skills, commands and subagents are all *instructions to a model*, which can be missed or reinterpreted.
**Hooks are code the harness runs regardless of what the model decides**, and a hook exiting with code `2` blocks the action outright.

---

## 1. Rules

**Files:** [`AGENTS.md`](AGENTS.md) (canonical) · [`CLAUDE.md`](CLAUDE.md) (import only)

The project's standing instructions live in `AGENTS.md`, loaded into context at the start of every session.
It defines the quality bar, the mandatory session-start sequence, domain conventions, the commit format, and an explicit list of things not to do.
It also states which data may reach the model provider and the expected sandbox mode.

`CLAUDE.md` exists only because Claude Code loads that filename by default: it imports `AGENTS.md` and adds a section about the skills, command, subagent, hooks and settings that exist only under `.claude/`.
The split exists because Codex and other agents read `AGENTS.md` directly; one canonical rulebook serves every tool, and no rule has to be kept in two copies that would drift apart.

The quality bar is stated as a requirement rather than an aspiration: *code at the level of a Senior iOS Engineer on a large production product with a large team*.
It comes with an explicit corollary — the small feature scope is deliberate, the quality level is not, and "it is only a learning project" is grounds to cut features, never to simplify an implementation.

The most consequential rule in the file:

> **A decision not covered by the docs is a stop, not an improvisation.**
> A silent choice made in code leaves no trace, so a year later it can neither be found nor challenged.

## 2. Skills

**Directory:** [`.claude/skills/`](.claude/skills/)

Skills are instruction sets the model loads on its own when a task matches their `description`.
Two of them exist here.

### `decision-log`

[`SKILL.md`](.claude/skills/decision-log/SKILL.md) · [`adr-template.md`](.claude/skills/decision-log/adr-template.md) · [`tech-debt-row.md`](.claude/skills/decision-log/tech-debt-row.md)

Fires *before* code is written, when work reaches a fork the documentation does not cover.
It writes the decision up as an ADR, or — if the choice is a deliberate shortcut — as a row in the technical-debt register with the columns "what was simplified", "what will break", "when it becomes a problem", and "how it gets repaid".

This skill produced the project's 51 ADRs.
Its opening line states why it has to run first: an ADR written after the code describes what already happened, and is therefore not a decision but a transcript.

### `screen`

[`SKILL.md`](.claude/skills/screen/SKILL.md)

The project's screen-construction recipe: four types per screen (`View`, `ViewModel`, `ViewState`, `ViewStateFactory`), routing, feature dependencies, localization, accessibility, and the matching tests.
Everything in it is derived from the architecture document rather than invented, and it says so explicitly.

Its last section is the interesting one — *"What the architecture does not specify — stop and ask"* — which routes genuine gaps back to a human instead of letting the model guess.

## 3. Slash command

**File:** [`.claude/commands/next-step.md`](.claude/commands/next-step.md)

`/next-step` is the project's main work loop, a strict ten-stage sequence:

1. Locate the first step in the plan that still has an unchecked box.
2. Present the scope and **wait for explicit confirmation** — silence does not count as consent.
3. Write tests first for domain steps, taking the cases from the prepared tables rather than inventing them.
4. Implement the step completely.
5. Run every check, saving expensive runs to their own log files.
6. Hand the result to the `dod-check` subagent.
7. Fix and re-verify, **at most two rounds**.
8. Update the plan checkboxes.
9. Print the commit command.
10. Stop.

It is a command rather than a skill on purpose.
`AGENTS.md` forbids advancing to the next step automatically, so a skill that auto-triggered would break the very rule it exists to serve.

The two-round limit is also deliberate, and the reasoning is stated in the file: the loop does not converge without a ceiling, because each round finds progressively smaller things while costing as much as the first, and the step stops ending.
Anything still open after two rounds becomes an entry in the plan or in the technical-debt register, not a third round.

## 4. Subagent

**File:** [`.claude/agents/dod-check.md`](.claude/agents/dod-check.md)

An isolated reviewer that walks all eleven Definition-of-Done items and returns `pass`/`fail` for each, with `file:line` citations and a statement of what is actually wrong.

Two design choices carry the weight.

**It runs in a fresh context and never sees the conversation in which the code was written.**
The author of a change knows why every line looks the way it does, and is therefore inclined to credit intent as result.
A reviewer who heard the reasoning cannot check it independently — the isolation is the feature, not a side effect.

**It has no write tools.**
Its toolset is `Read`, `Grep`, `Glob`, `Bash` and nothing else, on the stated grounds that its product is a verdict, not a patch.
Whoever fixes a problem is tempted to declare it fixed.

It also splits work by cost rather than by convenience:

| Check | Who |
|---|---|
| `swiftlint --strict`, layer guard, `--self-test`, full test suite | Runs them itself — these take seconds |
| 100-iteration runs, mutation testing | **Reads the logs**, does not repeat them |

The rule behind that split: a run that was claimed but not performed is worse than one never attempted, because it manufactures false confidence.
A missing log is a failed item, phrased as such — there is no evidence.

Four further constraints are worth stealing:

- **When in doubt, fail.** The cost is asymmetric: a false alarm costs one re-check, a missed problem costs the SPM migration step, where everything accumulated surfaces at once.
- **Do not invent rules.** Everything the reviewer demands must have a source in `docs/`. Code that merely looks bad, without violating any documented rule, becomes a separate note rather than a failure.
- **Say what you did not check.** A report of "all pass" with no list of checks actually performed is exactly what a reviewer who did nothing looks like.
- **Never run `xcodebuild` while a subagent is working.** Two concurrent builds crash the simulator, and the crash reads as a code failure. A subagent has its own context, but not its own machine.

## 5. Hooks

**Directory:** [`.claude/hooks/`](.claude/hooks/) · wired up in [`.claude/settings.json`](.claude/settings.json)

| Hook | Event | Action |
|---|---|---|
| [`guard-bash.py`](.claude/hooks/guard-bash.py) | `PreToolUse` on `Bash` | Refuses commits, pushes, history rewrites, network clients, secret reads and GitHub writes anywhere in a command chain, wrapper or substitution |
| [`swiftlint-changed-file.sh`](.claude/hooks/swiftlint-changed-file.sh) | `PostToolUse` on `Write`/`Edit` | SwiftLint `--strict` on the file just written |
| [`check-layers-on-stop.sh`](.claude/hooks/check-layers-on-stop.sh) | `Stop` | Layer-boundary guard across the whole project |

The choice of event is the design here, not a detail.

**The Bash guard on `PreToolUse`**, because a refused command must never run: the permission rules match only the start of a command, so `git status && git commit` would pass them.
The hook reads the whole command line and answers with a deny decision.

SwiftLint runs on `PostToolUse` because the edit is already on disk, so there is something to lint.
This shortens the time to detection from "next build" to "next write".
The hook contains no rules of its own — the rule set and severities live in `.swiftlint.yml`, one config for the whole project.

The layer guard runs on `Stop` because it inspects the project as a whole, and mid-step half the files do not exist yet: a new type is already referenced while its file has not been written.
On `PostToolUse` that would produce false positives on every other edit.
`Stop` is the moment the agent considers the work finished, and therefore the only moment the project state is required to be coherent.

The guard also carries a loop-breaker.
After `BLOCK_LIMIT = 2` failed attempts it stops blocking and hands the problem to a human, because an agent that cannot fix a violation would otherwise spin forever between "finish" and "blocked".

## 6. Permissions

**Files:** [`.claude/settings.json`](.claude/settings.json) (in git) · `.claude/settings.local.json` (git-ignored)

| Policy | Commands |
|---|---|
| **deny** | `git commit`, `git push`, `git reset --hard`, `git clean`, `git rebase`, `sudo`, `curl`, `wget`, `nc`, `ssh`, `scp`, `rsync`, `WebFetch`, `WebSearch`, reading `.env`, `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.netrc` and signing files (`*.p8`, `*.p12`, `*.pem`, `*.key`, `*.mobileprovision`) |
| **ask** | `rm`, `xcodebuild`, `git checkout`, `git restore`, `git stash` |
| **allow** | `Scripts/test.sh`, `Scripts/check-layers.sh`, `Scripts/test-hooks.sh`, `swiftlint`, `xcrun simctl`, read-only git commands |

Two entries are policy rather than convenience.

`git commit` sits in **deny** by design, which is what makes the workflow rule enforceable: the commit command is always *shown to the human, never executed*.

`xcodebuild` sits in **ask** so that bare invocations prompt for permission, which steers every test run through `Scripts/test.sh` — the script pins the simulator, disables parallel clones, and writes a full log to disk.

`.claude/settings.local.json` is git-ignored deliberately.
Shared team policy belongs in the repository; personal allowances saved with "Yes, don't ask again" do not, because otherwise one developer's convenience on one machine silently becomes everyone's policy.

## 7. Sandbox

The Bash tool runs in a sandbox; the permission lists are the second line, not the only one.
Allowed commands such as `xcodebuild` execute build phases the agent could edit itself.

The shared policy is the `sandbox` block in `.claude/settings.json`: the sandbox is enabled, unsandboxed retries are forbidden, an unavailable sandbox fails the command, the network allowlist is empty, and only the write paths the build genuinely needs are listed.
`~/Library/Developer` holds DerivedData and the CoreSimulator device state; `~/Library/Caches/SwiftLint` is the linter cache; the two SwiftPM directories are the package and manifest caches.
`sandbox.network.allowMachLookup` lists `com.apple.CoreSimulator.*` for the simulator's XPC services.

**The one exception is `Scripts/test.sh *`.** `xcodebuild test` needs a pseudo-terminal, which the macOS sandbox in Claude Code does not provide, so the wrapper is in `sandbox.excludedCommands`.
The command still passes the permission rules and the `PreToolUse` guard, but its build phases run with the developer's access.
That is a remaining risk, not a closed boundary: diff review before commit and CI running the same scripts on a clean GitHub runner cover it, and the exception list is kept to this one wrapper.

The sandbox is not a security boundary: Read, Edit and Write, hooks and MCP servers run outside it, and environment variables and the Keychain are not isolated.
The `permissions.deny` rules for secret reads stay mandatory, and a real boundary is a virtual machine or container without access to the person's keys.
The `/sandbox` command saves a choice in `.claude/settings.local.json` for one developer; the committed `.claude/settings.json` is the shared policy.
For Codex, the developer sets `sandbox_mode = "workspace-write"` with the network disabled, and `AGENTS.md` states that expected mode.

---

## Enforcement outside the agent

Two of the project scripts are wired in **twice** — as Xcode build phases and as hooks — so `xcodebuild build` enforces them regardless of who or what wrote the code.

| Tool | Guarantees |
|---|---|
| [`Scripts/test.sh`](Scripts/test.sh) | Pinned simulator, no parallel clones, full log on disk |
| [`Scripts/check-layers.sh`](Scripts/check-layers.sh) | Layer boundaries, plus `--self-test` |
| [`Scripts/test-hooks.sh`](Scripts/test-hooks.sh) | Proves that every hook and `settings.json` reference blocks what it should and fails closed when SwiftLint is missing |
| [`.swiftlint.yml`](.swiftlint.yml) | One rule set for the whole project |
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | Runs the hook tests, layer guard, strict SwiftLint and the full test suite on pushes to `main`, pull requests and manual dispatch, and uploads the test log |

The layer guard ships with `--self-test` on a specific piece of reasoning: a guard that cannot catch a deliberate violation is decoration, and its "passed" means nothing.
The boundaries matter more than usual here because the project is a single Xcode target, so the compiler does not enforce them — the script is the only automatic protection until the SPM migration.

---

## What this looks like in practice

A single step of the development plan runs like this:

```
/next-step
  ├─ reads the plan, finds the first unchecked step
  ├─ presents scope → waits for a human "yes"
  ├─ writes tests, then code
  ├─ Scripts/test.sh --clean · swiftlint --strict · check-layers.sh
  ├─ dod-check subagent → pass/fail on 11 items      [isolated context]
  ├─ fixes → dod-check again                          [max 2 rounds]
  ├─ updates the plan checkboxes
  └─ prints the commit command                        [never runs it]

throughout: PostToolUse hook lints every file written
at the end:  Stop hook runs the layer guard, blocks if it fails
```
