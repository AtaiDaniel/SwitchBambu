<#
    install.ps1 - installs SwitchBambu for the current Windows user.

    What it does, and nothing else:
      1. Copies the SwitchBambu scripts and icons to
         %LOCALAPPDATA%\Programs\SwitchBambu
      2. Adds "SwitchBambu" and "Uninstall SwitchBambu" to your Start menu.
      3. If you tick the box, makes SwitchBambu start when Windows starts.
      4. Starts SwitchBambu.

    It needs no administrator rights, downloads nothing, and does not touch
    your Bambu Studio files.

    Run it again from a newer download to update: it closes the running
    SwitchBambu, replaces the program files and starts the new version.
    Your profiles, backups and settings live elsewhere (in %APPDATA%) and
    are not touched. Run it by double-clicking install.cmd, which
    opens the installer window.

    For scripted installs, run it with -Unattended (no windows) and add
    -StartWithWindows to turn on automatic start.
#>

param(
    [switch]$Unattended,
    [switch]$StartWithWindows
)

$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
. (Join-Path $source 'SwitchBambu.Core.ps1')
. (Join-Path $source 'SwitchBambu.UI.ps1')
Initialize-SbUi -IconsDir (Join-Path $source 'assets\icons')

$installDir = Join-Path $env:LOCALAPPDATA 'Programs\SwitchBambu'
$startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'SwitchBambu'
$files = @('SwitchBambu.ps1', 'SwitchBambu.Core.ps1', 'SwitchBambu.UI.ps1', 'SwitchBambu.Theme.cs', 'SwitchBambu.Update.ps1',
    'uninstall.ps1', 'README.md', 'LICENSE', 'CHANGELOG.md')
$title = 'SwitchBambu Setup'

# Is SwitchBambu already installed? Then this is an update (or a reinstall).
# The installed version is read from the installed copy of SwitchBambu.Core.ps1.
$installedVersion = $null
$installedCore = Join-Path $installDir 'SwitchBambu.Core.ps1'
if (Test-Path -LiteralPath $installedCore) {
    $m = Select-String -LiteralPath $installedCore -Pattern "^\`$SbVersion\s*=\s*'([^']+)'" | Select-Object -First 1
    $installedVersion = if ($m) { $m.Matches[0].Groups[1].Value } else { 'an older version' }
}
$verb = 'Install'
$versionText = "Version $SbVersion"
$keepNote = ''
if ($installedVersion) {
    $order = 0   # < 0: this one is newer; > 0: the installed one is newer
    try { $order = ([version]$installedVersion).CompareTo([version]$SbVersion) } catch { $order = -1 }
    if ($order -lt 0) { $verb = 'Update'; $versionText = "From version $installedVersion to $SbVersion" }
    elseif ($order -eq 0) { $verb = 'Reinstall'; $versionText = "Version $SbVersion is already installed" }
    else { $verb = 'Install older version'; $versionText = "Version $installedVersion is installed; this is the older $SbVersion" }
    $keepNote = "Your profiles, backups and settings are kept.`n"
}

# Ask first. Nothing is changed until Install (or Update) is clicked.
# When updating, the "Start with Windows" box starts out as it is now.
$autoStart = [bool]$StartWithWindows
if (-not $Unattended) {
    $autoDefault = if ($installedVersion) { Test-Path -LiteralPath (Get-SbStartupShortcutPath) } else { $true }
    $choice = Show-SbDialog -Title $title -Hero -WideButtons -Heading "$verb SwitchBambu" `
        -Text "$versionText $([char]0x00B7) Switch Bambu Studio between your Bambu accounts" `
        -Note ("Installs to $installDir.`n$($keepNote)No administrator rights needed, and nothing is downloaded.`n`n" +
            'Unofficial community tool, not affiliated with Bambu Lab. Use at your own risk.') `
        -Options @('Start SwitchBambu with Windows') -OptionValues @($autoDefault) -Primary $(if ($verb -eq 'Install older version') { 'Install' } else { $verb }) -Secondary 'Cancel'
    if ($choice.Choice -ne 'primary') { exit }
    $autoStart = [bool]$choice.Options[0]
}

$launch = Get-SbLaunchCommand (Join-Path $installDir 'SwitchBambu.ps1')
try {
    # If an older SwitchBambu is running (when updating), close it first.
    $running = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object { $_.CommandLine -like '*SwitchBambu.ps1*' })
    foreach ($p in $running) { Stop-Process -Id $p.ProcessId -Force }

    # 1. Copy the files.
    New-Item -ItemType Directory -Path $installDir -Force | Out-Null
    foreach ($f in $files) {
        $from = Join-Path $source $f
        if (Test-Path -LiteralPath $from) { Copy-Item -LiteralPath $from -Destination $installDir -Force }
    }
    New-Item -ItemType Directory -Path (Join-Path $installDir 'assets') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'assets\icons') -Destination (Join-Path $installDir 'assets') -Recurse -Force

    # Files downloaded from the internet are marked as "blocked" by Windows.
    # These are plain text scripts you can read, so unblock the installed copies.
    Get-ChildItem -LiteralPath $installDir -Recurse -File | Unblock-File

    # 2. Start menu shortcuts.
    New-Item -ItemType Directory -Path $startMenu -Force | Out-Null
    $appIcon = Join-Path $installDir 'assets\icons\app.ico'
    New-SbShortcut -Path (Join-Path $startMenu 'SwitchBambu.lnk') -Target $launch.Target -Arguments $launch.Arguments `
        -WorkingDirectory $installDir -Description 'Switch Bambu Studio between your Bambu accounts' -IconLocation $appIcon
    $uninstallArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $installDir 'uninstall.ps1')`""
    New-SbShortcut -Path (Join-Path $startMenu 'Uninstall SwitchBambu.lnk') -Target $launch.Target -Arguments $uninstallArgs `
        -WorkingDirectory $env:TEMP -Description 'Remove SwitchBambu' -IconLocation $appIcon

    # 3. Start with Windows, as chosen. (When updating, unticking removes it.)
    $startup = Get-SbStartupShortcutPath
    if ($autoStart) {
        # -AtSignIn: at sign-in, SwitchBambu switches to your default profile (if you set one).
        New-SbShortcut -Path $startup -Target $launch.Target -Arguments "$($launch.Arguments) -AtSignIn" `
            -WorkingDirectory $installDir -Description 'SwitchBambu tray icon' -IconLocation $appIcon
    }
    elseif (Test-Path -LiteralPath $startup) { Remove-Item -LiteralPath $startup -Force }
}
catch {
    $why = $_.Exception.Message
    if ($Unattended) { throw }
    Show-SbMessage -Title $title -Icon attention -Heading 'Installation did not finish' `
        -Text "$why`n`nYour Bambu Studio files were not touched. Try running install.cmd again."
    exit 1
}

$done = if ($verb -eq 'Update') { 'updated' } else { 'installed' }
if ($Unattended) { Write-Host "SwitchBambu $SbVersion $done in $installDir." }
else {
    Show-SbDialog -Title $title -Hero -WideButtons -Heading "SwitchBambu $SbVersion is $done" `
        -Text 'Look for the SB icon in the taskbar tray, next to the clock. If you do not see it, click the small ^ arrow.' `
        -Primary 'Finish' | Out-Null
}

# 4. Start it.
Start-Process -FilePath $launch.Target -ArgumentList $launch.Arguments -WorkingDirectory $installDir -WindowStyle Hidden
