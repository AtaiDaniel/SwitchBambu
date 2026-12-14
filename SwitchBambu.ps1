<#
    SwitchBambu.ps1 - the tray icon.

    This file is only the user interface: the tray icon, its menu and the
    dialog boxes. Every change to your files is made by the functions in
    SwitchBambu.Core.ps1, which is where to look if you are auditing what
    SwitchBambu does.

    Start it with the "SwitchBambu" shortcut the installer creates, or with:
        powershell -ExecutionPolicy Bypass -File SwitchBambu.ps1
#>

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SwitchBambu.Core.ps1')
. (Join-Path $PSScriptRoot 'SwitchBambu.UI.ps1')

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
function Test-NewProfileName([string]$Name) {
    # Returns $null if the name can be used, or a sentence explaining why not.
    $problem = Test-SbProfileName $Name
    if (-not $problem -and (Test-SbProfileExists $Ctx $Name)) { $problem = "There is already a profile called '$Name'." }
    return $problem
}
function Ask-ProfileName([string]$Heading, [string]$Text, [string]$Default, [string]$OkText, [string]$CancelText = 'Cancel') {
    # The window stays open until the name is valid and unused, or the user cancels.
    $r = Show-SbDialog -Hero -Heading $Heading -Text $Text -InputLabel 'Profile name' -InputValue $Default `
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
# To use your own icons, put .ico files in the assets\icons folder:
#   <ProfileName>.ico  - used while that profile is active (e.g. Work.ico)
#   tray.ico           - used for any profile without its own icon
# tray.ico ships with SwitchBambu. If it is deleted and there is no
# per-profile icon, SwitchBambu draws a coloured badge with the
# profile's first letter.
# ---------------------------------------------------------------------------

$BadgeColors = @('#2E9E5B', '#2F6FD6', '#D9822B', '#8E44AD', '#C0392B', '#16A085', '#7F8C8D')

function Get-TrayIcon([string]$ProfileName) {
    # Ask for the tray's own size (16 px at 100% scaling) so Windows picks the sharp picture.
    $size = [System.Windows.Forms.SystemInformation]::SmallIconSize
    if ($ProfileName) {
        $own = Join-Path $IconsDir "$ProfileName.ico"
        if (Test-Path -LiteralPath $own) { return New-Object System.Drawing.Icon($own, $size) }
    }
    $shared = Join-Path $IconsDir 'tray.ico'
    if (Test-Path -LiteralPath $shared) { return New-Object System.Drawing.Icon($shared, $size) }

    # Draw a rounded badge. Grey with "?" when no profile is active yet.
    $letter = '?'; $color = '#7F8C8D'
    if ($ProfileName) {
        $letter = $ProfileName.Substring(0, 1).ToUpperInvariant()
        $index = [Math]::Abs(($ProfileName.ToUpperInvariant().ToCharArray() | ForEach-Object { [int]$_ } | Measure-Object -Sum).Sum) % $BadgeColors.Count
        $color = $BadgeColors[$index]
    }
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $r = 8
    $path.AddArc(0, 0, $r * 2, $r * 2, 180, 90); $path.AddArc(31 - $r * 2, 0, $r * 2, $r * 2, 270, 90)
    $path.AddArc(31 - $r * 2, 31 - $r * 2, $r * 2, $r * 2, 0, 90); $path.AddArc(0, 31 - $r * 2, $r * 2, $r * 2, 90, 90)
    $path.CloseFigure()
    $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($color))), $path)
    $font = New-Object System.Drawing.Font('Segoe UI', 17, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $fmt = New-Object System.Drawing.StringFormat
    $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
    $g.DrawString($letter, $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(0, 1, 32, 32)), $fmt)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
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
        -Text "$Why Nothing is moved or changed."
    if (-not $name) { return $false }
    try { Save-SbCurrentAsProfile $Ctx $name; Update-Tray; Show-Balloon "Saved your current account as '$name'."; return $true }
    catch { Show-Error $_.Exception.Message; return $false }
}

function Invoke-Switch([string]$To) {
    $state = Get-SbState $Ctx
    if ($state.ActiveExists -and -not $state.ActiveName) {
        if (-not (Invoke-SaveCurrent -Why "Before switching, name the account $StudioName is signed in to now, so it is kept safe.")) { return }
    }
    $wasRunning = @(Get-SbAppProcesses $Ctx).Count -gt 0
    if (-not (Close-StudioPolitely "before switching to '$To'" 'Close & Switch')) { return }
    try {
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
        Invoke-SbSwitch $Ctx $To
    }
    catch { Show-Error $_.Exception.Message; Update-Tray; return }
    finally { [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default }
    Update-Tray
    Show-Balloon "Switched to '$To'."
    if ($wasRunning) { Start-Studio }
}

function Invoke-NewProfile {
    $state = Get-SbState $Ctx
    if ($state.ActiveExists -and -not $state.ActiveName) {
        if (-not (Invoke-SaveCurrent -Why "First, name the account $StudioName is signed in to now, so it is kept safe.")) { return }
    }
    $name = Ask-ProfileName -Heading 'New profile' -Default '' -OkText 'Create' `
        -Text "For another Bambu account. It starts logged out; you log in to the other account in $StudioName."
    if (-not $name) { return }
    try { New-SbEmptyProfile $Ctx $name -CopyPlugin | Out-Null }
    catch { Show-Error $_.Exception.Message; return }
    if (Confirm-SbAction -Icon info -Heading "Switch to '$name' now?" -Yes 'Switch now' -No 'Not now' `
            -Text "$StudioName will start logged out. Log in with the other account, and from then on SwitchBambu remembers it.") {
        Invoke-Switch $name
        $nowActive = (Get-SbState $Ctx).ActiveName
        if ($nowActive -ieq $name -and @(Get-SbAppProcesses $Ctx).Count -eq 0) { Start-Studio }
    }
}

function Invoke-Backup {
    if (-not (Close-StudioPolitely 'to make a complete backup' 'Close & Back up')) { return }
    try { $zip = Backup-SbActive $Ctx }
    catch { Show-Error $_.Exception.Message; return }
    if ($zip) { Show-Balloon "Backup saved: $(Split-Path $zip -Leaf)" } else { Show-Info 'There is nothing to back up yet' }
}

function Set-StartWithWindows([bool]$Enabled) {
    $lnk = Get-SbStartupShortcutPath
    if ($Enabled) {
        $cmd = Get-SbLaunchCommand (Join-Path $PSScriptRoot 'SwitchBambu.ps1')
        New-SbShortcut -Path $lnk -Target $cmd.Target -Arguments $cmd.Arguments -WorkingDirectory $PSScriptRoot -Description 'SwitchBambu tray icon'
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

function Add-ProfileItem($Menu, [string]$Name, [bool]$IsActive, [bool]$Compact = $false) {
    if ($SbThemed) {
        $item = New-Object SwitchBambuUI.SbProfileItem
        $item.Compact = $Compact   # one slim line for the left-click list
        $item.ProfileName = $Name
        $item.IsActive = $IsActive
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

function Build-Menu($Menu) {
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

    foreach ($name in $state.All) { Add-ProfileItem $Menu $name ($name -ieq $state.ActiveName) }
    if (@($state.All).Count) { [void]$Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator)) }

    # Everyday actions stay in the main menu.
    if ($state.ActiveExists -and -not $state.ActiveName) {
        Add-MenuItem $Menu.Items 'Save current account as a profile...' { Invoke-SaveCurrent | Out-Null } $Glyph.Person | Out-Null
    }
    Add-MenuItem $Menu.Items 'New profile for another account...' { Invoke-NewProfile } $Glyph.Add | Out-Null
    Add-MenuItem $Menu.Items "Launch $StudioName" { Start-Studio } $Glyph.Play | Out-Null

    # Backups, folders, the log and settings go in the "More options" submenu.
    $more = Add-MenuItem $Menu.Items 'More options' $null $Glyph.More
    Add-MenuItem $more.DropDownItems 'Back up current profile now' { Invoke-Backup } $Glyph.Save | Out-Null
    Add-MenuItem $more.DropDownItems 'Open backups folder' { Open-Folder $Ctx.BackupsDir } $Glyph.FolderOpen | Out-Null
    Add-MenuItem $more.DropDownItems 'Open profiles folder' { Open-Folder $Ctx.ProfilesDir } $Glyph.Folder | Out-Null
    Add-MenuItem $more.DropDownItems 'View log' {
        if (Test-Path -LiteralPath $Ctx.LogFile) { Start-Process notepad.exe -ArgumentList "`"$($Ctx.LogFile)`"" } else { Show-Info 'The log is empty so far' }
    } $Glyph.Document | Out-Null
    [void]$more.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $startup = Test-Path -LiteralPath (Get-SbStartupShortcutPath)
    Add-MenuItem $more.DropDownItems 'Start SwitchBambu with Windows' { Set-StartWithWindows (-not (Test-Path -LiteralPath (Get-SbStartupShortcutPath))) } $Glyph.Power $startup | Out-Null

    [void]$Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    Add-MenuItem $Menu.Items 'Quit SwitchBambu' { $script:tray.Visible = $false; [System.Windows.Forms.Application]::Exit() } $Glyph.Close | Out-Null
}

# The left-click menu: only the profiles, one slim line each, for quick switching.
function Build-QuickMenu($Menu) {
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
