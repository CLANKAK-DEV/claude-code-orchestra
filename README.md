# claude-code-orchestra

[![CI](https://github.com/CLANKAK-DEV/claude-code-orchestra/actions/workflows/ci.yml/badge.svg)](https://github.com/CLANKAK-DEV/claude-code-orchestra/actions/workflows/ci.yml) Licensed under the [MIT License](LICENSE).

**A privacy-first team setup for [Claude Code](https://code.claude.com): rules that make one assistant plan, delegate to specialist agents on the right model, and prove the result before calling it done.**

It is for developers who use Claude Code on real projects and want a repeatable process instead of a single assistant doing everything in one conversation. The project is written in PowerShell and Markdown, installs into `~/.claude`, makes no network calls of its own, and is at version 0.1.0 (see [Project status](#project-status-and-limitations)).

> Quick links: [Install](#install) · [First task](docs/getting-started.md#4-run-your-first-task) · [How it works](#how-it-works) · [Documentation index](docs/README.md) · [Troubleshooting](docs/troubleshooting.md)

## The problem

By default, Claude Code is one assistant working in one session. On non-trivial work this tends to cause three problems:

- **No fixed process.** Planning, testing and review happen when the model remembers to do them.
- **No division of labour or cost control.** Every step runs on whichever model the session uses, and narrow tasks carry all of the session's context.
- **No independent check.** The same assistant that wrote a change usually also declares it finished.

## What this project adds

| You get | What it is |
|---|---|
| **Orchestrator rules** | A short instruction file, loaded every session, that tells Claude how to classify a request, pick a process, choose agents, pass a handoff, and verify. Source: [`payload/orchestration/ORCHESTRATOR.md`](payload/orchestration/ORCHESTRATOR.md). |
| **14 core agents** | Ready-made sub-agents with fixed scope, tools and output format: 11 task agents (frontend, backend, Android, Flutter, Firebase, mobile release, security, architect, code reviewer, verifier, docs) and 3 host agents for the library. |
| **50 library specialists** | Narrower agents in 6 packs, searched offline and loaded only when needed, so they add nothing to the per-session agent list until used. |
| **Model routing** | One file, `models.json`, maps each agent to a model tier (`opus`, `sonnet`, `haiku`), and the orchestrator passes the model on every dispatch. |
| **Privacy profiles** | `standard`, `strict` or `none`: turn off telemetry and block Claude's file tools from browser profiles, key stores and credential files. |
| **Safety tooling** | An installer that backs up first and never overwrites your edited files, backup and restore tools, a self-test of up to 31 checks, and an offline usage report. |

These are instructions and tooling around Claude Code, not a separate program. They shape what Claude does, but they cannot force it. See [Limitations](#project-status-and-limitations).

## How it works

Three layers cooperate. The main Claude session acts as the **orchestrator**.

| Layer | Question it answers | Provided by |
|---|---|---|
| **Process** (HOW) | In what order do we work: plan, test first, debug, review, verify? | The [Superpowers](https://github.com/obra/superpowers) plugin. Required, installed separately, not bundled. |
| **Agents** (WHO) | Who does each step, with which tools and on which model? | This project: `~/.claude/agents` and the agent library. |
| **Skills** (WHAT) | What domain knowledge is needed (for example Flutter or security review)? | Optional skills you install; at most 2 are loaded per task. |

```mermaid
flowchart LR
  U["You"] --> O["Main Claude session<br/>acts as orchestrator"]
  O -. reads each session .-> R["ORCHESTRATOR.md<br/>models.json<br/>skill-map.json"]
  O --> S["Superpowers<br/>process skills"]
  O --> C["14 core agents"]
  O --> L["Library: search, then<br/>run through a host agent"]
  C --> V["verifier and code-reviewer<br/>check the result"]
  L --> V
  V --> O
  O --> U
```

The orchestrator follows a fixed protocol: classify the request, understand it, choose a process, load at most two skills, pick the smallest team, execute, integrate results, verify with real commands, and report with evidence. Small tasks skip all of this and are answered directly. Details and diagrams: [docs/architecture.md](docs/architecture.md).

## Core agents

| Agent | Responsibility | Model tier |
|---|---|---|
| `architect` | Read-only design, trade-off analysis, plan review, rulings on disagreements | heavy (`opus`) |
| `security` | Security audits and security review of diffs | heavy (`opus`) |
| `backend` | Server-side code, APIs, data, migrations | standard (`sonnet`) |
| `frontend` | Web and UI work, components, accessibility | standard |
| `android-engineer` | Native Android (Kotlin, Compose, Gradle) | standard |
| `flutter-engineer` | Flutter and Dart | standard |
| `firebase-engineer` | Firestore, rules, Cloud Functions, Auth, FCM | standard |
| `mobile-release` | Mobile CI/CD and release preparation; never pushes, sets secrets or publishes without your approval | standard |
| `code-reviewer` | Independent, read-only review of a diff with evidence | standard |
| `verifier` | Runs the real tests and builds against acceptance criteria | standard |
| `docs-writer` | READMEs, guides, changelogs, comments | light (`haiku`) |
| `lib-reader`, `lib-runner`, `lib-writer` | Hosts that run a library specialist with a read-only, read-and-run, or write tool set | standard |

Full list with tools, skills and when not to use each: [docs/agents.md](docs/agents.md).

## Specialist agent library

Packs live in `~/.claude/agent-library` and are registered as a plugin marketplace named `claude-code-orchestra`.

| Pack | Agents | Focus |
|---|---|---|
| `mobile-android` | 8 | Gradle and Kotlin build fixes, Compose performance, Glance widgets, Room migrations, coroutines, Hilt, Kotlin Multiplatform |
| `flutter` | 6 | Build fixes, widget review, state management, performance profiling, platform channels, testing |
| `firebase-data` | 7 | Firestore modelling and rules audits, FCM, Firebase cost, Postgres tuning, schema design, migration planning |
| `mobile-release` | 3 | Store submission review, staged rollout health, store listing optimisation |
| `security-privacy` | 12 | Threat modelling, secrets, pentesting, XSS and CSP, mobile and API security, privacy, supply chain, CI hardening, prompt injection |
| `qa-testing` | 14 | Playwright end-to-end, load testing, flaky tests, accessibility automation, visual regression, test strategy, chaos, contract tests |

29 library agents are adapted from MIT-licensed projects and 21 are new; see [License and credits](#license-and-credits). Find and use one: [docs/agent-library.md](docs/agent-library.md).

## Model routing

[`models.json`](payload/orchestration/models.json) maps every core agent to a tier and every tier to a model alias. The orchestrator reads it once per session and passes the resulting model on every agent dispatch, so a sub-agent does not silently inherit the main session's model.

| Tier | Default | Used for |
|---|---|---|
| heavy | `opus` | Architecture, security audits, critical review, rulings |
| standard | `sonnet` | Implementation, standard review, verification |
| light | `haiku` | Documentation and mechanical edits |

Change a model by editing this one file. Guide: [docs/model-routing.md](docs/model-routing.md).

## Requirements

- [Claude Code](https://code.claude.com) (the `claude` CLI or the desktop app).
- PowerShell: Windows PowerShell 5.1 (built into Windows) or [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell) on Windows, macOS or Linux.
- Git, to clone the repository.
- Python 3 is optional. Only the library originality check (self-test L05) uses it.

## Install

```powershell
git clone https://github.com/CLANKAK-DEV/claude-code-orchestra.git
cd claude-code-orchestra
```

Preview first. `-WhatIf` writes nothing (on Windows PowerShell 5.1 it is verbose and its summary counts are unreliable; see [Getting started](docs/getting-started.md#2-install)):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -WhatIf      # Windows PowerShell 5.1
pwsh -NoProfile -File ./install.ps1 -WhatIf                                     # PowerShell 7 (any OS)
```

Then install (standard privacy profile; add `-Privacy strict` for the strict one):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1               # Windows PowerShell 5.1
pwsh -NoProfile -File ./install.ps1                                             # PowerShell 7 (any OS)
```

After installing:

1. Install the required process plugin once: `claude plugin install superpowers@claude-plugins-official`
2. Start a **new** Claude Code session. Agents and skills load only when a session starts.
3. Run the self-test: `pwsh -NoProfile -File ~/.claude/tools/Test-ClaudeSetup.ps1`

The installer takes a backup first, keeps any file of yours that differs from ours (unless you pass `-Force`), merges into `settings.json` without removing your keys, and adds one marked import line to `CLAUDE.md`. Full walkthrough: [docs/getting-started.md](docs/getting-started.md).

## Usage

You work with Claude as usual. The orchestrator decides the route:

| You ask | What the rules direct |
|---|---|
| "What does this function do?" | A direct answer. No agents, no workflow. |
| "My Flutter screen doesn't refresh" | Systematic debugging, then `flutter-engineer` writes a failing test and fixes it, then `verifier` runs the tests. |
| "Add Google sign-in" | Brainstorm and plan, then `firebase-engineer` and `flutter-engineer`, then `code-reviewer`, then `verifier`. |
| "Is this payment flow safe?" | `security` (heavy tier) audits and reports findings with file and line evidence. |

You can also name an agent: *"Use the architect agent to compare JSON and SQLite for storing settings. Read-only."* Worked examples with diagrams: [docs/workflows.md](docs/workflows.md). Everyday commands: [docs/usage.md](docs/usage.md).

## Testing

```powershell
pwsh -NoProfile -File ./tests/Run-Tests.ps1                                       # or the powershell.exe form on Windows
pwsh -NoProfile -File ./scripts/Test-Privacy.ps1                                  # repository privacy scan
```

The end-to-end tests run in throwaway folders and never touch your real `~/.claude`. CI runs both scripts on Windows PowerShell 5.1 and on PowerShell 7 (Windows, Ubuntu, macOS). What the tests can and cannot prove: [docs/testing.md](docs/testing.md).

## Security and privacy

Claude Code sends your prompts, and anything Claude reads, to the model provider. No setting changes that. This project makes sure its own tooling adds nothing else: the scripts make no network calls, ship no hooks, and the CI fails if that changes.

| Protection | Standard | Strict |
|---|---|---|
| Telemetry, error reporting, `/feedback` uploads, surveys disabled | yes | yes |
| Claude's file tools blocked from browser profiles, key stores, SSH and cloud credentials | yes | yes |
| `.env`, `.pem`, keystore files unreadable | no | yes |
| All non-essential network traffic off (also stops auto-update) | no | yes |
| Web fetch and search ask first | no | yes |
| Bypass-permissions mode disabled | no | yes |

Deny rules cover Claude's file tools and common shell readers, not every program. Read [PRIVACY.md](PRIVACY.md) for what each setting does and cannot do, [docs/security.md](docs/security.md) for installer safety and backups, and [SECURITY.md](SECURITY.md) to report a vulnerability.

## Project status and limitations

- **Version 0.1.0, pre-1.0.** Interfaces and file formats may change; see [CHANGELOG.md](CHANGELOG.md).
- **Instructions, not enforcement.** Routing, handoffs and verification are instructions Claude follows. The tests check the configuration, the resolver and the instruction text; no script can prove that a given session obeyed them. A small number of manual runs showed the expected dispatches, which is not a guarantee.
- **No measured savings.** This project makes no claim about token, cost or speed savings. [`Get-UsageReport.ps1`](docs/usage-report.md) can measure your own transcripts.
- **Optional skills are not bundled.** Agents skip optional skills that are not installed. Superpowers is required and installed separately.
- **Library search is a keyword heuristic.** Confirm a match by reading its description.
- **Platform coverage.** Written Windows-first. CI runs on four shell and OS combinations, but the maintainers' day-to-day testing is on Windows PowerShell 5.1.
- **Native Windows has no command sandbox,** so deny rules cannot cover every program. See [PRIVACY.md](PRIVACY.md).
- **`-WhatIf` on Windows PowerShell 5.1 is verbose and its summary counts are unreliable.** It still writes nothing. Preview by installing into a scratch `-ClaudeDir`.
- **Restore only your own backups.** `Restore-ClaudeConfig.ps1` refuses zips that point outside the managed paths, but a zip that passes can still overwrite your managed files. Do not restore a zip from an untrusted source.

More: [docs/troubleshooting.md](docs/troubleshooting.md).

## Update, roll back, uninstall

- **Update:** `git pull`, then run `install.ps1` again. Unchanged files are upgraded; files you edited are kept and listed.
- **Roll back:** `~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup <zip> -WhatIf`, then again without `-WhatIf`.
- **Uninstall:** `uninstall.ps1` removes only installed files that are unchanged, the marketplace entry and the `CLAUDE.md` import. Privacy settings stay unless you pass `-RemovePrivacy`.

## Project structure

```
install.ps1, uninstall.ps1      installer and uninstaller (no network)
payload/                        everything installed into ~/.claude
  orchestration/                ORCHESTRATOR.md, models.json, skill-map.json
  agents/                       14 core agents
  agent-library/                6 packs, 50 agents, registry, template, tools, attribution
  skills/orchestrate/           the orchestration playbook skill
  tools/                        backup, restore, model resolver, usage report, self-test
templates/                      privacy profiles, starter CLAUDE.md
scripts/Test-Privacy.ps1        repository privacy and secret scan
tests/Run-Tests.ps1             end-to-end tests (fixtures in tests/fixtures)
docs/                           documentation (start at docs/README.md)
.github/                        CI workflow, issue and pull request templates
```

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/development.md](docs/development.md). Ask for help or report a bug: [SUPPORT.md](SUPPORT.md). Report security problems privately, as described in [SECURITY.md](SECURITY.md).

## Documentation

[Documentation index](docs/README.md) · [Getting started](docs/getting-started.md) · [Architecture](docs/architecture.md) · [Agents](docs/agents.md) · [Agent library](docs/agent-library.md) · [Skills](docs/skills.md) · [Model routing](docs/model-routing.md) · [Usage](docs/usage.md) · [Workflows](docs/workflows.md) · [Usage report](docs/usage-report.md) · [Development](docs/development.md) · [Testing](docs/testing.md) · [Releasing](docs/releasing.md) · [Security](docs/security.md) · [Troubleshooting](docs/troubleshooting.md)

## License and credits

[MIT](LICENSE). Some library agents are adapted from MIT-licensed work by wshobson/agents, VoltAgent/awesome-claude-code-subagents, affaan-m/ECC and msitarzewski/agency-agents. The per-pack `SOURCES.md` files and [payload/agent-library/ATTRIBUTION.md](payload/agent-library/ATTRIBUTION.md) record the source path and commit. Superpowers is a separate MIT-licensed project by Jesse Vincent and is not bundled.
