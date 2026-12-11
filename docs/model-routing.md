# Model routing

One file decides which model each agent runs on: `~/.claude/orchestration/models.json` (source: `payload/orchestration/models.json`).

```json
{
  "tiers": { "heavy": "opus", "standard": "sonnet", "light": "haiku" },
  "defaultTier": "standard",
  "agents": { "architect": "heavy", "security": "heavy", "backend": "standard", "docs-writer": "light" }
}
```

(The shipped file lists all 14 core agents.)

## How it works
1. The orchestrator reads `models.json` once, before the first dispatch of a session.
2. For each dispatch it finds the agent's tier, then passes that tier's alias as the `model` of the Agent tool call.
3. An agent that is not listed, such as `general-purpose`, uses `defaultTier`. `general-purpose` is only for work no core agent fits, and the orchestrator says why.
4. A dispatch never leaves `model` out and never inherits the main session's model.

```mermaid
flowchart TB
  D["Orchestrator is about to dispatch an agent"] --> A{"models.json is valid?"}
  A -- no --> FB["Say so in one line, then use the model:<br/>in the agent's own file,<br/>or sonnet for general-purpose"]
  A -- yes --> B{"Agent listed under agents?"}
  B -- yes --> T["Use the agent's tier"]
  B -- "no, e.g. general-purpose" --> DT["Use defaultTier"]
  T --> AL["Tier to alias:<br/>heavy opus, standard sonnet, light haiku"]
  DT --> AL
  AL --> P["Pass the alias as the Agent tool's model parameter"]
  FB --> P
```

Claude Code applies a model in this order: the `model` passed on the dispatch, then the agent file's `model:`, then `CLAUDE_CODE_SUBAGENT_MODEL`, then the main session's model (checked against the official sub-agents documentation). The dispatch value wins, so editing `models.json` takes effect without touching any agent file. The agent file's `model:` is a safety net: if a dispatch ever omits the model, the agent still runs on its own tier, not on the parent model.

## Tiers
| Tier | Default | Use |
|---|---|---|
| heavy | opus | Architecture, security audits, critical or final review (auth, payments, data loss, releases), debugging after 3 failed fixes, disagreement rulings |
| standard | sonnet | Implementation, standard review, verification |
| light | haiku | Docs, formatting, simple lookups, mechanical edits |

The orchestrator may raise one dispatch to `heavy` for the heavy cases. It never moves review or verification down to `light`.

## Change a model
- **Move one agent:** change its tier, for example `"code-reviewer": "heavy"`.
- **Change a whole tier:** change the alias, for example `"standard": "opus"`.
- Allowed values: `opus`, `sonnet`, `haiku`. The Agent tool takes an alias, not a full model ID.
- The installer keeps your edited `models.json` when you update. Check it with:
  ```powershell
  pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Validate
  pwsh -NoProfile -File ~/.claude/tools/Resolve-AgentModel.ps1 -Agent architect
  ```
- The agent file's `model:` only matters as the fallback. If it differs from `models.json`, the setup test shows a warning (A06), and nothing breaks.

## Add a core agent
1. Create `payload/agents/<name>.md` with the eight standard sections and a `model:` equal to its tier's alias.
2. Add `"<name>": "<tier>"` to `payload/orchestration/models.json`.
3. Add the agent to `payload/orchestration/skill-map.json`. Core agents are chosen from their descriptions, so `ORCHESTRATOR.md` needs no per-agent entry.
4. Update the tests and docs that count core agents (see [development.md](development.md#add-a-core-agent)).
5. Run `tests/Run-Tests.ps1`. It fails if an agent has no tier, points at an unknown tier, or has no supported fallback model.

## When the configuration is invalid
`Resolve-AgentModel.ps1` and the orchestrator handle these cases the same way:

| Problem | Result |
|---|---|
| `models.json` missing | Warning. Uses the agent file's `model:`; `general-purpose` uses `sonnet`. |
| Not valid JSON | Same. |
| Unsupported model, missing tier, unknown tier on an agent, bad `defaultTier` | Same. |
| `-Strict` is passed to the script | Exit code 1, no fallback. |

The result is never empty and never "inherit". The setup test reports the problem as **M01** (FAIL). **M02** fails when a core agent has no tier. **M03** warns when a core agent file has no supported `model:`.

## What the tests cover, and what they cannot
`tests/Run-Tests.ps1` checks the mapping of all 14 agents, supported aliases, the resolver (configured model, customised model, missing and invalid files, `general-purpose`), the fallback model in every agent file, and that the orchestration text requires an explicit model. The dispatch itself is made by Claude following `ORCHESTRATOR.md`, so no script can prove a given session obeyed it; the tests verify the configuration, the resolver and the instructions.
