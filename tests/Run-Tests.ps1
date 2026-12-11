<#
.SYNOPSIS
  End-to-end tests for claude-code-orchestra. Uses throwaway folders only; never touches your real ~/.claude.
.DESCRIPTION
  1. Privacy scan of the repository.
  2. Registry in the repo matches the agent files.
  3. Fresh install -> setup test passes (CI mode).
  4. Re-install is idempotent.
  5. Existing user files, settings and CLAUDE.md text are preserved.
  6. The setup test catches injected faults.
  7. Model routing: models.json mapping, validation, fallback, customisation and dispatch rules.
  8. Uninstall removes only what was installed and keeps user content.
  9. Restore refuses backups whose zip entries or manifest point outside the managed set.
  No network calls. Exit code = number of failed tests.
#>
[CmdletBinding()]
param([string]$Repo)
$ErrorActionPreference = 'Stop'
if (-not $Repo) { $Repo = Split-Path $PSScriptRoot -Parent }
$enc = New-Object System.Text.UTF8Encoding($false)
$ps = (Get-Process -Id $PID).Path
$failed = 0; $passed = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
  if ($Ok) { $script:passed++; Write-Host "  PASS  $Name" -ForegroundColor Green } else { $script:failed++; Write-Host "  FAIL  $Name  $Detail" -ForegroundColor Red }
}
function Invoke-Script([string]$Path, [string[]]$ArgList) { & $ps -NoProfile -ExecutionPolicy Bypass -File $Path @ArgList *>&1 | Out-String }
function Get-Results([string]$Dir) { $f = Get-ChildItem (Join-Path $Dir 'orchestra/test-results') -Filter 'run-*.json' | Sort-Object LastWriteTime | Select-Object -Last 1; Get-Content $f.FullName -Raw | ConvertFrom-Json | ForEach-Object { $_ } }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("orchestra-test-" + [guid]::NewGuid().ToString('N'))
$cd = Join-Path $tmp '.claude'; $bk = Join-Path $tmp 'backups'
New-Item -ItemType Directory -Force $cd | Out-Null
try {
  Write-Host 'Privacy scan' -ForegroundColor Cyan
  $o = Invoke-Script (Join-Path $Repo 'scripts/Test-Privacy.ps1') @(); Check 'repository passes the privacy scan' ($o -match 'Privacy scan: PASS') ($o.Trim() -split "`n" | Select-Object -Last 3 | Out-String)

  Write-Host 'Repository content' -ForegroundColor Cyan
  $regPath = Join-Path $Repo 'payload/agent-library/registry.json'; $before = (Get-FileHash $regPath).Hash
  $copy = Join-Path $tmp 'libcopy'; Copy-Item (Join-Path $Repo 'payload/agent-library') $copy -Recurse
  Invoke-Script (Join-Path $copy 'tools/Build-AgentRegistry.ps1') @() | Out-Null
  $a = Get-Content $regPath -Raw | ConvertFrom-Json; $b = Get-Content (Join-Path $copy 'registry.json') -Raw | ConvertFrom-Json
  $same = (@($a.agents | ForEach-Object { "$($_.path)|$($_.sha256)" }) -join ';') -eq (@($b.agents | ForEach-Object { "$($_.path)|$($_.sha256)" }) -join ';')
  Check 'committed registry.json matches the agent files' $same 'run payload/agent-library/tools/Build-AgentRegistry.ps1 and commit'

  Write-Host 'Model routing' -ForegroundColor Cyan
  $pl = Join-Path $Repo 'payload'
  $resolver = Join-Path $pl 'tools/Resolve-AgentModel.ps1'
  $mjPath = Join-Path $pl 'orchestration/models.json'
  $mj = Get-Content $mjPath -Raw | ConvertFrom-Json
  $aliases = @('opus', 'sonnet', 'haiku')
  $agentFiles = @(Get-ChildItem (Join-Path $pl 'agents') -Filter *.md -File)
  $agentNames = @($agentFiles | ForEach-Object BaseName)
  # Runs the resolver; returns exit code, text output and (when -Json was used) the parsed object.
  function Invoke-Resolver([string[]]$ArgList) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # Windows PowerShell 5.1 turns native stderr into errors under 'Stop'
    try { $out = (& $ps -NoProfile -ExecutionPolicy Bypass -File $resolver @ArgList 2>&1 | Out-String); $code = $LASTEXITCODE } finally { $ErrorActionPreference = $prev }
    $obj = $null
    $line = @($out -split "`r?`n" | Where-Object { $_.Trim().StartsWith('{') }) | Select-Object -Last 1
    if ($line) { try { $obj = $line | ConvertFrom-Json } catch { } }
    [pscustomobject]@{ Code = $code; Text = $out; Obj = $obj }
  }
  function New-Config([string]$Name, [string]$Text) { $f = Join-Path $tmp $Name; [IO.File]::WriteAllText($f, $Text, $enc); $f }

  Check 'there are 14 core agents' ($agentNames.Count -eq 14) "found $($agentNames.Count)"
  $unmapped = @($agentNames | Where-Object { $mj.agents.PSObject.Properties.Name -notcontains $_ })
  Check 'every core agent has a tier in models.json' (-not $unmapped.Count) "unmapped: $($unmapped -join ', ')"
  $unknown = @($mj.agents.PSObject.Properties.Name | Where-Object { $agentNames -notcontains $_ })
  Check 'models.json lists no agent that does not exist' (-not $unknown.Count) "unknown: $($unknown -join ', ')"
  $badTier = @($mj.agents.PSObject.Properties | Where-Object { $mj.tiers.PSObject.Properties.Name -notcontains $_.Value } | ForEach-Object Name)
  Check 'every agent points at an existing tier' (-not $badTier.Count) "bad: $($badTier -join ', ')"
  $badAlias = @($mj.tiers.PSObject.Properties | Where-Object { $aliases -notcontains $_.Value } | ForEach-Object Name)
  Check 'every tier uses a supported alias (opus, sonnet, haiku)' (-not $badAlias.Count) "bad: $($badAlias -join ', ')"
  Check 'tiers are heavy=opus, standard=sonnet, light=haiku' (($mj.tiers.heavy -eq 'opus') -and ($mj.tiers.standard -eq 'sonnet') -and ($mj.tiers.light -eq 'haiku'))
  Check 'defaultTier is an existing tier' ($mj.tiers.PSObject.Properties.Name -contains $mj.defaultTier)

  $fbBad = @()
  foreach ($f in $agentFiles) {
    $m = [regex]::Match([IO.File]::ReadAllText($f.FullName, $enc), '(?m)^model:\s*(\S+)\s*$').Groups[1].Value
    if (-not $m -or $aliases -notcontains $m -or $m -ne $mj.tiers.($mj.agents.($f.BaseName))) { $fbBad += "$($f.BaseName)($m)" }
  }
  Check 'every agent file has a supported fallback model equal to its tier (never "inherit")' (-not $fbBad.Count) "bad: $($fbBad -join ', ')"

  $v = Invoke-Resolver @('-Validate', '-ConfigPath', $mjPath)
  Check 'shipped models.json validates' ($v.Code -eq 0) $v.Text
  $bi = [regex]::Match([IO.File]::ReadAllText($resolver, $enc), "\`$BuiltIn = @\{ heavy = '(\w+)'; standard = '(\w+)'; light = '(\w+)' \}")
  Check 'built-in fallback equals the shipped tiers' ($bi.Success -and $bi.Groups[1].Value -eq $mj.tiers.heavy -and $bi.Groups[2].Value -eq $mj.tiers.standard -and $bi.Groups[3].Value -eq $mj.tiers.light)

  $mapBad = @()
  foreach ($n in $agentNames) { $x = Invoke-Resolver @('-Agent', $n, '-Json', '-ConfigPath', $mjPath); if ($x.Code -ne 0 -or -not $x.Obj -or $x.Obj.Model -ne $mj.tiers.($mj.agents.$n) -or $x.Obj.Source -ne 'config') { $mapBad += $n } }
  Check 'dispatch resolves the configured model for all 14 agents' (-not $mapBad.Count) "bad: $($mapBad -join ', ')"

  $mapping = @{ architect = 'opus'; security = 'opus'; backend = 'sonnet'; frontend = 'sonnet'; 'code-reviewer' = 'sonnet'; verifier = 'sonnet'; 'docs-writer' = 'haiku' }
  $mBad = @($mapping.Keys | Where-Object { (Invoke-Resolver @('-Agent', $_, '-Json', '-ConfigPath', $mjPath)).Obj.Model -ne $mapping[$_] })
  Check 'default mapping: architect and security heavy, docs-writer light, the rest standard' (-not $mBad.Count) "bad: $($mBad -join ', ')"

  # Customising models.json changes dispatch without touching any agent file.
  $custom = New-Config 'custom-models.json' (([IO.File]::ReadAllText($mjPath, $enc)) -replace '"architect":\s*"heavy"', '"architect": "light"')
  $archBefore = (Get-FileHash (Join-Path $pl 'agents/architect.md')).Hash
  $x = Invoke-Resolver @('-Agent', 'architect', '-Json', '-ConfigPath', $custom)
  Check 'changing a tier assignment in models.json changes the model' ($x.Obj.Model -eq 'haiku' -and $x.Obj.Tier -eq 'light')
  Check 'agent files are not modified by customising models.json' ((Get-FileHash (Join-Path $pl 'agents/architect.md')).Hash -eq $archBefore)
  $custom2 = New-Config 'custom-tiers.json' (([IO.File]::ReadAllText($mjPath, $enc)) -replace '"standard":\s*"sonnet"', '"standard": "opus"')
  $x = Invoke-Resolver @('-Agent', 'backend', '-Json', '-ConfigPath', $custom2)
  Check 'changing a tier alias in models.json changes the model of its agents' ($x.Obj.Model -eq 'opus')

  # general-purpose: only a fallback, uses defaultTier and says so.
  $x = Invoke-Resolver @('-Agent', 'general-purpose', '-Json', '-ConfigPath', $mjPath)
  Check 'general-purpose gets the default tier and a justification note' ($x.Obj.Source -eq 'default-tier' -and $x.Obj.Model -eq $mj.tiers.($mj.defaultTier) -and $x.Obj.Note -match 'no core agent fits')

  # Missing configuration: documented fallback, never empty, never inherit.
  $missing = Join-Path $tmp 'does-not-exist.json'
  $x = Invoke-Resolver @('-Agent', 'architect', '-Json', '-ConfigPath', $missing, '-AgentsDir', (Join-Path $pl 'agents'))
  Check 'missing models.json: warns and falls back to the agent file model' ($x.Code -eq 0 -and $x.Obj.Model -eq 'opus' -and $x.Obj.Source -eq 'fallback:agent-file' -and $x.Text -match 'not found')
  $x = Invoke-Resolver @('-Agent', 'general-purpose', '-Json', '-ConfigPath', $missing, '-AgentsDir', (Join-Path $pl 'agents'))
  Check 'missing models.json: general-purpose falls back to the built-in standard model' ($x.Obj.Model -eq 'sonnet' -and $x.Obj.Source -eq 'fallback:built-in')
  $x = Invoke-Resolver @('-Agent', 'architect', '-Strict', '-ConfigPath', $missing)
  Check 'missing models.json with -Strict is an error' ($x.Code -ne 0)
  $x = Invoke-Resolver @('-Validate', '-ConfigPath', $missing)
  Check '-Validate reports a missing file as a problem' ($x.Code -ne 0)

  # Invalid configurations.
  $good = [IO.File]::ReadAllText($mjPath, $enc)
  $cases = [ordered]@{
    'not JSON'                  = '{ this is not json'
    'unsupported model (fable)' = ($good -replace '"heavy":\s*"opus"', '"heavy": "fable"')
    'unsupported model (id)'    = ($good -replace '"light":\s*"haiku"', '"light": "claude-haiku-5-5"')
    'agent with unknown tier'   = ($good -replace '"verifier":\s*"standard"', '"verifier": "ultra"')
    'missing light tier'        = ($good -replace ',\s*"light":\s*"haiku"', '')
    'defaultTier not a tier'    = ($good -replace '"defaultTier":\s*"standard"', '"defaultTier": "nope"')
    'no agents section'         = ('{ "tiers": { "heavy": "opus", "standard": "sonnet", "light": "haiku" }, "defaultTier": "standard" }')
  }
  $ci = 0
  foreach ($k in $cases.Keys) {
    $ci++; $cfg = New-Config "invalid-$ci.json" $cases[$k]
    $x = Invoke-Resolver @('-Validate', '-ConfigPath', $cfg)
    Check "invalid config is rejected: $k" ($x.Code -ne 0 -and $x.Text.Trim().Length -gt 0) "exit $($x.Code): $($x.Text)"
    $x = Invoke-Resolver @('-Agent', 'verifier', '-Json', '-ConfigPath', $cfg, '-AgentsDir', (Join-Path $pl 'agents'))
    Check "invalid config falls back to a supported model, never empty: $k" ($x.Code -eq 0 -and $aliases -contains $x.Obj.Model -and $x.Obj.Source -like 'fallback:*')
    $x = Invoke-Resolver @('-Agent', 'verifier', '-Strict', '-ConfigPath', $cfg)
    Check "invalid config with -Strict is an error: $k" ($x.Code -ne 0)
  }

  # The orchestration text actually requires an explicit model.
  $orch = [IO.File]::ReadAllText((Join-Path $pl 'orchestration/ORCHESTRATOR.md'), $enc)
  $skill = [IO.File]::ReadAllText((Join-Path $pl 'skills/orchestrate/SKILL.md'), $enc)
  Check 'ORCHESTRATOR requires an explicit model from models.json and forbids inheriting' (($orch -match 'models\.json') -and ($orch -match 'Always pass `model`') -and ($orch -match 'never inherit'))
  Check 'ORCHESTRATOR allows general-purpose only when no core agent fits' ($orch -match 'only when no core agent fits')
  Check 'ORCHESTRATOR says what happens on a bad configuration' ($orch -match 'Bad configuration')
  Check 'handoff and dispatch step pass the model' (($skill -match 'Model: <alias from models\.json>') -and ($skill -match 'Always pass `model`'))
  $fableHits = @(Get-ChildItem $pl -Recurse -File -Force | Where-Object { $_.Extension -in '.md', '.json', '.ps1' -and [IO.File]::ReadAllText($_.FullName, $enc) -match '(?i)\bfable\b' } | ForEach-Object { $_.FullName.Substring($pl.Length) })
  Check 'no payload file mentions fable' (-not $fableHits.Count) "found in: $($fableHits -join ', ')"
  $hard = @(Get-ChildItem (Join-Path $pl 'orchestration'), (Join-Path $pl 'skills/orchestrate') -Recurse -File | Where-Object { [IO.File]::ReadAllText($_.FullName, $enc) -match '\|\s*(opus|sonnet|haiku)\s*\|' } | ForEach-Object Name)
  Check 'orchestration docs do not repeat model aliases in routing tables' (-not $hard.Count) "found in: $($hard -join ', ')"

  Write-Host 'Usage report' -ForegroundColor Cyan
  $usageScript = Join-Path $pl 'tools/Get-UsageReport.ps1'
  $fx = Join-Path $Repo 'tests/fixtures/usage'
  $fxClean = Join-Path $Repo 'tests/fixtures/usage-clean'
  # Runs the report; returns exit code, stdout text and (with -Json) the parsed object. Pass -Json yourself to get Obj.
  function Invoke-Usage([string[]]$ArgList) {
    $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $out = (& $ps -NoProfile -ExecutionPolicy Bypass -File $usageScript @ArgList 2>&1 | Out-String); $code = $LASTEXITCODE } finally { $ErrorActionPreference = $prev }
    $obj = $null
    if ($ArgList -contains '-Json') { try { $obj = $out | ConvertFrom-Json } catch { } }
    [pscustomobject]@{ Code = $code; Text = $out; Obj = $obj }
  }
  $ur = Invoke-Usage @('-Path', $fx, '-Json')
  $r = $ur.Obj
  Check 'usage report runs on the synthetic fixtures and returns JSON' (($ur.Code -eq 0) -and $r -and $r.schemaVersion -eq 1) $ur.Text
  if ($r) {
    $m = @{}; foreach ($x in @($r.byModel)) { $m[$x.model] = $x }
    $t = $r.tokensMeasured
    Check 'sessions: subagent files fold into their parent session (3 sessions, 4 files, 1 subagent)' (($r.sessions.analyzed -eq 3) -and ($r.sessions.filesScanned -eq 4) -and ($r.sessions.subagentFiles -eq 1) -and ($r.sessions.mainFiles -eq 3))
    Check 'tokens: uncached input, cache creation, cache read and output are totalled separately' (($t.uncachedInput -eq 142) -and ($t.cacheCreation -eq 1130) -and ($t.cacheRead -eq 5540) -and ($t.output -eq 97))
    Check 'tokens: cache tokens are not folded into uncached input (input-side total is the explicit sum)' (($t.uncachedInput -lt $t.cacheRead) -and ($t.inputSideTotal -eq ($t.uncachedInput + $t.cacheCreation + $t.cacheRead)))
    Check 'tokens: cache creation splits into 5m, 1h and unsplit (older record shape)' (($t.cacheCreation5m -eq 700) -and ($t.cacheCreation1h -eq 400) -and ($t.cacheCreationUnsplit -eq 30))
    Check 'tokens: main-session and subagent tokens are separated' (($t.mainSessionTokens -eq 6405) -and ($t.subagentTokens -eq 504))
    Check 'model grouping: two models, synthetic records excluded' ((@($r.byModel).Count -eq 2) -and $m['model-a'] -and $m['model-b'] -and -not $m.ContainsKey('<synthetic>'))
    Check 'model grouping: model-a totals' (($m['model-a'].responses -eq 5) -and ($m['model-a'].uncachedInputTokens -eq 133) -and ($m['model-a'].cacheCreationTokens -eq 1030) -and ($m['model-a'].cacheReadTokens -eq 5040) -and ($m['model-a'].outputTokens -eq 85))
    Check 'model grouping: model-b totals (includes the subagent file)' (($m['model-b'].responses -eq 4) -and ($m['model-b'].uncachedInputTokens -eq 9) -and ($m['model-b'].cacheCreationTokens -eq 100) -and ($m['model-b'].cacheReadTokens -eq 500) -and ($m['model-b'].outputTokens -eq 12))
    Check 'streamed duplicates and forked-session copies of one message.id are counted once' (($r.parsing.duplicateRecordsSkipped -eq 2) -and ($r.parsing.responsesCounted -eq 9))
    Check 'malformed lines (truncated, not JSON, broken JSON) are counted and skipped' (($r.parsing.malformedLines -eq 3) -and ($ur.Code -eq 0))
    Check 'missing usage is counted, not guessed (1 record)' ($r.parsing.recordsWithoutUsage -eq 1)
    Check 'partial usage is counted; numeric strings are accepted; missing fields count as zero' (($r.parsing.recordsWithPartialUsage -eq 1) -and ($m['model-a'].uncachedInputTokens -eq 133))
    Check 'records without a message id are counted but cannot be de-duplicated' ($r.parsing.recordsWithoutMessageId -eq 1)
    Check 'synthetic records are skipped' ($r.parsing.syntheticRecordsSkipped -eq 1)
    Check 'dispatches: Agent and older Task calls counted; tool_use in a streamed duplicate record counted; same tool_use id once' (($r.dispatches.total -eq 3) -and ($r.dispatches.withExplicitModel -eq 2) -and ($r.dispatches.withoutExplicitModel -eq 1))
    Check 'dispatches: general-purpose share' (($r.dispatches.generalPurpose -eq 2) -and ($r.dispatches.generalPurposeShare -eq 66.7))
    Check 'dispatches: by subagent type and explicit model' ((@($r.dispatches.bySubagentType | Where-Object { $_.type -eq 'code-reviewer' -and $_.count -eq 1 }).Count -eq 1) -and (@($r.dispatches.byExplicitModel).Count -eq 2))
    $sk = @{}; foreach ($x in @($r.skills.listed)) { $sk[$x.skill] = $x }
    Check 'skills: invocations counted from the Skill tool' (($r.skills.invocationsTotal -eq 3) -and ($sk['alpha-skill'].invocations -eq 1) -and ($sk['beta-skill'].invocations -eq 1))
    Check 'skills: listed but never invoked is separate from unavailable in some sessions' (($sk['gamma-skill'].invocations -eq 0) -and ($sk['gamma-skill'].availableInSessions -eq 1) -and ($sk['gamma-skill'].unavailableInSessions -eq 1) -and ($sk['alpha-skill'].unavailableInSessions -eq 0))
    Check 'skills: sessions without a listing are reported as unknown, not unavailable' (($r.skills.sessionsWithListing -eq 2) -and ($r.skills.sessionsWithoutListing -eq 1) -and ($sk['alpha-skill'].sessionsWithoutListing -eq 1))
    Check 'skills: invoked skills missing from every listing are reported separately' ((@($r.skills.invokedButNotListed).Count -eq 1) -and ($r.skills.invokedButNotListed[0].skill -eq 'Other:unlisted'))
    Check 'first turn: only fresh sessions (resumed session rejected)' (($r.firstTurn.sessions -eq 2) -and ($r.firstTurn.notIdentified -eq 1))
    Check 'first turn: min, median and max context tokens' (($r.firstTurn.contextTokensMin -eq 4) -and ($r.firstTurn.contextTokensMedian -eq 1552) -and ($r.firstTurn.contextTokensMax -eq 3100))
    Check 'first turn: split into uncached, cache creation and cache read' (($r.firstTurn.meanUncachedInput -eq 52) -and ($r.firstTurn.meanCacheCreation -eq 500) -and ($r.firstTurn.meanCacheRead -eq 1000))
    Check 'JSON lists limitations' (@($r.limitations).Count -ge 6)
    $raw = $ur.Text
    Check 'JSON contains no transcript text or paths' (($raw -notmatch 'synthetic prompt|synthetic text|resumed prompt') -and ($raw -notmatch [regex]::Escape($Repo)))
  }

  # Cost: never invented.
  Check 'cost: not configured without a prices file (JSON)' (($r.cost.status -eq 'not configured') -and ($null -eq $r.cost.estimatedTotal) -and ($null -eq $r.cost.pricedSubtotal))
  $txt = Invoke-Usage @('-Path', $fx)
  Check 'terminal output: cost says "not configured" and shows no cost figure' (($txt.Code -eq 0) -and ($txt.Text -match 'not configured') -and ($txt.Text -cnotmatch 'ESTIMATED') -and ($txt.Text -cnotmatch 'PARTIAL'))
  Check 'terminal output: labels measured tokens, shows the session count and limitations' (($txt.Text -match 'Sessions analyzed : 3') -and ($txt.Text -match 'measured') -and ($txt.Text -match 'LIMITATIONS'))
  Check 'terminal output: explains the cache vs uncached distinction' ($txt.Text -match 'billed at different rates than uncached input')
  $ex = Get-Content (Join-Path $pl 'tools/prices.example.json') -Raw | ConvertFrom-Json
  $exVals = @(); foreach ($mp in $ex.models.PSObject.Properties) { foreach ($q in $mp.Value.PSObject.Properties) { $exVals += $q.Value } }
  Check 'prices.example.json is valid JSON with only null placeholder prices' (($exVals.Count -ge 5) -and (@($exVals | Where-Object { $null -ne $_ }).Count -eq 0))
  $e1 = Invoke-Usage @('-Path', $fx, '-PricesPath', (Join-Path $pl 'tools/prices.example.json'), '-Json')
  Check 'prices.example.json prices nothing' (($e1.Code -eq 0) -and ($e1.Obj.cost.status -eq 'not configured'))

  $pB = New-Config 'prices-b.json' '{"currency":"TST","models":{"model-b":{"input":1,"output":2,"cache_read":0.5,"cache_write_5m":1.25,"cache_write_1h":2}}}'
  $c1 = Invoke-Usage @('-Path', $fx, '-PricesPath', $pB, '-Json')
  $cm = @{}; foreach ($x in @($c1.Obj.cost.perModel)) { $cm[$x.model] = $x }
  Check 'custom pricing: priced model gets an estimate from measured tokens x your prices' (($cm['model-b'].status -eq 'estimated') -and ([math]::Abs([double]$cm['model-b'].estimatedCost - 0.000408) -lt 1e-9))
  Check 'custom pricing: a model missing from the file is not priced (no assumed price)' (($cm['model-a'].status -eq 'not configured') -and ($cm['model-a'].reason -match 'not in prices file'))
  Check 'custom pricing: partial result has a subtotal and no total' (($c1.Obj.cost.status -eq 'partial') -and ($null -eq $c1.Obj.cost.estimatedTotal) -and ([math]::Abs([double]$c1.Obj.cost.pricedSubtotal - 0.000408) -lt 1e-9) -and ($c1.Obj.cost.currency -eq 'TST'))
  $c1t = Invoke-Usage @('-Path', $fx, '-PricesPath', $pB)
  Check 'terminal output: partial cost is labelled PARTIAL, unpriced models say not configured' (($c1t.Text -cmatch 'PARTIAL') -and ($c1t.Text -match 'model-a\s+not configured'))
  $pAB = New-Config 'prices-ab.json' '{"currency":"TST","models":{"model-a":{"input":1,"output":2,"cache_read":0.5,"cache_write_5m":1.25,"cache_write_1h":2},"model-b":{"input":1,"output":2,"cache_read":0.5,"cache_write_5m":1.25,"cache_write_1h":2}}}'
  $c2 = Invoke-Usage @('-Path', $fx, '-PricesPath', $pAB, '-Json')
  $cm2 = @{}; foreach ($x in @($c2.Obj.cost.perModel)) { $cm2[$x.model] = $x }
  Check 'custom pricing: cache creation with an unknown 5m/1h split is not priced by assumption' (($cm2['model-a'].status -eq 'not configured') -and ($cm2['model-a'].reason -match 'split'))
  $pClean = New-Config 'prices-clean.json' '{"currency":"TST","models":{"model-a":{"input":1,"output":5,"cache_read":0.1,"cache_write_5m":1.5,"cache_write_1h":2}}}'
  $c3 = Invoke-Usage @('-Path', $fxClean, '-PricesPath', $pClean, '-Json')
  Check 'custom pricing: every model priced gives an estimated total' (($c3.Obj.cost.status -eq 'estimated') -and ([math]::Abs([double]$c3.Obj.cost.estimatedTotal - 0.00335) -lt 1e-9))
  $c3t = Invoke-Usage @('-Path', $fxClean, '-PricesPath', $pClean)
  Check 'terminal output: an estimate is labelled ESTIMATED and not a billing figure' (($c3t.Text -cmatch 'ESTIMATED') -and ($c3t.Text -match 'not a billing figure'))
  $pMiss = New-Config 'prices-missing.json' '{"currency":"TST","models":{"model-a":{"input":1,"output":5,"cache_read":null,"cache_write_5m":1.5,"cache_write_1h":2}}}'
  $c4 = Invoke-Usage @('-Path', $fxClean, '-PricesPath', $pMiss, '-Json')
  Check 'custom pricing: a null or missing rate leaves the model "not configured"' (($c4.Obj.cost.status -eq 'not configured') -and ($c4.Obj.cost.perModel[0].reason -match 'cache_read'))
  $pBad = New-Config 'prices-bad.json' 'this is not json'
  $c5 = Invoke-Usage @('-Path', $fxClean, '-PricesPath', $pBad, '-Json')
  Check 'unreadable prices file: report still runs, cost not configured' (($c5.Code -eq 0) -and ($c5.Obj.cost.status -eq 'not configured') -and ($c5.Obj.tokensMeasured.output -eq 300))
  $c6 = Invoke-Usage @('-Path', $fxClean, '-PricesPath', (Join-Path $tmp 'no-such-prices.json'), '-Json')
  Check 'missing prices file: report still runs, cost not configured' (($c6.Code -eq 0) -and ($c6.Obj.cost.status -eq 'not configured'))

  # Edge cases
  $emptyDir = Join-Path $tmp 'usage-empty'; New-Item -ItemType Directory -Force $emptyDir | Out-Null
  $em = Invoke-Usage @('-Path', $emptyDir, '-Json')
  Check 'empty directory: exit 0, zero sessions, valid JSON, cost not configured' (($em.Code -eq 0) -and $em.Obj -and ($em.Obj.sessions.analyzed -eq 0) -and ($em.Obj.tokensMeasured.output -eq 0) -and ($em.Obj.cost.status -eq 'not configured') -and ($null -eq $em.Obj.firstTurn))
  $emT = Invoke-Usage @('-Path', $emptyDir)
  Check 'empty directory: terminal output says nothing was found' (($emT.Code -eq 0) -and ($emT.Text -match 'No \.jsonl transcripts found'))
  $nf = Invoke-Usage @('-Path', (Join-Path $tmp 'does-not-exist'))
  Check 'missing path: non-zero exit' ($nf.Code -ne 0)
  $one = Invoke-Usage @('-Path', (Join-Path $fxClean 'proj-c/sess-c.jsonl'), '-Json')
  Check 'a single transcript file can be analyzed' (($one.Code -eq 0) -and ($one.Obj.sessions.analyzed -eq 1) -and ($one.Obj.tokensMeasured.cacheRead -eq 5000) -and ($one.Obj.firstTurn.contextTokensMedian -eq 6200))
  $noUsageDir = Join-Path $tmp 'usage-nousage'; New-Item -ItemType Directory -Force $noUsageDir | Out-Null
  [IO.File]::WriteAllText((Join-Path $noUsageDir 'a.jsonl'), ('{"type":"summary","note":"no assistant records here"}' + "`n" + '{"type":"assistant","message":{"id":"m1","model":"model-a","content":[]}}' + "`n"), $enc)
  $nu = Invoke-Usage @('-Path', $noUsageDir, '-Json')
  Check 'transcripts with no usage data: zero tokens, no first-turn, no crash' (($nu.Code -eq 0) -and ($nu.Obj.tokensMeasured.output -eq 0) -and ($nu.Obj.parsing.recordsWithoutUsage -eq 1) -and ($null -eq $nu.Obj.firstTurn))
  $future = Invoke-Usage @('-Path', $fx, '-Since', '2999-01-01', '-Json')
  Check '-Since filters out older files' (($future.Code -eq 0) -and ($future.Obj.sessions.analyzed -eq 0))

  # JSON export
  $jf = Join-Path $tmp 'usage-report.json'
  $jx = Invoke-Usage @('-Path', $fx, '-JsonPath', $jf)
  $jfObj = $null; if (Test-Path $jf) { try { $jfObj = Get-Content $jf -Raw | ConvertFrom-Json } catch { } }
  Check '-JsonPath writes a JSON report and still prints the terminal report' (($jx.Code -eq 0) -and $jfObj -and ($jfObj.tokensMeasured.output -eq 97) -and ($jx.Text -match 'Claude Code usage report'))
  $inside = Invoke-Usage @('-Path', $fx, '-JsonPath', (Join-Path $fx 'report.json'))
  Check '-JsonPath inside the transcript directory is refused' (($inside.Code -ne 0) -and -not (Test-Path (Join-Path $fx 'report.json')))

  # Static guarantees
  $us = [IO.File]::ReadAllText($usageScript, $enc)
  Check 'usage report makes no network calls and starts no processes' ($us -notmatch (('Invoke-' + 'WebRequest|Invoke-' + 'RestMethod|System\.' + 'Net|Web' + 'Client|cur' + 'l|wg' + 'et|Start-' + 'Process|Invoke-' + 'Expression|\bi' + 'ex\b')))
  Check 'usage report never reads a default location: -Path is mandatory and no ~/.claude path appears' (($us -match '\[Parameter\(Mandatory = \$true\)\]\[string\]\$Path') -and ($us -notmatch '\.claude|USERPROFILE|\$HOME|Join-Path \$env'))
  Check 'usage report is saved with a UTF-8 BOM (Windows PowerShell 5.1 reads BOM-less files as ANSI)' ([IO.File]::ReadAllBytes($usageScript)[0] -eq 0xEF)
  $fxText = (Get-ChildItem $fx, $fxClean -Recurse -File | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $enc) }) -join "`n"
  Check 'fixtures are synthetic (no email addresses, user paths or key-like strings)' ($fxText -notmatch '@|[A-Za-z]:\\|/home/|/Users/|sk-[A-Za-z0-9]|ghp_')
  Check 'usage report is documented' ((Test-Path (Join-Path $Repo 'docs/usage-report.md')) -and ([IO.File]::ReadAllText((Join-Path $Repo 'README.md'), $enc) -match 'usage-report\.md'))

  Write-Host 'Orchestration instructions' -ForegroundColor Cyan
  $rev = [IO.File]::ReadAllText((Join-Path $pl 'agents/code-reviewer.md'), $enc)
  $revDesc = [regex]::Match($rev, '(?m)^description:\s*(.*)$').Groups[1].Value
  $revOut = [regex]::Match($rev, '(?s)## Output(.*?)## Verification').Groups[1].Value
  $revTools = [regex]::Match($rev, '(?m)^tools:\s*(.*)$').Groups[1].Value
  # code-reviewer
  $missingFields = @('Verdict', 'Finding', 'Severity', 'Location', 'Evidence', 'Impact', 'Suggested fix', 'Reviewed', 'Not checked') | Where-Object { $revOut -notmatch [regex]::Escape($_ + ':') }
  Check 'code-reviewer output has Finding, Severity, Location, Evidence, Impact, Suggested fix' (-not $missingFields.Count) "missing: $($missingFields -join ', ')"
  $sevMissing = @('Critical', 'High', 'Medium', 'Low', 'Informational') | Where-Object { $rev -notmatch ('\*\*' + $_ + '\*\* ') }
  Check 'code-reviewer defines the five severity levels' (-not $sevMissing.Count) "missing: $($sevMissing -join ', ')"
  Check 'code-reviewer severity wording matches the spec' (($rev -match 'severe security or data-loss issue') -and ($rev -match 'major functional or security issue') -and ($rev -match 'meaningful bug or reliability issue') -and ($rev -match 'limited impact') -and ($rev -match 'without a confirmed defect'))
  Check 'code-reviewer no longer uses the old Important/Minor levels' ($rev -notmatch '\bImportant\b|\bMinor\b')
  Check 'code-reviewer requires path:line, evidence and a reproducible scenario' (($rev -match 'path:line') -and ($rev -match 'exact `path:line` and evidence') -and ($rev -match 'reproducible scenario'))
  Check 'code-reviewer separates Confirmed findings from Risks' (($rev -match '\*\*Confirmed\*\*') -and ($rev -match '\*\*Risk\*\*') -and ($rev -match 'Never present a Risk as Confirmed'))
  Check 'code-reviewer must not invent findings and reports an empty review honestly' (($rev -match 'No substantiated issues found') -and ($rev -match 'Do not add findings to fill a report') -and ($rev -match 'Not checked'))
  Check 'code-reviewer cannot edit: no Edit/Write tools, and edits only on an explicit implementation task' (($revTools -notmatch 'Edit|Write') -and ($rev -match 'unless the orchestrator explicitly assigns an implementation task') -and ($revDesc -match 'never edits files'))
  Check 'code-reviewer hands security and acceptance work to security and verifier' (($rev -match '→ `security`') -and ($rev -match '→ `verifier`'))
  Check 'code-reviewer description is concise (400 characters or fewer)' ($revDesc.Length -le 400) "$($revDesc.Length) characters"
  Check 'code-reviewer file stays within its size budget (5.5 KB)' ($rev.Length -le 5500) "$($rev.Length) characters"

  # ORCHESTRATOR.md and the playbook
  Check 'trivial tasks are handled directly, with no agent or workflow' (($orch -match 'do it directly, with no workflow and no agent') -and ($skill -match 'Small tasks skip all of it'))
  Check 'the smallest suitable team is chosen' (($orch -match 'smallest team that fits') -and ($skill -match 'Never add an agent that repeats another'))
  Check 'core agents come before general-purpose' (($orch -match '\*\*Core agent first\.\*\*') -and ($orch -match 'only when no core agent fits'))
  Check 'parallel work only when independent and on disjoint files' (($orch -match 'only when they are independent and touch disjoint files') -and ($skill -match 'no shared files and no ordering dependency'))
  Check 'the same task is not sent to several agents without a reason' (($orch -match 'same task or files to two agents without a stated reason') -and ($skill -match 'Do not give two agents the same question'))
  Check 'understanding comes before delegation' ($orch -match '\*\*Understand first\.\*\*')
  Check 'domain skills are loaded on demand only' (($orch -match 'At most 2 installed domain skills') -and ($orch -match 'Load nothing "just in case"'))
  Check 'results are integrated and conflicts settled by evidence' (($orch -match '\*\*Integrate\.\*\*') -and ($orch -match 're-running the disputed check') -and ($skill -match 'Evidence wins'))
  Check 'verification: small changes by the orchestrator, substantive ones by a different agent' (($orch -match 'run the check yourself and quote the output') -and ($orch -match 'a different agent \(`verifier`\) runs the real commands') -and ($skill -match 'a verifier other than the implementer'))
  Check 'honest reporting: no success claim without evidence, incomplete work stated' (($orch -match 'Never claim success without evidence') -and ($orch -match 'what is incomplete or uncertain') -and ($skill -match 'Do not report work as done when part of it failed or was skipped'))
  $hf = @('Objective', 'Relevant files', 'Scope and constraints', 'Expected output', 'Completion criteria') | Where-Object { $skill -notmatch ('(?m)^' + [regex]::Escape($_) + ':') }
  Check 'playbook has the compact handoff format' (-not $hf.Count) "missing: $($hf -join ', ')"
  $hfOrch = @('Objective', 'Relevant files', 'Scope and constraints', 'Expected output', 'Completion criteria') | Where-Object { $orch -notmatch ('`' + [regex]::Escape($_) + ':`') }
  Check 'ORCHESTRATOR carries the five handoff labels itself (the playbook is not loaded for single dispatches)' (-not $hfOrch.Count) "missing: $($hfOrch -join ', ')"
  Check 'ORCHESTRATOR tells every dispatch to name its skills or say none are needed' (($orch -match 'Load with the Skill tool') -and ($orch -match 'No skills needed'))

  # No duplicated or contradictory routing rules; every referenced tool exists.
  $coreNames = @($agentNames | Where-Object { $_ -notlike 'lib-*' })
  $tableRows = @(($orch -split "`n") | Where-Object { $_ -match '^\|' })
  Check 'ORCHESTRATOR has no per-agent routing table (tiers live only in models.json)' (-not $tableRows.Count) "table rows: $($tableRows.Count)"
  $aliasMentions = [regex]::Matches($orch + "`n" + $skill, '\b(opus|sonnet|haiku)\b').Count
  Check 'model aliases appear in the instructions only once (the documented fallback)' ($aliasMentions -le 1) "$aliasMentions mentions"
  $teamRows = @(($skill -split "`n") | Where-Object { $_ -match '^\| .*`(' + ($coreNames -join '|') + ')`' })
  $teamTier = @($teamRows | Where-Object { $_ -match '\b(heavy|standard|light)\b' })
  Check 'the playbook team table does not restate tiers' (-not $teamTier.Count) "rows: $($teamTier.Count)"
  $refs = @(); foreach ($txt in @($orch, $skill)) { foreach ($m in [regex]::Matches($txt, '~/\.claude/([A-Za-z0-9._/-]+)')) { $rel = $m.Groups[1].Value.TrimEnd('.', '/'); if ($rel -notin 'agents', 'skills', 'settings.json') { $refs += $rel } } }
  $refMissing = @($refs | Sort-Object -Unique | Where-Object { -not (Test-Path (Join-Path $pl $_)) })
  Check 'every ~/.claude path named in the instructions exists in the payload' (-not $refMissing.Count) "missing: $($refMissing -join ', ')"
  $scripts = @([regex]::Matches($orch + $skill, '\b[A-Z][A-Za-z]+-[A-Za-z]+\.ps1') | ForEach-Object Value | Sort-Object -Unique)
  $scriptMissing = @($scripts | Where-Object { -not (Get-ChildItem $pl -Recurse -Filter $_ -File) })
  Check 'every script named in the instructions exists' (-not $scriptMissing.Count) "missing: $($scriptMissing -join ', ')"
  $names = @([regex]::Matches($skill, '`(' + ($coreNames -join '|') + ')`') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
  Check 'the playbook names core agents that exist' ($names.Count -ge 8)
  Check 'ORCHESTRATOR stays within its size budget (6,000 bytes)' ($orch.Length -le 6000) "$($orch.Length) characters"
  Check 'playbook stays within its size budget (7,500 characters)' ($skill.Length -le 7500) "$($skill.Length) characters"

  Write-Host 'Pre-existing user setup' -ForegroundColor Cyan
  New-Item -ItemType Directory -Force (Join-Path $cd 'agents') | Out-Null
  [IO.File]::WriteAllText((Join-Path $cd 'agents/backend.md'), "---`nname: backend`ndescription: my own backend agent`n---`nmine`n", $enc)
  [IO.File]::WriteAllText((Join-Path $cd 'agents/my-agent.md'), "---`nname: my-agent`ndescription: unrelated`n---`nx`n", $enc)
  [IO.File]::WriteAllText((Join-Path $cd 'CLAUDE.md'), "# My rules`nAlways be kind.`n", $enc)
  [IO.File]::WriteAllText((Join-Path $cd 'settings.json'), '{ "theme": "dark", "permissions": { "deny": ["Read(~/secret.txt)"] }, "env": { "MY_VAR": "1" } }', $enc)

  Write-Host 'Install' -ForegroundColor Cyan
  $o = Invoke-Script (Join-Path $Repo 'install.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-NoTest')
  Check 'installer runs' (Test-Path (Join-Path $cd 'orchestra/install-manifest.json')) $o
  Check 'user file with the same name is kept' (([IO.File]::ReadAllText((Join-Path $cd 'agents/backend.md'), $enc)) -match 'my own backend agent')
  Check 'unrelated user agent untouched' (Test-Path (Join-Path $cd 'agents/my-agent.md'))
  $cmText = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'), $enc)
  Check 'CLAUDE.md keeps user text and gets one import' (($cmText -match 'Always be kind') -and @([regex]::Matches($cmText, '(?m)^@orchestration/ORCHESTRATOR\.md')).Count -eq 1)
  $s = Get-Content (Join-Path $cd 'settings.json') -Raw | ConvertFrom-Json
  Check 'settings keep user keys' (($s.theme -eq 'dark') -and ($s.env.MY_VAR -eq '1') -and (@($s.permissions.deny) -contains 'Read(~/secret.txt)'))
  Check 'privacy rules added' ((@($s.permissions.deny) -contains 'Read(~/.ssh/**)') -and ($s.env.DISABLE_TELEMETRY -eq '1'))
  Check 'marketplace registered' ($s.extraKnownMarketplaces.'claude-code-orchestra'.source.source -eq 'directory')
  Check 'backup taken before changes' (@(Get-ChildItem $bk -Filter *.zip -ErrorAction SilentlyContinue).Count -ge 1)

  # Replace the user's conflicting agent so the full setup can be checked, as a user would with -Force.
  Invoke-Script (Join-Path $Repo 'install.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-NoTest', '-NoBackup', '-Force') | Out-Null
  Invoke-Script (Join-Path $cd 'tools/Test-ClaudeSetup.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-Ci', '-Quiet') | Out-Null
  $r = Get-Results $cd; $fails = @($r | Where-Object status -eq 'FAIL')
  Check 'setup test passes after install (CI mode)' (-not $fails.Count) (($fails | ForEach-Object { "$($_.id): $($_.detail)" }) -join ' | ')
  Check 'installed setup: models.json checks pass' ((@($r | Where-Object { $_.id -in 'M01', 'M02', 'M03' -and $_.status -eq 'PASS' }).Count -eq 3)) (($r | Where-Object { $_.id -like 'M0*' } | ForEach-Object { "$($_.id)=$($_.status)" }) -join ' ')

  Write-Host 'Idempotency' -ForegroundColor Cyan
  $h1 = (Get-ChildItem $cd -Recurse -File -Force | Where-Object { $_.FullName -notmatch 'test-results|install-manifest' } | ForEach-Object { (Get-FileHash $_.FullName).Hash }) -join ''
  Invoke-Script (Join-Path $Repo 'install.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-NoTest', '-NoBackup') | Out-Null
  $h2 = (Get-ChildItem $cd -Recurse -File -Force | Where-Object { $_.FullName -notmatch 'test-results|install-manifest' } | ForEach-Object { (Get-FileHash $_.FullName).Hash }) -join ''
  Check 'second install changes nothing' ($h1 -eq $h2)
  $cmText = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'), $enc)
  Check 'import not duplicated' (@([regex]::Matches($cmText, '(?m)^@orchestration/ORCHESTRATOR\.md')).Count -eq 1)

  Write-Host 'Fault detection' -ForegroundColor Cyan
  $ag = Join-Path $cd 'agents/verifier.md'; $orig = [IO.File]::ReadAllText($ag, $enc)
  [IO.File]::WriteAllText($ag, $orig.Replace('tools: Read, Grep, Glob, Bash, Skill', 'tools: Read, Grep, Glob, Bash, Edit, Skill'), $enc)
  Invoke-Script (Join-Path $cd 'tools/Test-ClaudeSetup.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-Ci', '-Quiet') | Out-Null
  $r = Get-Results $cd
  Check 'read-only agent given Edit is caught' ((@($r | Where-Object { $_.id -eq 'A05' }).status -eq 'FAIL'))
  Check 'modified payload file is reported' ((@($r | Where-Object { $_.id -eq 'O02' }).status -eq 'WARN'))
  [IO.File]::WriteAllText($ag, $orig, $enc)
  $sp = Join-Path $cd 'settings.json'; $sv = [IO.File]::ReadAllText($sp, $enc)
  [IO.File]::WriteAllText($sp, ($sv -replace '"DISABLE_TELEMETRY":\s*"1"', '"DISABLE_TELEMETRY": "0"'), $enc)
  Invoke-Script (Join-Path $cd 'tools/Test-ClaudeSetup.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-Ci', '-Quiet') | Out-Null
  $r = Get-Results $cd
  Check 'telemetry turned back on is caught' ((@($r | Where-Object { $_.id -eq 'P02' }).status -eq 'FAIL'))
  [IO.File]::WriteAllText($sp, $sv, $enc)

  $mp = Join-Path $cd 'orchestration/models.json'; $mOrig = [IO.File]::ReadAllText($mp, $enc)
  [IO.File]::WriteAllText($mp, ($mOrig -replace '"heavy":\s*"opus"', '"heavy": "fable"'), $enc)
  Invoke-Script (Join-Path $cd 'tools/Test-ClaudeSetup.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-Ci', '-Quiet') | Out-Null
  $r = Get-Results $cd
  Check 'unsupported model in models.json is caught by the setup test' ((@($r | Where-Object { $_.id -eq 'M01' }).status -eq 'FAIL'))
  [IO.File]::WriteAllText($mp, ($mOrig -replace '"architect":\s*"heavy"', '"architect": "light"'), $enc)
  Invoke-Script (Join-Path $Repo 'install.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-NoTest', '-NoBackup') | Out-Null
  Check 're-install keeps a customised models.json' (([IO.File]::ReadAllText($mp, $enc)) -match '"architect":\s*"light"')
  Invoke-Script (Join-Path $cd 'tools/Test-ClaudeSetup.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk, '-Ci', '-Quiet') | Out-Null
  $r = Get-Results $cd
  Check 'a customised models.json still validates (agent-file difference is only a warning)' ((@($r | Where-Object { $_.id -eq 'M01' }).status -eq 'PASS') -and (@($r | Where-Object { $_.id -eq 'A06' }).status -eq 'WARN'))
  [IO.File]::WriteAllText($mp, $mOrig, $enc)

  Write-Host 'Uninstall' -ForegroundColor Cyan
  [IO.File]::AppendAllText((Join-Path $cd 'agents/architect.md'), "`nmy local note`n", $enc)
  $o = Invoke-Script (Join-Path $Repo 'uninstall.ps1') @('-ClaudeDir', $cd, '-BackupRoot', $bk)
  $left = @(Get-ChildItem (Join-Path $cd 'agent-library') -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($cd.Length) }) | Select-Object -First 6
  Check 'installed files removed' (-not (Test-Path (Join-Path $cd 'agent-library')) -and -not (Test-Path (Join-Path $cd 'agents/verifier.md'))) ("left: " + ($left -join ', ') + " | output: " + ($o.Trim() -replace '\s+', ' ' | ForEach-Object { if ($_.Length -gt 600) { $_.Substring($_.Length - 600) } else { $_ } }))
  Check 'user-modified installed file kept' (Test-Path (Join-Path $cd 'agents/architect.md'))
  Check 'unrelated user agent still there' (Test-Path (Join-Path $cd 'agents/my-agent.md'))
  $cmText = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'), $enc)
  Check 'CLAUDE.md import removed, user text kept' (($cmText -match 'Always be kind') -and ($cmText -notmatch 'ORCHESTRATOR'))
  $s = Get-Content (Join-Path $cd 'settings.json') -Raw | ConvertFrom-Json
  Check 'marketplace removed, user settings kept' ((-not ($s.extraKnownMarketplaces.PSObject.Properties.Name -contains 'claude-code-orchestra')) -and $s.theme -eq 'dark' -and $s.env.MY_VAR -eq '1')
  Check 'privacy settings kept by default' ((@($s.permissions.deny) -contains 'Read(~/.ssh/**)'))
  Write-Host 'Restore safety' -ForegroundColor Cyan
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  function New-TestZip([string]$Path, [hashtable]$Entries) {
    $fs = [IO.File]::Open($Path, 'Create'); $za = New-Object IO.Compression.ZipArchive($fs, 'Create')
    foreach ($k in $Entries.Keys) { $e = $za.CreateEntry($k); $w = New-Object IO.StreamWriter($e.Open(), $enc); $w.Write($Entries[$k]); $w.Dispose() }
    $za.Dispose(); $fs.Dispose()
  }
  function Get-TextHash([string]$Text) { $sha = [Security.Cryptography.SHA256]::Create(); [BitConverter]::ToString($sha.ComputeHash($enc.GetBytes($Text))).Replace('-', '') }
  function New-HostileBackup([string]$Path, $Managed, [string]$FilePath = 'agents/a.md', [hashtable]$ExtraEntries = @{}) {
    $entries = @{ 'agents/a.md' = 'from-backup' } + $ExtraEntries
    $man = [pscustomobject]@{ created = 'x'; managed = @($Managed); fileCount = 1; files = @([pscustomobject]@{ path = $FilePath; size = 11; sha256 = (Get-TextHash 'from-backup') }) }
    $entries['manifest.json'] = ($man | ConvertTo-Json -Depth 4)
    New-TestZip $Path $entries
  }
  $rt = Join-Path $tmp 'restore'; $rc = Join-Path $rt 'claude'; $rb = Join-Path $rt 'backups'; $victim = Join-Path $rt 'victim'
  New-Item -ItemType Directory -Force (Join-Path $rc 'agents'), $rb, $victim | Out-Null
  [IO.File]::WriteAllText((Join-Path $rc 'agents/a.md'), 'original', $enc)
  [IO.File]::WriteAllText((Join-Path $rc 'settings.json'), '{"theme":"dark"}', $enc)
  [IO.File]::WriteAllText((Join-Path $rc '.credentials.json'), 'SECRET', $enc)
  [IO.File]::WriteAllText((Join-Path $rc 'history.jsonl'), 'HISTORY', $enc)
  [IO.File]::WriteAllText((Join-Path $victim 'keep.txt'), 'KEEP', $enc)
  $restore = Join-Path $pl 'tools/Restore-ClaudeConfig.ps1'; $backupTool = Join-Path $pl 'tools/Backup-ClaudeConfig.ps1'
  # Run the restore script with confirmation prompts off and stderr captured (a refusal is a thrown error).
  function Invoke-Restore([string[]]$ArgList) {
    $quoted = ($ArgList | ForEach-Object { if ($_ -like '-*') { $_ } else { "'" + ($_ -replace "'", "''") + "'" } }) -join ' '
    $cmd = "`$ConfirmPreference = 'None'; & '" + ($restore -replace "'", "''") + "' " + $quoted
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { & $ps -NoProfile -ExecutionPolicy Bypass -Command $cmd 2>&1 | Out-String } finally { $ErrorActionPreference = $old }
  }
  function Test-Untouched { (Test-Path (Join-Path $rc '.credentials.json')) -and (Test-Path (Join-Path $rc 'history.jsonl')) -and (Test-Path (Join-Path $rc 'settings.json')) -and (Test-Path (Join-Path $victim 'keep.txt')) }

  Invoke-Script $backupTool @('-ClaudeDir', $rc, '-BackupRoot', $rb, '-Label', 'good') | Out-Null
  $good = @(Get-ChildItem $rb -Filter '*_good.zip')[0].FullName
  [IO.File]::WriteAllText((Join-Path $rc 'agents/a.md'), 'changed', $enc)
  $o = Invoke-Restore @('-Backup', $good, '-ClaudeDir', $rc)
  Check 'restore: a genuine backup restores the managed file' ([IO.File]::ReadAllText((Join-Path $rc 'agents/a.md')) -eq 'original') $o
  Check 'restore: credentials, history and settings untouched by a genuine restore' (Test-Untouched)

  $hostile = @(
    @{ name = 'manifest managed ["."]'; managed = @('.'); file = 'agents/a.md'; extra = @{}; extraArgs = @() },
    @{ name = 'manifest managed with ..\victim and -RemoveNew'; managed = @('..\victim'); file = 'agents/a.md'; extra = @{}; extraArgs = @('-RemoveNew') },
    @{ name = 'manifest managed with an absolute path'; managed = @($victim); file = 'agents/a.md'; extra = @{}; extraArgs = @('-RemoveNew') },
    @{ name = 'manifest file path with ..'; managed = @('agents'); file = '..\victim\keep.txt'; extra = @{}; extraArgs = @() },
    @{ name = 'zip entry outside the managed set'; managed = @('agents'); file = 'agents/a.md'; extra = @{ '../escaped.txt' = 'x' }; extraArgs = @() },
    @{ name = 'zip entry for credentials'; managed = @('agents'); file = 'agents/a.md'; extra = @{ '.credentials.json' = 'x' }; extraArgs = @() }
  )
  $i = 0
  foreach ($h in $hostile) {
    $i++; $z = Join-Path $rb "hostile$i.zip"
    New-HostileBackup $z $h.managed $h.file $h.extra
    $o = Invoke-Restore (@('-Backup', $z, '-ClaudeDir', $rc) + $h.extraArgs)
    Check "restore refuses a hostile backup: $($h.name)" ($o -match 'refusing|Refusing') $o
    Check "restore leaves data untouched: $($h.name)" ((Test-Untouched) -and -not (Test-Path (Join-Path $rt 'escaped.txt')) -and ([IO.File]::ReadAllText((Join-Path $rc 'agents/a.md')) -eq 'original')) $o
  }
  Write-Host 'Uninstall safety' -ForegroundColor Cyan
  $uc = Join-Path $rt 'uclaude'; New-Item -ItemType Directory -Force (Join-Path $uc 'orchestra') | Out-Null
  $uman = [pscustomobject]@{ files = @(
    [pscustomobject]@{ path = '..\victim\keep.txt'; sha256 = (Get-TextHash 'KEEP') },
    [pscustomobject]@{ path = $victim + '\keep.txt'; sha256 = (Get-TextHash 'KEEP') }) }
  [IO.File]::WriteAllText((Join-Path $uc 'orchestra/install-manifest.json'), ($uman | ConvertTo-Json -Depth 4), $enc)
  $uo = Invoke-Script (Join-Path $Repo 'uninstall.ps1') @('-ClaudeDir', $uc, '-BackupRoot', (Join-Path $rt 'ubackups'), '-NoBackup')
  Check 'uninstall ignores manifest paths that leave the Claude folder' ((Test-Path (Join-Path $victim 'keep.txt')) -and ([IO.File]::ReadAllText((Join-Path $victim 'keep.txt')) -eq 'KEEP')) $uo
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host "Tests: $passed passed, $failed failed (PowerShell $($PSVersionTable.PSVersion) on $([Environment]::OSVersion.Platform))"
exit $failed
