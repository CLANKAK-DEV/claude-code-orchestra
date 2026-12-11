# Troubleshooting

**"running scripts is disabled on this system" (Windows)**
Run the script with `powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1`. This applies to that one command only and doesn't change your system policy.

**New agents don't show up, or an edited agent behaves the old way**
Agents load once, when a session starts. Start a new Claude Code session.

**`Agent type 'x' not found`**
Same cause: start a new session after installing.

**S01 fails: Superpowers not installed**
Run `claude plugin install superpowers@claude-plugins-official`, then start a new session.

**A dispatch fails with HTTP 429 / "requires usage credits" / model not available**
The orchestrator reports it and asks; it does not silently move a security audit or critical review to a lower tier. To use a different model, change the tier in `~/.claude/orchestration/models.json`. To see what is wrong with the file, run `pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Validate`.

**The self-test shows `S01` FAIL, `P03` WARN or `B01` WARN right after installing**
These are expected on a first install. `S01` means Superpowers is not installed yet: run `claude plugin install superpowers@claude-plugins-official` and start a new session. `P03` warns that bypass-permissions mode is still allowed; only the `strict` profile disables it. `B01` warns that no backup exists yet, which is normal when you installed into an empty folder. `A09` is information only. Each check is described in [testing.md](testing.md).

**`install.ps1 -WhatIf` or `uninstall.ps1 -WhatIf` prints hundreds of `What if` lines, or its summary looks wrong**
This is a known issue in Windows PowerShell 5.1: the file-hashing step is intercepted by `-WhatIf`, so the preview is verbose and its counts are unreliable (the uninstall preview reports every file as changed). The preview still writes nothing. For a trustworthy preview, run the installer into a scratch folder: `install.ps1 -ClaudeDir ./try-claude -BackupRoot ./try-backups`.

**Claude does not use an agent for my request**
Several reasons are normal:
- Small tasks (a question, a read, one small edit) are done directly by design.
- The setup loads at session start. Start a new session, and check that `~/.claude/CLAUDE.md` contains the `claude-code-orchestra` import block (self-test `R01`).
- The rules are instructions. If you want a specific agent, name it: "Use the code-reviewer agent to review my uncommitted changes."
- To see what was dispatched and on which model, run the [usage report](usage-report.md) on your project's transcripts.

**A dispatch did not carry the model I expected**
Run `Resolve-AgentModel.ps1 -Validate` and `-Agent <name>` to see what `models.json` resolves to. The orchestrator is instructed to pass that model on every dispatch; the usage report shows how many dispatches named a model. If `models.json` is invalid, the orchestrator falls back to the agent file's `model:` (see [model-routing.md](model-routing.md)).

**A library pack's agents are not available in my project**
Enable the pack for that project with `Enable-AgentPack.ps1 -Project <path> -Pack <pack>`, then start a new session there or run `/reload-plugins`. Without it, the orchestrator can still run a specialist through a host agent after searching with `Find-Agent.ps1`.

**`claude was not found` or `Python was not found` warnings from the installer**
The installer still installs the files. Install Claude Code to use them. Python is optional: without it only the originality check `L05` is skipped.

**The installer kept one of my files**
You already had a file with the same name but different content, for example your own `agents/backend.md`. Rename yours, or re-run with `-Force`. The backup in `~/.claude-backups` keeps your version.

**The library search returns nothing**
Use task words ("room migration crash", "flaky playwright test"). If nothing fits, a core agent or the main session is the right choice.

**Garbled characters or broken regexes in Windows PowerShell 5.1**
Scripts must be saved as UTF-8 **with BOM**. Windows PowerShell 5.1 reads BOM-less files as ANSI.

**`bash` opens WSL instead of Git Bash (Windows)**
From PowerShell, `bash` may resolve to WSL. Run bash snippets through Claude Code's Bash tool (Git Bash) or Git Bash directly.

**Roll everything back**
```powershell
pwsh -NoProfile -File ~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup <zip from ~/.claude-backups> -WhatIf
```
Then run it again without `-WhatIf`.
