# Security and privacy

This page explains how the project protects your machine and data, what it cannot do, and how to report a problem. For the exact settings in each privacy profile, read [PRIVACY.md](../PRIVACY.md). To report a vulnerability, read [SECURITY.md](../SECURITY.md).

## Privacy model

Claude Code sends your prompts, and everything Claude reads or produces in a session, to the model provider. No setting in this project changes that. What the project controls is everything else:

- **Its own scripts never use the network.** The installer, uninstaller, backup, restore, resolver, library search and usage report make no web requests. CI fails if a shipped script contains a network API or URL.
- **No hooks and no telemetry.** Nothing in the project runs code on every tool call, and nothing reports usage anywhere.
- **Claude Code's own telemetry is turned off** by the `standard` and `strict` privacy profiles (telemetry, error reporting, `/feedback` uploads and surveys), where Claude Code supports the setting.
- **Claude's file tools are blocked from sensitive locations** by deny rules in `settings.json`: browser profiles, OS credential stores, SSH, GPG and cloud credentials, and similar.

| Profile | Adds |
|---|---|
| `standard` (default) | The settings above |
| `strict` | Also blocks `.env`, `.pem`, `.p12`, `.pfx`, keystore files; turns off all non-essential traffic (which also stops auto-updates); asks before web fetch or search; disables bypass-permissions mode |
| `none` | Installs agents and tools only; leaves your privacy settings alone |

The installer only adds rules and settings. It never removes yours.

## Secret handling

- **In the orchestrator rules:** Claude must never read browser profiles, password stores, SSH keys or credential files, must never send personal data or file contents to any service other than the model provider already in use, and must print a secret only as its type, length and last 4 characters.
- **In the privacy profiles:** the deny rules above. `strict` adds environment and key files.
- **In this repository:** `scripts/Test-Privacy.ps1` scans for known secret and token formats, e-mail addresses and home-folder paths with real user names. A maintainer can add a private denylist of names and project terms outside the repository, which the scan also checks without printing it.
- **For your own projects:** keep secrets in environment variables or a secret manager, not in tracked files. The `security-privacy` pack includes a `secrets-scanner` specialist.

## Installer safety

| Property | How |
|---|---|
| Preview before changing | `-WhatIf` (see the known issue below) |
| Backup first | If `~/.claude` exists, the managed files are zipped with a SHA-256 manifest to `~/.claude-backups` before anything is written |
| Never overwrites your edits | A file whose content differs from ours is kept and listed, unless you pass `-Force`. Even then the backup holds yours |
| Merges, never removes | `settings.json` gets the marketplace entry and your chosen privacy profile added; `CLAUDE.md` gets one import block between marker comments |
| No network | The installer makes no calls. Superpowers is installed by you, with a command it prints |
| Records what it wrote | `orchestra/install-manifest.json` holds each file's SHA-256, which the uninstaller and the self-test use |
| Verifies itself | The self-test (`Test-ClaudeSetup.ps1`) runs at the end unless `-NoTest` is given |

The end-to-end tests cover a fresh install, an install over existing files, a forced install, an idempotent re-install, fault detection and a clean uninstall. They run in throwaway folders.

## Backup, restore and uninstall

**Backup.** `Backup-ClaudeConfig.ps1` writes a timestamped zip to `~/.claude-backups` (or `-BackupRoot`). It contains `agents`, `skills`, `orchestration`, `agent-library`, `tools`, `orchestra`, `CLAUDE.md`, `settings.json` and `settings.local.json`, plus a `manifest.json` with the SHA-256 of every file. It never includes `.credentials.json`, and skips `__pycache__`, `test-results` and `node_modules`. It does **not** back up your session transcripts, `projects`, history or other files in `~/.claude`.

**Restore.** `Restore-ClaudeConfig.ps1` verifies every file in the zip against its manifest, takes a "pre-restore" backup of the current state, replaces the managed paths, and re-verifies. Always preview first:

```powershell
pwsh -NoProfile -File ~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup <zip> -WhatIf
pwsh -NoProfile -File ~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup <zip>
```

`-RemoveNew` also removes managed paths that did not exist when the backup was made.

A backup zip is treated as untrusted input. Before extracting anything, the restore tool checks every zip entry and every manifest path against a fixed list of managed names (`agents`, `skills`, `orchestration`, `agent-library`, `tools`, `orchestra`, `CLAUDE.md`, `settings.json`, `settings.local.json`). Paths with `..`, a drive letter or a leading separator, and anything outside that list, make it stop with "refusing to restore" before it changes a file. A manifest cannot add paths to the list. Still, **restore only backups you made yourself**: a zip that passes these checks can replace your managed files with whatever it contains.

**Uninstall.** `uninstall.ps1` backs up first, then deletes only installed files whose content still matches the recorded hash. Files you changed are kept and listed. It removes the marketplace entry and the `CLAUDE.md` import block. Privacy settings stay unless you pass `-RemovePrivacy`, because they only protect you.

## Security limitations

Read these before relying on the protections:

- **Instructions are not enforcement.** The orchestrator's safety rules (ask before commit, push, deploy or secret changes; treat fetched text as data) are instructions to Claude. They reduce risk but a given session may not follow them.
- **Deny rules do not cover every program.** They apply to Claude's file tools and to shell commands Claude Code recognises, such as `cat` and `head`. A different program or script run from the shell is not covered. Native Windows has no command sandbox; on macOS, Linux and WSL2 you can enable Claude Code's sandbox for enforcement at the OS level. See [PRIVACY.md](../PRIVACY.md).
- **Bypass-permissions mode stays allowed under `standard`.** Only `strict` disables it. The self-test warns (P03) when it is allowed.
- **Read-only agents are limited by tools, not always by behaviour.** An agent with no `Edit` or `Write` cannot edit. An agent that has `Bash` (such as `verifier`) is told not to modify files, and that is an instruction.
- **Host agents.** A library specialist runs inside `lib-reader`, `lib-runner` or `lib-writer`. The host's tool list is fixed and an agent definition cannot widen it, but a definition is still text Claude follows, so use only library agents you trust.
- **Third-party skills and plugins** (Superpowers, optional domain skills, MCP servers) are outside this project. Read a skill before installing it. The orchestrator rules require asking before any download or install.
- **The marketplace is a local directory** registered in `settings.json`. Nothing is fetched.
- **`-WhatIf` on Windows PowerShell 5.1 is unreliable.** It prints many extra lines and its summary counts can be wrong, for example `uninstall.ps1 -WhatIf` reports every file as changed. It still writes nothing. Preview by installing into a scratch `-ClaudeDir` instead.
- **Settings files are re-serialised.** The installer and `Enable-AgentPack.ps1` rewrite JSON with PowerShell's serialiser, which can change formatting. Both keep a backup first.
- **Paths with spaces in some deny rules** (for example macOS `Application Support`) follow the documented syntax but are not verified end to end.

## Reporting vulnerabilities

Do not open a public issue. Use GitHub's private reporting: **Security → Report a vulnerability** on the repository. Include what is affected, how to reproduce it, and what an attacker could do. The policy, scope and response times are in [SECURITY.md](../SECURITY.md).
