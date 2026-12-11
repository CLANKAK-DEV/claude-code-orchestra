<#
.SYNOPSIS
  Search the agent library registry by keywords. Prints the best matches with the host agent to dispatch through.
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/agent-library/tools/Find-Agent.ps1 -Query "glance widget not updating" -Top 3
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Query,
  [int]$Top = 5,
  [string]$Pack,
  [string]$Library,
  [switch]$Json
)
$ErrorActionPreference = 'Stop'
if (-not $Library) { $Library = Split-Path $PSScriptRoot -Parent }
$reg = Get-Content (Join-Path $Library 'registry.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$stop = @('a','an','the','and','or','for','to','of','in','on','with','my','is','it','not','fix','use','when','this','that','app','too','many','new','needs','need','after','from','by','be','our','we','i')
function Get-Stem([string]$w) { foreach ($suf in 'ing','ed','es','s') { if ($w.Length -gt ($suf.Length + 3) -and $w.EndsWith($suf)) { return $w.Substring(0, $w.Length - $suf.Length) } }; return $w }
function Get-Stems([string]$text) { @(($text.ToLower() -split '[^a-z0-9]+') | Where-Object { $_.Length -gt 1 -and $stop -notcontains $_ } | ForEach-Object { Get-Stem $_ }) }
$terms = @(Get-Stems $Query | Select-Object -Unique)
if (-not $terms.Count) { throw 'Query has no searchable terms.' }
function Test-StemMatch([string]$q, [string[]]$words) { foreach ($w in $words) { if ($w -eq $q) { return $true }; if ($q.Length -ge 4 -and $w.Length -ge 4 -and ($w.StartsWith($q) -or $q.StartsWith($w))) { return $true } }; return $false }
# Index once: stems per agent, then IDF per query term (rare terms count more than generic ones like "api" or "test").
$index = foreach ($a in $reg.agents) { [pscustomobject]@{ a = $a; name = (Get-Stems ($a.name -replace '-', ' ')); desc = (Get-Stems "$($a.description)"); extra = (Get-Stems ("$($a.pack) " + (@($a.skills) -join ' '))) } }
$N = @($index).Count; $idf = @{}
foreach ($q in $terms) { $df = @($index | Where-Object { (Test-StemMatch $q $_.name) -or (Test-StemMatch $q $_.desc) }).Count; $idf[$q] = [math]::Log(($N + 1) / ($df + 1)) + 0.1 }
$scored = foreach ($x in $index) {
  if ($Pack -and $x.a.pack -ne $Pack) { continue }
  $s = 0.0
  foreach ($q in $terms) {
    $w = 0; if (Test-StemMatch $q $x.name) { $w += 3 }; if (Test-StemMatch $q $x.desc) { $w += 2 }; if (Test-StemMatch $q $x.extra) { $w += 0.5 }
    $s += $w * $idf[$q]
  }
  if ($s -gt 0) { [pscustomobject]@{ score = [math]::Round($s, 2); id = $x.a.id; access = $x.a.access; host = $x.a.host; model = $x.a.model; path = (Join-Path $Library $x.a.path); description = $x.a.description } }
}
$res = @($scored | Sort-Object score -Descending | Select-Object -First $Top)
if ($Json) { $res | ConvertTo-Json -Depth 3; return }
if (-not $res.Count) { "No match for '$Query'. Use a core agent or the main session."; return }
$res | Format-Table score, id, access, host, model -AutoSize | Out-String -Width 160
"Dispatch: read the agent file, then call the host agent (Agent tool, subagent_type = host) with <agent-definition>file body</agent-definition><task>...</task>, the model shown, and the skills named in the file."
