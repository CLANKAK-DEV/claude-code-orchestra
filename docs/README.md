# Documentation

Pick the path that matches what you want to do. Every page is written to be read on its own.

## I want to use it

| Page | Read it to |
|---|---|
| [Getting started](getting-started.md) | Check requirements, install, run the self-test and run a first task |
| [Usage](usage.md) | Use agents day to day, search the library, enable packs, pick a model |
| [Workflows](workflows.md) | See how a task moves between agents in six worked examples |
| [Model routing](model-routing.md) | Change which model each agent runs on |
| [Usage report](usage-report.md) | Measure tokens, models and dispatches in your own transcripts |
| [Troubleshooting](troubleshooting.md) | Fix common installation and runtime problems |

## I want to understand it

| Page | Read it to |
|---|---|
| [Architecture](architecture.md) | Learn the layers, the orchestrator lifecycle, dispatch, routing and install flow |
| [Agents](agents.md) | See each core agent, its tools, tier and skills |
| [Agent library](agent-library.md) | Browse the 50 specialists and how to run one |
| [Skills](skills.md) | See which skills are required and which are optional |

## I want to contribute

| Page | Read it to |
|---|---|
| [Development](development.md) | Understand the repository, add an agent, a skill mapping or a model route |
| [Testing](testing.md) | Know what each test and self-test check covers, and what it cannot prove |
| [Releasing](releasing.md) | Follow the versioning policy and release steps |
| [CONTRIBUTING.md](../CONTRIBUTING.md) | Follow the contribution rules |
| [SUPPORT.md](../SUPPORT.md) | Ask a question or report a bug |

## I care about security and privacy

| Page | Read it to |
|---|---|
| [Security](security.md) | Understand installer safety, backups, secret handling and limits |
| [PRIVACY.md](../PRIVACY.md) | See exactly what each privacy setting does and cannot do |
| [SECURITY.md](../SECURITY.md) | Report a vulnerability privately |

## Terms used in these docs

| Term | Meaning |
|---|---|
| **Claude Code** | Anthropic's coding assistant that runs in your terminal or desktop app |
| **Agent** (sub-agent) | A separate Claude instance with its own instructions, tools and model, started by the main session for one task |
| **Orchestrator** | The main Claude session, following the rules in `ORCHESTRATOR.md` |
| **Dispatch** | The orchestrator starting an agent with a task, using Claude Code's Agent tool |
| **Handoff** | The structured prompt sent in a dispatch: objective, files, scope, expected output, completion criteria |
| **Skill** | A folder of instructions Claude loads on demand for a domain or method |
| **Superpowers** | A separate plugin that supplies process skills such as brainstorming, test-driven development and verification |
| **Tier** | A named model level (`heavy`, `standard`, `light`) mapped to a model alias in `models.json` |
| **Pack** | A group of related library agents, installed as one Claude Code plugin |
| **Host agent** | One of `lib-reader`, `lib-runner`, `lib-writer`: a core agent with a fixed tool set that runs a library specialist |
| **Privacy profile** | A bundle of settings written into `settings.json`: `standard`, `strict` or `none` |
