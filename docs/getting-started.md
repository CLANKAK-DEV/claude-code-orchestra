# Getting started

This page takes you from nothing to a first task run through the orchestrator. It assumes you can use a terminal and have used Claude Code at least once.

## 1. Requirements

| Needed | Why | Check |
|---|---|---|
| [Claude Code](https://code.claude.com) | The tool this project configures | `claude --version` |
| PowerShell 5.1 or 7+ | The installer and tools are PowerShell scripts | Windows: `$PSVersionTable.PSVersion` in PowerShell. macOS and Linux: install [PowerShell 7](https://learn.microsoft.com/powershell/scripting/install/installing-powershell), then `pwsh --version` |
| Git | To clone the repository | `git --version` |
| Python 3 (optional) | Only the self-test originality check (L05) uses it; without it that check is skipped | `python --version` |

On Windows, Windows PowerShell 5.1 is built in, so nothing extra is needed.

## 2. Install

```powershell
git clone https://github.com/CLANKAK-DEV/claude-code-orchestra.git
cd claude-code-orchestra
```

**Preview.** `-WhatIf` shows what would be written and writes nothing:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -WhatIf      # Windows PowerShell 5.1
pwsh -NoProfile -File ./install.ps1 -WhatIf                                     # PowerShell 7 on any OS
```

`-ExecutionPolicy Bypass` applies to that one command only. It does not change your system policy.

> **Known issue on Windows PowerShell 5.1:** `-WhatIf` is noisy. It prints a long list of `What if: Retrieve the value for property 'ProviderPath'` lines (one per file hashed), and the summary counts it prints are not reliable: the `uninstall.ps1` preview reports every file as "changed", and the `install.ps1` preview on an existing install can report files as "already current" that differ. The preview still writes nothing. For a trustworthy preview, install into a scratch folder instead (`-ClaudeDir`, below) and inspect it.

**Install.** Choose a privacy profile (the default is `standard`):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Privacy standard
pwsh -NoProfile -File ./install.ps1 -Privacy strict
```

| Installer option | Effect |
|---|---|
| `-Privacy standard\|strict\|none` | Which privacy profile to merge into `settings.json` (see [PRIVACY.md](../PRIVACY.md)) |
| `-Force` | Replace files of yours that differ from ours (the backup still has yours) |
| `-NoBackup` | Skip the backup (not recommended) |
| `-NoTest` | Skip the self-test at the end |
| `-ClaudeDir <path>` | Install somewhere other than `~/.claude` (useful to try it safely) |
| `-BackupRoot <path>` | Where backups go (default `~/.claude-backups`) |
| `-WhatIf` | Preview only |

To try the installer without touching your real configuration, point it at a scratch folder:

```powershell
pwsh -NoProfile -File ./install.ps1 -ClaudeDir ./try-claude -BackupRoot ./try-backups
```

### What the installer does

```mermaid
flowchart TB
  A["install.ps1"] --> B{"Existing ~/.claude?"}
  B -- yes --> C["Back up managed files<br/>to a zip with SHA-256 manifest"]
  B -- no --> D
  C --> D["Copy payload files<br/>(94 files)"]
  D --> E{"File already exists<br/>and differs?"}
  E -- "yes, and not -Force" --> F["Keep yours, list it"]
  E -- "no, or -Force" --> G["Write ours"]
  F --> H["Merge privacy profile and library<br/>marketplace into settings.json"]
  G --> H
  H --> I["Add one marked import line<br/>to CLAUDE.md"]
  I --> J["Rebuild registry.json,<br/>write install manifest"]
  J --> K["Print next steps and run<br/>the self-test"]
```

It makes no network calls. It does not install Superpowers for you; step 3 below does.

## 3. First setup

1. **Install the required process plugin** (once). Superpowers supplies the process skills the orchestrator relies on:

   ```powershell
   claude plugin install superpowers@claude-plugins-official
   ```

2. **Start a new Claude Code session.** Agents, skills and the `CLAUDE.md` import are read when a session starts, so an open session will not see the new setup.

3. **Run the self-test.** It checks the installed files, agents, skills, wiring and privacy settings (up to 31 checks; `S02` only runs once Superpowers is installed):

   ```powershell
   pwsh -NoProfile -File ~/.claude/tools/Test-ClaudeSetup.ps1
   powershell -NoProfile -ExecutionPolicy Bypass -File $HOME\.claude\tools\Test-ClaudeSetup.ps1   # Windows PowerShell 5.1
   ```

   On a fresh install into an empty folder, before Superpowers is installed, the result looks like this (26 passes, 2 warnings, 1 failure):

   | Check | Result | Meaning |
   |---|---|---|
   | `S01` | FAIL | Superpowers is not installed yet. Step 1 fixes it. |
   | `P03` | WARN | Bypass-permissions mode is still allowed. Only the `strict` profile disables it. |
   | `B01` | WARN | No backup exists yet. The installer only backs up an existing `~/.claude`. |
   | `A09` | INFO | Lists optional skills that are not installed. Agents skip them. |

   Each check is explained in [testing.md](testing.md). The exit code is the number of failures.

4. **Check the model routing:**

   ```powershell
   pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Validate
   pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Agent architect
   ```

   The first prints `models.json: OK (14 agents)` when the file is valid. The second prints the tier and model for that agent: `architect` resolves to tier `heavy`, model `opus`. To change a model, see [model-routing.md](model-routing.md).

## 4. Run your first task

Open a **new** Claude Code session in any project folder and ask for something that has a clear specialist. A safe first task is read-only:

> Use the architect agent to compare storing user settings in a JSON file versus SQLite for a small app. Read-only. Give a recommendation in 5 lines.

What you should see:

1. Claude decides this is not a quick question, and delegates to the `architect` agent. Claude Code shows the agent call.
2. The dispatch prompt follows the handoff format: `Objective:`, `Relevant files:`, `Scope and constraints:`, `Expected output:` and `Completion criteria:`, plus a line naming skills to load (or "No skills needed.").
3. The call carries `model: opus`, because `models.json` puts `architect` in the `heavy` tier.
4. The agent answers without editing files, and Claude reports the result.

Whether Claude follows these rules in a given session depends on the model, because they are instructions. If something differs, see [troubleshooting.md](troubleshooting.md).

### Check what actually happened

The offline usage report reads the session transcripts and shows which agents were dispatched and whether each dispatch named a model. Claude Code keeps transcripts in a `projects` folder under its configuration directory, one folder per project:

```powershell
pwsh -NoProfile -File ~/.claude/tools/Get-UsageReport.ps1 -Path ~/.claude/projects/<your-project-folder>
```

In the output, look at the agent dispatch counts and the line showing how many dispatches had an explicit model. Details and limits: [usage-report.md](usage-report.md).

## 5. Understand the output

For substantial work, the orchestrator's final report should contain: the files changed, the commands run with their results, what was not verified, and open risks. If a report claims success without quoting a command result, treat it as unverified and ask Claude to run the check.

## 6. Where to go next

- Everyday use and the library: [usage.md](usage.md)
- How tasks move between agents: [workflows.md](workflows.md)
- Why it is built this way: [architecture.md](architecture.md)
- Something wrong: [troubleshooting.md](troubleshooting.md)
- To remove it: run `uninstall.ps1` (see [security.md](security.md#backup-restore-and-uninstall))
