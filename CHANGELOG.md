# Changelog

## Unreleased
- Security: `Restore-ClaudeConfig.ps1` no longer trusts the backup zip. Zip entries and manifest paths are checked against a fixed list of managed names before extraction, and a path with `..`, an absolute path or an unlisted name makes it refuse. Previously a crafted zip could make restore delete files outside the managed set, including credentials and history. `uninstall.ps1` now skips manifest entries that leave the Claude folder. New tests cover both.
- Documentation: rewritten README, a documentation index, and new guides for getting started, usage, workflows (with Mermaid diagrams), development, releasing and security; `SUPPORT.md` added; architecture, testing, model routing and troubleshooting pages corrected and extended. Known issue documented: `-WhatIf` output is verbose and its summary counts are unreliable on Windows PowerShell 5.1.
- `ORCHESTRATOR.md` now carries the five handoff labels (`Objective:`, `Relevant files:`, `Scope and constraints:`, `Expected output:`, `Completion criteria:`) and the skill-naming line itself, so single dispatches follow the format without loading the playbook.
- Issue and pull request templates corrected and extended (PowerShell version command, changelog and docs checks).
- Offline usage report: `Get-UsageReport.ps1` (measured tokens by model with cache kept separate, dispatch and skill counts, first-turn usage, JSON export), `prices.example.json` with no prices, `docs/usage-report.md`, synthetic fixtures and about 60 tests. Cost is "not configured" unless you supply prices.
- Code-reviewer rewritten (Critical to Informational severities, Confirmed vs Risk, structured findings), `ORCHESTRATOR.md` shortened, playbook gains a compact handoff format, 31 instruction tests.
- Central model routing: `orchestration/models.json` (heavy, standard, light tiers), `Resolve-AgentModel.ps1`, setup checks M01 to M03 and 51 new tests. Every dispatch passes an explicit model. `architect` and `security` move from `fable` to `opus`; `fable` is no longer used.

## 0.1.0: first release
- Orchestrator protocol (`ORCHESTRATOR.md`) and `orchestrate` playbook skill.
- 14 core agents with scopes, contracts, verification and escalation rules, plus mandatory skill loading.
- Agent library: 50 specialists in 6 packs, with a search tool, host-agent dispatch and per-project enabling. 29 agents are adapted from MIT sources with attribution; 21 are new.
- Privacy profiles: standard, strict and none.
- Installer that makes no network calls, backs up first and merges settings. Uninstaller that keeps user changes.
- Backup and restore tools with SHA-256 manifests.
- Setup self-test (28 checks), a repository privacy scan, and end-to-end tests.
- CI on Windows PowerShell 5.1, plus PowerShell 7 on Windows, macOS and Linux.
