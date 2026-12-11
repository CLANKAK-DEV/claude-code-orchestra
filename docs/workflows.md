# Workflows

Six worked examples of how a task moves between agents. They show the route the orchestrator rules direct, taken from [`ORCHESTRATOR.md`](../payload/orchestration/ORCHESTRATOR.md) and the `orchestrate` playbook (`payload/skills/orchestrate/SKILL.md`). They are illustrations: the exact steps depend on the task, and Claude may take a different route. Models come from the default [`models.json`](../payload/orchestration/models.json).

## 1. A quick question

> "What does `parseConfig` do?"

The request is a question about code, so rule 1 (Classify) applies: Claude reads the file and answers. There is no plan, no agent and no verifier. This is deliberate: delegation has a cost, and small tasks do not need it.

## 2. A bug in a Flutter screen

> "My Flutter screen doesn't refresh after saving."

```mermaid
sequenceDiagram
  participant You
  participant O as Orchestrator
  participant F as flutter-engineer (sonnet)
  participant V as verifier (sonnet)
  You->>O: The screen does not refresh after saving
  O->>O: systematic-debugging: reproduce and locate the cause
  O->>F: Handoff with model sonnet, TDD skill named
  F->>F: Write a failing widget test, then fix
  F-->>O: Files changed, commands and results, risks
  O->>V: Handoff: run flutter analyze and flutter test
  V-->>O: Real command output as evidence
  O-->>You: Report with evidence and anything unverified
```

The dispatch prompt follows the handoff format:

```
Objective: Fix the profile screen not refreshing after save.
Relevant files: lib/profile/profile_screen.dart, test/profile/
Scope and constraints: owns lib/profile/** and test/profile/**; no changes to pubspec.yaml; no commit.
Expected output: changed files, commands run with results, risks, open questions
Completion criteria: flutter analyze and flutter test pass.
Load with the Skill tool: superpowers:test-driven-development, superpowers:systematic-debugging
```

The orchestrator also passes `model: sonnet` on the Agent tool call, because `flutter-engineer` is in the `standard` tier. `flutter-engineer` must show a failing check before its first edit, and `verifier` is a different agent from the one that made the change.

## 3. A full-stack feature

> "Add Google sign-in to the app."

```mermaid
sequenceDiagram
  participant You
  participant O as Orchestrator
  participant A as architect (opus)
  participant FB as firebase-engineer (sonnet)
  participant FL as flutter-engineer (sonnet)
  participant R as code-reviewer (sonnet)
  participant V as verifier (sonnet)
  You->>O: Add Google sign-in
  O->>You: Brainstorm and plan, confirm scope
  O->>A: Define the contract between app and backend
  A-->>O: Read-only design and risks
  O->>FB: Auth configuration and rules, emulator tests
  FB-->>O: Report
  O->>FL: Sign-in screen and state, after the contract is known
  FL-->>O: Report
  O->>R: Review the diff against the plan
  R-->>O: Findings with evidence
  O->>V: Run the real tests
  V-->>O: Evidence
  O-->>You: Report, nothing committed or pushed without your approval
```

Here the agents run one after another because the app depends on the contract. The playbook's team pattern for a full-stack feature is: `architect` defines the contract, then the backend or Firebase agent, then the client agent, then `code-reviewer`, then `verifier`.

## 4. A security review

> "Is the payment flow safe?"

The request goes to the `security` agent, which is in the `heavy` tier, so the dispatch carries `model: opus`. The agent audits the relevant code and reports findings with file and line evidence. If the audit is for CI workflows that call AI agents, the playbook names the optional `agentic-actions-auditor` skill. If the model is unavailable (for example a 429 or "requires usage credits" error), the orchestrator reports it and asks you. It does not silently move a security audit to a cheaper model.

## 5. A specialist from the library

> "My Glance widget stopped updating."

```mermaid
sequenceDiagram
  participant You
  participant O as Orchestrator
  participant S as Find-Agent.ps1
  participant H as lib-writer host (sonnet)
  participant V as verifier (sonnet)
  You->>O: The Glance widget stopped updating
  O->>S: Query: glance widget not updating
  S-->>O: mobile-android glance-widget-specialist, host lib-writer, model sonnet
  O->>H: Agent file as role definition, plus the task and owned paths
  H-->>O: Report
  O->>V: Run the Gradle tests
  V-->>O: Evidence
  O-->>You: Report
```

`glance-widget-specialist` has `write` access, so the host is `lib-writer`. The host's tool list is fixed, and the task names the paths it may edit.

## 6. Two independent problems in parallel

> "Fix the login timeout, and separately fix the typo-ridden README."

The two tasks touch different files and do not depend on each other, so the playbook allows them to run in parallel through Superpowers' `dispatching-parallel-agents`. When two or more agents write code, each gets its own git worktree, and the plan sets the merge order. Read-only investigations can share the working copy. The orchestrator will not send the same question to two agents without a stated reason.

## Reading the result

For substantial work the final report should list the files changed, the commands run with their results, what was not verified, and the remaining risks. The usage report can confirm which agents were dispatched and whether each call named a model: [usage-report.md](usage-report.md).
