<#
.SYNOPSIS
  Offline usage and orchestration report for Claude Code session transcripts.
.DESCRIPTION
  Reads the *.jsonl transcripts under a directory YOU choose (-Path is required; nothing is read
  automatically) and reports what the files actually contain:

    MEASURED  token counts (uncached input, cache creation, cache read, output), by model
    MEASURED  agent dispatches (count, explicit model or not, subagent types)
    MEASURED  skill invocations, plus skills listed as available but never invoked
    MEASURED  first-response context size of fresh sessions (when it can be identified)
    ESTIMATED cost, only from prices YOU provide in a prices file; "not configured" otherwise

  No network calls, no hooks, no telemetry. Transcript text is never printed or exported: only
  counts, model names, skill names and subagent type names appear in the output.

  Counting rules (see docs/usage-report.md):
    * Claude Code writes one record per streamed content block, so the same API response
      (same message.id) appears several times with identical usage. Each message.id is counted once,
      across all files, so forked or resumed sessions do not double-count.
    * Cache tokens are reported separately from uncached input. They are billed differently.
    * Records without usage, with partial usage, or that are not valid JSON are counted and skipped,
      never guessed.

  Windows PowerShell 5.1 and PowerShell 7+.
.PARAMETER Path
  Directory (searched recursively for *.jsonl) or a single .jsonl file. Required.
.PARAMETER PricesPath
  Optional prices file (see prices.example.json). Without it, cost is "not configured".
.PARAMETER Since
  Only analyze files last written on or after this date/time.
.PARAMETER Json
  Print the report as JSON on stdout instead of the terminal text.
.PARAMETER JsonPath
  Also write the JSON report to this file (it must not be inside the transcript directory).
.EXAMPLE
  pwsh -NoProfile -File ./Get-UsageReport.ps1 -Path D:\exported-transcripts
.EXAMPLE
  pwsh -NoProfile -File ./Get-UsageReport.ps1 -Path .\sessions -PricesPath .\prices.json -JsonPath .\report.json
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Path,
  [string]$PricesPath,
  [datetime]$Since,
  [switch]$Json,
  [string]$JsonPath
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path)) { Write-Error "Path not found: $Path"; exit 2 }
$rootItem = Get-Item -LiteralPath $Path -Force
$rootDir = if ($rootItem.PSIsContainer) { $rootItem.FullName } else { $rootItem.DirectoryName }
$files = @()
if ($rootItem.PSIsContainer) { $files = @(Get-ChildItem -LiteralPath $rootItem.FullName -Recurse -File -Force -Filter '*.jsonl') }
else { $files = @($rootItem) }
if ($PSBoundParameters.ContainsKey('Since')) { $files = @($files | Where-Object { $_.LastWriteTime -ge $Since }) }
if ($JsonPath) {
  $jp = [IO.Path]::GetFullPath($JsonPath)
  if ($jp.StartsWith($rootDir, [StringComparison]::OrdinalIgnoreCase) -and $rootItem.PSIsContainer) { Write-Error '-JsonPath must be outside the transcript directory.'; exit 2 }
}

# ---------- helpers ----------
$asstRx = New-Object System.Text.RegularExpressions.Regex('"type"\s*:\s*"assistant"', 'Compiled')
function ConvertTo-Count($v) {
  # Returns a non-negative [long], or $null when the value is missing or not a plain number.
  if ($null -eq $v) { return $null }
  if ($v -is [string]) { $n = 0L; if ([long]::TryParse($v, [ref]$n) -and $n -ge 0) { return $n } else { return $null } }
  if ($v -is [ValueType] -and $v -isnot [bool]) { try { $n = [long]$v; if ($n -ge 0) { return $n } } catch { } }
  return $null
}
function Get-Prop($obj, [string]$name) {
  if ($null -eq $obj -or $obj -is [string] -or $obj -is [ValueType]) { return $null }
  $p = $obj.PSObject.Properties[$name]
  if ($null -eq $p) { return $null }
  return $p.Value
}
function Get-SessionKey([string]$full) {
  $rel = $full.Substring([Math]::Min($rootDir.Length, $full.Length)).TrimStart('\', '/')
  $parts = @($rel -split '[\\/]')
  $i = [Array]::IndexOf($parts, 'subagents')
  if ($i -gt 0) { return (($parts[0..($i - 1)]) -join '/') }
  return ([IO.Path]::ChangeExtension($rel, $null)).TrimEnd('.').Replace('\', '/')
}
function Add-Tally($table, [string]$key, [long]$by = 1) { if ($table.ContainsKey($key)) { $table[$key] += $by } else { $table[$key] = $by } }

# ---------- accumulators ----------
$P = [ordered]@{ filesScanned = 0; mainFiles = 0; subagentFiles = 0; linesRead = 0; malformedLines = 0; assistantRecords = 0
  duplicateRecordsSkipped = 0; syntheticRecordsSkipped = 0; recordsWithoutUsage = 0; recordsWithPartialUsage = 0; recordsWithoutMessageId = 0 }
$seenMsg = @{}
$seenTool = @{}
$models = @{}        # model -> @{ responses; input; cc; cc5; cc1; ccUnsplit; cr; out }
$tot = @{ main = 0L; sub = 0L }
$sessions = @{}      # key -> $true
$listed = @{}        # sessionKey -> @{ skillLower = displayName }
$invoked = @{}       # skill -> count
$invokedIn = @{}     # skill -> @{ sessionKey = $true }
$disp = @{ total = 0L; explicitModel = 0L; noModel = 0L; noType = 0L; byType = @{}; byModel = @{} }
$firstTurn = New-Object System.Collections.ArrayList
$ftRejected = 0

foreach ($f in $files) {
  $P.filesScanned++
  $key = Get-SessionKey $f.FullName
  $isSub = ($f.FullName -match '[\\/]subagents[\\/]')
  if ($isSub) { $P.subagentFiles++ } else { $P.mainFiles++ }
  $sessions[$key] = $true
  $sawAssistant = $false; $freshOk = $true; $sawFirstMsg = $false
  $reader = $null
  try { $reader = [IO.File]::OpenText($f.FullName) } catch { $P.malformedLines++; continue }
  try {
    while ($null -ne ($line = $reader.ReadLine())) {
      $line = $line.Trim()
      if ($line.Length -eq 0) { continue }
      $P.linesRead++
      if (-not ($line.StartsWith('{') -and $line.EndsWith('}'))) { $P.malformedLines++; continue }

      $isAsst = $asstRx.IsMatch($line)
      $isListing = (-not $isAsst) -and $line.Contains('skill_listing')
      $needFresh = (-not $sawAssistant) -and (-not $isSub) -and (-not $isAsst) -and ($line.Contains('"parentUuid"') -or $line.Contains('derived-from') -or $line.Contains('isCompactSummary'))
      if (-not ($isAsst -or $isListing -or $needFresh)) { continue }

      $o = $null
      try { $o = $line | ConvertFrom-Json } catch { $P.malformedLines++; continue }
      if ($null -eq $o) { $P.malformedLines++; continue }
      $type = Get-Prop $o 'type'

      if ($type -eq 'attachment') {
        $a = Get-Prop $o 'attachment'
        if ((Get-Prop $a 'type') -eq 'skill_listing') {
          if (-not $listed.ContainsKey($key)) { $listed[$key] = @{} }
          foreach ($n in @(Get-Prop $a 'names')) { if ($n -is [string] -and $n.Length -gt 0) { $listed[$key][$n.ToLowerInvariant()] = $n } }
        }
        continue
      }
      if (-not $isAsst -and $needFresh) {
        if ($type -eq 'derived-from' -or (Get-Prop $o 'isCompactSummary') -eq $true) { $freshOk = $false }
        elseif (($type -eq 'user' -or $type -eq 'assistant') -and -not $sawFirstMsg) { $sawFirstMsg = $true; if ($null -ne (Get-Prop $o 'parentUuid')) { $freshOk = $false } }
        continue
      }
      if ($type -ne 'assistant') { continue }

      # ----- assistant record -----
      $P.assistantRecords++
      $msg = Get-Prop $o 'message'
      if ($null -eq $msg) { $P.recordsWithoutUsage++; continue }
      if (-not $sawFirstMsg -and -not $isSub) { $sawFirstMsg = $true; if ($null -ne (Get-Prop $o 'parentUuid')) { $freshOk = $false } }
      $mid = Get-Prop $msg 'id'
      $firstSight = $true
      if ($mid -is [string] -and $mid.Length -gt 0) {
        if ($seenMsg.ContainsKey($mid)) { $firstSight = $false; $P.duplicateRecordsSkipped++ } else { $seenMsg[$mid] = $true }
      } else { $P.recordsWithoutMessageId++ }

      # tool uses (dispatches, skills): every record can carry its own content block, so read them all
      # and de-duplicate by tool_use id instead of by message.id.
      if ($true) {
        $content = Get-Prop $msg 'content'
        if ($content -isnot [string]) {
          foreach ($b in @($content)) {
            if ((Get-Prop $b 'type') -ne 'tool_use') { continue }
            $tid = Get-Prop $b 'id'
            if ($tid -is [string] -and $tid.Length -gt 0) { if ($seenTool.ContainsKey($tid)) { continue } else { $seenTool[$tid] = $true } }
            $tn = Get-Prop $b 'name'; $inp = Get-Prop $b 'input'
            if ($tn -eq 'Agent' -or $tn -eq 'Task') {
              $disp.total++
              $st = Get-Prop $inp 'subagent_type'; $dm = Get-Prop $inp 'model'
              if ($st -is [string] -and $st.Length -gt 0) { Add-Tally $disp.byType $st } else { $disp.noType++; $st = '(none given)'; Add-Tally $disp.byType $st }
              if ($dm -is [string] -and $dm.Length -gt 0) { $disp.explicitModel++; Add-Tally $disp.byModel $dm } else { $disp.noModel++ }
            } elseif ($tn -eq 'Skill') {
              $sn = Get-Prop $inp 'skill'
              if ($sn -is [string] -and $sn.Length -gt 0) {
                Add-Tally $invoked $sn
                if (-not $invokedIn.ContainsKey($sn)) { $invokedIn[$sn] = @{} }
                $invokedIn[$sn][$key] = $true
              }
            }
          }
        }
      }
      if (-not $firstSight) { continue }

      $u = Get-Prop $msg 'usage'
      if ($null -eq $u -or $u -is [string] -or $u -is [ValueType]) { $P.recordsWithoutUsage++; if (-not $sawAssistant) { $sawAssistant = $true; if (-not $isSub) { $ftRejected++ } }; continue }
      $model = Get-Prop $msg 'model'
      if ($model -isnot [string] -or $model.Length -eq 0) { $model = '(unknown)' }
      if ($model -eq '<synthetic>') { $P.syntheticRecordsSkipped++; continue }

      $in = ConvertTo-Count (Get-Prop $u 'input_tokens')
      $cc = ConvertTo-Count (Get-Prop $u 'cache_creation_input_tokens')
      $cr = ConvertTo-Count (Get-Prop $u 'cache_read_input_tokens')
      $out = ConvertTo-Count (Get-Prop $u 'output_tokens')
      if ($null -eq $in -or $null -eq $cc -or $null -eq $cr -or $null -eq $out) { $P.recordsWithPartialUsage++ }
      $ccObj = Get-Prop $u 'cache_creation'
      $c5 = ConvertTo-Count (Get-Prop $ccObj 'ephemeral_5m_input_tokens')
      $c1 = ConvertTo-Count (Get-Prop $ccObj 'ephemeral_1h_input_tokens')
      $unsplit = 0L
      if ($null -ne $cc) {
        if ($null -ne $c5 -and $null -ne $c1 -and ($c5 + $c1) -eq $cc) { }            # fully split
        elseif ($null -ne $c5 -or $null -ne $c1) { $unsplit = $cc - [long]($c5) - [long]($c1); if ($unsplit -lt 0) { $unsplit = 0 } }
        else { $unsplit = $cc }
      }
      if (-not $models.ContainsKey($model)) { $models[$model] = @{ responses = 0L; input = 0L; cc = 0L; cc5 = 0L; cc1 = 0L; ccUnsplit = 0L; cr = 0L; out = 0L } }
      $m = $models[$model]
      $m.responses++; $m.input += [long]$in; $m.cc += [long]$cc; $m.cr += [long]$cr; $m.out += [long]$out
      if ($null -ne $cc) { $m.cc5 += [long]$c5; $m.cc1 += [long]$c1; $m.ccUnsplit += $unsplit }
      $tk = if ($isSub) { 'sub' } else { 'main' }
      $tot[$tk] += [long]$in + [long]$cc + [long]$cr + [long]$out

      # first-turn: the first assistant response of a top-level session, only when the session is fresh and usage is complete
      if (-not $sawAssistant -and -not $isSub) {
        $sawAssistant = $true
        $complete = ($null -ne $in -and $null -ne $cc -and $null -ne $cr -and $null -ne $out)
        if ($freshOk -and $sawFirstMsg -and $complete) {
          [void]$firstTurn.Add([pscustomobject]@{ model = $model; uncachedInput = [long]$in; cacheCreation = [long]$cc; cacheRead = [long]$cr; contextTokens = [long]$in + [long]$cc + [long]$cr })
        } else { $ftRejected++ }
      } elseif (-not $sawAssistant) { $sawAssistant = $true }
    }
  } finally { if ($reader) { $reader.Dispose() } }
}

# ---------- prices ----------
$prices = $null; $priceNote = 'not configured (no -PricesPath given)'; $priceCurrency = ''
if ($PricesPath) {
  try {
    $prices = Get-Content -LiteralPath $PricesPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $priceCurrency = [string](Get-Prop $prices 'currency')
    if ($null -eq (Get-Prop $prices 'models')) { $prices = $null; $priceNote = 'not configured (prices file has no "models" section)' } else { $priceNote = '' }
  } catch { $prices = $null; $priceNote = "not configured (prices file unreadable: $($_.Exception.Message))" }
}
function Get-Rate($pm, [string]$field) { $v = Get-Prop $pm $field; if ($v -is [string] -or $null -eq $v -or $v -is [bool]) { return $null }; try { $d = [decimal]$v; if ($d -lt 0) { return $null }; return $d } catch { return $null } }

# ---------- assemble ----------
$modelRows = @()
$costRows = @(); $estTotal = [decimal]0; $pricedCount = 0
foreach ($name in ($models.Keys | Sort-Object { -1 * ($models[$_].input + $models[$_].cc + $models[$_].cr + $models[$_].out) })) {
  $m = $models[$name]
  $modelRows += [pscustomobject][ordered]@{ model = $name; responses = $m.responses; uncachedInputTokens = $m.input; cacheCreationTokens = $m.cc
    cacheCreation5mTokens = $m.cc5; cacheCreation1hTokens = $m.cc1; cacheCreationUnsplitTokens = $m.ccUnsplit; cacheReadTokens = $m.cr; outputTokens = $m.out }
  $status = 'not configured'; $cost = $null; $why = $priceNote
  if ($prices) {
    $pm = $null; $mp = Get-Prop $prices 'models'; if ($mp) { $pm = $mp.PSObject.Properties[$name]; if ($pm) { $pm = $pm.Value } }
    if (-not $pm) { $why = 'model not in prices file' }
    else {
      $need = @(); $costSum = [decimal]0
      foreach ($pair in @(@('input', $m.input), @('output', $m.out), @('cache_read', $m.cr), @('cache_write_5m', $m.cc5), @('cache_write_1h', $m.cc1))) {
        if ($pair[1] -gt 0) { $r = Get-Rate $pm $pair[0]; if ($null -eq $r) { $need += $pair[0] } else { $costSum += [decimal]$pair[1] * $r / 1000000 } }
      }
      if ($m.ccUnsplit -gt 0) { $need += 'cache creation split (5m/1h) missing in transcript' }
      if ($need.Count -gt 0) { $why = 'missing: ' + ($need -join ', ') } else { $status = 'estimated'; $cost = $costSum; $why = ''; $estTotal += $costSum; $pricedCount++ }
    }
  }
  $costRows += [pscustomobject][ordered]@{ model = $name; status = $status; estimatedCost = $cost; reason = $why }
}
$allPriced = ($models.Count -gt 0 -and $pricedCount -eq $models.Count)

$sum = @{ input = 0L; cc = 0L; cc5 = 0L; cc1 = 0L; ccU = 0L; cr = 0L; out = 0L; resp = 0L }
foreach ($m in $models.Values) { $sum.input += $m.input; $sum.cc += $m.cc; $sum.cc5 += $m.cc5; $sum.cc1 += $m.cc1; $sum.ccU += $m.ccUnsplit; $sum.cr += $m.cr; $sum.out += $m.out; $sum.resp += $m.responses }

# skills
$sessCount = $sessions.Count
$listedSessions = @($listed.Keys)
$universe = @{}
foreach ($k in $listed.Keys) { foreach ($lk in $listed[$k].Keys) { $universe[$lk] = $listed[$k][$lk] } }
$skillRows = @()
foreach ($lk in ($universe.Keys | Sort-Object)) {
  $avail = 0; foreach ($k in $listedSessions) { if ($listed[$k].ContainsKey($lk)) { $avail++ } }
  $cnt = 0L; $inSess = 0
  foreach ($sn in $invoked.Keys) { if ($sn.ToLowerInvariant() -eq $lk) { $cnt += $invoked[$sn]; $inSess += $invokedIn[$sn].Count } }
  $skillRows += [pscustomobject][ordered]@{ skill = $universe[$lk]; invocations = $cnt; sessionsInvoked = $inSess; availableInSessions = $avail
    unavailableInSessions = ($listedSessions.Count - $avail); sessionsWithoutListing = ($sessCount - $listedSessions.Count) }
}
$notListed = @(); foreach ($sn in ($invoked.Keys | Sort-Object)) { if (-not $universe.ContainsKey($sn.ToLowerInvariant())) { $notListed += [pscustomobject][ordered]@{ skill = $sn; invocations = $invoked[$sn] } } }

# first turn
$ftSummary = $null
if ($firstTurn.Count -gt 0) {
  $ctx = @($firstTurn | ForEach-Object { $_.contextTokens } | Sort-Object)
  $mid = [int][Math]::Floor(($ctx.Count - 1) / 2)
  $med = if ($ctx.Count % 2 -eq 1) { $ctx[$mid] } else { [long][Math]::Round(($ctx[$mid] + $ctx[$mid + 1]) / 2) }
  $ftSummary = [ordered]@{ sessions = $firstTurn.Count; contextTokensMin = $ctx[0]; contextTokensMedian = $med; contextTokensMax = $ctx[-1]
    meanUncachedInput = [long][Math]::Round(($firstTurn | Measure-Object uncachedInput -Average).Average)
    meanCacheCreation = [long][Math]::Round(($firstTurn | Measure-Object cacheCreation -Average).Average)
    meanCacheRead = [long][Math]::Round(($firstTurn | Measure-Object cacheRead -Average).Average)
    notIdentified = $ftRejected }
}

$limitations = @(
  'Token counts are the API usage fields written in the transcripts. Files that were deleted, truncated or never written are not counted.'
  'Each message.id is counted once across all analyzed files; records without a message.id cannot be de-duplicated.'
  '"No explicit model" means the Agent call had no model parameter. The agent may still have run on its own file model: or the CLAUDE_CODE_SUBAGENT_MODEL / parent model. See the by-model usage for what actually ran.'
  'Skill counts cover calls to the Skill tool only. Skills loaded by slash commands, hooks or plugins that do not use the Skill tool are not counted.'
  'Availability comes from skill_listing records. Sessions without one have unknown availability, so they are excluded from "unavailable".'
  'First-turn usage is the first assistant response of a session that starts with no parent record and no resume/compact marker; it includes your first prompt and everything loaded at startup.'
  'Cost is an estimate: measured tokens multiplied by prices you supplied. Subscription plans, discounts, fast mode and tool-use surcharges are not modelled.'
)
if ($P.malformedLines -gt 0) { $limitations += "$($P.malformedLines) line(s) were not valid JSON objects and were skipped." }

$report = [ordered]@{
  tool = 'Get-UsageReport'; schemaVersion = 1; generatedAt = (Get-Date).ToString('s')
  sessions = [ordered]@{ analyzed = $sessCount; filesScanned = $P.filesScanned; mainFiles = $P.mainFiles; subagentFiles = $P.subagentFiles }
  parsing = [ordered]@{ linesRead = $P.linesRead; malformedLines = $P.malformedLines; assistantRecords = $P.assistantRecords; responsesCounted = $sum.resp
    duplicateRecordsSkipped = $P.duplicateRecordsSkipped; syntheticRecordsSkipped = $P.syntheticRecordsSkipped; recordsWithoutUsage = $P.recordsWithoutUsage
    recordsWithPartialUsage = $P.recordsWithPartialUsage; recordsWithoutMessageId = $P.recordsWithoutMessageId }
  tokensMeasured = [ordered]@{ uncachedInput = $sum.input; cacheCreation = $sum.cc; cacheCreation5m = $sum.cc5; cacheCreation1h = $sum.cc1; cacheCreationUnsplit = $sum.ccU
    cacheRead = $sum.cr; output = $sum.out; inputSideTotal = ($sum.input + $sum.cc + $sum.cr)
    mainSessionTokens = $tot.main; subagentTokens = $tot.sub }
  byModel = $modelRows
  dispatches = [ordered]@{ total = $disp.total; withExplicitModel = $disp.explicitModel; withoutExplicitModel = $disp.noModel; withoutSubagentType = $disp.noType
    generalPurpose = [long]($(if ($disp.byType.ContainsKey('general-purpose')) { $disp.byType['general-purpose'] } else { 0 }))
    generalPurposeShare = $(if ($disp.total -gt 0) { [Math]::Round(100 * ($(if ($disp.byType.ContainsKey('general-purpose')) { $disp.byType['general-purpose'] } else { 0 })) / $disp.total, 1) } else { $null })
    bySubagentType = @($disp.byType.Keys | Sort-Object { -1 * $disp.byType[$_] } | ForEach-Object { [pscustomobject][ordered]@{ type = $_; count = $disp.byType[$_] } })
    byExplicitModel = @($disp.byModel.Keys | Sort-Object | ForEach-Object { [pscustomobject][ordered]@{ model = $_; count = $disp.byModel[$_] } }) }
  skills = [ordered]@{ invocationsTotal = [long](($invoked.Values | Measure-Object -Sum).Sum); sessionsWithListing = $listedSessions.Count; sessionsWithoutListing = ($sessCount - $listedSessions.Count)
    listed = $skillRows; invokedButNotListed = $notListed }
  firstTurn = $ftSummary
  cost = [ordered]@{ status = $(if ($allPriced) { 'estimated' } elseif ($pricedCount -gt 0) { 'partial' } else { 'not configured' }); currency = $priceCurrency
    note = 'Estimated = measured tokens x the prices in your prices file. Never a billing figure.'
    estimatedTotal = $(if ($allPriced) { $estTotal } else { $null }); pricedSubtotal = $(if ($pricedCount -gt 0) { $estTotal } else { $null })
    modelsPriced = $pricedCount; modelsTotal = $models.Count; reasonIfNotConfigured = $priceNote; perModel = $costRows }
  limitations = $limitations
}

$jsonText = $report | ConvertTo-Json -Depth 8
if ($JsonPath) { [IO.File]::WriteAllText($jp, $jsonText, (New-Object System.Text.UTF8Encoding($false))) }
if ($Json) { $jsonText; exit 0 }

# ---------- terminal output ----------
function N($v) { if ($null -eq $v) { return '-' }; return ([long]$v).ToString('N0') }
$sb = New-Object System.Text.StringBuilder
function Out-Line([string]$s = '') { [void]$sb.AppendLine($s) }
Out-Line 'Claude Code usage report (offline)'
Out-Line '===================================='
Out-Line "Sessions analyzed : $sessCount  ($($P.mainFiles) main file(s), $($P.subagentFiles) subagent file(s))"
Out-Line "Responses counted : $(N $sum.resp)  (duplicate stream records skipped: $(N $P.duplicateRecordsSkipped))"
if ($sessCount -eq 0) { Out-Line ''; Out-Line 'No .jsonl transcripts found under the given path. Nothing to report.' }
Out-Line ''
Out-Line 'TOKENS (measured from transcript usage fields)'
Out-Line ("  Uncached input   : {0,16}   tokens sent fresh each time" -f (N $sum.input))
Out-Line ("  Cache creation   : {0,16}   written to the prompt cache (5m: {1}, 1h: {2}, split unknown: {3})" -f (N $sum.cc), (N $sum.cc5), (N $sum.cc1), (N $sum.ccU))
Out-Line ("  Cache read       : {0,16}   re-read from the cache" -f (N $sum.cr))
Out-Line ("  Output           : {0,16}" -f (N $sum.out))
Out-Line ("  Input side total : {0,16}   = uncached + cache creation + cache read (context processed, not what you paid for)" -f (N ($sum.input + $sum.cc + $sum.cr)))
Out-Line '  Cache creation and cache read are billed at different rates than uncached input; they are never added into "uncached input".'
Out-Line ("  Main sessions: {0}   Subagents: {1}   (all four token kinds)" -f (N $tot.main), (N $tot.sub))
Out-Line ''
Out-Line 'BY MODEL'
if ($modelRows.Count -eq 0) { Out-Line '  (no usage data found)' }
else {
  Out-Line ('  {0,-28} {1,9} {2,14} {3,14} {4,16} {5,12}' -f 'model', 'responses', 'uncached in', 'cache create', 'cache read', 'output')
  foreach ($r in $modelRows) { Out-Line ('  {0,-28} {1,9} {2,14} {3,14} {4,16} {5,12}' -f $r.model, (N $r.responses), (N $r.uncachedInputTokens), (N $r.cacheCreationTokens), (N $r.cacheReadTokens), (N $r.outputTokens)) }
}
Out-Line ''
Out-Line 'COST'
if ($report.cost.status -eq 'not configured') {
  Out-Line "  not configured$(if ($priceNote) { ' - ' + $priceNote.Replace('not configured ', '').Trim('()') })."
  Out-Line '  Token counts above are measured; no cost is shown without your own prices.'
  foreach ($c in $costRows) { if ($prices) { Out-Line ("    {0,-28} not configured ({1})" -f $c.model, $c.reason) } }
}
else {
  $cur = if ($priceCurrency) { " $priceCurrency" } else { '' }
  if ($allPriced) { Out-Line ("  ESTIMATED total: {0:N4}{1}  (measured tokens x your prices; not a billing figure)" -f $estTotal, $cur) }
  else { Out-Line ("  PARTIAL: estimated subtotal {0:N4}{1} for {2} of {3} model(s); no total because some models are not priced" -f $estTotal, $cur, $pricedCount, $models.Count) }
  foreach ($c in $costRows) { if ($c.status -eq 'estimated') { Out-Line ("    {0,-28} {1:N4}" -f $c.model, $c.estimatedCost) } else { Out-Line ("    {0,-28} not configured ({1})" -f $c.model, $c.reason) } }
}
Out-Line ''
Out-Line 'AGENT DISPATCHES'
if ($disp.total -eq 0) { Out-Line '  none found' }
else {
  Out-Line ("  Total: {0}   with explicit model: {1}   without: {2}   no subagent_type: {3}" -f $disp.total, $disp.explicitModel, $disp.noModel, $disp.noType)
  $gp = $report.dispatches.generalPurpose
  Out-Line ("  general-purpose: {0} ({1}%)" -f $gp, $report.dispatches.generalPurposeShare)
  foreach ($t in $report.dispatches.bySubagentType) { Out-Line ("    {0,-24} {1}" -f $t.type, $t.count) }
  if ($report.dispatches.byExplicitModel.Count -gt 0) { Out-Line ('  explicit models: ' + (($report.dispatches.byExplicitModel | ForEach-Object { "$($_.model) x$($_.count)" }) -join ', ')) }
  Out-Line '  ("without explicit model" = no model parameter on the call; the agent may still have used its own file model.)'
}
Out-Line ''
Out-Line 'SKILLS (Skill tool calls)'
Out-Line ("  Invocations: {0}   sessions with a skill listing: {1} of {2}" -f $report.skills.invocationsTotal, $listedSessions.Count, $sessCount)
$used = @($skillRows | Where-Object { $_.invocations -gt 0 } | Sort-Object invocations -Descending)
foreach ($s in $used) { Out-Line ("    {0,-32} {1} call(s) in {2} session(s)" -f $s.skill, $s.invocations, $s.sessionsInvoked) }
$never = @($skillRows | Where-Object { $_.invocations -eq 0 })
if ($never.Count -gt 0) {
  Out-Line ("  Available but never invoked ({0}); (k/n) = listed in only k of the n sessions that have a listing:" -f $never.Count)
  $shown = @($never | Select-Object -First 40)
  Out-Line ('    ' + (($shown | ForEach-Object { if ($_.unavailableInSessions -gt 0) { "$($_.skill) ($($_.availableInSessions)/$($listedSessions.Count))" } else { $_.skill } }) -join ', '))
  if ($never.Count -gt $shown.Count) { Out-Line ("    ... and {0} more (the full list is in the JSON report: skills.listed)" -f ($never.Count - $shown.Count)) }
}
if ($notListed.Count -gt 0) { Out-Line ('  Invoked but not in any listing (name differs or listing missing): ' + (($notListed | ForEach-Object { "$($_.skill) x$($_.invocations)" }) -join ', ')) }
if ($listedSessions.Count -eq 0 -and $sessCount -gt 0) { Out-Line '  No skill listing found: availability is unknown, so "never invoked" cannot be reported.' }
Out-Line ''
Out-Line 'FIRST-TURN USAGE (fresh sessions only)'
if ($null -eq $ftSummary) { Out-Line ("  none identified reliably ({0} session(s) rejected: resumed/compacted, or usage incomplete)" -f $ftRejected) }
else {
  Out-Line ("  Sessions: {0} (not identified: {1})" -f $ftSummary.sessions, $ftSummary.notIdentified)
  Out-Line ("  Context at first response: min {0}  median {1}  max {2} tokens" -f (N $ftSummary.contextTokensMin), (N $ftSummary.contextTokensMedian), (N $ftSummary.contextTokensMax))
  Out-Line ("  Mean split: uncached {0}, cache creation {1}, cache read {2}" -f (N $ftSummary.meanUncachedInput), (N $ftSummary.meanCacheCreation), (N $ftSummary.meanCacheRead))
}
Out-Line ''
Out-Line 'PARSING'
Out-Line ("  Lines read: {0}   malformed: {1}   assistant records without usage: {2}   with partial usage: {3}   synthetic skipped: {4}   without message id: {5}" -f (N $P.linesRead), (N $P.malformedLines), (N $P.recordsWithoutUsage), (N $P.recordsWithPartialUsage), (N $P.syntheticRecordsSkipped), (N $P.recordsWithoutMessageId))
Out-Line 'LIMITATIONS'
foreach ($l in $limitations) { Out-Line ("  - " + $l) }
$sb.ToString().TrimEnd()
