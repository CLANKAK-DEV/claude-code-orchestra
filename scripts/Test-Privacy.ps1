<#
.SYNOPSIS
  Privacy and secret scan of this repository. Fails (exit 1) if shipped code could send data anywhere,
  if anything installs hooks, or if personal data or secrets are committed.
.DESCRIPTION
  Checks:
  1. No network APIs in shipped scripts (.ps1 .psm1 .py .sh .js .ts).
  2. No URLs inside shipped scripts.
  3. No hooks in shipped settings templates or plugin manifests.
  4. No secrets or tokens anywhere (common provider formats, private keys).
  5. No personal data: e-mail addresses, home-folder paths with real user names.
  6. Optional local denylist: one literal per line in ~/.config/claude-code-orchestra/denylist.txt
     (your name, e-mail, project names). It never leaves your machine and is never committed.
  No network calls. Windows PowerShell 5.1 and PowerShell 7+.
#>
[CmdletBinding()]
param(
  [string]$Root,
  [string]$Denylist = (Join-Path $HOME '.config/claude-code-orchestra/denylist.txt')
)
$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path $PSScriptRoot -Parent }
$enc = New-Object System.Text.UTF8Encoding($false)
$self = $PSCommandPath
$files = @(Get-ChildItem $Root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' -and $_.FullName -ne $self })
$findings = New-Object System.Collections.Generic.List[string]
function Add-Finding([string]$Rule, $File, [string]$Detail) { $findings.Add("[$Rule] $($File.FullName.Substring($Root.Length).TrimStart('\','/')): $Detail") }

# Patterns are assembled from pieces so this file does not match itself if it is ever scanned.
$j = { param([string[]]$p) $p -join '' }
$netApi = (& $j 'Invoke-','WebRequest|Invoke-','RestMethod|\biwr\b|\birm\b|\bcurl\b|\bwget\b|Net\.','WebClient|Http','Client|Start-','BitsTransfer|System\.Net\.','Sockets|\brequests\.|urllib|http\.','client|\bsocket\.|\bfetch\(|XMLHttp','Request|Web','Socket')
$url = (& $j 'https?','://')
$secrets = @(
  (& $j 'gh','p_[A-Za-z0-9]{36}'), (& $j 'github','_pat_[A-Za-z0-9_]{40,}'), (& $j 'sk','-ant-[A-Za-z0-9-]{20,}'), (& $j 'sk','_live_[A-Za-z0-9]{16,}'),
  (& $j 'AK','IA[0-9A-Z]{16}'), (& $j 'AI','za[0-9A-Za-z_-]{35}'), (& $j 'xox','[baprs]-[A-Za-z0-9-]{10,}'), (& $j '-----BEGIN ','([A-Z]+ )?PRIVATE KEY-----')
)
$email = '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
$emailOk = '@(example\.(com|org|net)|users\.noreply\.github\.com)$|^noreply@|^git@github\.com$'
$homePath = '(?i)(C:[\\/]Users[\\/]|/Users/|/home/)([A-Za-z0-9._-]+)'
$homeOk = '^(you|your-name|username|user|alice|runner|runneradmin|Public|Default|<you>)$'
$codeExt = @('.ps1', '.psm1', '.py', '.sh', '.js', '.ts')

foreach ($f in $files) {
  $bytes = [IO.File]::ReadAllBytes($f.FullName)
  if ($bytes -contains 0) { continue }   # binary
  $t = $enc.GetString($bytes)
  if ($codeExt -contains $f.Extension.ToLower()) {
    foreach ($m in [regex]::Matches($t, $netApi)) { Add-Finding 'network-api' $f $m.Value }
    foreach ($m in [regex]::Matches($t, $url)) { Add-Finding 'url-in-code' $f $m.Value }
  }
  if ($f.Extension -eq '.json' -and $t -match '"hooks"\s*:') { Add-Finding 'hooks' $f 'a "hooks" key ships with the project' }
  foreach ($rx in $secrets) { foreach ($m in [regex]::Matches($t, $rx)) { Add-Finding 'secret' $f ($m.Value.Substring(0, [Math]::Min(6, $m.Value.Length)) + '...') } }
  foreach ($m in [regex]::Matches($t, $email)) { if ($m.Value -notmatch $emailOk) { Add-Finding 'email' $f $m.Value } }
  foreach ($m in [regex]::Matches($t, $homePath)) { if ($m.Groups[2].Value -notmatch $homeOk) { Add-Finding 'home-path' $f $m.Value } }
}

if (Test-Path -LiteralPath $Denylist) {
  $terms = @(Get-Content -LiteralPath $Denylist | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
  foreach ($f in $files) { $t = [IO.File]::ReadAllText($f.FullName, $enc)
    foreach ($term in $terms) { if ($t.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Finding 'denylist' $f "matches a term from your private denylist (term #$([array]::IndexOf($terms, $term) + 1))" } }
    if ($f.Name.IndexOf('denylist', [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Finding 'denylist' $f 'a denylist file must never be committed' } }
  Write-Host "Private denylist: $($terms.Count) terms checked (contents not printed)."
} else { Write-Host "Private denylist: none at $Denylist (optional)." }

Write-Host "Scanned $($files.Count) files."
if ($findings.Count) { $findings | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }; Write-Host "$($findings.Count) privacy finding(s)."; exit 1 }
Write-Host 'Privacy scan: PASS (no network APIs or URLs in scripts, no hooks, no secrets, no personal data).' -ForegroundColor Green
exit 0
