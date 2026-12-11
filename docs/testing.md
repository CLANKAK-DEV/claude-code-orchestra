# Testing

## 1. Setup self-test: `~/.claude/tools/Test-ClaudeSetup.ps1`
- **What it checks:** the installed setup on your machine, using up to 31 checks (`S02` runs only once Superpowers is installed, so a run before that shows 30).
- **Cost:** offline and free.
- **Exit code:** the number of FAILs.
- **`-Ci`:** skips checks that need a real Claude Code install.

| ID | Check | Fails when |
|---|---|---|
| O01 | Payload installed | an installed file is missing |
| O02 | Payload unmodified | (warning) you changed an installed file |
| S01–S02 | Superpowers | not installed or enabled, or a required skill is missing |
| A01 | Agent files valid | broken frontmatter, a duplicate name or an unknown model |
| A02 | Core agents present | one of the 14 is missing |
| A03 | Skill tool | an agent cannot load skills |
| A04 | Contract | a required section is missing |
| A05 | Read-only | a read-only agent has Edit or Write |
| A06 | Agent-file model | an agent file's `model:` differs from models.json (warning only; dispatch passes the models.json model) |
| M01 | models.json valid | the file is missing, not JSON, or has an unsupported model, tier or agent entry |
| M02 | Tiers | a core agent has no tier in models.json |
| M03 | Fallback model | a core agent file has no opus/sonnet/haiku `model:` (warning) |
| A07 | Skill map | an agent's Skills section differs from skill-map.json |
| A08 | Required skills | a Superpowers skill an agent names is missing |
| A09 | Optional skills | (info) lists optional skills not installed |
| A10 | Context budget | (warning) agent descriptions exceed about 2.2k tokens |
| R01 | Orchestrator wiring | CLAUDE.md doesn't import it exactly once, or it exceeds 12 KB |
| P01 | Privacy deny rules | a rule from your profile is missing |
| P02 | Telemetry off | a privacy env var was removed or changed |
| P03 | Bypass mode | it fails if the warning dialog is skipped, and warns if bypass is allowed |
| P04 | Hooks | (warning) user settings contain hooks to review |
| L01 | Library packs | the marketplace or a pack is malformed |
| L02 | Library template | an agent breaks the template, for example unquoted descriptions or tools that don't match its access |
| L03 | Library skills | a required skill is missing |
| L04 | Registry | registry.json is out of date |
| L05 | Originality | two agents are 60% or more identical |
| L06 | Attribution | an adapted agent has no source and commit recorded |
| L07 | Marketplace | the library is not registered in settings |
| V01 | Official validator | `claude plugin validate` rejects the marketplace, a pack or a core agent |
| B01 | Backups | (warning) there is no backup |

## 2. End-to-end tests: `tests/Run-Tests.ps1`
They run in a throwaway folder and never touch your real `~/.claude`. The script prints one `PASS` or `FAIL` line per assertion (about 160) and ends with `Tests: N passed, M failed`. The exit code is the number of failures. It covers:
- the privacy scan and registry sync;
- an install over an existing setup, keeping your agents, settings keys and CLAUDE.md text;
- a forced install, then a clean self-test;
- an idempotent re-install;
- fault detection: a read-only agent given Edit, telemetry turned back on, a modified file;
- an uninstall that keeps user-modified files, unrelated files and privacy settings;
- model routing: the mapping of all 14 agents, the resolver, missing and invalid `models.json`, and that the orchestration text requires an explicit model;
- the usage report, using synthetic transcripts in `tests/fixtures/` (token totals, cache accounting, dispatch and skill counts, missing prices, edge cases, JSON export);
- the instruction files: the `code-reviewer` output format, the handoff labels in `ORCHESTRATOR.md`, no contradictory routing rules, and that every tool the instructions name exists.

The suite does not cover:
- **Model behaviour.** No script can prove that a Claude session followed the orchestrator rules. The tests check the files, the resolver and the wording of the instructions.
- **Every kind of malformed backup.** The restore and uninstall tests cover path traversal (`..`, absolute paths, entries outside the managed set), not other corruption such as a truncated zip.
- **Windows PowerShell 5.1 `-WhatIf` summaries**, which are known to be unreliable (see [troubleshooting.md](troubleshooting.md)).

## 3. Privacy scan: `scripts/Test-Privacy.ps1`
It fails on:
- network APIs or URLs in shipped scripts;
- a shipped `hooks` key;
- secret and token formats;
- e-mail addresses and home-folder paths with real user names;
- any term from your private `~/.config/claude-code-orchestra/denylist.txt`.

## CI
`.github/workflows/ci.yml` is the only workflow.

| Item | Value |
|---|---|
| Triggers | A push to `main`, and every pull request |
| Matrix | Windows PowerShell 5.1 (`powershell`), and PowerShell 7 (`pwsh`) on Windows, Ubuntu and macOS: four jobs |
| Steps | Checkout, `scripts/Test-Privacy.ps1`, then `tests/Run-Tests.ps1` |
| Permissions | `contents: read` only; no secrets are used |
| Pinning | The checkout action is pinned to a commit SHA; Dependabot checks GitHub Actions monthly (`.github/dependabot.yml`) |
| Limits | 15-minute timeout per job; a newer run on the same ref cancels an older one |

A change is ready to merge when all four jobs are green. CI cannot read your private denylist, so the personal-term check only runs on a maintainer's machine.

## Live behaviour
Static checks cannot prove an agent behaves well. Before the first release, the maintainers ran the core agents by hand on throwaway repositories with planted bugs, looking for the right verdicts, skills loaded through the Skill tool, and no edits outside scope. That was a one-time manual check: it is not part of the test suite, and this repository does not contain a record of it. Treat it as a smoke test, not a guarantee.

To check a new or changed agent yourself, create a small git repository with a known bug, dispatch the agent in a **new** session, and inspect its transcript and `git status`. The [usage report](usage-report.md) shows which agents were dispatched and whether each call named a model.
