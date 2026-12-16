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
    $r = Invoke-SbSwitch $ctx 'Work'
    Check 'Work is active' ((Get-SbState $ctx).ActiveName -eq 'Work')
    Check 'result names the backup' ($r.From -eq 'Home' -and $r.To -eq 'Work' -and (Test-Path $r.Backup) -and -not $r.BackupError)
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
    Invoke-SbSwitch $ctx 'Home' | Out-Null
    Check 'Home login is back' ((ActiveToken) -eq 'token-for-home')
    Invoke-SbSwitch $ctx 'Work' | Out-Null
    Check 'Work login is back' ((ActiveToken) -eq 'token-for-work')
    Check 'switching to the active profile does nothing' ($null -eq (Invoke-SbSwitch $ctx 'Work') -and (ActiveToken) -eq 'token-for-work')
    Check 'unknown profile refused' (Throws { Invoke-SbSwitch $ctx 'Nope' })

    Write-Host 'The backup comes after the swap'
    # Work is active, Home is parked.
    $before = @(Get-SbProfileBackups $ctx 'Work').Count
    $script:stages = @(); $script:zipsAtSwap = -1
    $r = Invoke-SbSwitch $ctx 'Home' -OnProgress {
        param($stage)
        if ($stage -eq 'swapped') { $script:zipsAtSwap = @(Get-SbProfileBackups $ctx 'Work').Count }
        $script:stages += $stage
    }
    Check 'the new profile was active first' ($script:stages[0] -eq 'swapped' -and $script:zipsAtSwap -eq $before)
    Check 'backup progress reported after that' ($script:stages.Count -gt 1 -and @($script:stages | Select-Object -Skip 1) -notcontains 'swapped')
    Check 'then Work was backed up' (@(Get-SbProfileBackups $ctx 'Work').Count -eq $before + 1 -and (Test-Path $r.Backup))

    Write-Host 'A failed backup does not undo the switch'
    $realBackup = ${function:Backup-SbFolder}
    ${function:Backup-SbFolder} = { throw 'disk full (test)' }
    try { $r = Invoke-SbSwitch $ctx 'Work' } finally { ${function:Backup-SbFolder} = $realBackup }
    Check 'switched anyway' ((ActiveToken) -eq 'token-for-work' -and -not (Get-SbState $ctx).SwitchPending)
    Check 'the failure is reported' ($null -eq $r.Backup -and $r.BackupError -match 'disk full')
    Check 'and logged' ((Get-Content $ctx.LogFile -Raw) -match "backup of 'Home' failed")

    if ([Environment]::OSVersion.Platform -eq 'Win32NT') {
        Write-Host 'A file in use (Windows only)'
        # Another program holds a file in the active folder open, as an
        # antivirus or a running Bambu Studio would. Windows then refuses to
        # rename the folder.
        function Lock-File([string]$Path, [int]$Ms) {
            $exe = (Get-Process -Id $PID).Path
            $p = Start-Process $exe -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command',
                "`$f = [IO.File]::Open('$Path', 'Open', 'Read', 'None'); Start-Sleep -Milliseconds $Ms; `$f.Close()"
            # Wait until the file really is locked.
            for ($i = 0; $i -lt 200; $i++) {
                try { ([IO.File]::Open($Path, 'Open', 'Read', 'None')).Close(); Start-Sleep -Milliseconds 50 } catch { break }
            }
            return $p
        }
        $conf = Join-Path $ctx.ActiveDir 'BambuStudio.conf'

        $locker = Lock-File $conf 1200
        Invoke-SbSwitch $ctx 'Home' | Out-Null
        Check 'a short lock is waited out' ((ActiveToken) -eq 'token-for-home')
        $locker.WaitForExit()

        $locker = Lock-File $conf 15000
        $err = $null
        try { Invoke-SbSwitch $ctx 'Work' | Out-Null } catch { $err = $_.Exception.Message }
        Check 'a long lock stops the switch' ($err -match 'Nothing was changed')
        Check 'nothing changed' ((ActiveToken) -eq 'token-for-home' -and -not (Get-SbState $ctx).SwitchPending -and (Get-SbState $ctx).Parked -contains 'Work')

        $realProcesses = ${function:Get-SbAppProcesses}
        ${function:Get-SbAppProcesses} = { @('pretend Bambu Studio') }
        $err = $null
        try { Move-SbFolderWithRetry $ctx $ctx.ActiveDir (Join-Path $root 'aside') } catch { $err = $_.Exception.Message }
        finally { ${function:Get-SbAppProcesses} = $realProcesses }
        Check 'says when Studio was opened during the switch' ($err -match 'was opened during the switch')
        Stop-Process -Id $locker.Id -ErrorAction SilentlyContinue; $locker.WaitForExit()

        Invoke-SbSwitch $ctx 'Work' | Out-Null   # back to Work, as the checks below expect
    }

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
    # Interrupted after step 2: active folder parked, target not moved in.
    Write-SbJournal $ctx 'Work' 'Home'
    Move-SbFolder $ctx.ActiveDir (Join-Path $ctx.ProfilesDir 'Work')
    Check 'new switch refused while pending' (Throws { Invoke-SbSwitch $ctx 'Home' })
    $msg = Repair-SbInterruptedSwitch $ctx
    Check "undone: $msg" ((ActiveToken) -eq 'token-for-work' -and -not (Get-SbState $ctx).SwitchPending)

    # Interrupted after step 3: finished but note not removed.
    Write-SbJournal $ctx 'Work' 'Home'
    Move-SbFolder $ctx.ActiveDir (Join-Path $ctx.ProfilesDir 'Work')
    Move-SbFolder (Join-Path $ctx.ProfilesDir 'Home') $ctx.ActiveDir
    $msg = Repair-SbInterruptedSwitch $ctx
    Check "finished: $msg" ((ActiveToken) -eq 'token-for-home' -and -not (Get-SbState $ctx).SwitchPending)

    # Interrupted before step 2.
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

    Write-Host 'Default profile'
    Check 'no default at first' ($null -eq (Get-SbDefaultProfile $ctx))
    Set-SbDefaultProfile $ctx 'work'
    Check 'default stored with its real spelling' ((Get-SbDefaultProfile $ctx) -ceq 'Work')
    Check 'unknown default refused' (Throws { Set-SbDefaultProfile $ctx 'Nope' })
    Set-SbDefaultProfile $ctx ''
    Check 'default cleared' ($null -eq (Get-SbDefaultProfile $ctx))

    Write-Host 'Rename'
    # Home is active; Work and Lab are parked. Work has a backup.
    Backup-SbActive $ctx | Out-Null
    Invoke-SbSwitch $ctx 'Work' | Out-Null; Invoke-SbSwitch $ctx 'Home' | Out-Null
    Set-SbDefaultProfile $ctx 'Work'
    $workBackups = @(Get-SbProfileBackups $ctx 'Work').Count
    Rename-SbProfile $ctx 'Work' 'Office'
    $state = Get-SbState $ctx
    Check 'parked folder renamed' ($state.Parked -contains 'Office' -and $state.Parked -notcontains 'Work')
    Check 'marker renamed' ((Get-SbMarker (Join-Path $ctx.ProfilesDir 'Office')) -ceq 'Office')
    Check 'login kept' ((Get-Content (Join-Path $ctx.ProfilesDir 'Office\BambuNetworkEngine.conf')) -eq 'token-for-work')
    Check 'backups follow the name' ($workBackups -gt 0 -and @(Get-SbProfileBackups $ctx 'Office').Count -eq $workBackups -and @(Get-SbProfileBackups $ctx 'Work').Count -eq 0)
    Check 'default follows the name' ((Get-SbDefaultProfile $ctx) -ceq 'Office')
    Rename-SbProfile $ctx 'office' 'OFFICE'
    Check 'capitals-only rename works' ((Get-SbState $ctx).Parked -ccontains 'OFFICE')
    Rename-SbProfile $ctx 'Home' 'House'
    Check 'active profile renamed in place' ((Get-SbState $ctx).ActiveName -ceq 'House' -and (ActiveToken) -eq 'token-for-home')
    Check 'rename onto another profile refused' (Throws { Rename-SbProfile $ctx 'House' 'lab' })
    Check 'bad new name refused' (Throws { Rename-SbProfile $ctx 'House' 'a\b' })
    Invoke-SbSwitch $ctx 'OFFICE' | Out-Null
    Check 'renamed profile switches in' ((ActiveToken) -eq 'token-for-work')
    Invoke-SbSwitch $ctx 'House' | Out-Null

    Write-Host 'Restore a backup'
    # House is active with the home login; OFFICE and Lab are parked.
    $zip = @(Get-SbProfileBackups $ctx 'House' | Sort-Object Name)[-1].FullName
    Set-Content (Join-Path $ctx.ActiveDir 'BambuNetworkEngine.conf') 'changed-by-mistake'
    $undo = Restore-SbBackup $ctx 'House' $zip -Permanently
    Check 'active profile restored' ((ActiveToken) -eq 'token-for-home')
    Check 'still the active profile' ((Get-SbState $ctx).ActiveName -ceq 'House')
    Check 'plugin kept through the restore' (Test-Path (Join-Path $ctx.ActiveDir 'plugins\bambu_networking.dll'))
    $z = [IO.Compression.ZipFile]::OpenRead($undo)
    $e = $z.GetEntry('BambuNetworkEngine.conf'); $r = New-Object IO.StreamReader($e.Open()); $undone = $r.ReadToEnd().Trim(); $r.Dispose(); $z.Dispose()
    Check 'state before the restore was backed up' ($undone -eq 'changed-by-mistake')
    Check 'no work folders left' (@(Get-ChildItem $ctx.RestoreDir).Count -eq 0 -and -not (Test-Path $ctx.RestoreJournal))
    $officeZip = @(Get-SbProfileBackups $ctx 'OFFICE' | Sort-Object Name)[-1].FullName
    Set-Content (Join-Path $ctx.ProfilesDir 'OFFICE\BambuNetworkEngine.conf') 'broken'
    Restore-SbBackup $ctx 'office' $officeZip -Permanently | Out-Null
    Check 'parked profile restored' ((Get-Content (Join-Path $ctx.ProfilesDir 'OFFICE\BambuNetworkEngine.conf')) -eq 'token-for-work')
    Check 'missing backup refused' (Throws { Restore-SbBackup $ctx 'House' (Join-Path $ctx.BackupsDir 'nope.zip') -Permanently })
    Check 'active profile untouched by parked restore' ((ActiveToken) -eq 'token-for-home')

    Write-Host 'Interrupted restore'
    # Stopped right after the current folder was moved aside.
    New-Item -ItemType Directory -Path $ctx.RestoreDir -Force | Out-Null
    $labDir = Join-Path $ctx.ProfilesDir 'Lab'
    $aside = Join-Path $ctx.RestoreDir 'replaced-test'
    Move-SbFolder $labDir $aside
    $note = [pscustomobject]@{ Profile = 'Lab'; Target = $labDir; Staging = (Join-Path $ctx.RestoreDir 'unpacked-test'); Replaced = $aside }
    Set-Content $ctx.RestoreJournal ($note | ConvertTo-Json)
    Check 'switch refused while a restore is pending' (Throws { Invoke-SbSwitch $ctx 'OFFICE' })
    $msg = Repair-SbInterruptedRestore $ctx
    Check "undone: $msg" ((Test-Path $labDir) -and -not (Test-Path $aside) -and -not (Test-Path $ctx.RestoreJournal))

    Write-Host 'Colours'
    Check 'no colour at first' ($null -eq (Get-SbProfileColor $ctx 'Lab'))
    Set-SbProfileColor $ctx 'Lab' '#2f80ed'
    Check 'colour stored' ((Get-SbProfileColor $ctx 'lab') -ceq '#2F80ED')
    Check 'bad colour refused' (Throws { Set-SbProfileColor $ctx 'Lab' 'blue' })
    Set-SbDefaultProfile $ctx 'House'
    Check 'colour and default kept side by side' ((Get-SbDefaultProfile $ctx) -eq 'House' -and (Get-SbProfileColor $ctx 'Lab') -eq '#2F80ED')
    Rename-SbProfile $ctx 'Lab' 'Lab2'
    Check 'colour follows a rename' ((Get-SbProfileColor $ctx 'Lab2') -eq '#2F80ED' -and $null -eq (Get-SbProfileColor $ctx 'Lab'))
    Rename-SbProfile $ctx 'Lab2' 'Lab'
    Set-SbDefaultProfile $ctx 'OFFICE'   # as before, for the Delete checks

    Write-Host 'Bambu Studio updates'
    function Get-SbAppVersion { $script:fakeStudioVersion }
    $script:fakeStudioVersion = '02.09.02.65'
    Check 'first check only remembers the version' ($null -eq (Test-SbAppUpdated $ctx))
    Check 'same version: nothing to report' ($null -eq (Test-SbAppUpdated $ctx))
    $script:fakeStudioVersion = '02.10.00.10'
    $u = Test-SbAppUpdated $ctx
    Check 'update noticed' ($u -and $u.Old -eq '02.09.02.65' -and $u.New -eq '02.10.00.10')
    Check 'reported only once' ($null -eq (Test-SbAppUpdated $ctx))
    Check 'colours survive other settings' ((Get-SbProfileColor $ctx 'Lab') -eq '#2F80ED')

    Write-Host 'Delete'
    Check 'active profile cannot be deleted' (Throws { Remove-SbProfile $ctx 'House' -Permanently })
    Check 'unknown profile refused' (Throws { Remove-SbProfile $ctx 'Ghost' -Permanently })
    $houseBackups = @(Get-SbProfileBackups $ctx 'House').Count
    $removed = Remove-SbProfile $ctx 'OFFICE' -WithBackups -Permanently
    Check 'profile gone' ((Get-SbState $ctx).All -notcontains 'OFFICE')
    Check 'its backups gone' ($removed -gt 0 -and @(Get-SbProfileBackups $ctx 'OFFICE').Count -eq 0)
    Check 'other backups kept' (@(Get-SbProfileBackups $ctx 'House').Count -eq $houseBackups)
    Check 'default cleared with it' ($null -eq (Get-SbDefaultProfile $ctx))
    Remove-SbProfile $ctx 'Lab' -Permanently | Out-Null
    Check 'colour removed with the profile' ($null -eq (Get-SbProfileColor $ctx 'Lab'))
    Check 'active profile untouched' ((ActiveToken) -eq 'token-for-home' -and @((Get-SbState $ctx).All).Count -eq 1)

    Write-Host 'Log'
    Check 'log mentions switches' ((Get-Content $ctx.LogFile -Raw) -match "Switched to 'Work'")
}
finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failures) { Write-Host "$($script:failures) test(s) failed." -ForegroundColor Red; exit 1 }
Write-Host 'All tests passed.' -ForegroundColor Green
