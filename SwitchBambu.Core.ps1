<#
    SwitchBambu.Core.ps1 - the part of SwitchBambu that touches your files.

    Read this file if you want to know exactly what SwitchBambu does to your
    computer. It has no user interface and no network code. The tray app
    (SwitchBambu.ps1) and the uninstaller call the functions below.

    HOW SWITCHING WORKS
    -------------------
    Bambu Studio keeps everything about you (login, printers, presets,
    preferences) in one folder: %APPDATA%\BambuStudio. SwitchBambu keeps one
    such folder per account ("profile"):

      %APPDATA%\BambuStudio                          <- the active profile
      %APPDATA%\SwitchBambu\Profiles\BambuStudio\Work  <- a parked profile
      %APPDATA%\SwitchBambu\Profiles\BambuStudio\Lab   <- another parked one

    Each profile folder contains a small text file, SwitchBambu-profile.txt,
    that holds the profile's name. That is how SwitchBambu knows which
    profile is active.

    To switch from "Home" to "Work", with Bambu Studio closed, it:
      1. makes a backup zip of the active folder (settings and login only),
      2. writes a "switch in progress" note,
      3. renames %APPDATA%\BambuStudio  ->  ...\Profiles\BambuStudio\Home
      4. renames ...\Profiles\BambuStudio\Work  ->  %APPDATA%\BambuStudio
      5. deletes the "switch in progress" note.

    Renaming a folder on the same drive is a single, all-or-nothing operation
    in Windows: nothing is copied and nothing is deleted. If step 4 fails,
    step 3 is undone. If the computer loses power between steps, the note
    from step 2 lets SwitchBambu finish or undo the switch the next time it
    starts (see Repair-SbInterruptedSwitch).

    SwitchBambu never deletes a profile. The only files it ever deletes are
    its own: the "switch in progress" note, unfinished backup zips
    (".zip.partial"), and its oldest backup zips (it keeps the newest
    $SbBackupsToKeep per profile).
#>

Set-StrictMode -Version 2.0

# The SwitchBambu version, shown by the installer. Keep in step with CHANGELOG.md.
$SbVersion = '1.0.0'

# How many backup zips to keep per profile. Older ones are removed.
$SbBackupsToKeep = 10

# Name of the marker file placed inside every profile folder.
$SbMarkerFileName = 'SwitchBambu-profile.txt'

# Folders inside the data folder that are NOT included in backups, because
# they are large and can be re-created by Bambu Studio (network plugin
# download, log files, caches, and the printer error-code library "hms",
# which Studio downloads from Bambu and which can be 200 MB or more).
# Your login and settings are not in them. Without this list a backup can
# take 40 seconds or more; with it, a second or two.
$SbBackupSkipFolders = @('plugins', 'log', 'cache', 'hms')

# Supported apps. Each entry describes where an app keeps its data folder and
# what its process is called. Orca Slicer can be added later as one more
# entry with DataFolderName 'OrcaSlicer' and ProcessNames 'orca-slicer'.
$SbApps = @{
    BambuStudio = @{
        DisplayName    = 'Bambu Studio'
        DataFolderName = 'BambuStudio'            # under %APPDATA%
        ProcessNames   = @('bambu-studio', 'BambuStudio')
        ExeName        = 'bambu-studio.exe'
        UninstallMatch = 'Bambu Studio*'          # registry DisplayName to look for
    }
}

# ---------------------------------------------------------------------------
# Context: all the paths SwitchBambu uses, in one place.
# ---------------------------------------------------------------------------

function New-SbContext {
    <#
        Returns an object with every path SwitchBambu reads or writes.
        AppDataRoot defaults to %APPDATA%. The tests pass a temporary folder
        instead, so they never touch real data.
    #>
    param(
        [string]$AppKey = 'BambuStudio',
        [string]$AppDataRoot = $env:APPDATA
    )
    if (-not $AppDataRoot) { throw 'APPDATA is not set, so SwitchBambu cannot find Bambu Studio.' }
    $app = $SbApps[$AppKey]
    if (-not $app) { throw "Unknown app '$AppKey'." }

    $stateDir = Join-Path $AppDataRoot 'SwitchBambu'
    return [pscustomobject]@{
        AppKey       = $AppKey
        App          = $app
        ActiveDir    = Join-Path $AppDataRoot $app.DataFolderName       # %APPDATA%\BambuStudio
        StateDir     = $stateDir                                       # %APPDATA%\SwitchBambu
        ProfilesDir  = Join-Path (Join-Path $stateDir 'Profiles') $AppKey
        BackupsDir   = Join-Path (Join-Path $stateDir 'Backups') $AppKey
        LogFile      = Join-Path $stateDir 'SwitchBambu.log'
        JournalFile  = Join-Path $stateDir "switch-in-progress-$AppKey.json"
    }
}

function Initialize-SbFolders {
    param([Parameter(Mandatory)]$Ctx)
    foreach ($dir in @($Ctx.StateDir, $Ctx.ProfilesDir, $Ctx.BackupsDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }
}

# ---------------------------------------------------------------------------
# Log: every change is written to %APPDATA%\SwitchBambu\SwitchBambu.log
# ---------------------------------------------------------------------------

function Write-SbLog {
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Message)
    Initialize-SbFolders $Ctx
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $Ctx.LogFile -Value $line -Encoding UTF8
}

# ---------------------------------------------------------------------------
# Profile names and marker files
# ---------------------------------------------------------------------------

function Test-SbProfileName {
    <# Returns $null if the name is fine, otherwise a sentence explaining why not. #>
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return 'Please type a name.' }
    if ($Name.Length -gt 32) { return 'Please use 32 characters or fewer.' }
    if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9 _\-]*$') {
        return 'Use letters, numbers, spaces, - and _ only, starting with a letter or number.'
    }
    if ($Name.TrimEnd() -ne $Name) { return 'The name cannot end with a space.' }
    $reserved = @('CON', 'PRN', 'AUX', 'NUL') + (1..9 | ForEach-Object { "COM$_"; "LPT$_" })
    if ($reserved -contains $Name.ToUpperInvariant()) { return "'$Name' is reserved by Windows." }
    return $null
}

function Get-SbMarker {
    <# Reads the profile name from a folder's marker file, or returns $null. #>
    param([Parameter(Mandatory)][string]$Dir)
    $file = Join-Path $Dir $SbMarkerFileName
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    foreach ($line in (Get-Content -LiteralPath $file -Encoding UTF8)) {
        $t = $line.Trim()
        if ($t -and -not $t.StartsWith('#')) { return $t }
    }
    return $null
}

function Set-SbMarker {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Name)
    $text = @(
        '# This folder is a SwitchBambu profile. The line below is its name.',
        '# Do not edit it by hand; use the SwitchBambu tray menu instead.',
        $Name
    )
    Set-Content -LiteralPath (Join-Path $Dir $SbMarkerFileName) -Value $text -Encoding UTF8
}

function Remove-SbMarker {
    param([Parameter(Mandatory)][string]$Dir)
    $file = Join-Path $Dir $SbMarkerFileName
    if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force }
}

# ---------------------------------------------------------------------------
# Reading the current state (never changes anything)
# ---------------------------------------------------------------------------

function Get-SbState {
    <#
        Describes what is on disk right now:
          ActiveExists   - does %APPDATA%\BambuStudio exist?
          ActiveName     - the active profile's name, or $null if it has none yet
          Parked         - names of the profiles waiting in the Profiles folder
          All            - every profile name, sorted
          SwitchPending  - $true if a switch was interrupted and needs repair
    #>
    param([Parameter(Mandatory)]$Ctx)
    $activeExists = Test-Path -LiteralPath $Ctx.ActiveDir
    $activeName = $null
    if ($activeExists) { $activeName = Get-SbMarker $Ctx.ActiveDir }

    $parked = @()
    if (Test-Path -LiteralPath $Ctx.ProfilesDir) {
        $parked = @(Get-ChildItem -LiteralPath $Ctx.ProfilesDir -Directory | ForEach-Object { $_.Name } | Sort-Object)
    }
    $all = @($parked)
    if ($activeName) { $all += $activeName }

    return [pscustomobject]@{
        ActiveExists  = $activeExists
        ActiveName    = $activeName
        Parked        = $parked
        All           = @($all | Sort-Object -Unique)
        SwitchPending = (Test-Path -LiteralPath $Ctx.JournalFile)
    }
}

function Test-SbProfileExists {
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name)
    $state = Get-SbState $Ctx
    return @($state.All | Where-Object { $_ -ieq $Name }).Count -gt 0
}

# ---------------------------------------------------------------------------
# Bambu Studio process and program location
# ---------------------------------------------------------------------------

function Get-SbAppProcesses {
    <# Returns the running Bambu Studio processes (empty if it is closed). #>
    param([Parameter(Mandatory)]$Ctx)
    return @(Get-Process -Name $Ctx.App.ProcessNames -ErrorAction SilentlyContinue)
}

function Find-SbAppExe {
    <#
        Finds bambu-studio.exe. Looks at a running copy first, then at the
        "Apps & features" entries in the registry (read only), then at the
        default install location. Returns $null if not found.
    #>
    param([Parameter(Mandatory)]$Ctx)
    foreach ($p in (Get-SbAppProcesses $Ctx)) {
        try { if ($p.Path -and (Test-Path -LiteralPath $p.Path)) { return $p.Path } } catch { }
    }
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($key in $keys) {
        $entries = @(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue |
            Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like $Ctx.App.UninstallMatch })
        foreach ($e in $entries) {
            if ($e.PSObject.Properties['InstallLocation'] -and $e.InstallLocation) {
                $exe = Join-Path $e.InstallLocation.Trim('"') $Ctx.App.ExeName
                if (Test-Path -LiteralPath $exe) { return $exe }
            }
            if ($e.PSObject.Properties['DisplayIcon'] -and $e.DisplayIcon) {
                $exe = ($e.DisplayIcon -split ',')[0].Trim('"')
                if ($exe -like '*.exe' -and (Test-Path -LiteralPath $exe)) { return $exe }
            }
        }
    }
    if ($env:ProgramFiles) {
        $exe = Join-Path (Join-Path $env:ProgramFiles $Ctx.App.DisplayName) $Ctx.App.ExeName
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
    return $null
}

function Assert-SbAppClosed {
    param([Parameter(Mandatory)]$Ctx)
    if (@(Get-SbAppProcesses $Ctx).Count -gt 0) {
        throw "$($Ctx.App.DisplayName) is still running. Close it first; nothing was changed."
    }
}

# ---------------------------------------------------------------------------
# Creating profiles
# ---------------------------------------------------------------------------

function Save-SbCurrentAsProfile {
    <#
        Gives the folder Bambu Studio is using right now a profile name.
        This only adds the small marker file; nothing is moved.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name)
    $problem = Test-SbProfileName $Name
    if ($problem) { throw $problem }
    $state = Get-SbState $Ctx
    if (-not $state.ActiveExists) {
        throw "There is no $($Ctx.App.DisplayName) data folder yet. Open $($Ctx.App.DisplayName) and log in once first."
    }
    if ($state.ActiveName) { throw "The current folder is already the profile '$($state.ActiveName)'." }
    if (Test-SbProfileExists $Ctx $Name) { throw "A profile called '$Name' already exists." }

    Initialize-SbFolders $Ctx
    Set-SbMarker $Ctx.ActiveDir $Name
    Write-SbLog $Ctx "Saved the current $($Ctx.App.DisplayName) folder as profile '$Name'."
}

function New-SbEmptyProfile {
    <#
        Creates a new, logged-out profile in the Profiles folder. When you
        switch to it, Bambu Studio starts fresh and you log in to another
        account.

        If the active folder has the Bambu network plugin, the plugin folder
        is copied into the new profile so it does not have to be downloaded
        again. The plugin contains no login data.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name, [switch]$CopyPlugin)
    $problem = Test-SbProfileName $Name
    if ($problem) { throw $problem }
    if (Test-SbProfileExists $Ctx $Name) { throw "A profile called '$Name' already exists." }

    Initialize-SbFolders $Ctx
    $dir = Join-Path $Ctx.ProfilesDir $Name
    if (Test-Path -LiteralPath $dir) { throw "The folder '$dir' already exists; nothing was changed." }
    New-Item -ItemType Directory -Path $dir | Out-Null
    Set-SbMarker $dir $Name

    $plugins = Join-Path $Ctx.ActiveDir 'plugins'
    if ($CopyPlugin -and (Test-Path -LiteralPath $plugins)) {
        Copy-Item -LiteralPath $plugins -Destination (Join-Path $dir 'plugins') -Recurse -Force
    }
    Write-SbLog $Ctx "Created new empty profile '$Name' in $dir."
    return $dir
}

# ---------------------------------------------------------------------------
# Backups
# ---------------------------------------------------------------------------

function Backup-SbActive {
    <#
        Zips the active data folder into %APPDATA%\SwitchBambu\Backups.
        The plugins, log and cache folders are skipped (see top of file).
        Bambu Studio must be closed so every file can be read.
        Returns the path of the new zip, or $null if there is nothing to back up.
    #>
    param([Parameter(Mandatory)]$Ctx)
    if (-not (Test-Path -LiteralPath $Ctx.ActiveDir)) { return $null }
    Assert-SbAppClosed $Ctx
    Initialize-SbFolders $Ctx
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

    # A ".zip.partial" file is a backup that never finished (SwitchBambu was
    # closed or the PC shut down while zipping). It is SwitchBambu's own
    # unfinished file, never your data, so remove it instead of letting it pile up.
    foreach ($stale in @(Get-ChildItem -LiteralPath $Ctx.BackupsDir -Filter '*.zip.partial' -File -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $stale.FullName -Force
        Write-SbLog $Ctx "Removed unfinished backup $($stale.FullName)."
    }

    $name = Get-SbMarker $Ctx.ActiveDir
    if (-not $name) { $name = '(unnamed)' }
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff'
    $zipPath = Join-Path $Ctx.BackupsDir "$name $stamp.zip"
    $partial = "$zipPath.partial"

    $root = (Get-Item -LiteralPath $Ctx.ActiveDir).FullName.TrimEnd('\', '/')
    $stream = [System.IO.File]::Open($partial, [System.IO.FileMode]::CreateNew)
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($stream, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Force)) {
                $relative = $file.FullName.Substring($root.Length + 1)
                $top = ($relative -split '[\\/]')[0]
                if ($file.DirectoryName.TrimEnd('\', '/') -ne $root -and ($SbBackupSkipFolders -contains $top)) { continue }
                $entryName = $relative -replace '\\', '/'
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $zip, $file.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
        } finally { $zip.Dispose() }
    } catch {
        $stream.Dispose()
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        throw "Could not create a backup, so nothing was changed. $($_.Exception.Message)"
    } finally { $stream.Dispose() }

    Move-Item -LiteralPath $partial -Destination $zipPath
    Write-SbLog $Ctx "Backed up profile '$name' to $zipPath."

    # Keep only the newest backups for this profile.
    # (The exact pattern makes sure "Home" never matches "Home 2"'s backups.)
    $pattern = '^' + [regex]::Escape($name) + ' \d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}-\d{3}\.zip$'
    $old = @(Get-ChildItem -LiteralPath $Ctx.BackupsDir -File | Where-Object { $_.Name -match $pattern } |
        Sort-Object Name -Descending | Select-Object -Skip $SbBackupsToKeep)
    foreach ($f in $old) {
        Remove-Item -LiteralPath $f.FullName -Force
        Write-SbLog $Ctx "Removed old backup $($f.FullName)."
    }
    return $zipPath
}

# ---------------------------------------------------------------------------
# Switching
# ---------------------------------------------------------------------------

function Write-SbJournal {
    param([Parameter(Mandatory)]$Ctx, $From, [Parameter(Mandatory)][string]$To)
    $json = [pscustomobject]@{ From = $From; To = $To; Started = (Get-Date -Format 'o') } | ConvertTo-Json
    Set-Content -LiteralPath $Ctx.JournalFile -Value $json -Encoding UTF8
}

function Move-SbFolder {
    <#
        Renames a folder. [System.IO.Directory]::Move refuses to overwrite an
        existing folder and refuses to copy across drives, so it can only
        ever succeed completely or not at all.
    #>
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To)
    [System.IO.Directory]::Move($From, $To)
}

function Invoke-SbSwitch {
    <#
        Switches the active profile to $To. Bambu Studio must be closed.
        Throws an error (and leaves everything as it was) if anything is off.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$To)

    if (Test-Path -LiteralPath $Ctx.JournalFile) {
        throw 'An earlier switch was interrupted. Restart SwitchBambu so it can finish or undo that first.'
    }
    Assert-SbAppClosed $Ctx

    $state = Get-SbState $Ctx
    if ($state.ActiveName -and $state.ActiveName -ieq $To) { return }   # already active

    $target = Join-Path $Ctx.ProfilesDir $To
    if (-not (Test-Path -LiteralPath $target)) { throw "There is no profile called '$To'." }

    $from = $null
    $parkAt = $null
    if ($state.ActiveExists) {
        $from = $state.ActiveName
        if (-not $from) {
            throw "The current $($Ctx.App.DisplayName) folder has no profile name yet. Save it as a profile first, so it is not lost."
        }
        $parkAt = Join-Path $Ctx.ProfilesDir $from
        if (Test-Path -LiteralPath $parkAt) {
            throw "Cannot park '$from': the folder '$parkAt' already exists. Nothing was changed."
        }
        # Step 1: backup. If this fails, we stop before touching anything.
        Backup-SbActive $Ctx | Out-Null
    }

    # Step 2: note that a switch is in progress.
    Write-SbJournal $Ctx $from $To
    Write-SbLog $Ctx "Switching from '$from' to '$To'."

    # Step 3: park the active profile.
    if ($from) {
        try { Move-SbFolder $Ctx.ActiveDir $parkAt }
        catch {
            Remove-Item -LiteralPath $Ctx.JournalFile -Force
            Write-SbLog $Ctx "Switch cancelled: could not move '$from' aside. $($_.Exception.Message)"
            throw "Could not move the current profile aside (is a file in it open?). Nothing was changed. $($_.Exception.Message)"
        }
    }

    # Step 4: bring the target profile in. Undo step 3 if this fails.
    try { Move-SbFolder $target $Ctx.ActiveDir }
    catch {
        $err = $_.Exception.Message
        if ($from) { Move-SbFolder $parkAt $Ctx.ActiveDir }
        Remove-Item -LiteralPath $Ctx.JournalFile -Force
        Write-SbLog $Ctx "Switch undone: could not activate '$To'. $err"
        throw "Could not activate '$To', so the switch was undone. '$from' is still active. $err"
    }

    # Step 5: done.
    Set-SbMarker $Ctx.ActiveDir $To     # keep the marker in step with the folder name
    Remove-Item -LiteralPath $Ctx.JournalFile -Force
    Write-SbLog $Ctx "Switched to '$To'."
}

function Repair-SbInterruptedSwitch {
    <#
        Called at startup. If a switch was interrupted (power cut, crash),
        looks at the folders and either confirms it finished, or undoes it.
        Returns a sentence describing what it did, or $null if there was
        nothing to do. If the folders are in a state it does not recognise,
        it changes nothing and throws an error naming the folders to check.
    #>
    param([Parameter(Mandatory)]$Ctx)
    if (-not (Test-Path -LiteralPath $Ctx.JournalFile)) { return $null }

    $j = Get-Content -LiteralPath $Ctx.JournalFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $from = $j.From
    $to = $j.To
    $activeExists = Test-Path -LiteralPath $Ctx.ActiveDir
    $activeName = $null
    if ($activeExists) { $activeName = Get-SbMarker $Ctx.ActiveDir }
    $fromParked = $from -and (Test-Path -LiteralPath (Join-Path $Ctx.ProfilesDir $from))
    $toParked = Test-Path -LiteralPath (Join-Path $Ctx.ProfilesDir $to)

    $result = $null
    if ($activeExists -and $activeName -ieq $to -and ($fromParked -or -not $from)) {
        $result = "The switch to '$to' had finished."
    }
    elseif ($activeExists -and $from -and $activeName -ieq $from -and $toParked) {
        $result = "The switch to '$to' had not started; '$from' is still active."
    }
    elseif (-not $activeExists -and $fromParked -and $toParked) {
        Assert-SbAppClosed $Ctx
        Move-SbFolder (Join-Path $Ctx.ProfilesDir $from) $Ctx.ActiveDir
        $result = "The switch to '$to' was interrupted and has been undone; '$from' is active again."
    }
    elseif (-not $activeExists -and -not $from -and $toParked) {
        $result = "The switch to '$to' had not started."
    }
    else {
        Write-SbLog $Ctx "Interrupted switch from '$from' to '$to' left an unexpected state. Nothing changed."
        throw ("An earlier switch from '$from' to '$to' was interrupted and SwitchBambu cannot tell how far it got, " +
            "so it has not changed anything. Please check these folders: '$($Ctx.ActiveDir)' and '$($Ctx.ProfilesDir)'. " +
            "When they look right, delete '$($Ctx.JournalFile)'.")
    }
    Remove-Item -LiteralPath $Ctx.JournalFile -Force
    Write-SbLog $Ctx "Repair: $result"
    return $result
}

# ---------------------------------------------------------------------------
# Shortcuts (Start menu, Startup). Windows only.
# ---------------------------------------------------------------------------

function Get-SbLaunchCommand {
    <# The command a shortcut runs to start the tray app hidden. #>
    param([Parameter(Mandatory)][string]$ScriptPath)
    return [pscustomobject]@{
        Target    = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""
    }
}

function New-SbShortcut {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Target,
        [string]$Arguments = '',
        [string]$WorkingDirectory = '',
        [string]$Description = '',
        [string]$IconLocation = ''
    )
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($Path)
    $lnk.TargetPath = $Target
    $lnk.Arguments = $Arguments
    if ($WorkingDirectory) { $lnk.WorkingDirectory = $WorkingDirectory }
    if ($Description) { $lnk.Description = $Description }
    if ($IconLocation) { $lnk.IconLocation = $IconLocation }
    $lnk.WindowStyle = 7   # minimized, so no console window flashes up
    $lnk.Save()
}

function Get-SbStartupShortcutPath {
    return Join-Path ([Environment]::GetFolderPath('Startup')) 'SwitchBambu.lnk'
}
