<#
.SYNOPSIS
  Build agent-library/registry.json from packs/*/agents/*.md (frontmatter + provenance comment + Skills section).
.DESCRIPTION
  Run after adding or editing library agents. No network calls. Windows PowerShell 5.1 and PowerShell 7+.
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/agent-library/tools/Build-AgentRegistry.ps1
#>
[CmdletBinding()]
param([string]$Library)
$ErrorActionPreference = 'Stop'
if (-not $Library) { $Library = Split-Path $PSScriptRoot -Parent }
$enc = New-Object System.Text.UTF8Encoding($false)
$dot =[regex]::Escape([string][char]0x00B7)
$provRx = "<!--\s*access:\s*(read|run|write)\s*$dot\s*pack:\s*([a-z0-9-]+)\s*$dot\s*source:\s*(.*?)\s*$dot\s*license:\s*([^$([char]0x00B7)]+?)\s*$dot"
$hostFor = @{ read = 'lib-reader'; run = 'lib-runner'; write = 'lib-writer' }
$entries = New-Object System.Collections.Generic.List[object]
foreach ($f in (Get-ChildItem (Join-Path $Library 'packs') -Recurse -Filter *.md -File | Where-Object { $_.Directory.Name -eq 'agents' } | Sort-Object FullName)) {
  $lines = [IO.File]::ReadAllText($f.FullName, $enc).TrimStart([char]0xFEFF) -split "`r?`n"
  if ($lines[0].Trim() -ne '---') { Write-Warning "no frontmatter: $($f.FullName)"; continue }
  $fm = @{}; $i = 1
  while ($i -lt $lines.Count -and $lines[$i].Trim() -ne '---') { if ($lines[$i] -match '^([A-Za-z0-9_-]+):\s*(.*)$') { $fm[$Matches[1]] = $Matches[2].Trim().Trim('"') }; $i++ }
  $body = ($lines[($i + 1)..($lines.Count - 1)] -join "`n")
  $prov = if ($body -match $provRx) { @{ access = $Matches[1]; source = $Matches[3]; license = $Matches[4].Trim() } } else { @{} }
  $skills = @()
  if ($body -match '(?s)## Skills(.*?)(\n## |\z)') {
    foreach ($l in ($Matches[1] -split "`n")) { if ($l -match '^\s*-\s*`') { $head = if ($l -match '^(.*?`)\s*:\s') { $Matches[1] } else { $l }; $skills += @([regex]::Matches($head, '`([a-z0-9:-]+)`') | ForEach-Object { $_.Groups[1].Value }) } }
  }
  $pack = $f.Directory.Parent.Name
  $entries.Add([pscustomobject][ordered]@{
    id = "$pack`:$($fm['name'])"; name = $fm['name']; pack = $pack; description = $fm['description']
    access = $prov['access']; host = $(if ($prov['access']) { $hostFor[$prov['access']] } else { $null })
    model = $fm['model']; tools = $fm['tools']; skills = @($skills | Sort-Object -Unique)
    source = $prov['source']; license = $prov['license']
    path = $f.FullName.Substring($Library.Length).TrimStart('\', '/').Replace('\', '/')
    lines = $lines.Count; sha256 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
  })
}
$reg = [ordered]@{ count = $entries.Count; packs = @($entries | Group-Object pack | Sort-Object Name | ForEach-Object { [ordered]@{ pack = $_.Name; count = $_.Count } }); agents = $entries }
[IO.File]::WriteAllText((Join-Path $Library 'registry.json'), ($reg | ConvertTo-Json -Depth 6), $enc)
"registry.json: $($entries.Count) agents in $(@($reg.packs).Count) packs"
