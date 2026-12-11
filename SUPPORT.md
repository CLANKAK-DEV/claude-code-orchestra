# Support

## Before you ask

1. Read [docs/troubleshooting.md](docs/troubleshooting.md). It covers the most common installation and runtime problems.
2. Run the self-test and keep its output: `pwsh -NoProfile -File ~/.claude/tools/Test-ClaudeSetup.ps1`
3. Check whether the question is answered in the [documentation index](docs/README.md).

## Report a bug

Open an issue with the **Bug report** template. Include:

- what happened, what you expected, and the steps to reproduce;
- your OS, your PowerShell version (`$PSVersionTable.PSVersion`), your Claude Code version (`claude --version`) and your privacy profile;
- the self-test output.

Remove anything personal before pasting: names, e-mail addresses, home-folder paths, project names, tokens.

## Ask for a new library agent

Use the **Agent request** template. Say what job it does, why no existing agent covers it, and which access it needs (`read`, `run` or `write`). A request that overlaps an existing agent is more likely to become an improvement to that agent.

## Report a security problem

Do **not** open a public issue. Follow [SECURITY.md](SECURITY.md) and use GitHub's private reporting.

## What to expect

This is a small open-source project. Issues are handled on a best-effort basis, and no response time is guaranteed for non-security reports. Security reports get an acknowledgement within 7 days, as stated in [SECURITY.md](SECURITY.md).

## Contribute a fix

See [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/development.md](docs/development.md).
