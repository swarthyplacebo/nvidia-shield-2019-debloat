# Runs shield-debloat.ps1 against the fake adb. Works on Windows (needs Git Bash) and on Linux/macOS pwsh.
$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
$isWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($IsWindows -eq $true)
$mock = if ($isWin) { Join-Path $PSScriptRoot 'mock-adb.cmd' } else { Join-Path $PSScriptRoot 'mock-adb.sh' }
if (-not $isWin) { chmod +x $mock }
$fail = 0
function Check([bool]$c, [string]$m) { if ($c) { Write-Host "ok   $m" } else { Write-Host "FAIL $m"; $script:fail = 1 } }
function Fresh { $env:MOCK_DIR = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()); New-Item -ItemType Directory -Force $env:MOCK_DIR | Out-Null; Remove-Item -Recurse -Force (Join-Path $repo 'backups') -ErrorAction SilentlyContinue }
function Run([string[]]$a) { & pwsh -NoProfile -File (Join-Path $repo 'shield-debloat.ps1') -Adb $mock -Ip 192.168.1.50 -Yes @a 2>&1 | Out-String }
function Off { if (Test-Path "$env:MOCK_DIR/disabled.txt") { @(Get-Content "$env:MOCK_DIR/disabled.txt" | Where-Object { $_ }) } else { @() } }

Fresh; [void](Run @())
Check ((Off) -contains 'com.nvidia.stats') 'recommended list disabled'
foreach ($p in 'com.google.android.gms', 'com.google.android.tvlauncher', 'com.google.android.tvrecommendations', 'com.nvidia.shield.remote.server', 'com.android.keychain') { Check ((Off) -notcontains $p) "protected $p untouched" }
Check ((Off) -notcontains 'com.nvidia.ota') 'updates NOT frozen by default'

Fresh; [void](Run @('-Groups', 'screensaver,livetv', '-FreezeUpdates'))
Check (((Off) -contains 'com.google.android.backdrop') -and ((Off) -contains 'com.google.android.tv')) 'optional groups applied on request (comma list)'
Check ((Off) -contains 'com.nvidia.ota') '-FreezeUpdates disables the updater'

[void](Run @('-Restore'))
Check ((Off).Count -eq 0) '-Restore re-enables everything it changed'

Fresh; [void](Run @('-DryRun'))
Check ((Off).Count -eq 0 -and -not (Test-Path (Join-Path $repo 'backups'))) '-DryRun changes and writes nothing'

Fresh; $env:MOCK_HOME_BROKEN = '1'; $o = Run @(); Remove-Item Env:MOCK_HOME_BROKEN
Check (($o -match 'Rolled back') -and ((Off).Count -eq 0)) 'broken Home triggers automatic rollback'

Remove-Item -Recurse -Force (Join-Path $repo 'backups') -ErrorAction SilentlyContinue
if ($fail -eq 0) { Write-Host 'ALL PASSED' } else { Write-Host 'FAILURES' }
exit $fail
