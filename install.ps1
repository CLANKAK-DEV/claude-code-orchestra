<#
.SYNOPSIS
  Install claude-code-orchestra into ~/.claude: orchestrator rules, 14 core agents, the 50-agent library,
  the orchestrate skill, backup/restore/test tools, and a privacy profile.
.DESCRIPTION
  Safe by design:
  - Makes no network calls. Plugins you need (Superpowers) are installed by you with the printed command.
  - Takes a backup of everything it may change before changing it.
  - Never overwrites a file you wrote or edited, unless you pass -Force (the backup still has it).
  - Merges into settings.json and CLAUDE.md; never removes your keys, rules or text.
  Works on Windows PowerShell 5.1 and PowerShell 7+ (Windows, macOS, Linux).
.PARAMETER Privacy
  standard (default), strict, or none. See PRIVACY.md.
.EXAMPLE
  pwsh -NoProfile -File ./install.ps1 -WhatIf
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Privacy strict
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [string]$ClaudeDir = (Join-Path $HOME '.claude'),
  [string]$BackupRoot = (Join-Path $HOME '.claude-backups'),
  [ValidateSet('standard', 'strict', 'none')][string]$Privacy = 'standard',
  [switch]$Force,
  [switch]$NoBackup,
  [switch]$NoTest
)
$ErrorActionPreference = 'Stop'
$Repo = $PSScriptRoot
$Payload = Join-Path $Repo 'payload'
$enc = New-Object System.Text.UTF8Encoding($false)
$version = (Get-Content (Join-Path $Repo 'VERSION') -Raw).Trim()
$MarkStart = '<!-- claude-code-orchestra:start -->'; $MarkEnd = '<!-- claude-code-orchestra:end -->'

function Write-Step([string]$m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Get-Rel([string]$Base, [string]$Full) { $Full.Substring($Base.Length).TrimStart('\', '/').Replace('\', '/') }
function Set-Prop($obj, [string]$name, $value) { if ($obj.PSObject.Properties.Name -contains $name) { $obj.$name = $value } else { $obj | Add-Member -NotePropertyName $name -NotePropertyValue $value } }
function Get-Prop($obj, [string]$name) { if ($obj -and $obj.PSObject.Properties.Name -contains $name) { $obj.$name } else { $null } }

if (-not (Test-Path (Join-Path $Payload 'orchestration/ORCHESTRATOR.md'))) { throw "Run install.ps1 from the repository root (payload/ not found next to it)." }
Write-Step "claude-code-orchestra $version -> $ClaudeDir (privacy: $Privacy)"
if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { Write-Warning 'The claude CLI was not found on PATH. Install Claude Code first; the files below still install.' }
if (-not (@('python', 'python3') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue })) { Write-Warning 'Python was not found. Only the optional originality check needs it.' }

# 1. Backup
if (-not $NoBackup -and (Test-Path $ClaudeDir) -and $PSCmdlet.ShouldProcess($ClaudeDir, 'Back up managed files')) {
  Write-Step 'Backing up current configuration'
  & (Join-Path $Payload 'tools/Backup-ClaudeConfig.ps1') -ClaudeDir $ClaudeDir -BackupRoot $BackupRoot -Label "pre-orchestra-$version" | Format-List | Out-String | Write-Host
}

# 2. Payload files
$oldManifestPath = Join-Path $ClaudeDir 'orchestra/install-manifest.json'
$old = @{}; if (Test-Path $oldManifestPath) { foreach ($f in (Get-Content $oldManifestPath -Raw | ConvertFrom-Json).files) { $old[$f.path] = $f.sha256 } }
$written = 0; $same = 0; $kept = @(); $files = New-Object System.Collections.Generic.List[object]
Write-Step 'Copying agents, library, orchestrator and tools'
foreach ($src in Get-ChildItem $Payload -Recurse -File -Force) {
  if ($src.FullName -match '[\\/]__pycache__[\\/]') { continue }
  $rel = Get-Rel $Payload $src.FullName; $dst = Join-Path $ClaudeDir $rel
  $srcHash = (Get-FileHash -LiteralPath $src.FullName -Algorithm SHA256).Hash
  if (Test-Path -LiteralPath $dst) {
    $dstHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
    if ($dstHash -eq $srcHash) { $same++; $files.Add([pscustomobject]@{ path = $rel; sha256 = $srcHash }); continue }
    $ours = $old.ContainsKey($rel) -and $old[$rel] -eq $dstHash   # an unmodified copy of an older version
    if (-not $ours -and -not $Force) { $kept += $rel; continue }
  }
  if ($PSCmdlet.ShouldProcess($dst, 'Write')) {
    New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    Copy-Item -LiteralPath $src.FullName -Destination $dst -Force
  }
  $written++; $files.Add([pscustomobject]@{ path = $rel; sha256 = $srcHash })
}
Write-Host "    written: $written, already current: $same, kept yours: $($kept.Count)"
foreach ($k in $kept) { Write-Warning "Kept your existing file (differs from ours): $k. Re-run with -Force to replace it; the backup keeps yours." }

# 3. Privacy profile
$profiles = Get-Content (Join-Path $Repo 'templates/privacy-profiles.json') -Raw | ConvertFrom-Json
$want = [ordered]@{ name = $Privacy; env = [ordered]@{}; deny = @(); ask = @(); disableBypass = $false }
$chain = if ($Privacy -eq 'strict') { @('standard', 'strict') } else { @($Privacy) }
foreach ($p in $chain) { $pr = $profiles.$p
  foreach ($e in @($pr.env.PSObject.Properties)) { $want.env[$e.Name] = [string]$e.Value }
  $want.deny += @($pr.deny); $want.ask += @($pr.ask); if ($pr.disableBypassPermissionsMode) { $want.disableBypass = $true } }

# 4. settings.json (merge, never remove)
$settingsPath = Join-Path $ClaudeDir 'settings.json'
$settings = if (Test-Path $settingsPath) { Get-Content $settingsPath -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
if (-not $settings) { $settings = [pscustomobject]@{} }
$libPath = (Join-Path $ClaudeDir 'agent-library')
$mk = Get-Prop $settings 'extraKnownMarketplaces'; if (-not $mk) { $mk = [pscustomobject]@{}; Set-Prop $settings 'extraKnownMarketplaces' $mk }
Set-Prop $mk 'claude-code-orchestra' ([pscustomobject]@{ source = [pscustomobject]@{ source = 'directory'; path = $libPath } })
if ($Privacy -ne 'none') {
  $perm = Get-Prop $settings 'permissions'; if (-not $perm) { $perm = [pscustomobject]@{}; Set-Prop $settings 'permissions' $perm }
  foreach ($kind in 'deny', 'ask') { $cur = @(Get-Prop $perm $kind | Where-Object { $_ }); $add = @($want[$kind] | Where-Object { $cur -notcontains $_ })
    if ($add.Count -or $cur.Count) { Set-Prop $perm $kind @($cur + $add) } }
  if ($want.disableBypass) { Set-Prop $perm 'disableBypassPermissionsMode' 'disable' }
  $envObj = Get-Prop $settings 'env'; if (-not $envObj) { $envObj = [pscustomobject]@{}; Set-Prop $settings 'env' $envObj }
  foreach ($k in $want.env.Keys) { Set-Prop $envObj $k $want.env[$k] }
}
if ($PSCmdlet.ShouldProcess($settingsPath, 'Merge settings')) {
  New-Item -ItemType Directory -Force $ClaudeDir | Out-Null
  [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 32), $enc)
  Write-Step "Merged settings.json (marketplace + privacy profile '$Privacy')"
}

# 5. CLAUDE.md: add one import block between markers
$cm = Join-Path $ClaudeDir 'CLAUDE.md'
$block = "$MarkStart`n## Orchestration (claude-code-orchestra)`n@orchestration/ORCHESTRATOR.md`n$MarkEnd`n"
$text = if (Test-Path $cm) { [IO.File]::ReadAllText($cm, $enc) } else { [IO.File]::ReadAllText((Join-Path $Repo 'templates/CLAUDE.md'), $enc) }
if ($text -notmatch [regex]::Escape($MarkStart) -and $text -notmatch '(?m)^@orchestration/ORCHESTRATOR\.md\s*$') {
  $text = $text.TrimEnd() + "`n`n" + $block
  if ($PSCmdlet.ShouldProcess($cm, 'Add orchestrator import')) { [IO.File]::WriteAllText($cm, $text, $enc); Write-Step 'Added the orchestrator import to CLAUDE.md' }
}

# 6. Manifest and registry
if ($PSCmdlet.ShouldProcess($ClaudeDir, 'Write install manifest')) {
  # Rebuild the registry first, then record its final hash (it is a generated file).
  & (Join-Path $ClaudeDir 'agent-library/tools/Build-AgentRegistry.ps1') | Out-Null
  $regFile = Join-Path $ClaudeDir 'agent-library/registry.json'
  if (Test-Path -LiteralPath $regFile) {
    $regHash = (Get-FileHash -LiteralPath $regFile -Algorithm SHA256).Hash
    $entry = $files | Where-Object { ($_.path -replace '\\', '/') -eq 'agent-library/registry.json' } | Select-Object -First 1
    if ($entry) { $entry.sha256 = $regHash } else { $files.Add([pscustomobject]@{ path = 'agent-library/registry.json'; sha256 = $regHash }) }
  }
  $odir = Join-Path $ClaudeDir 'orchestra'; New-Item -ItemType Directory -Force $odir | Out-Null
  $man = [ordered]@{ name = 'claude-code-orchestra'; version = $version; installedAt = (Get-Date).ToString('o'); privacyProfile = $Privacy; addedClaudeMdBlock = $true; files = $files }
  [IO.File]::WriteAllText((Join-Path $odir 'install-manifest.json'), ($man | ConvertTo-Json -Depth 5), $enc)
  [IO.File]::WriteAllText((Join-Path $odir 'privacy-profile.json'), ([pscustomobject]$want | ConvertTo-Json -Depth 5), $enc)
}

# 7. Next steps and self-test
Write-Host ''
Write-Step 'Next steps'
Write-Host '  1. Install the required Superpowers plugin (one time):'
Write-Host '       claude plugin install superpowers@claude-plugins-official'
Write-Host '  2. Start a new Claude Code session (agents and skills load at session start).'
Write-Host '  3. Optional domain skills the agents can use are listed in docs/skills.md.'
if (-not $NoTest -and -not $WhatIfPreference) {
  Write-Host ''; Write-Step 'Self-test'
  & (Join-Path $ClaudeDir 'tools/Test-ClaudeSetup.ps1') -ClaudeDir $ClaudeDir -BackupRoot $BackupRoot -Quiet
}
