<#
.SYNOPSIS
  Enable or disable agent-library packs for ONE project (writes <project>\.claude\settings.json enabledPlugins).
.DESCRIPTION
  Backs up the project's settings.json first (settings.json.bak-<timestamp>). Packs stay disabled everywhere else.
  The marketplace must be known to Claude Code (extraKnownMarketplaces "claude-code-orchestra" in ~/.claude/settings.json; install.ps1 adds it).
  Changes load in the next session in that project (or after /reload-plugins).
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/agent-library/tools/Enable-AgentPack.ps1 -Project "C:\src\my-flutter-app" -Pack flutter,firebase-data -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [Parameter(Mandatory = $true)][string]$Project,
  [Parameter(Mandatory = $true)][string[]]$Pack,
  [switch]$Disable,
  [string]$Library,
  [string]$Marketplace = 'claude-code-orchestra'
)
$ErrorActionPreference = 'Stop'
if (-not $Library) { $Library = Split-Path $PSScriptRoot -Parent }
if (-not (Test-Path -LiteralPath $Project -PathType Container)) { throw "Project folder not found: $Project" }
$known = @(Get-ChildItem (Join-Path $Library 'packs') -Directory | ForEach-Object Name)
$Pack = @($Pack | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$bad = @($Pack | Where-Object { $known -notcontains $_ })
if ($bad.Count) { throw "Unknown pack(s): $($bad -join ', '). Known: $($known -join ', ')" }

$dir = Join-Path $Project '.claude'; $path = Join-Path $dir 'settings.json'
$enc = New-Object System.Text.UTF8Encoding($false)
$settings = if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } else { [pscustomobject]@{} }
if (-not ($settings.PSObject.Properties.Name -contains 'enabledPlugins')) { $settings | Add-Member enabledPlugins ([pscustomobject]@{}) }
foreach ($p in $Pack) {
  $key = "$p@$Marketplace"
  if ($settings.enabledPlugins.PSObject.Properties.Name -contains $key) { $settings.enabledPlugins.$key = (-not $Disable) }
  else { $settings.enabledPlugins | Add-Member $key (-not $Disable) }
}
if ($PSCmdlet.ShouldProcess($path, ($(if ($Disable) { 'Disable' } else { 'Enable' }) + " packs: $($Pack -join ', ')"))) {
  New-Item -ItemType Directory -Force $dir | Out-Null
  if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination "$path.bak-$(Get-Date -Format yyyyMMdd-HHmmss)" }
  [IO.File]::WriteAllText($path, ($settings | ConvertTo-Json -Depth 8), $enc)
  "Updated $path. Start a new session in that project (or /reload-plugins) to load the change."
}
