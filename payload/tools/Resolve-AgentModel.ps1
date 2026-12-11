<#
.SYNOPSIS
  Resolve (or validate) the model for an agent from orchestration/models.json.
.DESCRIPTION
  models.json maps agents to tiers (heavy, standard, light) and tiers to model aliases.
  The orchestrator passes the resolved alias as the `model` of every Agent dispatch.

  -Agent <name>   Print the resolved model for that agent.
  -Validate       Check models.json only. Exit 1 when it has problems.
  -Strict         With -Agent: exit 1 instead of falling back when the config is unusable.

  When the config is missing or invalid (and -Strict is not set) the script prints a warning and falls back:
    1. the `model:` in the agent's own file (agents/<name>.md), when it is a supported alias;
    2. the built-in default for the standard tier (sonnet).
  It never returns an empty model and never means "inherit the parent model".

  No network calls. Windows PowerShell 5.1 and PowerShell 7+.
.EXAMPLE
  pwsh -NoProfile -File ./Resolve-AgentModel.ps1 -Agent architect
  pwsh -NoProfile -File ./Resolve-AgentModel.ps1 -Validate
#>
[CmdletBinding()]
param(
  [string]$Agent,
  [string]$ConfigPath,
  [string]$AgentsDir,
  [switch]$Validate,
  [switch]$Strict,
  [switch]$Json
)
$ErrorActionPreference = 'Stop'
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot '../orchestration/models.json' }
if (-not $AgentsDir) { $AgentsDir = Join-Path $PSScriptRoot '../agents' }

# Supported aliases (the Agent tool's `model` parameter takes an alias, not a full model ID).
$Supported = @('opus', 'sonnet', 'haiku')
$Tiers = @('heavy', 'standard', 'light')
# Built-in fallback. A test keeps this identical to the shipped models.json.
$BuiltIn = @{ heavy = 'opus'; standard = 'sonnet'; light = 'haiku' }

function Get-ConfigProblems($cfg) {
  $p = New-Object System.Collections.Generic.List[string]
  if (-not $cfg) { $p.Add('config is empty'); return $p }
  $names = @($cfg.PSObject.Properties.Name)
  foreach ($k in 'tiers', 'defaultTier', 'agents') { if ($names -notcontains $k) { $p.Add("missing key: $k") } }
  if ($p.Count) { return $p }
  $tierNames = @($cfg.tiers.PSObject.Properties.Name)
  foreach ($t in $Tiers) { if ($tierNames -notcontains $t) { $p.Add("missing tier: $t") } }
  foreach ($t in $tierNames) {
    $m = "$($cfg.tiers.$t)"
    if ($Supported -notcontains $m) { $p.Add("tier '$t' uses unsupported model '$m' (allowed: $($Supported -join ', '))") }
  }
  if ($tierNames -notcontains "$($cfg.defaultTier)") { $p.Add("defaultTier '$($cfg.defaultTier)' is not a tier") }
  foreach ($a in $cfg.agents.PSObject.Properties) {
    if ($tierNames -notcontains "$($a.Value)") { $p.Add("agent '$($a.Name)' uses unknown tier '$($a.Value)'") }
  }
  return $p
}

function Read-Config([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return @{ cfg = $null; problems = @("models.json not found at $path") } }
  try { $cfg = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json }
  catch { return @{ cfg = $null; problems = @("models.json is not valid JSON: $($_.Exception.Message)") } }
  $pr = @(Get-ConfigProblems $cfg)
  return @{ cfg = $cfg; problems = $pr }
}

$r = Read-Config $ConfigPath

if ($Validate) {
  if ($r.problems.Count) { $r.problems | ForEach-Object { Write-Host "models.json: $_" }; exit 1 }
  Write-Host "models.json: OK ($(@($r.cfg.agents.PSObject.Properties).Count) agents)"; exit 0
}
if (-not $Agent) { throw 'Give -Agent <name> or -Validate.' }

$note = ''
if (-not $r.problems.Count) {
  $cfg = $r.cfg
  $mapped = @($cfg.agents.PSObject.Properties.Name) -contains $Agent
  $tier = if ($mapped) { "$($cfg.agents.$Agent)" } else { "$($cfg.defaultTier)" }
  $source = if ($mapped) { 'config' } else { 'default-tier' }
  if (-not $mapped) { $note = 'not a mapped core agent: use it only when no core agent fits, and say why' }
  $out = [pscustomobject]@{ Agent = $Agent; Tier = $tier; Model = "$($cfg.tiers.$tier)"; Source = $source; Note = $note }
} else {
  if ($Strict) { $r.problems | ForEach-Object { [Console]::Error.WriteLine("models.json: $_") }; exit 1 }
  $r.problems | ForEach-Object { Write-Warning "models.json: $_ (using fallback)" }
  $fm = $null
  $f = Join-Path $AgentsDir "$Agent.md"
  if (Test-Path -LiteralPath $f) {
    $t = Get-Content -LiteralPath $f -Raw -Encoding UTF8
    if ($t -match '(?m)^model:\s*(\S+)\s*$') { $fm = $Matches[1] }
  }
  if ($fm -and ($Supported -contains $fm)) { $out = [pscustomobject]@{ Agent = $Agent; Tier = ''; Model = $fm; Source = 'fallback:agent-file'; Note = 'models.json unusable' } }
  else { $out = [pscustomobject]@{ Agent = $Agent; Tier = 'standard'; Model = $BuiltIn.standard; Source = 'fallback:built-in'; Note = 'models.json unusable' } }
}
if ($Json) { $out | ConvertTo-Json -Compress } else { $out }
