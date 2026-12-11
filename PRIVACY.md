# Privacy

## Short version
- **No network calls.** This project's scripts never make one. The installer, tests, backup, restore, search and registry tools all work offline. CI fails if a network API or URL appears in any shipped script.
- **Claude Code itself still talks to its model provider.** Your prompts, and anything Claude reads or produces in the session, are sent to the model provider. No setting turns that off. What the provider does with it is covered by its own terms and data-usage policy, not by this project.
- **Everything else is turned off or blocked where Claude Code allows it.** The settings that do this are listed below.

## What the privacy profiles change
They are written into `~/.claude/settings.json`. The installer only **adds**; it never removes your own rules.

### standard (default)
| Setting | Effect |
|---|---|
| `DISABLE_TELEMETRY=1` | No usage metrics. This also stops feature-flag fetching, which some features (e.g. Remote Control) rely on. |
| `DISABLE_ERROR_REPORTING=1` | No error reports. |
| `DISABLE_FEEDBACK_COMMAND=1` | Disables `/feedback` and `/bug`, which would upload the conversation. |
| `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1` | No session surveys. |
| `permissions.deny` `Read(...)` rules | Claude's file tools cannot read these locations. |

**Browser data** (profiles, cookies, history, saved passwords):
- **Windows:** Chrome, Chromium, Edge, Brave, Vivaldi, Firefox, Opera.
- **macOS:** Chrome, Chromium, Edge, Brave, Firefox, Safari, Cookies.
- **Linux:** Chrome, Chromium, Edge, Brave, Firefox.

**OS secret stores:**
- **Windows:** `Credentials` and `Protect`.
- **macOS:** `Keychains`.
- **Linux:** `keyrings`.

**Keys and credentials:** `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.azure`, `~/.config/gcloud`, `~/.kube`, `~/.docker/config.json`, `~/.netrc`, `~/.git-credentials`, `~/.npmrc`, `~/.pypirc`, and Claude Code's own `~/.claude/.credentials.json`.

### strict
Everything in standard, plus:

| Setting | Effect |
|---|---|
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` | Turns off all non-essential traffic, including auto-updates, release notes and feature flags. Update manually with `claude update`. |
| Deny `**/.env`, `**/.env.*`, `*.pem`, `*.p12`, `*.pfx`, `*.keystore`, `*.jks` | Secrets in projects stay unreadable to Claude's file tools. |
| Ask before `WebFetch` / `WebSearch` | Nothing is fetched or searched without your approval, so data cannot leave inside a URL silently. |
| `disableBypassPermissionsMode: "disable"` | Bypass mode, which skips every permission prompt, cannot be turned on. |

### none
Installs agents and tools only.

## What these settings cannot do (read this)
- **Shell commands.** Deny rules apply to Claude's file tools, and Claude Code also applies them to shell commands it recognises, such as `cat`, `head` and `tail`. A different program run from the shell, or a script, is **not** covered.
  - **macOS, Linux, WSL2:** enable Claude Code's sandbox (`sandbox.enabled`, with `sandbox.filesystem.denyRead` and network allow lists) for enforcement at the operating-system level.
  - **Native Windows:** there is no sandbox, so keep permission prompts on and read commands before approving them.
- **Paths with spaces.** Rules such as the macOS `Application Support` paths follow the documented syntax, but are not yet verified end to end. Please report a rule that does not block as expected.
- **Other tools.** MCP servers, browser extensions and plugins you install yourself have their own network behaviour. Check them before installing. This project installs none.
- **Third-party skills.** Some optional skills named in `docs/skills.md` may suggest installing tools or calling services. The orchestrator rules require Claude to ask before any download or install.

## How the project checks itself
- **On every push,** `scripts/Test-Privacy.ps1` fails the build when it finds:
  - network APIs or URLs in shipped scripts;
  - a shipped `hooks` key;
  - known secret and token formats;
  - e-mail addresses;
  - home-folder paths with real user names.
- **Private denylist (for maintainers).** Put your name, e-mail and project names in `~/.config/claude-code-orchestra/denylist.txt`, one per line. The scan checks that none of them appears in the repository. The file stays on your machine, and its contents are never printed.
- **Installed settings.** `~/.claude/tools/Test-ClaudeSetup.ps1` checks P01–P04 on the installed settings. It fails if a deny rule is missing or telemetry was turned back on, and warns about bypass mode and unreviewed hooks.
