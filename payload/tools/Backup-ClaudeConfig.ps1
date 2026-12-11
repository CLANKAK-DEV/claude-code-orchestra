<#
.SYNOPSIS
  Back up the parts of ~/.claude that claude-code-orchestra manages, to a timestamped zip with a SHA-256 manifest.
.DESCRIPTION
  Never copies credentials, transcripts, caches or plugin code. No network calls.
  Works on Windows PowerShell 5.1 and PowerShell 7+ (Windows, macOS, Linux).
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/tools/Backup-ClaudeConfig.ps1 -Label before-upgrade
#>
[CmdletBinding()]
param(
  [string]$ClaudeDir = (Join-Path $HOME '.claude'),
  [string]$BackupRoot = (Join-Path $HOME '.claude-backups'),
  [string]$Label = ''
)
$ErrorActionPreference = 'Stop'
$Managed = @('agents', 'skills', 'orchestration', 'agent-library', 'tools', 'orchestra', 'CLAUDE.md', 'settings.json', 'settings.local.json')
$Exclude = '[\\/](__pycache__|test-results|node_modules)[\\/]'
$Never = '(^|[\\/])\.credentials\.json$'

$name = (Get-Date -Format 'yyyy-MM-dd_HHmmss') + $(if ($Label) { "_$Label" } else { '' })
$stage = Join-Path ([IO.Path]::GetTempPath()) "claude-backup-$name"
$zip = Join-Path $BackupRoot "$name.zip"
New-Item -ItemType Directory -Force $BackupRoot, $stage | Out-Null

$entries = New-Object System.Collections.Generic.List[object]
foreach ($rel in $Managed) {
  $src = Join-Path $ClaudeDir $rel
  if (-not (Test-Path -LiteralPath $src)) { continue }
  $files = if ((Get-Item -LiteralPath $src).PSIsContainer) { Get-ChildItem -LiteralPath $src -Recurse -File -Force } else { @(Get-Item -LiteralPath $src) }
  foreach ($f in $files) {
    if ($f.FullName -match $Exclude -or $f.FullName -match $Never) { continue }
    $relPath = $f.FullName.Substring($ClaudeDir.Length).TrimStart('\', '/')
    $dst = Join-Path $stage $relPath
    New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    $entries.Add([pscustomobject]@{ path = $relPath.Replace('\', '/'); size = $f.Length; sha256 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash })
  }
}
$manifest = [pscustomobject]@{ created = (Get-Date).ToString('o'); managed = $Managed; fileCount = $entries.Count; files = $entries }
[IO.File]::WriteAllText((Join-Path $stage 'manifest.json'), ($manifest | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
# Compress-Archive skips dot-folders (such as .claude-plugin) on Linux/macOS, so build the zip with .NET directly.
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
Remove-Item -LiteralPath $stage -Recurse -Force

Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [System.IO.Compression.ZipFile]::OpenRead($zip)
try { $count = @($z.Entries | Where-Object { $_.Name }).Count } finally { $z.Dispose() }
if ($count -lt $entries.Count + 1) { throw "Backup verification failed: zip has $count files, expected $($entries.Count + 1)" }
[pscustomobject]@{ Backup = $zip; Files = $entries.Count; Bytes = (Get-Item $zip).Length }
