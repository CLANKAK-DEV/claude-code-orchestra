# Usage

After installing and starting a new session (see [getting-started.md](getting-started.md)), you use Claude Code as before. The orchestrator rules, loaded automatically, decide whether a request needs agents.

## Everyday use

| You say | What the rules direct |
|---|---|
| A question, a file read, or one small edit | Claude answers or edits directly. No agent, no plan. |
| A bug or failing test | Systematic debugging first, then the right engineer agent writes a failing test and fixes it, then `verifier` runs the real commands. |
| A new feature | Brainstorming and a plan first, then agents per layer, then `code-reviewer` and `verifier`. |
| "Is this safe?" or "audit this" | `security` (heavy tier) reviews and reports findings with file and line evidence. |
| Documentation | `docs-writer` (light tier). |

You do not have to name an agent. When you do, Claude treats it as a strong hint:

> Use the code-reviewer agent to review the uncommitted change in this repository.

> Use the security agent to review `auth/` for access-control problems. Read-only.

Some tips that follow from how the system works:

- **Start a new session after installing or editing agents.** Agents, skills and `CLAUDE.md` are read when a session starts.
- **State constraints.** "Read-only", "do not touch `payments/`" and "ask before installing anything" all carry into the handoff.
- **Ask for evidence.** Substantive work should end with commands and their results. If it does not, ask Claude to run the check and quote the output.
- **Nothing outward happens unprompted.** The rules require asking before a commit, push, deploy, release or secret change.

Worked examples with diagrams are in [workflows.md](workflows.md).

## Core agents

Fourteen agents are always available. Their responsibilities, tools, tiers and skills are listed in [agents.md](agents.md). Read-only agents (`architect`, `code-reviewer`, `verifier`, and the `lib-reader` and `lib-runner` hosts) have no edit tools.

## The specialist library

The 50 library agents are not in Claude's agent list. Find one by describing the work, using task words:

```powershell
pwsh -NoProfile -File ~/.claude/agent-library/tools/Find-Agent.ps1 -Query "glance widget not updating" -Top 3
```

It prints the best matches. Example output (from the shipped registry):

```
score id                                      access host       model
----- --                                      ------ ----       -----
32.54 mobile-android:glance-widget-specialist write  lib-writer sonnet
 11.2 flutter:flutter-widget-reviewer         read   lib-reader sonnet
```

| Option | Meaning |
|---|---|
| `-Query` (required) | Task words |
| `-Top <n>` | Number of results (default 5) |
| `-Pack <name>` | Search one pack only |
| `-Json` | Machine-readable output |
| `-Library <path>` | Use a different library folder |

The search is a keyword heuristic, so confirm the match by reading its description. The host column says which core agent runs it, and the access column says what it may do: `read`, `run` (can run commands) or `write` (can edit, only in the paths named in the task).

**One-off use.** Ask Claude to use it: *"Use the glance-widget-specialist from the library to find why my widget does not update."* The orchestrator searches, reads the agent file and dispatches the matching host with the file as the role definition.

**Frequent use in one project.** Enable the whole pack for that project only:

```powershell
pwsh -NoProfile -File ~/.claude/agent-library/tools/Enable-AgentPack.ps1 -Project ./my-app -Pack flutter,firebase-data
```

This writes `enabledPlugins` entries such as `flutter@claude-code-orchestra` into `./my-app/.claude/settings.json`, after copying any existing file to `settings.json.bak-<timestamp>`. Start a new session in that project (or run `/reload-plugins`) to load it. Add `-Disable` to turn packs off again, and `-WhatIf` to preview. Other projects are unaffected. Pack names: `mobile-android`, `flutter`, `firebase-data`, `mobile-release`, `security-privacy`, `qa-testing`. The agents in every pack are listed in [agent-library.md](agent-library.md).

## Model configuration

Edit `~/.claude/orchestration/models.json` to move an agent to another tier or a tier to another model, then check it:

```powershell
pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Validate
pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Agent code-reviewer
```

Allowed values are `opus`, `sonnet` and `haiku`. The installer keeps your edited file on update. Full guide, including what happens when the file is invalid: [model-routing.md](model-routing.md).

## Optional skills

Agents use domain skills when they are installed and skip them otherwise. Skills are instructions Claude follows, so read a skill before installing it. The list and sources are in [skills.md](skills.md). After installing skills, re-run the self-test; check `A09` lists what is still missing.

## Measure what happened

`Get-UsageReport.ps1` reads session transcripts you point it at and reports tokens by model, agent dispatches (and how many named a model), skill use and first-turn size. It runs offline and prints no transcript text. See [usage-report.md](usage-report.md).

## Update, roll back, uninstall

```powershell
git pull                                                   # in your clone
pwsh -NoProfile -File ./install.ps1                        # unchanged files upgrade; files you edited are kept and listed
pwsh -NoProfile -File ~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup <zip from ~/.claude-backups> -WhatIf
pwsh -NoProfile -File ./uninstall.ps1                      # add -RemovePrivacy to also remove the privacy settings it added
```

Details and safety notes: [security.md](security.md#backup-restore-and-uninstall).
