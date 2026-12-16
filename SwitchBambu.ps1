<#
    SwitchBambu.ps1 - the tray icon.

    This file is only the user interface: the tray icon, its menu and the
    dialog boxes. Every change to your files is made by the functions in
    SwitchBambu.Core.ps1, which is where to look if you are auditing what
    SwitchBambu does.

    Start it with the "SwitchBambu" shortcut the installer creates, or with:
        powershell -ExecutionPolicy Bypass -File SwitchBambu.ps1

    -AtSignIn is added by the "Start with Windows" shortcut. With it,
    SwitchBambu switches to your default profile, if you have set one.
#>

param([switch]$AtSignIn)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SwitchBambu.Core.ps1')
. (Join-Path $PSScriptRoot 'SwitchBambu.UI.ps1')
. (Join-Path $PSScriptRoot 'SwitchBambu.Update.ps1')   # used only by "Check for updates..."

# Load the dark look before any window or tray icon exists (see SwitchBambu.UI.ps1).
$IconsDir = Join-Path $PSScriptRoot 'assets\icons'
Initialize-SbUi -IconsDir $IconsDir

$AppTitle = 'SwitchBambu'
$Ctx = New-SbContext -AppKey 'BambuStudio'
$StudioName = $Ctx.App.DisplayName
if (-not $SbThemed) { Write-SbLog $Ctx "Using plain Windows dialogs; the SwitchBambu theme did not load: $SbUiProblem" }

# Only one SwitchBambu tray icon at a time.
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\SwitchBambu-Tray', [ref]$createdNew)
if (-not $createdNew) {
    Show-SbMessage 'SwitchBambu is already running' 'Look for its icon in the taskbar tray, next to the clock. You may need to click the small ^ arrow.'
    exit
}

# ---------------------------------------------------------------------------
# Small dialog helpers (the windows themselves are in SwitchBambu.UI.ps1)
# ---------------------------------------------------------------------------

function Show-Info([string]$Heading, [string]$Text = '') {
    Show-SbMessage -Heading $Heading -Text $Text -Icon info
}
function Show-Error([string]$Text) {
    Show-SbMessage -Heading 'Something went wrong' -Icon attention `
        -Text ($Text + "`n`nDetails are in the log: right-click the tray icon, then More options, then View log.")
}
# Shown under the name box, so nobody wonders whether SwitchBambu wants their Bambu login.
$NameOnlyNote = "This is only a label for SwitchBambu. You always log in inside $StudioName itself; SwitchBambu never asks for your password and never sends anything about you or your accounts anywhere."

$script:RenamingFrom = $null   # while renaming, the profile's own name is allowed (e.g. "work" -> "Work")
function Test-NewProfileName([string]$Name) {
    # Returns $null if the name can be used, or a sentence explaining why not.
    $problem = Test-SbProfileName $Name
    if (-not $problem -and $Name -ine $script:RenamingFrom -and (Test-SbProfileExists $Ctx $Name)) { $problem = "There is already a profile called '$Name'." }
    return $problem
}
function Ask-ProfileName([string]$Heading, [string]$Text, [string]$Default, [string]$OkText, [string]$CancelText = 'Cancel', [string]$Note) {
    # The window stays open until the name is valid and unused, or the user cancels.
    $r = Show-SbDialog -Hero -Heading $Heading -Text $Text -Note $Note -InputLabel 'Profile name' -InputValue $Default `
        -InputPlaceholder 'e.g. Home, Work or Lab' -Validate ${function:Test-NewProfileName} -Primary $OkText -Secondary $CancelText
    if ($r.Choice -ne 'primary') { return $null }
    return $r.Input
}
function Show-Balloon([string]$Text) {
    $script:tray.ShowBalloonTip(3000, $AppTitle, $Text, 'Info')
}

# ---------------------------------------------------------------------------
# Tray icon artwork
#
# A profile's tray icon is chosen in this order:
#   1. assets\icons\<ProfileName>.ico, if you made one (e.g. Work.ico)
#   2. a rounded badge with the profile's first letter, in the colour you
#      picked under Manage profiles > (profile) > Colour
#   3. assets\icons\tray.ico, the SB logo that ships with SwitchBambu
#   4. a grey badge, if tray.ico has been deleted
# ---------------------------------------------------------------------------

# The colours offered under Manage profiles. Change or add your own here.
$ProfileColors = [ordered]@{
    Green = '#00C853'; Blue = '#2F80ED'; Purple = '#9B51E0'; Pink = '#E84393'
    Red = '#EB5757'; Orange = '#F2994A'; Yellow = '#F2C94C'; Teal = '#1ABC9C'
}

function New-BadgeIcon([string]$Letter, [string]$Color, [int]$Size) {
    # Drawn at the tray's own size so the letter stays sharp.
    $back = [System.Drawing.ColorTranslator]::FromHtml($Color)
    # Dark letter on light colours (like yellow), white on the rest.
    $light = (0.299 * $back.R + 0.587 * $back.G + 0.114 * $back.B) / 255 -gt 0.6
    $ink = if ($light) { [System.Drawing.ColorTranslator]::FromHtml('#141923') } else { [System.Drawing.Color]::White }
    $bmp = New-Object System.Drawing.Bitmap $Size, $Size
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $r = [Math]::Max(2, [int]($Size / 4)); $e = $Size - 1
    $path.AddArc(0, 0, $r * 2, $r * 2, 180, 90); $path.AddArc($e - $r * 2, 0, $r * 2, $r * 2, 270, 90)
    $path.AddArc($e - $r * 2, $e - $r * 2, $r * 2, $r * 2, 0, 90); $path.AddArc(0, $e - $r * 2, $r * 2, $r * 2, 90, 90)
    $path.CloseFigure()
    $g.FillPath((New-Object System.Drawing.SolidBrush $back), $path)
    $font = New-Object System.Drawing.Font('Segoe UI', [float]($Size * 0.7), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $g.DrawString($Letter, $font, (New-Object System.Drawing.SolidBrush $ink), (New-Object System.Drawing.RectangleF(0, [float]($Size / 32), $Size, $Size)), $fmt)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

function Get-TrayIcon([string]$ProfileName) {
    # Ask for the tray's own size (16 px at 100% scaling) so Windows picks the sharp picture.
    $size = [System.Windows.Forms.SystemInformation]::SmallIconSize
    if ($ProfileName) {
        $own = Join-Path $IconsDir "$ProfileName.ico"
        if (Test-Path -LiteralPath $own) { return New-Object System.Drawing.Icon($own, $size) }
        $color = Get-SbProfileColor $Ctx $ProfileName
        if ($color) { return New-BadgeIcon $ProfileName.Substring(0, 1).ToUpperInvariant() $color $size.Width }
    }
    $shared = Join-Path $IconsDir 'tray.ico'
    if (Test-Path -LiteralPath $shared) { return New-Object System.Drawing.Icon($shared, $size) }
    $letter = if ($ProfileName) { $ProfileName.Substring(0, 1).ToUpperInvariant() } else { '?' }
    return New-BadgeIcon $letter '#7F8C8D' $size.Width
}

function Update-Tray {
    $state = Get-SbState $Ctx
    $script:tray.Icon = Get-TrayIcon $state.ActiveName
    if ($state.ActiveName) { $text = "SwitchBambu: $($state.ActiveName)" }
    elseif ($state.ActiveExists) { $text = 'SwitchBambu: current account not saved yet' }
    else { $text = 'SwitchBambu: no profile yet' }
    $script:tray.Text = $text.Substring(0, [Math]::Min(63, $text.Length))   # Windows limit
}

# ---------------------------------------------------------------------------
# Bambu Studio: close and start
# ---------------------------------------------------------------------------

function Close-StudioPolitely {
    <#
        Asks Bambu Studio to close, exactly like clicking its X button, so it
        can ask you to save. Waits up to 2 minutes. It never force-closes it.
        Returns $true when Studio is closed.
    #>
    param([string]$Reason, [string]$ButtonText = "Close $StudioName")
    if (@(Get-SbAppProcesses $Ctx).Count -eq 0) { return $true }
    $ok = Confirm-SbAction -Heading "$StudioName is open" -Yes $ButtonText -No 'Cancel' `
        -Text "$StudioName must be closed $Reason. If you have unsaved work, $StudioName will ask you about it as usual."
    if (-not $ok) { return $false }

    foreach ($p in (Get-SbAppProcesses $Ctx)) { [void]$p.CloseMainWindow() }
    $deadline = (Get-Date).AddMinutes(2)
    while ((Get-Date) -lt $deadline -and @(Get-SbAppProcesses $Ctx).Count -gt 0) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 250
    }
    if (@(Get-SbAppProcesses $Ctx).Count -gt 0) {
        Show-Info "$StudioName is still open" 'It may be waiting for you to save something. Nothing was changed. Close it yourself, then try again.'
        return $false
    }
    Start-Sleep -Seconds 2   # give Windows a moment to release its files
    return $true
}

function Start-Studio {
    if (@(Get-SbAppProcesses $Ctx).Count -gt 0) { Show-Info "$StudioName is already open"; return }
    $exe = Find-SbAppExe $Ctx
    if (-not $exe) { Show-Error "Could not find $StudioName. Is it installed?"; return }
    Start-Process -FilePath $exe
}

# ---------------------------------------------------------------------------
# Menu actions
# ---------------------------------------------------------------------------

function Invoke-SaveCurrent([string]$Heading = 'Name your current profile', [string]$Why = "Enter a name for the account $StudioName is signed in to now.") {
    $name = Ask-ProfileName -Heading $Heading -Default 'Home' -OkText 'Save' -CancelText 'Not now' `
        -Text "$Why Nothing is moved or changed." -Note $NameOnlyNote
    if (-not $name) { return $false }
    try { Save-SbCurrentAsProfile $Ctx $name; Update-Tray; Show-Balloon "Saved your current account as '$name'."; return $true }
    catch { Show-Error $_.Exception.Message; return $false }
}

# ---------------------------------------------------------------------------
# Switching, with a small progress window above the tray
#
# The folder swap takes well under a second; the backup of the profile that
# was moved aside comes after it (see Invoke-SbSwitch in SwitchBambu.Core.ps1).
# The window says when it is safe to open Bambu Studio, and the tray menu is
# put on hold until the backup is finished, so nothing else touches that
# profile meanwhile.
# ---------------------------------------------------------------------------

$script:Busy = $false          # $true while a switch (and its backup) or an update check is running
$script:BusyText = 'Finishing a switch, one moment...'   # what the tray menu shows meanwhile
$script:Switching = $null      # what the progress callback needs to know

function Invoke-SwitchProgressStep([string]$Stage) {
    # Called by Invoke-SbSwitch: 'swapped' once the new profile is active,
    # 'backup' after each file of the backup.
    $s = $script:Switching
    if ($Stage -eq 'swapped') {
        Update-Tray
        if ($s.From -and $s.Progress) {
            $s.Progress.ShowBusy("Switched to '$($s.To)'", "Saving a backup of '$($s.From)'. You can open $StudioName now.")
        }
        if ($s.StartStudio) { Start-Studio }
    }
    # Repaint the spinner now and then (not after every file, which would slow the backup).
    if ($s.Progress -and [Environment]::TickCount - $s.LastPump -ge 40) {
        $s.LastPump = [Environment]::TickCount
        $s.Progress.Pump()
    }
}

function Start-SwitchWithProgress([string]$To, [bool]$StartStudio, [string]$DoneText) {
    # Runs one switch with Bambu Studio already closed. Returns $true if it switched.
    $from = (Get-SbState $Ctx).ActiveName
    $progress = $null
    if ($SbThemed) {
        $progress = New-Object SwitchBambuUI.SbProgress
        $progress.add_ButtonClick({ param($window) $window.CloseNow(); Start-Studio })
        $progress.ShowBusy("Switching to '$To'...", "This takes a moment. Please wait before opening $StudioName.")
        $progress.Pump()
    }
    $script:Switching = @{ From = $from; To = $To; Progress = $progress; StartStudio = $StartStudio; LastPump = 0 }
    $script:Busy = $true; $script:BusyText = 'Finishing a switch, one moment...'
    try {
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
        $result = Invoke-SbSwitch $Ctx $To -OnProgress ${function:Invoke-SwitchProgressStep}
    }
    catch {
        if ($progress) { $progress.CloseNow() }
        Update-Tray
        Show-Error $_.Exception.Message
        return $false
    }
    finally {
        $script:Busy = $false
        $script:Switching = $null
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default
    }
    Update-Tray
    if (-not $result) { if ($progress) { $progress.Dismiss() }; return $false }   # it was already active

    if (-not $DoneText) { $DoneText = "Switched to '$To'." }
    $problem = $null
    if ($result.BackupError) {
        $problem = "The backup of '$($result.From)' could not be made: $($result.BackupError) Its profile folder is safe as it was. Details are in the log."
    }
    if ($progress) {
        $button = if (@(Get-SbAppProcesses $Ctx).Count -eq 0) { "Open $StudioName" } else { $null }
        if ($problem) { $progress.AutoCloseMs = 0; $progress.ShowDone($DoneText.TrimEnd('.'), $problem, $button, $true) }
        elseif ($result.Backup) { $progress.ShowDone($DoneText.TrimEnd('.'), "A backup of '$($result.From)' was saved.", $button, $false) }
        else { $progress.ShowDone($DoneText.TrimEnd('.'), '', $button, $false) }
    }
    else {
        Show-Balloon $DoneText
        if ($problem) { Show-Info 'The backup could not be made' $problem }
    }
    return $true
}

function Invoke-Switch([string]$To, [switch]$StartStudio) {
    # -StartStudio opens Bambu Studio as soon as the new profile is active.
    if ($script:Busy) { Show-Balloon 'SwitchBambu is still finishing the last switch. Try again in a moment.'; return }
    Show-StudioUpdateNotice
    $state = Get-SbState $Ctx
    if ($state.ActiveExists -and -not $state.ActiveName) {
        if (-not (Invoke-SaveCurrent -Why "Before switching, name the account $StudioName is signed in to now, so it is kept safe.")) { return }
    }
    $wasRunning = @(Get-SbAppProcesses $Ctx).Count -gt 0
    if (-not (Close-StudioPolitely "before switching to '$To'" 'Close & Switch')) { return }
    Start-SwitchWithProgress $To ($wasRunning -or $StartStudio) | Out-Null
}

function Invoke-NewProfile {
    $state = Get-SbState $Ctx
    if ($state.ActiveExists -and -not $state.ActiveName) {
        if (-not (Invoke-SaveCurrent -Why "First, name the account $StudioName is signed in to now, so it is kept safe.")) { return }
    }
    $name = Ask-ProfileName -Heading 'New profile' -Default '' -OkText 'Create' `
        -Text "For another Bambu account. It starts logged out; you log in to the other account in $StudioName." -Note $NameOnlyNote
    if (-not $name) { return }
    try { New-SbEmptyProfile $Ctx $name -CopyPlugin | Out-Null }
    catch { Show-Error $_.Exception.Message; return }
    if (Confirm-SbAction -Icon info -Heading "Switch to '$name' now?" -Yes 'Switch now' -No 'Not now' `
            -Text "$StudioName will start logged out. Log in with the other account, and from then on SwitchBambu remembers it.") {
        Invoke-Switch $name -StartStudio
    }
}

function Invoke-Backup {
    if (-not (Close-StudioPolitely 'to make a complete backup' 'Close & Back up')) { return }
    try { $zip = Backup-SbActive $Ctx }
    catch { Show-Error $_.Exception.Message; return }
    if ($zip) { Show-Balloon "Backup saved: $(Split-Path $zip -Leaf)" } else { Show-Info 'There is nothing to back up yet' }
}

function Invoke-RenameProfile([string]$Name) {
    $script:RenamingFrom = $Name
    try {
        $new = Ask-ProfileName -Heading "Rename '$Name'" -Default $Name -OkText 'Rename' `
            -Text 'Only the name changes. The account, printers and settings in this profile stay as they are.'
    }
    finally { $script:RenamingFrom = $null }
    if (-not $new -or $new -ceq $Name) { return }
    try { Rename-SbProfile $Ctx $Name $new; Update-Tray; Show-Balloon "Renamed '$Name' to '$new'." }
    catch { Show-Error $_.Exception.Message }
}

function Invoke-SetDefaultProfile([string]$Name) {
    # An empty name clears the default.
    try { Set-SbDefaultProfile $Ctx $Name }
    catch { Show-Error $_.Exception.Message; return }
    if (-not $Name) { Show-Balloon 'No default profile any more.'; return }
    if (Test-Path -LiteralPath (Get-SbStartupShortcutPath)) {
        Show-Balloon "'$Name' is now your default profile. SwitchBambu switches to it when you sign in to Windows."
        return
    }
    if (Confirm-SbAction -Icon info -Heading "'$Name' is now your default profile" -Yes 'Turn on' -No 'Not now' `
            -Text "SwitchBambu switches to your default profile when it starts with Windows, but starting with Windows is off. Turn it on?") {
        Set-StartWithWindows $true
    }
}

function Invoke-DeleteProfile([string]$Name) {
    $backups = @(Get-SbProfileBackups $Ctx $Name).Count
    $options = @(); $values = @()
    if ($backups) { $options = @("Also delete its $backups backup$(if ($backups -ne 1) { 's' })"); $values = @($true) }
    $r = Show-SbDialog -Icon attention -Heading "Delete '$Name'?" -Primary 'Delete' -Secondary 'Cancel' -Options $options -OptionValues $values `
        -Text "This removes the Bambu login, printers, presets and settings saved in this profile. They go to the Recycle Bin, so you can still restore them from there."
    if ($r.Choice -ne 'primary') { return }
    $withBackups = $backups -and [bool]$r.Options[0]
    try {
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
        Remove-SbProfile $Ctx $Name -WithBackups:$withBackups | Out-Null
    }
    catch { Show-Error $_.Exception.Message; return }
    finally { [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default }
    Update-Tray
    Show-Balloon "Deleted '$Name'. It is in the Recycle Bin if you need it back."
}

function Invoke-SetProfileColor([string]$Name, [string]$Color) {
    # An empty colour goes back to the SB logo.
    try { Set-SbProfileColor $Ctx $Name $Color; Update-Tray }
    catch { Show-Error $_.Exception.Message }
}

function Invoke-RestoreBackup([string]$Name, [string]$ZipPath) {
    $when = (Get-SbBackupTime (Split-Path $ZipPath -Leaf)).ToString('d MMMM yyyy, HH:mm')
    $isActive = (Get-SbState $Ctx).ActiveName -ieq $Name
    if (-not (Confirm-SbAction -Heading "Restore '$Name' to $($when)?" -Yes 'Restore' -No 'Cancel' `
            -Text ("The login, printers, presets and settings in '$Name' go back to how they were then. " +
                "First, SwitchBambu backs up '$Name' as it is now, so you can undo this by restoring that backup."))) { return }
    $wasRunning = $false
    if ($isActive) {
        $wasRunning = @(Get-SbAppProcesses $Ctx).Count -gt 0
        if (-not (Close-StudioPolitely "to restore '$Name'" 'Close & Restore')) { return }
    }
    try {
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
        Restore-SbBackup $Ctx $Name $ZipPath | Out-Null
    }
    catch { Show-Error $_.Exception.Message; return }
    finally { [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default }
    Show-Balloon "Restored '$Name' to $when."
    if ($wasRunning) { Start-Studio }
}

function Show-StudioUpdateNotice {
    # Says once when Bambu Studio has been updated since SwitchBambu last looked.
    try { $u = Test-SbAppUpdated $Ctx } catch { return }
    if (-not $u) { return }
    Show-Info "$StudioName was updated" ("$StudioName changed from version $($u.Old) to $($u.New). SwitchBambu was tested with $SbTestedStudioVersion. " +
        "Switching will most likely keep working, and every switch also makes a backup. " +
        "If something looks wrong after a switch, see Troubleshooting in the SwitchBambu README.")
}

function Switch-ToDefaultAtSignIn {
    # Runs once when SwitchBambu starts with Windows. It never closes Bambu Studio.
    $default = Get-SbDefaultProfile $Ctx
    $state = Get-SbState $Ctx
    if (-not $default -or -not $state.ActiveName -or $state.ActiveName -ceq $default -or $state.SwitchPending) { return }
    if (@(Get-SbAppProcesses $Ctx).Count -gt 0) {
        Write-SbLog $Ctx "At sign-in: $StudioName was already open, so stayed on '$($state.ActiveName)' instead of the default '$default'."
        return
    }
    Start-SwitchWithProgress $default $false "Switched to your default profile, '$default'." | Out-Null
}

# ---------------------------------------------------------------------------
# Check for updates: the only time SwitchBambu goes online, and only when you
# click it. The internet part is in SwitchBambu.Update.ps1.
# ---------------------------------------------------------------------------

function Invoke-CheckForUpdates {
    if ($script:Busy) { Show-Balloon 'SwitchBambu is busy for a moment. Try again shortly.'; return }
    $progress = $null
    if ($SbThemed) {
        $progress = New-Object SwitchBambuUI.SbProgress
        $progress.ShowBusy('Checking for updates...', 'Asking GitHub for the newest version of SwitchBambu.')
        $progress.Pump()
    }
    $pump = { if ($progress) { $progress.Pump() } else { [System.Windows.Forms.Application]::DoEvents() } }.GetNewClosure()

    $script:Busy = $true; $script:BusyText = 'Checking for updates, one moment...'
    try {
        try { $latest = Get-SbLatestRelease -OnWait $pump }
        catch {
            if ($progress) { $progress.CloseNow() }
            Show-SbMessage -Icon attention -Heading 'Could not check for updates' -Text $_.Exception.Message
            return
        }

        if (-not $latest -or -not (Test-SbNewerVersion $SbVersion $latest.Version)) {
            if ($progress) { $progress.ShowDone("You have the latest version", "SwitchBambu $SbVersion is up to date.", '', $false) }
            else { Show-Info 'You have the latest version' "SwitchBambu $SbVersion is up to date." }
            return
        }
        if ($progress) { $progress.CloseNow() }

        $notes = Format-SbReleaseNotes $latest.Notes
        $text = "You have $SbVersion. The update keeps your profiles, backups and settings, and SwitchBambu restarts by itself afterwards."
        $r = Show-SbDialog -Icon info -Heading "SwitchBambu $($latest.Version) is available" -Text $text `
            -Note $(if ($notes) { "What's new:`n$notes" } else { $null }) -Primary 'Install update' -Secondary 'Not now'
        if ($r.Choice -ne 'primary') { return }

        if ($SbThemed) {
            $progress = New-Object SwitchBambuUI.SbProgress
            $progress.ShowBusy("Downloading SwitchBambu $($latest.Version)...", 'From GitHub.')
            $progress.Pump()
        }
        $script:BusyText = 'Downloading the update, one moment...'
        $showBytes = {
            param($bytes)
            if ($progress) {
                if ($bytes -gt 0) { $progress.ShowBusy("Downloading SwitchBambu $($latest.Version)...", ('From GitHub. {0:N1} MB so far.' -f ($bytes / 1MB))) }
                $progress.Pump()
            }
            else { [System.Windows.Forms.Application]::DoEvents() }
        }.GetNewClosure()
        try { $folder = Save-SbUpdate $latest -OnProgress $showBytes }
        catch {
            if ($progress) { $progress.CloseNow() }
            Show-Error $_.Exception.Message
            return
        }
        Write-SbLog $Ctx "Downloaded SwitchBambu $($latest.Version) to $folder and started its installer."
        if ($progress) { $progress.ShowDone("SwitchBambu $($latest.Version) is downloaded", 'Click Update in the installer window to finish.', '', $false) }
        Start-SbUpdateInstaller $folder
    }
    finally { $script:Busy = $false }
}

function Set-StartWithWindows([bool]$Enabled) {
    $lnk = Get-SbStartupShortcutPath
    if ($Enabled) {
        $cmd = Get-SbLaunchCommand (Join-Path $PSScriptRoot 'SwitchBambu.ps1')
        New-SbShortcut -Path $lnk -Target $cmd.Target -Arguments "$($cmd.Arguments) -AtSignIn" -WorkingDirectory $PSScriptRoot -Description 'SwitchBambu tray icon'
    }
    elseif (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force }
}

function Open-Folder([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -ItemType Directory -Path $Path -Force | Out-Null }
    Start-Process explorer.exe -ArgumentList "`"$Path`""
}

# ---------------------------------------------------------------------------
# The tray menu (rebuilt each time it opens, so it always shows the truth)
# ---------------------------------------------------------------------------

# Line icons from Windows' built-in icon font (Segoe Fluent Icons / Segoe MDL2 Assets).
$Glyph = @{
    Add = [char]0xE710; Person = [char]0xE77B; Play = [char]0xE768; Folder = [char]0xE8B7; Save = [char]0xE74E
    FolderOpen = [char]0xE838; Document = [char]0xE8A5; Power = [char]0xE7E8; Close = [char]0xE8BB; More = [char]0xE712
    People = [char]0xE716; Rename = [char]0xE70F; Delete = [char]0xE74D; Star = [char]0xE734; StarFilled = [char]0xE735
    Palette = [char]0xE790; History = [char]0xE81C; Update = [char]0xE895
}

function Add-MenuItem($Items, [string]$Text, [scriptblock]$OnClick, [string]$Icon = '', [bool]$Checked = $false) {
    # Adds a command to $Items: the main menu's Items, or a submenu's DropDownItems.
    # Themed item when the dark theme loaded, otherwise a plain Windows one.
    if ($SbThemed) { $item = New-Object SwitchBambuUI.SbActionItem; $item.Glyph = $Icon }
    else { $item = New-Object System.Windows.Forms.ToolStripMenuItem }
    $item.Text = $Text
    $item.Checked = $Checked
    if ($OnClick) { $item.add_Click($OnClick) }
    [void]$Items.Add($item)
    return $item
}

function Add-ProfileItem($Menu, [string]$Name, [bool]$IsActive, [bool]$Compact = $false, [bool]$IsDefault = $false) {
    $color = Get-SbProfileColor $Ctx $Name
    if ($SbThemed) {
        $item = New-Object SwitchBambuUI.SbProfileItem
        $item.Compact = $Compact   # one slim line for the left-click list
        $item.ProfileName = $Name
        $item.IsActive = $IsActive
        $item.IsDefault = $IsDefault
        if ($color) { $item.Swatch = [System.Drawing.ColorTranslator]::FromHtml($color) }
        $item.Text = if ($IsActive) { "$Name (active)" } else { "Switch to $Name" }   # read by screen readers
    }
    else {
        $label = if ($IsActive) { "$Name  (active)" } else { "Switch to $Name" }
        $item = New-Object System.Windows.Forms.ToolStripMenuItem($label)
        $item.Checked = $IsActive
    }
    # Clicking the active profile does nothing; clicking another switches to it.
    if (-not $IsActive) { $item.add_Click({ param($clicked) Invoke-Switch $clicked.Tag }) }
    $item.Tag = $Name   # the click handler reads the profile name from here
    [void]$Menu.Items.Add($item)
}

function Add-BusyNotice($Menu) {
    # While a switch is finishing, the menus show only this line, so nothing
    # else (rename, delete, restore, another switch) touches the profiles.
    $Menu.Items.Clear()
    (Add-MenuItem $Menu.Items $script:BusyText $null '').Enabled = $false
}

function Build-Menu($Menu) {
    if ($script:Busy) { Add-BusyNotice $Menu; return }
    $Menu.Items.Clear()
    $state = Get-SbState $Ctx

    if ($SbThemed) {
        $h = New-Object SwitchBambuUI.SbMenuHeader
        $h.ProfileCount = @($state.All).Count
        $h.Text = if ($state.ActiveName) { "Active profile: $($state.ActiveName)" } else { 'No active profile' }
        [void]$Menu.Items.Add($h)
    }
    else {
        $header = if ($state.ActiveName) { "Active profile: $($state.ActiveName)" } else { 'No active profile' }
        $h = New-Object System.Windows.Forms.ToolStripMenuItem($header)
        $h.Enabled = $false
        $h.Font = New-Object System.Drawing.Font($h.Font, [System.Drawing.FontStyle]::Bold)
        [void]$Menu.Items.Add($h)
    }
    [void]$Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $default = Get-SbDefaultProfile $Ctx
    foreach ($name in $state.All) { Add-ProfileItem $Menu $name ($name -ieq $state.ActiveName) $false ($name -ceq $default) }
    if (@($state.All).Count) { [void]$Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) }

    # Everyday actions stay in the main menu.
    if ($state.ActiveExists -and -not $state.ActiveName) {
        Add-MenuItem $Menu.Items 'Save current account as a profile...' { Invoke-SaveCurrent | Out-Null } $Glyph.Person | Out-Null
    }
    Add-MenuItem $Menu.Items 'New profile for another account...' { Invoke-NewProfile } $Glyph.Add | Out-Null
    if (@($state.All).Count) { Add-ManageMenu $Menu.Items $state $default }
    Add-MenuItem $Menu.Items "Launch $StudioName" { Start-Studio } $Glyph.Play | Out-Null

    # Backups, folders, the log and settings go in the "More options" submenu.
    $more = Add-MenuItem $Menu.Items 'More options' $null $Glyph.More
    Add-MenuItem $more.DropDownItems 'Back up current profile now' { Invoke-Backup } $Glyph.Save | Out-Null
    Add-MenuItem $more.DropDownItems 'Open backups folder' { Open-Folder $Ctx.BackupsDir } $Glyph.FolderOpen | Out-Null
    Add-MenuItem $more.DropDownItems 'Open profiles folder' { Open-Folder $Ctx.ProfilesDir } $Glyph.Folder | Out-Null
    Add-MenuItem $more.DropDownItems 'View log' {
        if (Test-Path -LiteralPath $Ctx.LogFile) { Start-Process notepad.exe -ArgumentList "`"$($Ctx.LogFile)`"" } else { Show-Info 'The log is empty so far' }
    } $Glyph.Document | Out-Null
    Add-MenuItem $more.DropDownItems 'Check for updates...' { Invoke-CheckForUpdates } $Glyph.Update | Out-Null
    [void]$more.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $startup = Test-Path -LiteralPath (Get-SbStartupShortcutPath)
    Add-MenuItem $more.DropDownItems 'Start SwitchBambu with Windows' { Set-StartWithWindows (-not (Test-Path -LiteralPath (Get-SbStartupShortcutPath))) } $Glyph.Power $startup | Out-Null

    [void]$Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    Add-MenuItem $Menu.Items 'Quit SwitchBambu' { $script:tray.Visible = $false; [System.Windows.Forms.Application]::Exit() } $Glyph.Close | Out-Null
}

# "Manage profiles": one entry per profile, each with Rename, Set as default and Delete.
# Each command finds its profile's name in its Tag, like the profile rows above.
function Add-ManageMenu($Items, $State, [string]$Default) {
    $manage = Add-MenuItem $Items 'Manage profiles' $null $Glyph.People
    foreach ($name in $State.All) {
        $isActive = $name -ieq $State.ActiveName
        $isDefault = $name -ceq $Default
        $parts = @()
        if ($isActive) { $parts += 'Active' }
        if ($isDefault) { $parts += 'Default' }
        $hint = $parts -join ' / '
        $label = if ($SbThemed -or -not $hint) { $name } else { "$name  ($hint)" }
        $p = Add-MenuItem $manage.DropDownItems $label $null $(if ($isDefault) { $Glyph.StarFilled } else { $Glyph.Person })
        if ($SbThemed -and $hint) { $p.Hint = $hint }

        $rename = Add-MenuItem $p.DropDownItems 'Rename...' { param($s) Invoke-RenameProfile $s.Tag } $Glyph.Rename
        $rename.Tag = $name

        # Colour: shown in the tray icon and the menu while this profile is in use.
        $current = Get-SbProfileColor $Ctx $name
        $colors = Add-MenuItem $p.DropDownItems 'Colour' $null $Glyph.Palette
        $logo = Add-MenuItem $colors.DropDownItems 'SB logo (no colour)' { param($s) Invoke-SetProfileColor $s.Tag.Name '' } $Glyph.Person (-not $current)
        $logo.Tag = [pscustomobject]@{ Name = $name; Color = '' }
        foreach ($c in $ProfileColors.GetEnumerator()) {
            $ci = Add-MenuItem $colors.DropDownItems $c.Key { param($s) Invoke-SetProfileColor $s.Tag.Name $s.Tag.Color } '' ($current -ieq $c.Value)
            if ($SbThemed) { $ci.Swatch = [System.Drawing.ColorTranslator]::FromHtml($c.Value) }
            $ci.Tag = [pscustomobject]@{ Name = $name; Color = $c.Value }
        }

        # Restore a backup: newest first.
        $zips = @(Get-SbProfileBackups $Ctx $name | Sort-Object Name -Descending)
        $restore = Add-MenuItem $p.DropDownItems 'Restore a backup' $null $Glyph.History
        if ($zips.Count) {
            foreach ($z in $zips) {
                $label = (Get-SbBackupTime $z.Name).ToString('d MMM yyyy, HH:mm:ss') + '...'
                $zi = Add-MenuItem $restore.DropDownItems $label { param($s) Invoke-RestoreBackup $s.Tag.Name $s.Tag.Zip } $Glyph.History
                $zi.Tag = [pscustomobject]@{ Name = $name; Zip = $z.FullName }
            }
        }
        else { (Add-MenuItem $restore.DropDownItems 'No backups yet' $null '').Enabled = $false }

        if ($isDefault) { $def = Add-MenuItem $p.DropDownItems 'Stop using as default' { Invoke-SetDefaultProfile '' } $Glyph.Star }
        else { $def = Add-MenuItem $p.DropDownItems 'Set as default' { param($s) Invoke-SetDefaultProfile $s.Tag } $Glyph.StarFilled }
        $def.Tag = $name
        if ($isActive) {
            $del = Add-MenuItem $p.DropDownItems 'Delete (switch to another first)' $null $Glyph.Delete
            $del.Enabled = $false
        }
        else {
            $del = Add-MenuItem $p.DropDownItems 'Delete...' { param($s) Invoke-DeleteProfile $s.Tag } $Glyph.Delete
            $del.Tag = $name
        }
    }
}

# The left-click menu: only the profiles, one slim line each, for quick switching.
function Build-QuickMenu($Menu) {
    if ($script:Busy) { Add-BusyNotice $Menu; return }
    $Menu.Items.Clear()
    $state = Get-SbState $Ctx
    foreach ($name in $state.All) { Add-ProfileItem $Menu $name ($name -ieq $state.ActiveName) $true }
}

function Move-MenuAboveTaskbar($Menu) {
    # Windows opens tray menus at the mouse pointer, so they overlap the taskbar.
    # Nudge the menu fully inside the usable screen area (above a bottom taskbar,
    # beside a side one), with a small gap.
    $area = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).WorkingArea
    $gap = if ($SbThemed) { [SwitchBambuUI.Theme]::S(8) } else { 8 }
    $x = [Math]::Max($area.Left + $gap, [Math]::Min($Menu.Left, $area.Right - $Menu.Width - $gap))
    $y = [Math]::Max($area.Top + $gap, [Math]::Min($Menu.Top, $area.Bottom - $Menu.Height - $gap))
    if ($x -ne $Menu.Left -or $y -ne $Menu.Top) { $Menu.Location = New-Object System.Drawing.Point($x, $y) }
}

function Show-QuickMenu {
    # With no profiles yet there is nothing to switch to, so show the full menu instead.
    $target = if (@((Get-SbState $Ctx).All).Count) { $script:quickMenu } else { $script:menu }
    # Windows only opens a tray menu properly (closing it when you click elsewhere) through
    # NotifyIcon's own ShowContextMenu, which is not public. So the quick menu is lent to
    # the tray icon for a moment and the full menu is put back when it closes.
    $show = [System.Windows.Forms.NotifyIcon].GetMethod('ShowContextMenu', [System.Reflection.BindingFlags]'NonPublic, Instance')
    if ($show) {
        $script:tray.ContextMenuStrip = $target
        $show.Invoke($script:tray, $null)
    }
    else { $target.Show([System.Windows.Forms.Cursor]::Position) }
}

# ---------------------------------------------------------------------------
# Start up
# ---------------------------------------------------------------------------

# Right-click: the full menu. Left-click: the quick list of profiles.
$script:menu = if ($SbThemed) { New-Object SwitchBambuUI.SbMenu } else { New-Object System.Windows.Forms.ContextMenuStrip }
$menu.add_Opening({ Build-Menu $menu })
# Each menu must have at least one item, or Windows will not open it.
[void]$menu.Items.Add('...')

$script:quickMenu = if ($SbThemed) { New-Object SwitchBambuUI.SbMenu } else { New-Object System.Windows.Forms.ContextMenuStrip }
if ($SbThemed) { $quickMenu.MinimumSize = New-Object System.Drawing.Size([SwitchBambuUI.Theme]::S(224), 0) }
$quickMenu.add_Opening({ Build-QuickMenu $quickMenu })
$quickMenu.add_Closed({ $script:tray.ContextMenuStrip = $script:menu })   # right-click shows the full menu again
$menu.add_Opened({ Move-MenuAboveTaskbar $script:menu })
$quickMenu.add_Opened({ Move-MenuAboveTaskbar $script:quickMenu })
[void]$quickMenu.Items.Add('...')

$script:tray = New-Object System.Windows.Forms.NotifyIcon
$tray.ContextMenuStrip = $menu
$tray.add_MouseUp({ param($source, $e) if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Show-QuickMenu } })
Update-Tray
$tray.Visible = $true

# Finish or undo a switch that was interrupted last time.
try {
    $repaired = Repair-SbInterruptedSwitch $Ctx
    if ($repaired) { Show-Info 'An earlier switch was interrupted' $repaired; Update-Tray }
}
catch { Show-Error $_.Exception.Message }
try {
    $repaired = Repair-SbInterruptedRestore $Ctx
    if ($repaired) { Show-Info 'An earlier restore was interrupted' $repaired; Update-Tray }
}
catch { Show-Error $_.Exception.Message }

# Say once if Bambu Studio was updated since last time.
Show-StudioUpdateNotice

# Started with Windows: switch to the default profile, if one is set.
if ($AtSignIn) { Switch-ToDefaultAtSignIn }

# First run: offer to name the account that is logged in now.
$state = Get-SbState $Ctx
if ($state.ActiveExists -and -not $state.ActiveName -and -not $state.SwitchPending) {
    Invoke-SaveCurrent -Heading 'Welcome to SwitchBambu' `
        -Why "First, name the account $StudioName is signed in to now, for example Home or Work." | Out-Null
}
elseif (-not $state.ActiveExists -and $state.All.Count -eq 0) {
    Show-Info 'Welcome to SwitchBambu' "$StudioName has not been set up on this computer yet. Open it and log in once, then right-click the SwitchBambu tray icon."
}

try { [System.Windows.Forms.Application]::Run() }
finally {
    $tray.Visible = $false
    $tray.Dispose()
    $mutex.ReleaseMutex()
}
