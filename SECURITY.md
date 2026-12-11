# Security policy

## Reporting a vulnerability
Please **do not open a public issue** for security problems. Use GitHub's private reporting instead: **Security → Report a vulnerability** on this repository.

Include:
- what is affected (file, script, agent or setting);
- how to reproduce it;
- what an attacker could do with it.

You will get an acknowledgement within 7 days. Fixes are released as a patch version, with credit unless you ask otherwise.

## In scope
- The installer, uninstaller and tools writing outside `~/.claude`, deleting user files, or weakening existing settings.
- Any path by which this project sends data off the machine.
- Privacy deny rules that do not block what PRIVACY.md says they block.
- Agent or orchestrator instructions that lead Claude to run destructive, outward-facing or credential-handling actions without asking.
- Prompt-injection weaknesses in how library agent definitions are passed to host agents.

## Out of scope
- How Claude Code itself or the model provider handles data. Report that to Anthropic.
- Third-party skills, plugins or MCP servers you install yourself.

## Design rules this project follows
- **No network:** the scripts make no network calls, and CI enforces it.
- **No hooks:** none ship. Hooks run code on every tool call, so users should add their own deliberately.
- **Backups:** the installer backs up before changing anything, and never overwrites user files without `-Force`.
- **Read-only roles:** they have no Edit or Write tools. Library agents run inside a host whose tool envelope cannot be widened by the agent text.
- **Pinned CI:** actions are pinned to commit SHAs, permissions are read-only, and no secrets are used.
