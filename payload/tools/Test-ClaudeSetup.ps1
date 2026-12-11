<#
.SYNOPSIS
  Verify a claude-code-orchestra installation: payload integrity, Superpowers, agents, skills,
  orchestrator wiring, privacy settings, agent library and (optionally) the official validator.
.DESCRIPTION
  Offline and free; makes no network calls. Works on Windows PowerShell 5.1 and PowerShell 7+
  (Windows, macOS, Linux). Exit code = number of FAIL results.
  Statuses: PASS, FAIL, WARN (works, but review it), INFO, SKIP (not applicable here).
  -Ci skips checks that need a real Claude Code install (Superpowers, validator, backups).
.EXAMPLE
  pwsh -NoProfile -File ~/.claude/tools/Test-ClaudeSetup.ps1
#>
[CmdletBinding()]
param(
  [string]$ClaudeDir = (Join-Path $HOME '.claude'),
  [string]$BackupRoot = (Join-Path $HOME '.claude-backups'),
  [switch]$Ci,
  [switch]$Quiet
)
$ErrorActionPreference = 'Stop'
$enc = New-Object System.Text.UTF8Encoding($false)
$dot = [string][char]0x00B7
$results = New-Object System.Collections.Generic.List[object]
function Add-Result([string]$Id, [string]$Check, [string]$Status, [string]$Detail) { $results.Add([pscustomobject]@{ id = $Id; check = $Check; status = $Status; detail = $Detail }) }
function Get-Rel([string]$Base, [string]$Full) { $Full.Substring($Base.Length).TrimStart('\', '/').Replace('\', '/') }
function Read-Json([string]$Path) { if (Test-Path -LiteralPath $Path) { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null } }
function Get-Frontmatter([string]$Path) {
  $lines = [IO.File]::ReadAllText($Path, $enc).TrimStart([char]0xFEFF) -split "`r?`n"
  if ($lines.Count -lt 3 -or $lines[0].Trim() -ne '---') { return $null }
  $fm = [ordered]@{}; $i = 1
  while ($i -lt $lines.Count -and $lines[$i].Trim() -ne '---') { if ($lines[$i] -match '^([A-Za-z0-9_-]+):\s*(.*)$') { $fm[$Matches[1]] = $Matches[2].Trim().Trim('"') }; $i++ }
  if ($i -ge $lines.Count) { return $null }
  $fm['__body'] = ($lines[($i + 1)..($lines.Count - 1)] -join "`n"); return $fm
}
function Get-SkillList([string]$Body) {
  $out = @()
  if ($Body -match '(?s)## Skills(.*?)(\n## |\z)') {
    foreach ($l in ($Matches[1] -split "`n")) { if ($l -match '^\s*-\s*`') { $head = if ($l -match '^(.*?`)\s*:\s') { $Matches[1] } else { $l }; $out += @([regex]::Matches($head, '`([a-z0-9:-]+)`') | ForEach-Object { $_.Groups[1].Value }) } }
  }
  @($out | Sort-Object -Unique)
}

$settings = Read-Json (Join-Path $ClaudeDir 'settings.json'); if (-not $settings) { $settings = [pscustomobject]@{} }
$manifest = Read-Json (Join-Path $ClaudeDir 'orchestra/install-manifest.json')
$map = Read-Json (Join-Path $ClaudeDir 'orchestration/skill-map.json')
$skillsRoot = Join-Path $ClaudeDir 'skills'
$ValidModels = '^(sonnet|opus|haiku|inherit|claude-[a-z0-9.-]+)$'
$Aliases = @('opus', 'sonnet', 'haiku')   # the only values models.json may use
$Sections = @('## Identity', '## Scope', '## Skills', '## Inputs', '## Method', '## Output', '## Verification', '## Handoff')

# ---- O: payload ----
if ($manifest) {
  $missing = @(); $changed = @()
  foreach ($f in $manifest.files) { $p = Join-Path $ClaudeDir $f.path
    if (-not (Test-Path -LiteralPath $p)) { $missing += $f.path } elseif ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $f.sha256) { $changed += $f.path } }
  Add-Result 'O01' 'Payload installed' $(if (-not $missing.Count) { 'PASS' } else { 'FAIL' }) "$(@($manifest.files).Count) files, version $($manifest.version); missing: [$($missing -join ', ')]"
  Add-Result 'O02' 'Payload unmodified' $(if (-not $changed.Count) { 'PASS' } else { 'WARN' }) "locally changed: [$((($changed | Select-Object -First 8) -join ', '))]$(if ($changed.Count -gt 8) { " +$($changed.Count - 8) more" })"
} else { Add-Result 'O01' 'Payload installed' 'FAIL' 'orchestra/install-manifest.json not found: run install.ps1' }

# ---- S: Superpowers (required) ----
$installed = Read-Json (Join-Path $ClaudeDir 'plugins/installed_plugins.json')
$spKey = if ($installed) { @($installed.plugins.PSObject.Properties.Name | Where-Object { $_ -like 'superpowers@*' }) | Select-Object -First 1 } else { $null }
$isSkip = { param($c) if ($Ci) { 'SKIP' } else { $c } }
if ($spKey) {
  $sp = @($installed.plugins.$spKey)[0]
  $enabled = $settings.enabledPlugins -and $settings.enabledPlugins.$spKey
  Add-Result 'S01' 'Superpowers installed and enabled' $(if ($enabled) { 'PASS' } else { 'FAIL' }) "$spKey $($sp.version); enabled: $enabled"
  $req = @($map.required | Where-Object { $_ -like 'superpowers:*' } | ForEach-Object { $_ -replace '^superpowers:', '' })
  $miss = @($req | Where-Object { -not (Test-Path (Join-Path $sp.installPath "skills/$_/SKILL.md")) })
  Add-Result 'S02' 'Required Superpowers skills present' $(if (-not $miss.Count) { 'PASS' } else { 'FAIL' }) "$($req.Count - $miss.Count)/$($req.Count); missing: [$($miss -join ', ')]"
} else { Add-Result 'S01' 'Superpowers installed and enabled' (& $isSkip 'FAIL') 'not installed: claude plugin install superpowers@claude-plugins-official' }

# ---- A: agents ----
$agentFiles = @(Get-ChildItem (Join-Path $ClaudeDir 'agents') -Filter *.md -File -ErrorAction SilentlyContinue)
$coreFm = @{}; $names = @{}; $bad = @(); $noSkill = @(); $sec = @(); $ro = @(); $modelDrift = @(); $drift = @(); $reqMiss = @(); $optMiss = @(); $desc = 0
function Test-SkillRef([string]$n) {
  if ($n -match '^superpowers:(.+)$') { if ($spKey) { return (Test-Path (Join-Path (@($installed.plugins.$spKey)[0]).installPath "skills/$($Matches[1])/SKILL.md")) } else { return $null } }
  if ($n -match ':') { return $null }   # other plugin skills cannot be checked offline
  return (Test-Path (Join-Path $skillsRoot "$n/SKILL.md"))
}
foreach ($a in $agentFiles) {
  $fm = Get-Frontmatter $a.FullName
  if (-not $fm -or -not $fm['name'] -or -not $fm['description']) { $bad += $a.Name; continue }
  $n = $fm['name']; $body = $fm['__body']; $desc += $fm['description'].Length
  if ($fm['model'] -and $fm['model'] -notmatch $ValidModels) { $bad += "$n(model)" }
  if ($names.ContainsKey($n)) { $bad += "$n(duplicate)" } else { $names[$n] = 1 }
  $tools = @(($fm['tools'] -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
  if (-not $map -or -not ($map.agents.PSObject.Properties.Name -contains $n)) { continue }   # user's own agents: not ours to judge
  if ($tools.Count -and $tools -notcontains 'Skill') { $noSkill += $n }
  $m = @($Sections | Where-Object { $body -notmatch [regex]::Escape($_) }); if ($m.Count) { $sec += "$n[-$($m -join ',')]" }
  if (($map.readOnly -contains $n) -and ($tools -contains 'Edit' -or $tools -contains 'Write')) { $ro += $n }
  $coreFm[$n] = $fm['model']
  $listed = Get-SkillList $body
  $d = @(Compare-Object (@($map.agents.$n) | Sort-Object -Unique) $listed -ErrorAction SilentlyContinue | ForEach-Object { "$($_.SideIndicator)$($_.InputObject)" }); if ($d.Count) { $drift += "${n}:[$($d -join ' ')]" }
  foreach ($s in $listed) { $r = Test-SkillRef $s; if ($r -eq $false) { if (@($map.required) -contains $s) { $reqMiss += "$n->$s" } else { $optMiss += $s } } }
}
$core = if ($map) { @($map.agents.PSObject.Properties.Name) } else { @() }
$missingCore = @($core | Where-Object { -not $names.ContainsKey($_) })
Add-Result 'A01' 'Agent files valid, no duplicates' $(if (-not $bad.Count) { 'PASS' } else { 'FAIL' }) "$($agentFiles.Count) agent files; problems: [$($bad -join ', ')]"
Add-Result 'A02' 'All core agents present' $(if ($map -and -not $missingCore.Count) { 'PASS' } else { 'FAIL' }) "$($core.Count - $missingCore.Count)/$($core.Count); missing: [$($missingCore -join ', ')]"
Add-Result 'A03' 'Agents can load skills (Skill tool)' $(if (-not $noSkill.Count) { 'PASS' } else { 'FAIL' }) "without Skill: [$($noSkill -join ', ')]"
Add-Result 'A04' 'Agent contract sections' $(if (-not $sec.Count) { 'PASS' } else { 'FAIL' }) "[$($sec -join '; ')]"
Add-Result 'A05' 'Read-only agents cannot edit' $(if (-not $ro.Count) { 'PASS' } else { 'FAIL' }) "violations: [$($ro -join ', ')]"
# ---- M: model routing (models.json) ----
$modelsPath = Join-Path $ClaudeDir 'orchestration/models.json'
$resolver = Join-Path $PSScriptRoot 'Resolve-AgentModel.ps1'
$mOut = ''; $mOk = $false
if (Test-Path -LiteralPath $resolver) { $mOut = (& $resolver -Validate -ConfigPath $modelsPath *>&1 | Out-String).Trim() -replace '\s+', ' '; $mOk = ($LASTEXITCODE -eq 0) } else { $mOut = 'Resolve-AgentModel.ps1 not found next to this script' }
Add-Result 'M01' 'models.json valid' $(if ($mOk) { 'PASS' } else { 'FAIL' }) $mOut
$models = if ($mOk) { Read-Json $modelsPath } else { $null }
$mProblems = @(); $fbProblems = @()
foreach ($n in $core) {
  if ($models -and -not ($models.agents.PSObject.Properties.Name -contains $n)) { $mProblems += $n }
  if ($coreFm.ContainsKey($n) -and $Aliases -notcontains $coreFm[$n]) { $fbProblems += "$n('$($coreFm[$n])')" }
}
Add-Result 'M02' 'Every core agent has a tier in models.json' $(if ($models -and -not $mProblems.Count) { 'PASS' } else { 'FAIL' }) "$($core.Count) core agents; not mapped: [$($mProblems -join ', ')]"
Add-Result 'M03' 'Core agent files carry a safe fallback model' $(if (-not $fbProblems.Count) { 'PASS' } else { 'WARN' }) "without an opus/sonnet/haiku model (a dispatch that forgets `model` could inherit the main model): [$($fbProblems -join ', ')]"
$modelDrift = @(); if ($models) { foreach ($n in $core) { if ($coreFm.ContainsKey($n) -and ($models.agents.PSObject.Properties.Name -contains $n)) { $want = $models.tiers.($models.agents.$n); if ($coreFm[$n] -ne $want) { $modelDrift += "$n(file $($coreFm[$n]), models.json $want)" } } } }
Add-Result 'A06' 'Agent-file model matches models.json (fallback only)' $(if (-not $modelDrift.Count) { 'PASS' } else { 'WARN' }) "differs (harmless: dispatch passes the models.json model): [$($modelDrift -join ', ')]"
Add-Result 'A07' 'Skill map matches agent files' $(if (-not $drift.Count) { 'PASS' } else { 'FAIL' }) "[$($drift -join '; ')]"
Add-Result 'A08' 'Required skills available' $(if (-not $reqMiss.Count) { 'PASS' } else { 'FAIL' }) "missing: [$($reqMiss -join ', ')]"
Add-Result 'A09' 'Optional skills' 'INFO' "not installed (agents skip them): [$((@($optMiss | Sort-Object -Unique)) -join ', ')]"
Add-Result 'A10' 'Agent listing context budget' $(if ($desc -le 9000) { 'PASS' } else { 'WARN' }) "$desc description chars (~$([int]($desc / 4)) tokens per session)"

# ---- R: orchestrator wiring ----
$cm = Join-Path $ClaudeDir 'CLAUDE.md'; $orch = Join-Path $ClaudeDir 'orchestration/ORCHESTRATOR.md'
$imports = if (Test-Path $cm) { @([regex]::Matches([IO.File]::ReadAllText($cm, $enc), '(?m)^@orchestration/ORCHESTRATOR\.md\s*$')).Count } else { 0 }
$size = if (Test-Path $orch) { (Get-Item $orch).Length } else { 0 }
Add-Result 'R01' 'Orchestrator imported once by CLAUDE.md' $(if ($imports -eq 1 -and $size -gt 0 -and $size -lt 12000) { 'PASS' } else { 'FAIL' }) "import lines: $imports; ORCHESTRATOR.md: $size bytes (budget 12000)"

# ---- P: privacy ----
$privProfile = if ($manifest) { $manifest.privacyProfile } else { 'unknown' }
$want = Read-Json (Join-Path $ClaudeDir 'orchestra/privacy-profile.json')
if ($want -and $privProfile -ne 'none') {
  $deny = @($settings.permissions.deny); $missDeny = @($want.deny | Where-Object { $deny -notcontains $_ })
  Add-Result 'P01' 'Privacy deny rules present' $(if (-not $missDeny.Count) { 'PASS' } else { 'FAIL' }) "profile $privProfile; $(@($want.deny).Count - $missDeny.Count)/$(@($want.deny).Count) rules; missing: [$((($missDeny | Select-Object -First 5) -join ', '))]"
  $missEnv = @($want.env.PSObject.Properties | Where-Object { -not $settings.env -or "$($settings.env.($_.Name))" -ne "$($_.Value)" } | ForEach-Object { $_.Name })
  Add-Result 'P02' 'Telemetry and reporting off' $(if (-not $missEnv.Count) { 'PASS' } else { 'FAIL' }) "missing env: [$($missEnv -join ', ')]"
} else { Add-Result 'P01' 'Privacy deny rules present' 'WARN' "privacy profile: $privProfile" }
$skip = $settings.PSObject.Properties.Name -contains 'skipDangerousModePermissionPrompt' -and $settings.skipDangerousModePermissionPrompt
$bypassOff = $settings.permissions -and $settings.permissions.disableBypassPermissionsMode -eq 'disable'
Add-Result 'P03' 'Bypass mode guarded' $(if ($skip) { 'FAIL' } elseif ($bypassOff) { 'PASS' } else { 'WARN' }) "disableBypassPermissionsMode=$($settings.permissions.disableBypassPermissionsMode); warning dialog skipped=$skip"
$hookCmds = @(); if ($settings.hooks) { foreach ($ev in $settings.hooks.PSObject.Properties) { foreach ($h in @($ev.Value)) { foreach ($x in @($h.hooks)) { $hookCmds += "$($ev.Name): $($x.command)" } } } }
Add-Result 'P04' 'No unreviewed hooks in user settings' $(if (-not $hookCmds.Count) { 'PASS' } else { 'WARN' }) "[$((($hookCmds | Select-Object -First 5) -join ' | '))]"

# ---- L: agent library ----
$lib = Join-Path $ClaudeDir 'agent-library'
if (Test-Path $lib) {
  $libFiles = @(Get-ChildItem (Join-Path $lib 'packs') -Recurse -Filter *.md -File | Where-Object { $_.Directory.Name -eq 'agents' })
  $struct = @()
  try { $mk = Read-Json (Join-Path $lib '.claude-plugin/marketplace.json') } catch { $struct += 'marketplace.json invalid' }
  foreach ($p in @($mk.plugins)) { $pd = Join-Path $lib "packs/$($p.name)"
    if (-not (Test-Path (Join-Path $pd '.claude-plugin/plugin.json'))) { $struct += "$($p.name)(no plugin.json)" }
    if (-not @(Get-ChildItem (Join-Path $pd 'agents') -Filter *.md -ErrorAction SilentlyContinue).Count) { $struct += "$($p.name)(no agents)" } }
  Add-Result 'L01' 'Library packs well-formed' $(if ($mk -and -not $struct.Count) { 'PASS' } else { 'FAIL' }) "$(@($mk.plugins).Count) packs, $($libFiles.Count) agents; problems: [$($struct -join ', ')]"
  $toolsFor = @{ read = 'Read, Grep, Glob, Skill'; run = 'Read, Grep, Glob, Bash, Skill'; write = 'Read, Grep, Glob, Bash, Edit, Write, Skill' }
  $provRx = '<!--\s*access:\s*(read|run|write)\s*' + [regex]::Escape($dot) + '\s*pack:'
  $conf = @(); $libSkill = @(); $libNames = @{}
  foreach ($f in $libFiles) { $fm = Get-Frontmatter $f.FullName; $id = "$($f.Directory.Parent.Name)/$($f.BaseName)"
    if (-not $fm) { $conf += "$id(frontmatter)"; continue }
    $extra = @($fm.Keys | Where-Object { $_ -ne '__body' -and @('name', 'description', 'model', 'tools') -notcontains $_ }); if ($extra.Count) { $conf += "$id(keys)" }
    if ($fm['name'] -ne $f.BaseName) { $conf += "$id(name)" }
    if ($fm['model'] -notmatch '^(haiku|sonnet|opus)$') { $conf += "$id(model)" }
    if ($libNames.ContainsKey($fm['name'])) { $conf += "$id(duplicate)" } else { $libNames[$fm['name']] = 1 }
    $raw = [IO.File]::ReadAllText($f.FullName, $enc); if ($raw -notmatch '(?m)^description: ".*"\s*$') { $conf += "$id(description not quoted)" }
    $body = $fm['__body']; if ($body -notmatch $provRx) { $conf += "$id(provenance)"; continue }; $acc = $Matches[1]
    if ((@(($fm['tools'] -split ',') | ForEach-Object { $_.Trim() }) -join ', ') -ne $toolsFor[$acc]) { $conf += "$id(tools!=$acc)" }
    $m = @($Sections | Where-Object { $body -notmatch [regex]::Escape($_) }); if ($m.Count) { $conf += "$id(sections)" }
    if ($body -notmatch 'reading this list does not load them') { $conf += "$id(skill load)" }
    if ($acc -eq 'write' -and $body -notmatch 'show it failing before your first edit') { $conf += "$id(tdd)" }
    if ($acc -ne 'read' -and $body -notmatch 'Shell hygiene') { $conf += "$id(hygiene)" }
    foreach ($s in (Get-SkillList $body)) { if ($s -match '^superpowers:' -and (Test-SkillRef $s) -eq $false) { $libSkill += "$id->$s" } } }
  Add-Result 'L02' 'Library agents follow the template' $(if (-not $conf.Count) { 'PASS' } else { 'FAIL' }) "$($libFiles.Count) checked; problems: [$((($conf | Select-Object -First 10) -join '; '))]"
  Add-Result 'L03' 'Library required skills available' $(if (-not $libSkill.Count) { 'PASS' } else { 'FAIL' }) "[$((($libSkill | Select-Object -First 8) -join ', '))]"
  $reg = Read-Json (Join-Path $lib 'registry.json'); $regBad = @()
  if ($reg) { $byPath = @{}; foreach ($e in $reg.agents) { $byPath[$e.path.Replace('\', '/')] = $e }
    foreach ($f in $libFiles) { $rel = Get-Rel $lib $f.FullName; $e = $byPath[$rel]
      if (-not $e) { $regBad += "missing:$rel" } elseif ($e.sha256 -ne (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash) { $regBad += "stale:$rel" } } }
  else { $regBad += 'registry.json missing' }
  Add-Result 'L04' 'Registry in sync' $(if (-not $regBad.Count) { 'PASS' } else { 'FAIL' }) "[$((($regBad | Select-Object -First 6) -join ', '))]"
  $py = @('python', 'python3') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue } | Select-Object -First 1
  if ($py) { $o = & $py (Join-Path $lib 'tools/Test-Originality.py') 2>&1; Add-Result 'L05' 'No duplicate agents (originality)' $(if ($LASTEXITCODE -eq 0) { 'PASS' } else { 'FAIL' }) "$(($o | Select-Object -First 3) -join ' | ')" }
  else { Add-Result 'L05' 'No duplicate agents (originality)' 'SKIP' 'python not found' }
  $attr = @(); foreach ($pd in Get-ChildItem (Join-Path $lib 'packs') -Directory) { $src = Join-Path $pd.FullName 'SOURCES.md'; $st = if (Test-Path $src) { [IO.File]::ReadAllText($src, $enc) } else { '' }
    foreach ($f in @(Get-ChildItem (Join-Path $pd.FullName 'agents') -Filter *.md)) { if ([IO.File]::ReadAllText($f.FullName, $enc) -match 'source:\s*NEW') { continue }
      if ($st -notmatch ('(?m)' + [regex]::Escape($f.BaseName) + '.*[0-9a-f]{40}')) { $attr += "$($pd.Name)/$($f.BaseName)" } } }
  Add-Result 'L06' 'Source attribution recorded' $(if (-not $attr.Count) { 'PASS' } else { 'FAIL' }) "missing: [$($attr -join ', ')]"
  $mkName = if ($mk) { $mk.name } else { '' }; $reg2 = $settings.extraKnownMarketplaces.$mkName
  $okMk = $reg2 -and $reg2.source.source -eq 'directory' -and ((Resolve-Path -LiteralPath $reg2.source.path -ErrorAction SilentlyContinue).Path -eq (Resolve-Path -LiteralPath $lib).Path)
  Add-Result 'L07' 'Library marketplace registered' $(if ($okMk) { 'PASS' } else { 'FAIL' }) "settings.extraKnownMarketplaces.$mkName -> $($reg2.source.path)"
} else { Add-Result 'L01' 'Library packs well-formed' 'FAIL' 'agent-library missing' }

# ---- V: official validator ----
$claudeCmd = Get-Command claude -ErrorAction SilentlyContinue
if ($Ci -or -not $claudeCmd) { Add-Result 'V01' 'Official validator (claude plugin validate)' 'SKIP' $(if ($Ci) { 'CI mode' } else { 'claude CLI not on PATH' }) }
else {
  $saved = @{}; Get-ChildItem env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)' } | ForEach-Object { $saved[$_.Name] = $_.Value; Remove-Item "env:$($_.Name)" -ErrorAction SilentlyContinue }
  $vb = @(); $wrap = Join-Path ([IO.Path]::GetTempPath()) ("orchestra-validate-" + [guid]::NewGuid().ToString('N'))
  try {
    $targets = @(); if (Test-Path $lib) { $targets += $lib; $targets += @(Get-ChildItem (Join-Path $lib 'packs') -Directory | ForEach-Object FullName) }
    New-Item -ItemType Directory -Force (Join-Path $wrap '.claude-plugin'), (Join-Path $wrap 'agents') | Out-Null
    [IO.File]::WriteAllText((Join-Path $wrap '.claude-plugin/plugin.json'), '{ "name": "core-agents-check", "version": "0.0.0", "description": "temporary wrapper" }', $enc)
    foreach ($a in $agentFiles) { if ($map.agents.PSObject.Properties.Name -contains $a.BaseName) { Copy-Item $a.FullName (Join-Path $wrap 'agents') } }
    $targets += $wrap
    foreach ($t in $targets) { $o = (& claude plugin validate $t 2>&1 | Out-String); if ($o -notmatch 'Validation passed') { $vb += $(if ($t -eq $wrap) { 'core-agents' } else { Split-Path $t -Leaf }) } }
  } finally { Remove-Item $wrap -Recurse -Force -ErrorAction SilentlyContinue; foreach ($k in $saved.Keys) { if ($saved[$k]) { Set-Item "env:$k" $saved[$k] } } }
  Add-Result 'V01' 'Official validator (claude plugin validate)' $(if (-not $vb.Count) { 'PASS' } else { 'FAIL' }) "$($targets.Count) targets; failing: [$($vb -join ', ')]"
}

# ---- B: backups ----
$latest = Get-ChildItem $BackupRoot -Filter *.zip -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($Ci) { Add-Result 'B01' 'Backup available' 'SKIP' 'CI mode' }
else { Add-Result 'B01' 'Backup available' $(if ($latest) { 'PASS' } else { 'WARN' }) $(if ($latest) { $latest.Name } else { "none in $BackupRoot" }) }

# ---- report ----
$outDir = Join-Path $ClaudeDir 'orchestra/test-results'; New-Item -ItemType Directory -Force $outDir | Out-Null
$out = Join-Path $outDir ("run-" + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.json')
[IO.File]::WriteAllText($out, ($results | ConvertTo-Json -Depth 3), $enc)
if (-not $Quiet) { $results | Format-Table id, status, check, detail -AutoSize -Wrap | Out-String -Width 200 | Write-Host }
$fails = @($results | Where-Object status -eq 'FAIL').Count
Write-Host ("Summary: {0} PASS, {1} WARN, {2} FAIL, {3} SKIP -> {4}" -f @($results | Where-Object status -eq 'PASS').Count, @($results | Where-Object status -eq 'WARN').Count, $fails, @($results | Where-Object status -eq 'SKIP').Count, $out)
exit $fails
