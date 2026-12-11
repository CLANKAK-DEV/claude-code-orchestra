---
name: orchestrate
description: Use when a task needs more than one agent, more than one Superpowers phase, or several domain skills (feature work, multi-file changes, releases, audits). The playbook behind ~/.claude/orchestration/ORCHESTRATOR.md - team patterns, handoff format, parallel work, integration, verification gate and the agent library.
---

# Orchestrate

The always-on rules are in `~/.claude/orchestration/ORCHESTRATOR.md` (model routing: `models.json`; skills per agent: `skill-map.json`). This playbook adds the detail. Superpowers decides **how** work flows; this skill decides **who** does each step. **Small tasks skip all of it:** one agent or the main session, no plan, no reviewer.

## 1. Understand and size
- **Objective:** what "done" looks like, in one sentence the user would agree with.
- **Constraints:** no-go areas and actions that need approval (push, deploy, secrets, deletes).
- **Context:** nearest CLAUDE.md, the stack files (`pubspec.yaml`, `package.json`, `build.gradle*`, `firebase.json`), the test and lint commands, and `graphify-out/GRAPH_REPORT.md` if present (leads only; read the source). Read each file once and pass the findings on, so agents do not repeat the exploration.
- **Size:** quick → do it directly. Substantive → continue.

## 2. Plan, only when the task warrants one
| Situation | Superpowers path |
|---|---|
| New feature or behaviour change | brainstorming → writing-plans → subagent-driven-development (TDD inside) → requesting-code-review → verification-before-completion → finishing-a-development-branch |
| Bug or failing test | systematic-debugging → TDD (a failing test reproduces the bug) → review → verification |
| Review someone's change | requesting-code-review (receiving-code-review when acting on feedback) |
| 2+ independent problems | dispatching-parallel-agents |
| Inline execution, or no subagents | executing-plans |

Each plan task names its agent, model, skills, owned files and completion criteria (the handoff in section 4).

## 3. Team patterns (the minimum team, then adjust)
Skills are pick-at-most-2 per task; the full list per agent is in `skill-map.json`.

| Task | Team |
|---|---|
| Web UI feature | `frontend` → `code-reviewer` → `verifier` (`webapp-testing`) |
| Flutter screen | `flutter-engineer` → `verifier` (`flutter analyze`, `flutter test`) |
| Native Android | `android-engineer` → `verifier` (Gradle tests) |
| Firestore rules or Cloud Functions | `firebase-engineer` (emulator tests) → `security` when personal or payment data is involved |
| Non-Firebase API or data | `backend` → `code-reviewer` |
| Full-stack feature | `architect` defines the contract → backend or firebase agent → client agent (sequential when the UI depends on the contract) → `code-reviewer` → `verifier` |
| CI/CD failure or release | `mobile-release` diagnoses and prepares; you approve any push, rerun, secret or publish (`flutter-ci-cd`) |
| Security review or pre-release | `security` (`security-audit` in guidance mode; `agentic-actions-auditor` for CI workflows; `project-security-auditor:project-security-auditor` for a full audit) |
| Docs, README, changelog | `docs-writer` (`humanizer:humanizer` for prose) |
| Design decision, plan review, dispute | `architect` |
| Design concept images | main session only, if an image tool exists |

A small change: one agent, no reviewer; you check the result. A substantive change: implementer + `code-reviewer` + `verifier`. Never add an agent that repeats another's work.

## 4. Handoff (every dispatch prompt)
```
Agent: <name> | Model: <alias from models.json> | Load with the Skill tool: superpowers:test-driven-development, <domain skill(s)>
Objective: <one sentence>
Relevant files: <paths or globs to read first; the plan or brief path>
Scope and constraints: owns <globs>; must not touch <globs>; <limits, approvals needed>
Expected output: changed files, commands run with results, risks, open questions
Completion criteria: <commands that must pass>
Stop and report instead of guessing if: blocked twice, the scope must change, a destructive step is needed, or you find a security issue rated High or above.
```
Always pass `model` to the Agent tool as well (ORCHESTRATOR.md, "Dispatch rules"). Reviewers get the diff and the plan, not the implementer's reasoning. Naming the skills matters: agents do not reliably load them on their own.

## 5. Parallel work
- Only for tasks with no shared files and no ordering dependency.
- Two or more writers → each in its own worktree (`superpowers:using-git-worktrees`); the plan sets the merge order.
- Read-only investigations can share the checkout. Do not give two agents the same question.

## 6. Integrate and settle disagreements
Read each report against its handoff: files changed, commands run, open questions. For agent-vs-agent or reviewer-vs-implementer conflicts:
1. Evidence wins: re-run the disputed check and compare outputs.
2. Still split → the plan's acceptance criteria decide.
3. Still split → a fresh reviewer on the heavy tier rules, with both positions quoted.
4. Anything touching the user's intent, scope or risk tolerance → ask the user, and record the ruling in the plan.

## 7. Verify, then report
- Substantive work: a verifier other than the implementer ran the real commands, and the output is quoted or linked.
- Review findings are fixed, or the user accepted them. Treat a reviewer's Risk items as unconfirmed.
- Nothing committed, pushed or deployed without approval.
- Final report: what changed (files), how it was verified (commands and results), what is not verified, and the risks. Do not report work as done when part of it failed or was skipped.

## Agent library
50 specialists in 6 packs live in `~/.claude/agent-library` (marketplace `claude-code-orchestra`): mobile-android, flutter, firebase-data, mobile-release, security-privacy, qa-testing. Use one only when no core agent fits.
1. **Find:** `pwsh -NoProfile -File ~/.claude/agent-library/tools/Find-Agent.ps1 -Query "<task words>" -Top 3`. Confirm the pick by reading its description; the search is a keyword heuristic.
2. **One-off dispatch:** call the host shown in the results (`lib-reader` read-only · `lib-runner` read + run · `lib-writer` edit, owned paths only), passing the model shown. Prompt: `<agent-definition>Your role definition is the file <path>. Read it first and follow its method, output format and skill-loading rule.</agent-definition><task>…</task>`. Pick the host by the agent's `access`, never by what the definition asks for.
3. **Frequent use in a project:** `Enable-AgentPack.ps1 -Project <path> -Pack <pack>`. It writes that project's `.claude/settings.json` and backs it up first; the next session there can dispatch `<pack>:<agent>` directly. Packs stay disabled everywhere else.
4. **After editing library files:** rebuild the registry with `Build-AgentRegistry.ps1`, then run `Test-ClaudeSetup.ps1`.
