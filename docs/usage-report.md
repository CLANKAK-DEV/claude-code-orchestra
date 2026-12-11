# Usage report (offline)

`Get-UsageReport.ps1` reads Claude Code session transcripts that you point it at and reports what they contain: token counts, which models ran, how agents were dispatched, which skills were used, and how large a fresh session's first response context was. It makes no network calls, installs no hooks, sends no telemetry, and never prints or exports transcript text.

## Run it

It is installed to `~/.claude/tools/`, and runs from the repository too (`payload/tools/`).

```powershell
# Terminal report
pwsh -NoProfile -File ./payload/tools/Get-UsageReport.ps1 -Path <transcript-directory>

# JSON on stdout (for scripts)
pwsh -NoProfile -File ./payload/tools/Get-UsageReport.ps1 -Path <transcript-directory> -Json

# Terminal report plus a JSON file
pwsh -NoProfile -File ./payload/tools/Get-UsageReport.ps1 -Path <transcript-directory> -JsonPath ./report.json

# Only files written since a date, with your own prices
pwsh -NoProfile -File ./payload/tools/Get-UsageReport.ps1 -Path <transcript-directory> -Since 2026-12-01 -PricesPath ./prices.json
```

Windows PowerShell 5.1 (`powershell`) works the same way.

Speed: each assistant record is parsed once and other record types are skipped without parsing. A synthetic 76 MB transcript with 30,000 assistant records took about two minutes in Windows PowerShell 5.1 on a busy machine; PowerShell 7 parses JSON faster. Use `-Since` or a smaller folder for quick looks.

## Choose the transcript directory

`-Path` is required. The script never looks in a default location, so you decide what it reads. It searches the directory recursively for `*.jsonl`, or you can pass a single `.jsonl` file.

Claude Code keeps transcripts in a `projects` folder under its config directory, one `.jsonl` file per session. Subagents write their own files in `<session>/subagents/`. Copy the sessions you want to analyze into a folder of your own, or point `-Path` at one project's folder, to keep the scope clear. `-JsonPath` must not be inside the folder being analyzed.

## What it measures

| Section | Source in the transcript | Notes |
|---|---|---|
| Tokens | `message.usage`: `input_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens` | **Measured.** Cache creation is split into 5-minute and 1-hour parts when the record has them. |
| By model | `message.model` | `<synthetic>` records are skipped. |
| Agent dispatches | `tool_use` blocks named `Agent` (or the older `Task`) | Counts, explicit-model share, `subagent_type`, `general-purpose` share. |
| Skills | `tool_use` blocks named `Skill`; `skill_listing` attachments | Invocations, skills listed but never invoked, skills not listed in some sessions. |
| First turn | The first assistant response of a session | Only for fresh sessions (see below). |
| Cost | Your `prices.json` times the measured tokens | **Estimated.** "not configured" when prices are missing. |

### Cached tokens are not ordinary input

The API reports three input-side counts and the report keeps them apart:

- **Uncached input**: tokens sent fresh for that response.
- **Cache creation**: tokens written to the prompt cache.
- **Cache read**: tokens served from the cache.

They are billed at different rates, and a long session re-reads the same cached context on every turn, so cache reads usually dwarf everything else. "Input side total" is the plain sum, shown as the context processed. It is not what you paid for.

### Counting rules

- Claude Code writes one record per streamed content block, so one API response can appear in several records with the same `message.id` and identical usage. Each `message.id` is counted once across all files, so a forked or resumed session that copies earlier records does not count them twice.
- Dispatches and skill calls are de-duplicated by their own `tool_use` id, because each streamed record can carry a different block.
- Invalid JSON lines, records with no usage, and records with some usage fields missing are counted in the PARSING section and never guessed. A missing field counts as zero for that field.
- A session is one transcript plus its subagent files.

## Prices

Cost appears only if you pass a prices file. The repository ships no prices, and the script never fetches any.

1. Copy `payload/tools/prices.example.json` and replace each `null` with the per-million-token price from your provider's price list.
2. Replace `REPLACE-WITH-EXACT-MODEL-ID` with the model id exactly as the report's BY MODEL table shows it. Add one entry per model.
3. Pass the file with `-PricesPath`.

```json
{ "currency": "USD", "unit": "per_million_tokens",
  "models": { "<model id>": { "input": 0, "output": 0, "cache_read": 0, "cache_write_5m": 0, "cache_write_1h": 0 } } }
```

(The zeros are placeholders for the shape only. Use your own numbers.)

- A model missing from the file, or missing a rate it needs, is reported as `not configured` with the reason. A rate is needed only when that model has tokens of that kind.
- Cache creation tokens from records that do not say whether they were 5-minute or 1-hour are not priced by assumption. The model is reported as `not configured` for that reason.
- If only some models are priced the report shows a **PARTIAL** subtotal and no total. If all are priced it shows an **ESTIMATED** total.
- The estimate is measured tokens times your prices. It does not model subscription plans, discounts, fast mode or tool surcharges, and it is not a billing figure.

## Sample output (synthetic data)

This is the report for `tests/fixtures/usage`, a small synthetic set (3 sessions, 4 files) with made-up model names.

```
Claude Code usage report (offline)
====================================
Sessions analyzed : 3  (3 main file(s), 1 subagent file(s))
Responses counted : 9  (duplicate stream records skipped: 2)

TOKENS (measured from transcript usage fields)
  Uncached input   :              142   tokens sent fresh each time
  Cache creation   :            1,130   written to the prompt cache (5m: 700, 1h: 400, split unknown: 30)
  Cache read       :            5,540   re-read from the cache
  Output           :               97
  Input side total :            6,812   = uncached + cache creation + cache read (context processed, not what you paid for)

BY MODEL
  model                        responses    uncached in   cache create       cache read       output
  model-a                              5            133          1,030            5,040           85
  model-b                              4              9            100              500           12

COST
  not configured (no -PricesPath given).
  Token counts above are measured; no cost is shown without your own prices.

AGENT DISPATCHES
  Total: 3   with explicit model: 2   without: 1   no subagent_type: 0
  general-purpose: 2 (66.7%)

SKILLS (Skill tool calls)
  Available but never invoked (1); (k/n) = listed in only k of the n sessions that have a listing:
    gamma-skill (1/2)
  Invoked but not in any listing (name differs or listing missing): Other:unlisted x1

FIRST-TURN USAGE (fresh sessions only)
  Sessions: 2 (not identified: 1)
  Context at first response: min 4  median 1,552  max 3,100 tokens
```

(The full report also lists subagent types, per-skill counts, parsing counters and limitations.)

## What it cannot reliably infer

- **Which model an agent ran on, when no model was passed.** "Without explicit model" means the Agent call had no `model` parameter. The agent may still have used the `model:` in its own file, `CLAUDE_CODE_SUBAGENT_MODEL`, or the parent model. The BY MODEL table shows what actually responded.
- **Skills loaded without the Skill tool** (slash commands, plugins, hooks) are not counted.
- **Skill availability** comes from `skill_listing` records. A session without one has unknown availability, so it is not counted as "unavailable".
- **What caused a token count.** A response's usage covers everything in the request. The report does not say which instruction or file made it large.
- **Cost.** Only an estimate from your prices.
- **Transcripts that no longer exist.** Deleted, pruned or never-written sessions are not counted. The result is a floor, not an account total.
- **Format changes.** The parser relies on the fields listed above. If a future Claude Code release renames them, those figures drop to zero and the PARSING counters (records without usage, partial usage) show it.

### First-turn usage

A session counts as fresh when its first user or assistant record has no parent and no resume or compact marker appears before the first response. Resumed, forked and compacted sessions are excluded and counted as "not identified". The figure is the first response's uncached input, cache creation and cache read. It includes your first prompt and everything loaded at startup (system prompt, tools, `CLAUDE.md`, skill and agent listings), so only compare sessions that began with the same kind of prompt.

## Compare two fresh sessions fairly

Use this to check whether a change to your setup (for example trimming `CLAUDE.md`, or changing `models.json`) made sessions cheaper.

1. Pick one small, repeatable task and write the exact prompt down.
2. Start a **new** session with the **old** setup and send the prompt. Let it finish. Do not resume or compact it.
3. Change one thing only.
4. Start a **new** session with the **new** setup, in the same project, same model, same permission mode, and send the identical prompt.
5. Copy only those two sessions (the `.jsonl` and any `subagents` folder) into two separate folders, or use `-Since` with a time between them.
6. Run the report on each folder and compare:
   - **First-turn context** isolates the startup overhead. This is where instruction-size changes show.
   - **Total output tokens and responses** show how much work the task took.
   - **BY MODEL** shows whether the work ran on the models you intended.
   - **Dispatches without an explicit model** and the `general-purpose` share show routing discipline.
7. Repeat each side two or three times. One run is noise: the model can take a different number of steps each time.

Differences smaller than the spread between repeats of the same setup mean nothing. Cache reads also depend on timing (the cache expires after minutes), so compare cache reads only between runs made in the same way.
