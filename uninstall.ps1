<#
.SYNOPSIS
  Remove claude-code-orchestra from ~/.claude.
.DESCRIPTION
  - Takes a backup first.
  - Deletes only files the installer wrote that you have not changed since; changed files are kept and listed.
  - Removes the marketplace entry and the CLAUDE.md import block.
  - Keeps the privacy settings (they only protect you) unless you pass -RemovePrivacy.
  No network calls. Windows PowerShell 5.1 and PowerShell 7+.
.EXAMPLE
  pwsh -NoProfile -File ./uninstall.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string]$ClaudeDir = (Join-Path $HOME '.claude'),
  [string]$BackupRoot = (Join-Path $HOME '.claude-backups'),
  [switch]$RemovePrivacy,
  [switch]$NoBackup
)
$ErrorActionPreference = 'Stop'
$enc = New-Object System.Text.UTF8Encoding($false)
$manPath = Join-Path $ClaudeDir 'orchestra/install-manifest.json'
if (-not (Test-Path $manPath)) { throw "No install manifest at $manPath; nothing to uninstall." }
$man = Get-Content $manPath -Raw | ConvertFrom-Json

if (-not $NoBackup -and $PSCmdlet.ShouldProcess($ClaudeDir, 'Back up before uninstall')) {
  & (Join-Path $PSScriptRoot 'payload/tools/Backup-ClaudeConfig.ps1') -ClaudeDir $ClaudeDir -BackupRoot $BackupRoot -Label 'pre-uninstall' | Out-Null
}

$removed = 0; $kept = @()
foreach ($f in $man.files) {
  # The manifest is a local file; never act on a path that leaves the Claude folder.
  $p = $null
  try {
    $p = Join-Path $ClaudeDir $f.path
    $root = [IO.Path]::GetFullPath($ClaudeDir).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not [IO.Path]::GetFullPath($p).StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { $p = $null }
  } catch { $p = $null }
  if (-not $p) { Write-Warning "Skipping manifest entry outside the Claude folder: $($f.path)"; $kept += $f.path; continue }
  if (-not (Test-Path -LiteralPath $p)) { continue }
  if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -eq $f.sha256) { if ($PSCmdlet.ShouldProcess($p, 'Delete')) { Remove-Item -LiteralPath $p -Force }; $removed++ }
  else { $kept += $f.path }
}
foreach ($d in 'agent-library', 'orchestration', 'skills/orchestrate', 'tools', 'agents') {
  $dp = Join-Path $ClaudeDir $d
  # Python byte-code caches are generated files, not ours: remove them so the folder can empty out.
  if (Test-Path $dp) { Get-ChildItem $dp -Recurse -Directory -Force | Where-Object { $_.Name -eq '__pycache__' } | ForEach-Object { if ($PSCmdlet.ShouldProcess($_.FullName, 'Remove cache')) { Remove-Item $_.FullName -Recurse -Force } } }
  if (Test-Path $dp) { Get-ChildItem $dp -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending | Where-Object { -not (Get-ChildItem $_.FullName -Force) } | ForEach-Object { if ($PSCmdlet.ShouldProcess($_.FullName, 'Remove empty folder')) { Remove-Item $_.FullName -Force } }
    if (-not (Get-ChildItem $dp -Force) -and $PSCmdlet.ShouldProcess($dp, 'Remove empty folder')) { Remove-Item $dp -Force } }
}

$settingsPath = Join-Path $ClaudeDir 'settings.json'
if (Test-Path $settingsPath) {
  $s = Get-Content $settingsPath -Raw | ConvertFrom-Json
  if ($s.extraKnownMarketplaces -and $s.extraKnownMarketplaces.PSObject.Properties.Name -contains 'claude-code-orchestra') { $s.extraKnownMarketplaces.PSObject.Properties.Remove('claude-code-orchestra') }
  $pp = Join-Path $ClaudeDir 'orchestra/privacy-profile.json'
  if ($RemovePrivacy -and (Test-Path $pp)) {
    $want = Get-Content $pp -Raw | ConvertFrom-Json
    foreach ($kind in 'deny', 'ask') { if ($s.permissions -and $s.permissions.$kind) { $s.permissions.$kind = @($s.permissions.$kind | Where-Object { @($want.$kind) -notcontains $_ }) } }
    if ($s.env) { foreach ($e in @($want.env.PSObject.Properties)) { if ("$($s.env.($e.Name))" -eq "$($e.Value)") { $s.env.PSObject.Properties.Remove($e.Name) } } }
  }
  if ($PSCmdlet.ShouldProcess($settingsPath, 'Update settings')) { [IO.File]::WriteAllText($settingsPath, ($s | ConvertTo-Json -Depth 32), $enc) }
}

$cm = Join-Path $ClaudeDir 'CLAUDE.md'
if (Test-Path $cm) {
  $t = [IO.File]::ReadAllText($cm, $enc)
  $n = [regex]::Replace($t, '(?s)\r?\n*<!-- claude-code-orchestra:start -->.*?<!-- claude-code-orchestra:end -->\r?\n?', "`n")
  if ($n -ne $t -and $PSCmdlet.ShouldProcess($cm, 'Remove orchestrator import block')) { [IO.File]::WriteAllText($cm, $n.TrimEnd() + "`n", $enc) }
}

if ($PSCmdlet.ShouldProcess((Join-Path $ClaudeDir 'orchestra'), 'Remove manifest folder')) { Remove-Item (Join-Path $ClaudeDir 'orchestra') -Recurse -Force -ErrorAction SilentlyContinue }
"Removed $removed files. Kept $($kept.Count) files you changed: $($kept -join ', ')"
if (-not $RemovePrivacy) { 'Privacy settings were kept. Run with -RemovePrivacy to remove the ones the installer added.' }
