<#
    Tests for SwitchBambu.Core.ps1.

    They run against a throwaway folder in your TEMP directory and never touch
    your real Bambu Studio data. Run them with:

        powershell -ExecutionPolicy Bypass -File tests\Core.Tests.ps1

    (They also run under PowerShell 7 on Linux or macOS.)
#>

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\SwitchBambu.Core.ps1')

$script:failures = 0
function Check([string]$What, [bool]$Ok) {
    if ($Ok) { Write-Host "  ok    $What" -ForegroundColor Green }
    else { Write-Host "  FAIL  $What" -ForegroundColor Red; $script:failures++ }
}
function Throws([scriptblock]$Block) {
    try { & $Block; return $false } catch { return $true }
}

# A fake %APPDATA% with a fake, logged-in Bambu Studio folder.
$root = Join-Path ([IO.Path]::GetTempPath()) ("sb-test-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $root | Out-Null
$ctx = New-SbContext -AppDataRoot $root
function New-FakeStudioFolder([string]$Dir, [string]$Account) {
    New-Item -ItemType Directory -Path (Join-Path $Dir 'user\123') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $Dir 'plugins') -Force | Out-Null
    Set-Content (Join-Path $Dir 'BambuNetworkEngine.conf') "token-for-$Account"
    Set-Content (Join-Path $Dir 'BambuStudio.conf') "settings-for-$Account"
    Set-Content (Join-Path $Dir 'user\123\preset.json') "preset-for-$Account"
    Set-Content (Join-Path $Dir 'plugins\bambu_networking.dll') 'big plugin'
    New-Item -ItemType Directory -Path (Join-Path $Dir 'hms') -Force | Out-Null
    Set-Content (Join-Path $Dir 'hms\hms_en_093.json') 'downloaded error codes'
}
function ActiveToken { Get-Content (Join-Path $ctx.ActiveDir 'BambuNetworkEngine.conf') }

try {
    Write-Host 'Names'
    Check 'accepts "Home"' ($null -eq (Test-SbProfileName 'Home'))
    Check 'accepts "Lab 2_b-c"' ($null -eq (Test-SbProfileName 'Lab 2_b-c'))
    Check 'rejects empty' ($null -ne (Test-SbProfileName ''))
    Check 'rejects slashes' ($null -ne (Test-SbProfileName 'a\b'))
    Check 'rejects ..' ($null -ne (Test-SbProfileName '..'))
    Check 'rejects CON' ($null -ne (Test-SbProfileName 'con'))

    Write-Host 'First run'
    Check 'switch refused while nothing is set up' (Throws { Invoke-SbSwitch $ctx 'Work' })
    Check 'save refused when Studio never ran' (Throws { Save-SbCurrentAsProfile $ctx 'Home' })
    New-FakeStudioFolder $ctx.ActiveDir 'home'
    Check 'unmanaged folder has no name' ($null -eq (Get-SbState $ctx).ActiveName)
    Save-SbCurrentAsProfile $ctx 'Home'
    Check 'current folder is now "Home"' ((Get-SbState $ctx).ActiveName -eq 'Home')
    Check 'saving twice is refused' (Throws { Save-SbCurrentAsProfile $ctx 'Other' })

    Write-Host 'New profile'
    New-SbEmptyProfile $ctx 'Work' -CopyPlugin | Out-Null
    $work = Join-Path $ctx.ProfilesDir 'Work'
    Check 'Work exists and is parked' ((Get-SbState $ctx).Parked -contains 'Work')
    Check 'plugin was copied' (Test-Path (Join-Path $work 'plugins\bambu_networking.dll'))
    Check 'login was NOT copied' (-not (Test-Path (Join-Path $work 'BambuNetworkEngine.conf')))
    Check 'duplicate name refused' (Throws { New-SbEmptyProfile $ctx 'work' })
    Check 'name of active profile refused' (Throws { New-SbEmptyProfile $ctx 'Home' })

    Write-Host 'Switch Home -> Work'
    Invoke-SbSwitch $ctx 'Work'
    Check 'Work is active' ((Get-SbState $ctx).ActiveName -eq 'Work')
    Check 'Home is parked with its login' ((Get-Content (Join-Path $ctx.ProfilesDir 'Home\BambuNetworkEngine.conf')) -eq 'token-for-home')
    Check 'no switch left pending' (-not (Get-SbState $ctx).SwitchPending)
    $zips = @(Get-ChildItem $ctx.BackupsDir -Filter 'Home *.zip')
    Check 'a backup of Home was made' ($zips.Count -eq 1)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($zips[0].FullName)
    $entries = @($z.Entries | ForEach-Object { $_.FullName }); $z.Dispose()
    Check 'backup has the login file' ($entries -contains 'BambuNetworkEngine.conf')
    Check 'backup has presets' ($entries -contains 'user/123/preset.json')
    Check 'backup skips the plugin' (-not ($entries -like 'plugins/*'))
    Check 'backup skips the hms download cache' (-not ($entries -like 'hms/*'))

    # Pretend the user logs in to the work account in Studio.
    New-FakeStudioFolder $ctx.ActiveDir 'work'

    Write-Host 'Switch back and forth'
    Invoke-SbSwitch $ctx 'Home'
    Check 'Home login is back' ((ActiveToken) -eq 'token-for-home')
    Invoke-SbSwitch $ctx 'Work'
    Check 'Work login is back' ((ActiveToken) -eq 'token-for-work')
    Invoke-SbSwitch $ctx 'Work'
    Check 'switching to the active profile does nothing' ((ActiveToken) -eq 'token-for-work')
    Check 'unknown profile refused' (Throws { Invoke-SbSwitch $ctx 'Nope' })

    Write-Host 'Never overwrite'
    New-Item -ItemType Directory -Path (Join-Path $ctx.ProfilesDir 'Lab') | Out-Null
    Set-SbMarker (Join-Path $ctx.ProfilesDir 'Lab') 'Lab'
    # Simulate a stray folder where "Work" would be parked.
    New-Item -ItemType Directory -Path (Join-Path $ctx.ProfilesDir 'Work') | Out-Null
    Check 'switch refused when parking spot is taken' (Throws { Invoke-SbSwitch $ctx 'Lab' })
    Check 'Work still active and intact' ((ActiveToken) -eq 'token-for-work')
    Remove-Item (Join-Path $ctx.ProfilesDir 'Work')

    Write-Host 'Unnamed active folder is never parked'
    Remove-SbMarker $ctx.ActiveDir
    Check 'switch refused' (Throws { Invoke-SbSwitch $ctx 'Home' })
    Check 'folder untouched' ((ActiveToken) -eq 'token-for-work')
    Set-SbMarker $ctx.ActiveDir 'Work'

    Write-Host 'Repair after an interruption'
    # Interrupted after step 3: active folder parked, target not moved in.
    Write-SbJournal $ctx 'Work' 'Home'
    Move-SbFolder $ctx.ActiveDir (Join-Path $ctx.ProfilesDir 'Work')
    Check 'new switch refused while pending' (Throws { Invoke-SbSwitch $ctx 'Home' })
    $msg = Repair-SbInterruptedSwitch $ctx
    Check "undone: $msg" ((ActiveToken) -eq 'token-for-work' -and -not (Get-SbState $ctx).SwitchPending)

    # Interrupted after step 4: finished but note not removed.
    Write-SbJournal $ctx 'Work' 'Home'
    Move-SbFolder $ctx.ActiveDir (Join-Path $ctx.ProfilesDir 'Work')
    Move-SbFolder (Join-Path $ctx.ProfilesDir 'Home') $ctx.ActiveDir
    $msg = Repair-SbInterruptedSwitch $ctx
    Check "finished: $msg" ((ActiveToken) -eq 'token-for-home' -and -not (Get-SbState $ctx).SwitchPending)

    # Interrupted before step 3.
    Write-SbJournal $ctx 'Home' 'Work'
    $msg = Repair-SbInterruptedSwitch $ctx
    Check "not started: $msg" ((ActiveToken) -eq 'token-for-home')

    # Unrecognised state: change nothing.
    Write-SbJournal $ctx 'Home' 'Ghost'
    Check 'unknown state throws' (Throws { Repair-SbInterruptedSwitch $ctx })
    Check 'note kept for the user' ((Get-SbState $ctx).SwitchPending)
    Check 'active untouched' ((ActiveToken) -eq 'token-for-home')
    Remove-Item $ctx.JournalFile

    Write-Host 'Backups are pruned per profile'
    $SbBackupsToKeep = 2
    # A backup that was cut off half-way is cleaned up by the next one.
    Set-Content (Join-Path $ctx.BackupsDir 'Home 2000-01-01_00-00-00-000.zip.partial') 'half a zip'
    1..3 | ForEach-Object { Backup-SbActive $ctx | Out-Null; Start-Sleep -Milliseconds 20 }
    Check 'only 2 Home backups kept' (@(Get-ChildItem $ctx.BackupsDir -Filter 'Home *.zip').Count -eq 2)
    Check 'unfinished backup removed' (@(Get-ChildItem $ctx.BackupsDir -Filter '*.partial').Count -eq 0)

    Write-Host 'Log'
    Check 'log mentions switches' ((Get-Content $ctx.LogFile -Raw) -match "Switched to 'Work'")
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failures) { Write-Host "$($script:failures) test(s) failed." -ForegroundColor Red; exit 1 }
Write-Host 'All tests passed.' -ForegroundColor Green
