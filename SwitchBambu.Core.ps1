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
      1. writes a "switch in progress" note,
      2. renames %APPDATA%\BambuStudio  ->  ...\Profiles\BambuStudio\Home
      3. renames ...\Profiles\BambuStudio\Work  ->  %APPDATA%\BambuStudio
      4. deletes the "switch in progress" note,
      5. makes a backup zip of Home (settings and login only), now parked.

    Renaming a folder on the same drive is a single, all-or-nothing operation
    in Windows: nothing is copied, changed or deleted. If step 3 fails,
    step 2 is undone. If the computer loses power between steps, the note
    from step 1 lets SwitchBambu finish or undo the switch the next time it
    starts (see Repair-SbInterruptedSwitch).

    The backup comes last on purpose. Steps 1 to 4 take well under a second,
    so opening Bambu Studio by accident during a switch is very unlikely to
    get in the way. Zipping can take longer, but Bambu Studio never uses a
    parked profile, so it can be opened while the backup is made. The zip
    holds exactly what the folder held before the switch, because renaming
    does not change any file.

    SwitchBambu deletes a profile only when you choose "Delete" for it under
    Manage profiles, and then it sends it to the Windows Recycle Bin, so it
    can still be restored (see Remove-SbProfile). Restoring a backup also
    sends the profile's replaced folder to the Recycle Bin, after backing it
    up first (see Restore-SbBackup). The only other files it
    deletes are its own: the "switch in progress" note, unfinished backup
    zips (".zip.partial"), and its oldest backup zips (it keeps the newest
    $SbBackupsToKeep per profile).
#>

Set-StrictMode -Version 2.0

# The SwitchBambu version, shown by the installer. Keep in step with CHANGELOG.md.
$SbVersion = '1.2.2'

# The Bambu Studio version SwitchBambu was last tested with. When Studio is
# updated, SwitchBambu says so once (see Test-SbAppUpdated).
$SbTestedStudioVersion = '02.09.02.65'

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
        SettingsFile = Join-Path $stateDir "settings-$AppKey.json"       # default profile, colours, Studio version
        RestoreDir   = Join-Path (Join-Path $stateDir 'Restoring') $AppKey  # work folder while a backup is restored
        RestoreJournal = Join-Path $stateDir "restore-in-progress-$AppKey.json"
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
# Managing profiles: default, rename, delete
# ---------------------------------------------------------------------------

function Get-SbSettings {
    <#
        Reads settings-BambuStudio.json, a small file with your choices:
          DefaultProfile     - the profile to use when SwitchBambu starts with Windows
          Colors             - a colour per profile, e.g. { "Work": "#2F80ED" }
          LastStudioVersion  - the Bambu Studio version seen last time
        Returns a hashtable. A missing or damaged file gives empty settings.
    #>
    param([Parameter(Mandatory)]$Ctx)
    $settings = @{ DefaultProfile = $null; Colors = @{}; LastStudioVersion = $null }
    if (-not (Test-Path -LiteralPath $Ctx.SettingsFile)) { return $settings }
    try { $s = Get-Content -LiteralPath $Ctx.SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $settings }
    if (-not $s) { return $settings }
    foreach ($key in 'DefaultProfile', 'LastStudioVersion') {
        if ($s.PSObject.Properties[$key] -and $s.$key) { $settings[$key] = [string]$s.$key }
    }
    if ($s.PSObject.Properties['Colors'] -and $s.Colors) {
        foreach ($p in $s.Colors.PSObject.Properties) { $settings.Colors[$p.Name] = [string]$p.Value }
    }
    return $settings
}

function Save-SbSettings {
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][hashtable]$Settings)
    Initialize-SbFolders $Ctx
    $json = [pscustomobject]@{
        DefaultProfile    = $Settings.DefaultProfile
        Colors            = [pscustomobject]$Settings.Colors
        LastStudioVersion = $Settings.LastStudioVersion
    } | ConvertTo-Json
    Set-Content -LiteralPath $Ctx.SettingsFile -Value $json -Encoding UTF8
}

function Get-SbDefaultProfile {
    <#
        Returns the default profile's name, or $null. The default is the
        profile SwitchBambu switches to when it starts with Windows.
    #>
    param([Parameter(Mandatory)]$Ctx)
    $name = (Get-SbSettings $Ctx).DefaultProfile
    if (-not $name) { return $null }
    # Only report it if that profile still exists, with its exact spelling.
    $match = @((Get-SbState $Ctx).All | Where-Object { $_ -ieq $name })
    if ($match.Count) { return $match[0] }
    return $null
}

function Set-SbDefaultProfile {
    <# Makes $Name the default profile. An empty $Name means "no default". #>
    param([Parameter(Mandatory)]$Ctx, [string]$Name)
    if ($Name -and -not (Test-SbProfileExists $Ctx $Name)) { throw "There is no profile called '$Name'." }
    $s = Get-SbSettings $Ctx
    $s.DefaultProfile = $(if ($Name) { $Name } else { $null })
    Save-SbSettings $Ctx $s
    if ($Name) { Write-SbLog $Ctx "Default profile set to '$Name'." } else { Write-SbLog $Ctx 'Default profile cleared.' }
}

function Get-SbProfileColor {
    <# Returns the colour chosen for a profile, such as "#2F80ED", or $null. #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name)
    $colors = (Get-SbSettings $Ctx).Colors
    foreach ($key in $colors.Keys) { if ($key -ieq $Name) { return $colors[$key] } }
    return $null
}

function Set-SbProfileColor {
    <# Sets a profile's colour ("#RRGGBB"). An empty $Color removes it. #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name, [string]$Color)
    if ($Color -and $Color -notmatch '^#[0-9A-Fa-f]{6}$') { throw "'$Color' is not a colour like #2F80ED." }
    $s = Get-SbSettings $Ctx
    foreach ($key in @($s.Colors.Keys)) { if ($key -ieq $Name) { $s.Colors.Remove($key) } }
    if ($Color) { $s.Colors[$Name] = $Color.ToUpperInvariant() }
    Save-SbSettings $Ctx $s
}

function Get-SbAppVersion {
    <# Returns the installed Bambu Studio version, e.g. "02.09.02.65", or $null. #>
    param([Parameter(Mandatory)]$Ctx)
    $exe = Find-SbAppExe $Ctx
    if (-not $exe) { return $null }
    try { $v = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion } catch { return $null }
    if ($v) { return $v.Trim() }
    return $null
}

function Test-SbAppUpdated {
    <#
        Compares the installed Bambu Studio version with the one seen last
        time, and remembers the new one. Returns $null when nothing changed
        (or on the very first check), otherwise an object with Old and New.
    #>
    param([Parameter(Mandatory)]$Ctx)
    $now = Get-SbAppVersion $Ctx
    if (-not $now) { return $null }
    $s = Get-SbSettings $Ctx
    $before = $s.LastStudioVersion
    if ($before -eq $now) { return $null }
    $s.LastStudioVersion = $now
    Save-SbSettings $Ctx $s
    if (-not $before) { return $null }
    Write-SbLog $Ctx "$($Ctx.App.DisplayName) was updated from $before to $now (SwitchBambu was tested with $SbTestedStudioVersion)."
    return [pscustomobject]@{ Old = $before; New = $now }
}

function Get-SbProfileBackups {
    <#
        Returns the backup zips of one profile. The exact pattern makes sure
        "Home" never matches the backups of "Home 2".
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name)
    if (-not (Test-Path -LiteralPath $Ctx.BackupsDir)) { return @() }
    $pattern = '^' + [regex]::Escape($Name) + ' \d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}-\d{3}\.zip$'
    return @(Get-ChildItem -LiteralPath $Ctx.BackupsDir -File | Where-Object { $_.Name -match $pattern })
}

function Assert-SbNothingPending {
    <# Refuses to change profiles while an interrupted switch or restore still needs repairing. #>
    param([Parameter(Mandatory)]$Ctx)
    if ((Test-Path -LiteralPath $Ctx.JournalFile) -or (Test-Path -LiteralPath $Ctx.RestoreJournal)) {
        throw 'An earlier switch or restore was interrupted. Restart SwitchBambu so it can finish or undo that first.'
    }
}

function Get-SbExactProfileName {
    <# Returns the profile's name as stored (e.g. "Work" for "work"), or throws if there is none. #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name)
    $match = @((Get-SbState $Ctx).All | Where-Object { $_ -ieq $Name })
    if (-not $match.Count) { throw "There is no profile called '$Name'." }
    return $match[0]
}

function Rename-SbProfile {
    <#
        Renames a profile: its folder (if it is parked), the name in its
        marker file, its backup zips and the default setting. Nothing inside
        the profile changes, so its login and settings stay as they are.
        Bambu Studio may stay open: the active folder itself is not moved.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$NewName)
    $problem = Test-SbProfileName $NewName
    if ($problem) { throw $problem }
    Assert-SbNothingPending $Ctx
    $Name = Get-SbExactProfileName $Ctx $Name
    if ($NewName -ceq $Name) { return }
    if ($NewName -ine $Name -and (Test-SbProfileExists $Ctx $NewName)) { throw "There is already a profile called '$NewName'." }
    $wasDefault = (Get-SbDefaultProfile $Ctx) -ceq $Name
    $color = Get-SbProfileColor $Ctx $Name

    $state = Get-SbState $Ctx
    if ($state.ActiveName -ceq $Name) {
        Set-SbMarker $Ctx.ActiveDir $NewName
    }
    else {
        $from = Join-Path $Ctx.ProfilesDir $Name
        $to = Join-Path $Ctx.ProfilesDir $NewName
        if ($NewName -ieq $Name) {
            # Only the capitals change. Windows sees that as the same folder,
            # so rename it in two steps, through a temporary name.
            $temp = Join-Path $Ctx.ProfilesDir ("$Name.renaming-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
            Move-SbFolder $from $temp
            try { Move-SbFolder $temp $to } catch { Move-SbFolder $temp $from; throw }
        }
        else {
            if (Test-Path -LiteralPath $to) { throw "The folder '$to' already exists; nothing was changed." }
            Move-SbFolder $from $to
        }
        Set-SbMarker $to $NewName
    }

    # Keep the backups with the profile: "Work 2026-...zip" -> "Office 2026-...zip".
    foreach ($zip in (Get-SbProfileBackups $Ctx $Name)) {
        $newZip = $NewName + $zip.Name.Substring($Name.Length)
        if (-not (Test-Path -LiteralPath (Join-Path $zip.DirectoryName $newZip))) { Rename-Item -LiteralPath $zip.FullName -NewName $newZip }
    }
    if ($wasDefault) { Set-SbDefaultProfile $Ctx $NewName }
    if ($color) { Set-SbProfileColor $Ctx $Name ''; Set-SbProfileColor $Ctx $NewName $color }
    Write-SbLog $Ctx "Renamed profile '$Name' to '$NewName'."
}

function Remove-SbProfile {
    <#
        Deletes a parked profile: its folder and, with -WithBackups, its backup
        zips. They go to the Windows Recycle Bin, so they can be restored from
        there. The active profile cannot be deleted; switch to another first.
        -Permanently skips the Recycle Bin (used by the tests only).
        Returns the number of backups removed.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name, [switch]$WithBackups, [switch]$Permanently)
    Assert-SbNothingPending $Ctx
    $Name = Get-SbExactProfileName $Ctx $Name
    if ((Get-SbState $Ctx).ActiveName -ieq $Name) { throw "'$Name' is the active profile. Switch to another profile first, then delete it." }
    $dir = Join-Path $Ctx.ProfilesDir $Name
    if (-not (Test-Path -LiteralPath $dir)) { throw "The folder '$dir' was not found; nothing was changed." }

    if (-not $Permanently) { Add-Type -AssemblyName Microsoft.VisualBasic }
    $wasDefault = (Get-SbDefaultProfile $Ctx) -ceq $Name
    if ($Permanently) { Remove-Item -LiteralPath $dir -Recurse -Force }
    else {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir,
            [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
    }
    Write-SbLog $Ctx "Deleted profile '$Name' ($dir)$(if (-not $Permanently) { ' to the Recycle Bin' })."
    if ($wasDefault) { Set-SbDefaultProfile $Ctx '' }
    if (Get-SbProfileColor $Ctx $Name) { Set-SbProfileColor $Ctx $Name '' }

    $removed = 0
    if ($WithBackups) {
        foreach ($zip in (Get-SbProfileBackups $Ctx $Name)) {
            if ($Permanently) { Remove-Item -LiteralPath $zip.FullName -Force }
            else {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($zip.FullName,
                    [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
            }
            $removed++
        }
        if ($removed) { Write-SbLog $Ctx "Deleted $removed backup(s) of '$Name'." }
    }
    return $removed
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
    $name = Get-SbMarker $Ctx.ActiveDir
    if (-not $name) { $name = '(unnamed)' }
    return Backup-SbFolder $Ctx $Ctx.ActiveDir $name
}

function Backup-SbFolder {
    <#
        Zips one profile folder (active or parked) into the backups folder as
        "<Name> <date and time>.zip". Used by Backup-SbActive and before a
        backup is restored. Returns the path of the new zip.
        $OnFile, if given, is called after each file is added (the tray icon
        uses it to keep its progress window moving).
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Name, [scriptblock]$OnFile)
    Initialize-SbFolders $Ctx
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

    # A ".zip.partial" file is a backup that never finished (SwitchBambu was
    # closed or the PC shut down while zipping). It is SwitchBambu's own
    # unfinished file, never your data, so remove it instead of letting it pile up.
    foreach ($stale in @(Get-ChildItem -LiteralPath $Ctx.BackupsDir -Filter '*.zip.partial' -File -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $stale.FullName -Force
        Write-SbLog $Ctx "Removed unfinished backup $($stale.FullName)."
    }

    $name = $Name
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff'
    $zipPath = Join-Path $Ctx.BackupsDir "$name $stamp.zip"
    $partial = "$zipPath.partial"

    $root = (Get-Item -LiteralPath $Dir).FullName.TrimEnd('\', '/')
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
                if ($OnFile) { & $OnFile }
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
    $old = @(Get-SbProfileBackups $Ctx $name | Sort-Object Name -Descending | Select-Object -Skip $SbBackupsToKeep)
    foreach ($f in $old) {
        Remove-Item -LiteralPath $f.FullName -Force
        Write-SbLog $Ctx "Removed old backup $($f.FullName)."
    }
    return $zipPath
}

# ---------------------------------------------------------------------------
# Restoring a backup
# ---------------------------------------------------------------------------

function Get-SbBackupTime {
    <# Reads the date and time from a backup's file name, e.g. "Work 2026-12-14_14-42-47-578.zip". #>
    param([Parameter(Mandatory)][string]$FileName)
    $m = [regex]::Match($FileName, '(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}-\d{3})\.zip$')
    if (-not $m.Success) { return $null }
    return [datetime]::ParseExact($m.Groups[1].Value, 'yyyy-MM-dd_HH-mm-ss-fff', [Globalization.CultureInfo]::InvariantCulture)
}

function Move-SbSkippedFolders {
    <#
        Moves the folders that backups leave out (plugins, log, cache, hms)
        from one folder to another, so a restored profile keeps its network
        plugin and does not have to download it again.
    #>
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To)
    foreach ($f in $SbBackupSkipFolders) {
        $src = Join-Path $From $f
        $dst = Join-Path $To $f
        if ((Test-Path -LiteralPath $src) -and -not (Test-Path -LiteralPath $dst)) { Move-SbFolder $src $dst }
    }
}

function Remove-SbFolderSafely {
    <# Sends a folder to the Recycle Bin, or deletes it with -Permanently (tests). #>
    param([Parameter(Mandatory)][string]$Dir, [switch]$Permanently)
    if ($Permanently) { Remove-Item -LiteralPath $Dir -Recurse -Force; return }
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($Dir,
        [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
}

function Restore-SbBackup {
    <#
        Puts a profile back the way it was in one of its backup zips.
        Bambu Studio must be closed if the profile is the active one.

          1. unpacks the zip into %APPDATA%\SwitchBambu\Restoring (if this
             fails, nothing has changed),
          2. makes a fresh backup of the profile as it is now, so the restore
             can be undone by restoring that backup,
          3. moves the folders backups leave out (such as the network plugin)
             into the unpacked copy,
          4. writes a "restore in progress" note, then swaps the folders by
             renaming: the current folder out, the unpacked copy in,
          5. sends the replaced folder to the Recycle Bin.

        If the computer stops during step 4, Repair-SbInterruptedRestore puts
        the original folder back the next time SwitchBambu starts.
        Returns the path of the backup made in step 2.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$ZipPath, [switch]$Permanently)
    Assert-SbNothingPending $Ctx
    $Name = Get-SbExactProfileName $Ctx $Name
    if (-not (Test-Path -LiteralPath $ZipPath)) { throw "The backup '$ZipPath' was not found; nothing was changed." }
    $isActive = (Get-SbState $Ctx).ActiveName -ceq $Name
    if ($isActive) { Assert-SbAppClosed $Ctx; $target = $Ctx.ActiveDir }
    else { $target = Join-Path $Ctx.ProfilesDir $Name }
    if (-not (Test-Path -LiteralPath $target)) { throw "The folder '$target' was not found; nothing was changed." }

    if (-not (Test-Path -LiteralPath $Ctx.RestoreDir)) { New-Item -ItemType Directory -Path $Ctx.RestoreDir -Force | Out-Null }
    $tag = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $staging = Join-Path $Ctx.RestoreDir "unpacked-$tag"
    $replaced = Join-Path $Ctx.RestoreDir "replaced-$tag"

    # Step 1: unpack.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
        [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $staging)
        if (-not (Get-ChildItem -LiteralPath $staging -Force | Select-Object -First 1)) { throw 'The backup is empty.' }
    }
    catch {
        if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
        throw "Could not unpack the backup, so nothing was changed. $($_.Exception.Message)"
    }

    # Step 2: back up the profile as it is now.
    try { $undoZip = Backup-SbFolder $Ctx $target $Name }
    catch { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue; throw }

    # Step 3: keep the plugin and other re-creatable folders.
    try { Move-SbSkippedFolders $target $staging }
    catch {
        Move-SbSkippedFolders $staging $target
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        throw "Could not prepare the restore (is a file in the profile open?). Nothing was changed. $($_.Exception.Message)"
    }

    # Step 4: swap, with a note in case the computer stops half-way.
    $note = [pscustomobject]@{ Profile = $Name; Target = $target; Staging = $staging; Replaced = $replaced; Started = (Get-Date -Format 'o') }
    Set-Content -LiteralPath $Ctx.RestoreJournal -Value ($note | ConvertTo-Json) -Encoding UTF8
    Write-SbLog $Ctx "Restoring '$Name' from $ZipPath."
    try { Move-SbFolder $target $replaced }
    catch {
        Move-SbSkippedFolders $staging $target
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $Ctx.RestoreJournal -Force
        throw "Could not move the current profile aside (is a file in it open?). Nothing was changed. $($_.Exception.Message)"
    }
    try { Move-SbFolder $staging $target }
    catch {
        $err = $_.Exception.Message
        Move-SbFolder $replaced $target
        Move-SbSkippedFolders $staging $target
        Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $Ctx.RestoreJournal -Force
        throw "Could not put the backup in place, so the restore was undone. Nothing was changed. $err"
    }
    Set-SbMarker $target $Name   # the backup's marker could carry an older name
    Remove-Item -LiteralPath $Ctx.RestoreJournal -Force

    # Step 5: the replaced folder is also in the backup from step 2.
    try { Remove-SbFolderSafely $replaced -Permanently:$Permanently }
    catch { Write-SbLog $Ctx "Restore: could not remove the old copy at $replaced. You can delete it yourself. $($_.Exception.Message)" }
    Write-SbLog $Ctx "Restored '$Name' from $ZipPath. Its previous state was saved as $undoZip."
    return $undoZip
}

function Repair-SbInterruptedRestore {
    <#
        Called at startup. If a restore was interrupted, puts the profile's
        original folder back (or confirms the restore finished), and tidies
        the Restoring work folder. Returns a sentence, or $null if there was
        nothing to do.
    #>
    param([Parameter(Mandatory)]$Ctx)
    $result = $null
    if (Test-Path -LiteralPath $Ctx.RestoreJournal) {
        $j = Get-Content -LiteralPath $Ctx.RestoreJournal -Raw -Encoding UTF8 | ConvertFrom-Json
        $targetThere = Test-Path -LiteralPath $j.Target
        $stagingThere = Test-Path -LiteralPath $j.Staging
        $replacedThere = Test-Path -LiteralPath $j.Replaced
        if (-not $targetThere -and $replacedThere) {
            if ($j.Target -eq $Ctx.ActiveDir) { Assert-SbAppClosed $Ctx }
            Move-SbFolder $j.Replaced $j.Target
            if ($stagingThere) { Move-SbSkippedFolders $j.Staging $j.Target }
            $result = "Restoring a backup of '$($j.Profile)' was interrupted and has been undone. '$($j.Profile)' is as it was before."
        }
        elseif ($targetThere -and $stagingThere) {
            Move-SbSkippedFolders $j.Staging $j.Target
            $result = "Restoring a backup of '$($j.Profile)' was interrupted before it started. '$($j.Profile)' is as it was before."
        }
        elseif ($targetThere) {
            Set-SbMarker $j.Target $j.Profile
            $result = "The backup of '$($j.Profile)' had been restored."
        }
        else {
            Write-SbLog $Ctx "Interrupted restore of '$($j.Profile)' left an unexpected state. Nothing changed."
            throw ("Restoring a backup of '$($j.Profile)' was interrupted and SwitchBambu cannot tell how far it got, so it has not changed anything. " +
                "Please check '$($j.Target)' and the folder '$($Ctx.RestoreDir)'. When they look right, delete '$($Ctx.RestoreJournal)'.")
        }
        Remove-Item -LiteralPath $Ctx.RestoreJournal -Force
        Write-SbLog $Ctx "Repair: $result"
    }
    # Leftovers: unpacked copies are only copies of a zip that still exists.
    # A replaced folder left behind is the profile's previous state, which
    # was backed up first, so it goes to the Recycle Bin rather than away.
    if (Test-Path -LiteralPath $Ctx.RestoreDir) {
        foreach ($d in @(Get-ChildItem -LiteralPath $Ctx.RestoreDir -Directory)) {
            try {
                if ($d.Name -like 'unpacked-*') { Remove-Item -LiteralPath $d.FullName -Recurse -Force }
                elseif ($d.Name -like 'replaced-*') { Remove-SbFolderSafely $d.FullName }
            }
            catch { Write-SbLog $Ctx "Could not tidy $($d.FullName). $($_.Exception.Message)" }
        }
    }
    return $result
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

function Move-SbFolderWithRetry {
    <#
        Like Move-SbFolder, but if Windows says a file is in use, tries again
        for a few seconds first. An antivirus or backup program often opens a
        file for a moment, and that should not stop a switch.
        Throws a clear message if Bambu Studio was opened in the meantime.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$To,
        [int]$Tries = 6, [int]$WaitMs = 500)
    for ($i = 1; ; $i++) {
        try { Move-SbFolder $From $To; return }
        catch {
            if (@(Get-SbAppProcesses $Ctx).Count -gt 0) {
                throw "$($Ctx.App.DisplayName) was opened during the switch. $($_.Exception.Message)"
            }
            if ($i -ge $Tries) { throw }
            Start-Sleep -Milliseconds $WaitMs
        }
    }
}

function Invoke-SbSwitch {
    <#
        Switches the active profile to $To. Bambu Studio must be closed.
        Throws an error (and leaves everything as it was) if the switch
        cannot be made.

        The folder swap comes first and takes well under a second, so there
        is almost no time in which opening Bambu Studio could get in the way.
        The profile that was moved aside is then backed up. Bambu Studio
        never uses a moved-aside profile, so it is safe to open it while that
        backup is being made. A failed backup does not undo the switch: the
        profile is safe in its folder, and the result says what went wrong.

        $OnProgress, if given, is called with 'swapped' once the new profile
        is active, and with 'backup' every few files while backing up (the
        tray icon uses this to update its progress window).

        Returns an object with From, To, Backup (the zip's path, or $null)
        and BackupError (why the backup failed, or $null); $null if $To was
        already active.
    #>
    param([Parameter(Mandatory)]$Ctx, [Parameter(Mandatory)][string]$To, [scriptblock]$OnProgress)

    Assert-SbNothingPending $Ctx
    Assert-SbAppClosed $Ctx

    $state = Get-SbState $Ctx
    if ($state.ActiveName -and $state.ActiveName -ieq $To) { return $null }   # already active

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
    }

    # Step 1: note that a switch is in progress.
    Write-SbJournal $Ctx $from $To
    Write-SbLog $Ctx "Switching from '$from' to '$To'."

    # Step 2: park the active profile. Checked once more just before, in case
    # Bambu Studio was opened since the checks above.
    if ($from) {
        try { Assert-SbAppClosed $Ctx; Move-SbFolderWithRetry $Ctx $Ctx.ActiveDir $parkAt }
        catch {
            Remove-Item -LiteralPath $Ctx.JournalFile -Force
            Write-SbLog $Ctx "Switch cancelled: could not move '$from' aside. $($_.Exception.Message)"
            throw ("Could not move the current profile aside, because a file in it is open in another program. " +
                "Nothing was changed. Close $($Ctx.App.DisplayName) and anything else that may use its folder, then try again. $($_.Exception.Message)")
        }
    }

    # Step 3: bring the target profile in. Undo step 2 if this fails.
    try { Move-SbFolderWithRetry $Ctx $target $Ctx.ActiveDir }
    catch {
        $err = $_.Exception.Message
        if ($from) { Move-SbFolder $parkAt $Ctx.ActiveDir }
        Remove-Item -LiteralPath $Ctx.JournalFile -Force
        Write-SbLog $Ctx "Switch undone: could not activate '$To'. $err"
        throw "Could not activate '$To', so the switch was undone. '$from' is still active. $err"
    }

    # Step 4: the switch is done.
    Set-SbMarker $Ctx.ActiveDir $To     # keep the marker in step with the folder name
    Remove-Item -LiteralPath $Ctx.JournalFile -Force
    Write-SbLog $Ctx "Switched to '$To'."
    $result = [pscustomobject]@{ From = $from; To = $To; Backup = $null; BackupError = $null }
    if ($OnProgress) { & $OnProgress 'swapped' }

    # Step 5: back up the profile that was moved aside. Nothing uses it now.
    if ($from) {
        $onFile = $null
        if ($OnProgress) { $onFile = { & $OnProgress 'backup' }.GetNewClosure() }
        try { $result.Backup = Backup-SbFolder $Ctx $parkAt $from -OnFile $onFile }
        catch {
            $result.BackupError = $_.Exception.Message
            Write-SbLog $Ctx "Switched to '$To', but the backup of '$from' failed: $($result.BackupError)"
        }
    }
    return $result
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
