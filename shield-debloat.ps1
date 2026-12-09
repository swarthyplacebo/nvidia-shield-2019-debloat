<#
  NVIDIA SHIELD TV (2019) guided debloat. Windows PowerShell 5.1 or PowerShell 7.
  Walks you through connecting over the network, backs up first, disables (never uninstalls) the packages
  in packages.tsv, checks nothing important broke, and can undo everything.

  Normal use: double-click Run-Windows.bat. Power users:
    .\shield-debloat.ps1 -Ip 192.168.1.50 -Yes                 recommended list, no questions
    .\shield-debloat.ps1 -Groups screensaver,livetv            add optional groups
    .\shield-debloat.ps1 -FreezeUpdates                        also stop NVIDIA firmware updates (opt-in)
    .\shield-debloat.ps1 -DryRun                               show what would change, change nothing
    .\shield-debloat.ps1 -Check                                after a firmware update: re-apply what came back
    .\shield-debloat.ps1 -Restore                              undo everything this script did
    .\shield-debloat.ps1 -Repair                               bring back protected/updater packages removed earlier
#>
param(
  [string]$Ip,
  [string[]]$Groups = @(),
  [switch]$FreezeUpdates,
  [switch]$Restore,
  [switch]$Check,
  [switch]$Repair,
  [switch]$DryRun,
  [switch]$Yes,
  [string]$Adb,
  [string]$ListFile
)

$Groups = @($Groups | ForEach-Object { $_ -split ',' } | Where-Object { $_ })   # -File passes "a,b" as one string
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ListFile) { $ListFile = Join-Path $Root 'packages.tsv' }
$BackupDir = Join-Path $Root 'backups'
$Port = 5555
$script:AdbPath = $null
$script:Serial = $null
$script:Pkgs = @()
$script:GroupDesc = @()

function Say([string]$m, [string]$c = 'Gray') { Write-Host $m -ForegroundColor $c }
function Head([string]$m) { Write-Host ''; Write-Host "== $m" -ForegroundColor Cyan }
function Ask([string]$q, [bool]$default) {
  if ($Yes) { return $default }
  $hint = if ($default) { '[Y/n]' } else { '[y/N]' }
  while ($true) {
    $a = (Read-Host "$q $hint").Trim().ToLower()
    if ($a -eq '') { return $default }
    if ($a -in @('y', 'yes')) { return $true }
    if ($a -in @('n', 'no')) { return $false }
  }
}
function WaitEnter([string]$m) { if (-not $Yes) { [void](Read-Host $m) } }
function Die([string]$m) { Say "`nStopped: $m" Red; exit 1 }

function Invoke-Adb([string[]]$a) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $o = & $script:AdbPath @a 2>&1 | ForEach-Object { "$_" } } finally { $ErrorActionPreference = $old }
  return (($o -join "`n").Trim())
}
function Shell([string[]]$a) { Invoke-Adb (@('-s', $script:Serial, 'shell') + $a) }
function Pkg-Names([string]$text) {
  foreach ($l in ($text -split "`n")) { if ($l.Trim() -match '^package:(\S+)$') { $Matches[1] } }
}

function Find-Adb {
  if ($Adb) { if (Test-Path $Adb) { return $Adb } else { Die "adb not found at $Adb" } }
  $c = Get-Command adb -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($p in @((Join-Path $Root 'platform-tools\adb.exe'), (Join-Path $Root 'platform-tools/adb'))) {
    if (Test-Path $p) { return $p }
  }
  Say "adb (Google's Android Platform Tools) is not installed on this computer." Yellow
  $win = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($IsWindows -eq $true)
  if (-not $win) { Die 'Install adb first (macOS: brew install android-platform-tools; Linux: sudo apt install adb), or use shield-debloat.sh.' }
  if (-not (Ask 'Download it from Google (dl.google.com, about 7 MB) into this folder?' $true)) { Die 'adb is required.' }
  $zip = Join-Path ([IO.Path]::GetTempPath()) 'platform-tools.zip'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing
  Expand-Archive -Path $zip -DestinationPath $Root -Force
  Remove-Item $zip -Force
  $p = Join-Path $Root 'platform-tools\adb.exe'
  if (-not (Test-Path $p)) { Die 'Download finished but adb.exe is missing.' }
  return $p
}

function Read-List {
  if (-not (Test-Path $ListFile)) { Die "Package list not found: $ListFile (keep packages.tsv next to this script)." }
  $pk = @(); $gd = @()
  foreach ($line in Get-Content $ListFile) {
    if ($line -match '^\s*(#|$)') { continue }
    $f = $line -split '\|', 4
    if ($f[0].StartsWith('@')) { $gd += [pscustomobject]@{ Tier = $f[0].Substring(1); Group = $f[1]; Desc = $f[2] }; continue }
    if ($f.Count -lt 3) { continue }
    $note = ''; if ($f.Count -ge 4) { $note = $f[3] }
    $pk += [pscustomobject]@{ Tier = $f[0]; Group = $f[1]; Pkg = $f[2]; Note = $note }
  }
  $script:Pkgs = $pk; $script:GroupDesc = $gd
}

function Get-Devices {
  $out = Invoke-Adb @('devices')
  foreach ($l in ($out -split "`n")) {
    if ($l.Trim() -match '^(\S+)\s+(device|unauthorized|offline)$') { [pscustomobject]@{ Serial = $Matches[1]; State = $Matches[2] } }
  }
}

function Try-Connect([string]$ip) {
  $t = "${ip}:$Port"
  Say "  Connecting to $t ..."
  Say ('  adb says: ' + (Invoke-Adb @('connect', $t))) DarkGray
  for ($i = 0; $i -lt 3; $i++) {
    $st = @(Get-Devices) | Where-Object { $_.Serial -eq $t } | Select-Object -First 1
    if ($st -and $st.State -eq 'device') { return $t }
    if ($st -and $st.State -eq 'unauthorized') {
      Say '  Look at your TV now. A box asks "Allow USB debugging?". Tick "Always allow from this computer", then press Allow.' Yellow
      WaitEnter '  Press Enter here after you pressed Allow'
      Start-Sleep -Seconds 2
      continue
    }
    if ($st -and $st.State -eq 'offline') { [void](Invoke-Adb @('disconnect', $t)); [void](Invoke-Adb @('connect', $t)); Start-Sleep -Seconds 2; continue }
    break
  }
  return $null
}

function Connect-Shield {
  Head 'Step 1 of 4: connect to your Shield'
  if ($Ip) {
    $s = Try-Connect $Ip
    if (-not $s) { Die "Could not connect to $Ip. Check the IP and that Network debugging is on (run without -Ip for the guided steps)." }
    return $s
  }
  $ready = @(@(Get-Devices) | Where-Object { $_.State -eq 'device' })
  if ($ready.Count -eq 1) { Say "Found a connected device: $($ready[0].Serial)" Green; return $ready[0].Serial }
  if ($ready.Count -gt 1) {
    if ($Yes) { Die 'More than one device is connected. Pass -Ip with your Shield address.' }
    $i = 1; foreach ($d in $ready) { Say "  [$i] $($d.Serial)"; $i++ }
    while ($true) { $n = Read-Host 'Which one is the Shield? Number'; if ($n -match '^\d+$' -and [int]$n -ge 1 -and [int]$n -le $ready.Count) { return $ready[[int]$n - 1].Serial } }
  }
  Say @'
Your Shield has no USB port you can connect to a computer, so ADB runs over your home network.
"Wired" simply means the Shield's Ethernet cable goes to the same router as this computer. Wi-Fi works too.

On the Shield, with its remote:
  1. Settings > Device Preferences > About. Press OK on "Build" 7 times ("You are now a developer").
  2. Back out to Device Preferences > Developer options. Turn ON "USB debugging" and "Network debugging".
  3. Settings > Device Preferences > About > Status. Write down the IP address (Ethernet or Wi-Fi).
Keep the Shield awake and on the same network as this computer.
'@ Yellow
  for ($try = 0; $try -lt 5; $try++) {
    $ip = (Read-Host 'Type the Shield IP address (example 192.168.1.50)').Trim()
    if ($ip -notmatch '^(\d{1,3}\.){3}\d{1,3}$') { Say '  That does not look like an IPv4 address.' Red; continue }
    $s = Try-Connect $ip
    if ($s) { return $s }
    Say '  No luck. Check: same network as this computer, Network debugging is ON, the IP is right. A Shield can change IP after a reboot.' Red
  }
  Die 'Could not connect after 5 tries.'
}

function Verify-Shield {
  Head 'Step 2 of 4: check this really is a Shield'
  $dev = (Shell @('getprop', 'ro.product.device')).Trim()
  $man = (Shell @('getprop', 'ro.product.manufacturer')).Trim()
  $build = (Shell @('getprop', 'ro.build.version.incremental')).Trim()
  $abi = (Shell @('getprop', 'ro.product.cpu.abi')).Trim()
  if ($man -notmatch '(?i)nvidia') { Die "This device reports manufacturer '$man', not NVIDIA. Nothing was changed." }
  $name = switch ($dev) { 'sif' { 'SHIELD TV (2019 tube)' } 'mdarcy' { 'SHIELD TV Pro (2019)' } default { "NVIDIA device '$dev'" } }
  Say "  $name   build $build   $abi" Green
  if ($dev -notin @('sif', 'mdarcy')) {
    Say '  The lists were tested on the 2019 models. The 2015 and 2017 Shields run the same software, so it is probably fine, but it is less proven.' Yellow
    if (-not (Ask '  Continue anyway?' $false)) { Die 'Cancelled. Nothing was changed.' }
  }
}

function Sets {
  $script:Installed = @(Pkg-Names (Shell @('pm', 'list', 'packages')))
  $script:Disabled = @(Pkg-Names (Shell @('pm', 'list', 'packages', '-d')))
  # -u also lists packages removed for this user (pm uninstall --user 0) that can still be brought back
  $script:Hidden = @(Pkg-Names (Shell @('pm', 'list', 'packages', '-u')) | Where-Object { $script:Installed -notcontains $_ })
}
function Safe-Name([string]$s) { return ($s -replace '[^A-Za-z0-9]', '_') }

function Health-Check([bool]$offerRepair) {
  Sets
  $prot = @($script:Pkgs | Where-Object { $_.Tier -eq 'protected' -and $_.Group -ne 'launcher' })
  # Stock launchers are protected from this tool, but a disabled one is normal when a custom launcher is Home: report, never re-enable.
  $stock = @($script:Pkgs | Where-Object { $_.Group -eq 'launcher' -and $script:Disabled -contains $_.Pkg })
  if ($stock.Count) { Say ('  Stock launcher is off (fine while another Home app is installed; left as is): ' + (($stock | ForEach-Object { $_.Pkg }) -join ', ')) DarkGray }
  $off = @($prot | Where-Object { $script:Disabled -contains $_.Pkg })
  $gone = @($prot | Where-Object { $script:Hidden -contains $_.Pkg })
  if ($off.Count -eq 0 -and $gone.Count -eq 0) { Say '  Protected packages: none are switched off or removed.' Green; return }
  if ($off.Count) { Say ('  Protected packages switched off: ' + (($off | ForEach-Object { $_.Pkg }) -join ', ')) Yellow }
  if ($gone.Count) { Say ('  Protected packages removed earlier (pm uninstall --user 0): ' + (($gone | ForEach-Object { $_.Pkg }) -join ', ')) Yellow }
  if ($offerRepair -and (Ask '  Re-enable / bring back what is switched off or missing?' $true)) {
    foreach ($p in $off) { Say ('    enable ' + $p.Pkg + ': ' + ((Shell @('pm', 'enable', '--user', '0', $p.Pkg)) -replace '\s+', ' ')) }
    foreach ($p in $gone) {
      $r = Shell @('cmd', 'package', 'install-existing', '--user', '0', $p.Pkg)
      if ($r -match 'installed for user') { Say ('    brought back ' + $p.Pkg) Green }
    }
  }
}

function Disable-Packages($items, [string]$changeFile) {
  Sets
  $protNames = @($script:Pkgs | Where-Object { $_.Tier -eq 'protected' } | ForEach-Object { $_.Pkg })
  $n = @{ done = 0; already = 0; absent = 0; fail = 0 }
  foreach ($it in $items) {
    $p = $it.Pkg
    if ($protNames -contains $p) { Say "  refused  $p (protected)" Red; continue }
    if ($script:Installed -notcontains $p) { Say "  skip     $p (not on this Shield)" DarkGray; $n.absent++; continue }
    if ($script:Disabled -contains $p) { Say "  skip     $p (already off)" DarkGray; $n.already++; continue }
    if ($DryRun) { Say "  would    $p" Cyan; $n.done++; continue }
    $r = Shell @('pm', 'disable-user', '--user', '0', $p)
    if ($r -match 'disabled-user') {
      Say "  off      $p" Green; $n.done++
      Add-Content -Path $changeFile -Value $p
      Add-Content -Path (Join-Path $BackupDir 'applied.txt') -Value $p
    } else { Say "  FAILED   $p : $($r -replace '\s+', ' ')" Red; $n.fail++ }
  }
  return $n
}

function Home-Ok {
  $r = Shell @('cmd', 'package', 'resolve-activity', '-c', 'android.intent.category.HOME', '-a', 'android.intent.action.MAIN')
  return (($r -match 'name=\S+') -and ($r -notmatch 'No activity found'))
}

function Do-Restore {
  Head 'Undo: re-enable what this script switched off'
  $files = @(Get-ChildItem -Path $BackupDir -Filter 'changes_*.txt' -ErrorAction SilentlyContinue)
  $pk = @(); foreach ($f in $files) { $pk += Get-Content $f.FullName }
  $pk = @($pk | Where-Object { $_ } | Sort-Object -Unique)
  if (-not $pk.Count) { Say 'No change record found in backups\. Nothing to undo from this computer.' Yellow; return }
  Sets
  foreach ($p in $pk) {
    if ($script:Installed -notcontains $p) {
      if ($script:Hidden -contains $p) { $r = Shell @('cmd', 'package', 'install-existing', '--user', '0', $p); Say "  $p : $($r -replace '\s+', ' ')" Green }
      else { Say "  $p : not on this Shield, nothing to undo" DarkGray }
      continue
    }
    if ($DryRun) { Say "  would enable $p" Cyan; continue }
    $r = Shell @('pm', 'enable', '--user', '0', $p)
    Say "  $p : $($r -replace '\s+', ' ')" Green
  }
  if (-not $DryRun) {
    $arch = Join-Path $BackupDir 'restored'; New-Item -ItemType Directory -Force -Path $arch | Out-Null
    foreach ($f in $files) { Move-Item $f.FullName $arch -Force }
    Remove-Item (Join-Path $BackupDir 'applied.txt') -ErrorAction SilentlyContinue
  }
  Say "`nDone. Restart the Shield (Settings > Device Preferences > Restart) so everything starts clean." Green
}

function Do-Check {
  Head 'Check: what a firmware update switched back on'
  $af = Join-Path $BackupDir 'applied.txt'
  if (-not (Test-Path $af)) { Say 'No record of an earlier run on this computer (backups\applied.txt).' Yellow; return }
  Sets
  $want = @(Get-Content $af | Where-Object { $_ } | Sort-Object -Unique)
  $back = @($want | Where-Object { ($script:Installed -contains $_) -and ($script:Disabled -notcontains $_) })
  if (-not $back.Count) { Say '  Everything you disabled is still off.' Green; return }
  Say ('  Back on: ' + ($back -join ', ')) Yellow
  if (Ask '  Switch them off again?' $true) {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $cf = Join-Path $BackupDir ("changes_{0}_{1}.txt" -f (Safe-Name $script:Serial), (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $items = $back | ForEach-Object { [pscustomobject]@{ Pkg = $_ } }
    [void](Disable-Packages $items $cf)
  }
}

# ---------------------------------------------------------------- main
Say @'

  NVIDIA SHIELD TV (2019) debloat
  - Nothing is uninstalled. Every change can be undone (run this again with -Restore).
  - A backup of your package state is saved first, in the backups folder.
  - Only packages listed in packages.tsv are touched. Remote, casting, Play, Bluetooth and Home are protected.
'@ Cyan

Read-List
$script:AdbPath = Find-Adb
[void](Invoke-Adb @('start-server'))
Say "Using adb: $script:AdbPath" DarkGray
$script:Serial = Connect-Shield
Verify-Shield

if ($Restore) { Do-Restore; exit 0 }
if ($Check) { Do-Check; exit 0 }
if ($Repair) {
  Head 'Repair: bring back protected and updater packages'
  Health-Check $true
  Sets
  $upd = @($script:Pkgs | Where-Object { $_.Tier -eq 'updates' -and ($script:Hidden -contains $_.Pkg -or $script:Disabled -contains $_.Pkg) })
  if ($upd.Count -and (Ask '  NVIDIA firmware updater is off or removed. Bring it back? (This turns firmware updates and security patches back on.)' $false)) {
    foreach ($p in $upd) {
      if ($script:Hidden -contains $p.Pkg) { $r = Shell @('cmd', 'package', 'install-existing', '--user', '0', $p.Pkg); if ($r -match 'installed for user') { Say "  brought back $($p.Pkg)" Green } }
      else { Say ("  enable $($p.Pkg): " + ((Shell @('pm', 'enable', '--user', '0', $p.Pkg)) -replace '\s+', ' ')) }
    }
  }
  exit 0
}

Head 'Step 3 of 4: choose what to switch off'
Say 'Health check first (so we do not build on something already broken):'
Health-Check (-not $DryRun)

$sel = @()
$sel += @($script:Pkgs | Where-Object { $_.Tier -eq 'recommended' })
Say "`nRecommended (always included): telemetry, promos and factory-test apps, leftover gaming apps, unused preloaded apps." Green

$optGroups = @($script:GroupDesc | Where-Object { $_.Tier -in @('optional', 'advanced') })
foreach ($g in $optGroups) {
  $take = $Groups -contains $g.Group
  if (-not $take -and -not $Yes -and $Groups.Count -eq 0) {
    if ($g.Tier -eq 'advanced' -and -not $script:AskedAdvanced) {
      $script:AskedAdvanced = $true
      if (-not (Ask "`nReview ADVANCED NVIDIA services too? (Rarely needed.)" $false)) { $script:SkipAdvanced = $true }
    }
    if ($g.Tier -eq 'advanced' -and $script:SkipAdvanced) { continue }
    if ($g.Tier -eq 'optional' -and -not $script:AskedOptional) {
      $script:AskedOptional = $true
      if (-not (Ask "`nReview OPTIONAL extras one by one? (screensaver, Live Channels, file sharing, ...)" $false)) { $script:SkipOptional = $true }
    }
    if ($g.Tier -eq 'optional' -and $script:SkipOptional) { continue }
    $take = Ask ("  Switch off: " + $g.Desc + '?') $false
  }
  if ($take) { $sel += @($script:Pkgs | Where-Object { $_.Group -eq $g.Group -and $_.Tier -eq $g.Tier }) }
}

$freeze = [bool]$FreezeUpdates
if (-not $freeze -and -not $Yes) {
  Say @'

Firmware updates. You may want NVIDIA's updater off. Know the trade first:
  - It stops SHIELD Experience updates AND NVIDIA's security patches until you undo it.
  - A restore (or Settings > Apps) turns it back on. Most tested lists leave updates ON.
'@ Yellow
  $freeze = Ask 'Freeze NVIDIA firmware updates?' $false
}
if ($freeze) { $sel += @($script:Pkgs | Where-Object { $_.Tier -eq 'updates' }) }

$sel = @($sel | Sort-Object Pkg -Unique)
Say "`n$($sel.Count) packages selected. Nothing is uninstalled; undo any time with -Restore." Cyan
if (-not (Ask 'Go ahead?' $true)) { Die 'Cancelled. Nothing was changed.' }

Head 'Step 4 of 4: backup, apply, verify'
if (-not $DryRun) {
  New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
  $stamp = '{0}_{1}' -f (Safe-Name $script:Serial), (Get-Date -Format 'yyyyMMdd-HHmmss')
  Set-Content -Path (Join-Path $BackupDir "all_$stamp.txt") -Value (Shell @('pm', 'list', 'packages'))
  Set-Content -Path (Join-Path $BackupDir "disabled_$stamp.txt") -Value (Shell @('pm', 'list', 'packages', '-d'))
  Say "  Backup saved: $BackupDir\*_$stamp.txt" Green
  $changeFile = Join-Path $BackupDir "changes_$stamp.txt"
} else { $changeFile = $null }

$n = Disable-Packages $sel $changeFile
Say "`n  switched off: $($n.done)   already off: $($n.already)   not on this Shield: $($n.absent)   failed: $($n.fail)"

if (-not $DryRun) {
  Head 'Safety check'
  if (-not (Home-Ok)) {
    Say '  Home screen did not resolve. Rolling back this run now.' Red
    if (Test-Path $changeFile) { foreach ($p in (Get-Content $changeFile)) { [void](Shell @('pm', 'enable', '--user', '0', $p)) } }
    Die 'Rolled back. Nothing is left switched off from this run.'
  }
  Say '  Home screen still resolves.' Green
  Health-Check $false
  Say @'

Done. Now:
  1. Restart the Shield (Settings > Device Preferences > Restart).
  2. Try: Home screen, the remote and the SHIELD phone app, your streaming apps, casting, voice search.
  3. Anything wrong? Run this again with -Restore.
  4. When finished, turn OFF Network debugging in Developer options (it is unencrypted).
  5. After any SHIELD Experience update, run with -Check: updates can switch packages back on.
'@ Green
}
