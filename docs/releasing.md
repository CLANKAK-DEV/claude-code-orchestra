# Releasing

This page is the maintainers' checklist. It also states the versioning policy contributors can rely on.

## Versioning policy

The project follows [Semantic Versioning](https://semver.org) (`MAJOR.MINOR.PATCH`), with one caveat for `0.x`:

| Change | Version bump |
|---|---|
| Bug fix, documentation, wording that does not change behaviour | PATCH |
| New agent, new tool, new option, new documented behaviour | MINOR |
| Anything that can break an existing install or workflow: renamed or removed agents, scripts, options, `models.json` or `skill-map.json` fields; changed install layout | MAJOR once the project is `1.0.0` or later. While the version is `0.x`, such changes go in a MINOR release and are called out under **Breaking** in the changelog. |

The first release is `0.1.0`. The project stays in `0.x` until the interfaces (file layout, `models.json` schema, script options) are considered stable. No date or milestone has been committed for `1.0.0`.

## What carries the version number

| File | Field |
|---|---|
| `VERSION` | the whole file; `install.ps1` reads it |
| `payload/agent-library/.claude-plugin/marketplace.json` | `metadata.version` and each plugin's `version` |
| `payload/agent-library/packs/<pack>/.claude-plugin/plugin.json` | `version` (6 packs) |
| `CHANGELOG.md` | the release heading |
| `README.md` | the version in "Project status and limitations" |

Keep them equal.

## Changelog rules

`CHANGELOG.md` has an `Unreleased` section at the top. Every pull request that changes behaviour, adds a feature or fixes a bug adds one line there, written for a user ("Restore tool now rejects ..."), not for a developer. Use these prefixes when relevant: **Breaking**, **Security**. At release time, `Unreleased` becomes the new version's heading with its date and a fresh empty `Unreleased` goes above it.

## Release checklist

Run on an up-to-date `main` with a clean working tree.

1. **CI is green** on `main` for all four jobs.
2. **Run the checks locally:**

   ```powershell
   pwsh -NoProfile -File ./tests/Run-Tests.ps1
   pwsh -NoProfile -File ./scripts/Test-Privacy.ps1
   ```

3. **Review documentation counts and commands** against the implementation ([development.md](development.md#documentation-changes)).
4. **Update the version** in every file listed above, and move the `Unreleased` entries under the new heading in `CHANGELOG.md`.
5. **Commit** the release change on a branch and open a pull request. Merge it after CI passes.
6. **Tag** the merge commit with an annotated tag `vX.Y.Z` and push the tag.
7. **Create a GitHub release** from the tag, using the changelog entries as the notes.
8. **Smoke test the install** from a fresh clone into a scratch folder:

   ```powershell
   git clone <repository-url> release-check
   cd release-check
   pwsh -NoProfile -File ./install.ps1 -ClaudeDir ./scratch-claude -BackupRoot ./scratch-backups
   ```

   Expect the only failing self-test check to be `S01` until Superpowers is installed.

## Hotfixes

For a security fix, follow [SECURITY.md](../SECURITY.md): fix privately, release as a PATCH, and credit the reporter unless they ask otherwise.
