<#
.SYNOPSIS
  Restore the managed parts of ~/.claude from a zip made by Backup-ClaudeConfig.ps1.
.DESCRIPTION
  1. Checks every path in the zip and its manifest against the fixed list of managed paths (nothing outside
     it is ever read, replaced or deleted), then verifies the backup against its SHA-256 manifest.
  2. Takes a pre-restore backup of the current state.
  3. Replaces each managed folder or file that the backup contains; with -RemoveNew also removes
     managed paths that did not exist at backup time.
  4. Verifies every restored file. Use -WhatIf to preview. No network calls.
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/tools/Restore-ClaudeConfig.ps1 -Backup ~/.claude-backups/2026-01-01_120000.zip -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
  [Parameter(Mandatory = $true)][string]$Backup,
  [string]$ClaudeDir = (Join-Path $HOME '.claude'),
  [switch]$RemoveNew
)
$ErrorActionPreference = 'Stop'
# The only top-level names a restore may touch. Keep in sync with $Managed in Backup-ClaudeConfig.ps1.
# A backup is untrusted input: its manifest never widens this list.
$Managed = @('agents', 'skills', 'orchestration', 'agent-library', 'tools', 'orchestra', 'CLAUDE.md', 'settings.json', 'settings.local.json')

# True only for a relative path whose first segment is a managed name and which has no '..' segment,
# drive letter, colon or leading separator.
function Test-ManagedRelativePath([string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
  $Path = $Path.TrimEnd('/', '\')
  if ($Path -match '^[\\/]' -or $Path -match ':' -or [IO.Path]::IsPathRooted($Path)) { return $false }
  $segments = $Path -split '[\\/]'
  if ($segments -contains '..') { return $false }
  return ($Managed -ccontains $segments[0])
}
# Throws unless $Path resolves to a location inside $Root.
function Assert-InsideDirectory([string]$Path, [string]$Root) {
  $full = [IO.Path]::GetFullPath($Path)
  $base = [IO.Path]::GetFullPath($Root).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  if (-not $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { throw "Refusing to touch a path outside '$Root': $Path" }
}

if (-not (Test-Path -LiteralPath $Backup)) { throw "Backup not found: $Backup" }
$Backup = (Resolve-Path -LiteralPath $Backup).ProviderPath
# Check every zip entry name before extracting anything.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($Backup)
try {
  foreach ($e in $zip.Entries) {
    if ($e.FullName -ne 'manifest.json' -and -not (Test-ManagedRelativePath $e.FullName)) { throw "Backup contains an unexpected path ('$($e.FullName)'); refusing to restore." }
  }
} finally { $zip.Dispose() }
$stage = Join-Path ([IO.Path]::GetTempPath()) ("claude-restore-" + [guid]::NewGuid().ToString('N'))
Expand-Archive -LiteralPath $Backup -DestinationPath $stage -Force
try {
  $manifestPath = Join-Path $stage 'manifest.json'
  if (-not (Test-Path $manifestPath)) { throw 'manifest.json missing from backup; refusing to restore.' }
  $m = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
  foreach ($rel in @($m.managed)) {
    if (-not (Test-ManagedRelativePath ([string]$rel)) -or ([string]$rel -split '[\\/]').Count -ne 1) { throw "Backup manifest lists '$rel', which is not a managed path; refusing to restore." }
  }
  foreach ($f in @($m.files)) {
    if (-not (Test-ManagedRelativePath ([string]$f.path))) { throw "Backup manifest lists '$($f.path)', which is not a managed path; refusing to restore." }
    Assert-InsideDirectory (Join-Path $stage $f.path) $stage
    $p = Join-Path $stage $f.path
    if (-not (Test-Path -LiteralPath $p) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $f.sha256) { throw "Backup is corrupt at $($f.path)" }
  }
  if ($PSCmdlet.ShouldProcess($ClaudeDir, "Restore $($m.fileCount) files from $Backup")) {
    & (Join-Path $PSScriptRoot 'Backup-ClaudeConfig.ps1') -ClaudeDir $ClaudeDir -Label 'pre-restore' | Out-Host
    foreach ($rel in $m.managed) {
      $dst = Join-Path $ClaudeDir $rel; $src = Join-Path $stage $rel
      Assert-InsideDirectory $dst $ClaudeDir; Assert-InsideDirectory $src $stage
      if (Test-Path -LiteralPath $src) {
        if ((Get-Item -LiteralPath $src).PSIsContainer) {
          if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
          Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
        } else {
          New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
          Copy-Item -LiteralPath $src -Destination $dst -Force
        }
      } elseif ($RemoveNew -and (Test-Path -LiteralPath $dst)) { Remove-Item -LiteralPath $dst -Recurse -Force }
    }
    $bad = @($m.files | Where-Object { $p = Join-Path $ClaudeDir $_.path; -not (Test-Path -LiteralPath $p) -or (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $_.sha256 } | ForEach-Object path)
    if ($bad.Count) { throw "Restore verification failed for: $($bad -join ', ')" }
    "Restored and verified $($m.fileCount) files. Start a new Claude Code session to load them."
  }
} finally {
  Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue -WhatIf:$false -Confirm:$false
}
