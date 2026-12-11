# Contributing

Thanks for helping. This project values **correctness, privacy and evidence** over size: one sharp agent beats ten generic ones.

Useful pages before you start: [docs/development.md](docs/development.md) (repository layout, how to add an agent, a skill mapping or a model route), [docs/testing.md](docs/testing.md) (what the checks cover), and [SUPPORT.md](SUPPORT.md) (questions and bug reports). Report security problems privately, as described in [SECURITY.md](SECURITY.md), never in a public issue.

## Ground rules
- Run the tests before opening a pull request:
  - `pwsh -NoProfile -File ./tests/Run-Tests.ps1`
  - on Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1`
- Shipped scripts must stay **offline**: no web requests, sockets or URLs. `scripts/Test-Privacy.ps1` enforces this.
- Never commit personal data: names, e-mails, home-folder paths, project names or tokens.
- Keep PowerShell scripts compatible with **Windows PowerShell 5.1 and PowerShell 7**. Save them as UTF-8 **with BOM**, and keep them ASCII-only where possible.
- Don't add hooks, telemetry, or dependencies that download code at runtime.

## Adding or changing a library agent
1. Follow `payload/agent-library/TEMPLATE.md` exactly:
   - frontmatter keys `name`, `description` (quoted), `model` and `tools`;
   - the provenance comment;
   - all eight sections.
2. Pick the **access** level and give exactly that level's tools:
   - `read`: Read, Grep, Glob, Skill
   - `run`: adds Bash
   - `write`: adds Edit, Write
3. Make it distinct. If it overlaps a core agent or another library agent, narrow it, and say who to hand off to.
4. If you adapted someone else's work, record the source repository, path, full commit SHA and license in that pack's `SOURCES.md`. Only adapt permissively licensed work.
5. Rebuild the registry with `pwsh -NoProfile -File payload/agent-library/tools/Build-AgentRegistry.ps1`, and commit `registry.json`.
6. Run the tests. With Claude Code installed, also run `claude plugin validate payload/agent-library/packs/<pack>`.

## Changing core agents or the orchestrator
- **Skill map and models:** keep `payload/orchestration/skill-map.json` in sync with each agent's `## Skills` section, and give every new core agent a tier in `payload/orchestration/models.json` plus a matching `model:` in its file. The tests check both.
- **Orchestrator size:** `ORCHESTRATOR.md` loads in every session, so keep it under 12 KB. Put detail in the `orchestrate` skill instead.

## Documentation
- Describe only what the code does, and run every command you document.
- Keep counts consistent across the README and the docs (core agents, library agents and packs, self-test checks).
- Do not add claims about token, cost or speed savings without a measurement and its method.
- Mark planned work as planned.

## Pull requests
1. Branch from `main` and keep the change focused.
2. Add or update tests for behaviour you change.
3. Fill in the pull request template, including the `Tests:` line from `tests/Run-Tests.ps1`.
4. Add a line to the `Unreleased` section of `CHANGELOG.md` for any user-visible change.
5. All four CI jobs must pass.

## Commit style
- Write short, imperative subject lines.
- Describe what changed and how you verified it.

## Conduct
Be respectful and assume good intent. Keep review comments about the code, not the person. Maintainers may close issues or pull requests that are abusive or off topic.
