<#
    uninstall.ps1 - removes SwitchBambu and leaves Bambu Studio as a normal,
    single-account install.

    What it does:
      1. Closes the SwitchBambu tray icon.
      2. Finishes or undoes any switch that was interrupted.
      3. Removes the small SwitchBambu-profile.txt marker from
         %APPDATA%\BambuStudio. Whatever profile is active now simply stays
         as your normal Bambu Studio folder.
      4. Removes the Start menu and startup shortcuts and the program files
         in %LOCALAPPDATA%\Programs\SwitchBambu.

    What it does NOT do:
      It never deletes your other profiles or your backups. They stay in
      %APPDATA%\SwitchBambu so you can go back to them, or delete them
      yourself when you are sure you no longer need them.

    For scripted use, run it with -Unattended (no windows, no questions).
#>

param([switch]$Unattended)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SwitchBambu.Core.ps1')
. (Join-Path $PSScriptRoot 'SwitchBambu.UI.ps1')
Initialize-SbUi -IconsDir (Join-Path $PSScriptRoot 'assets\icons')
Set-Location $env:TEMP   # so the install folder is not "in use"

$installDir = Join-Path $env:LOCALAPPDATA 'Programs\SwitchBambu'
$startMenu = Join-Path ([Environment]::GetFolderPath('Programs')) 'SwitchBambu'
$ctx = New-SbContext -AppKey 'BambuStudio'
$title = 'Uninstall SwitchBambu'

# Ask first, saying exactly what stays.
$state = Get-SbState $ctx
$others = @($state.Parked)
$text = ''
if ($state.ActiveName) { $text = "'$($state.ActiveName)' stays as your normal Bambu Studio login. " }
if ($others.Count) {
    $text += "Your other profiles ($($others -join ', ')) and your backups are kept in $($ctx.StateDir). Nothing is deleted.`n`n" +
        'To keep a different profile as your login, click Cancel and switch to it first.'
}
else { $text += 'Your backups are kept in ' + $ctx.StateDir + '.' }

if (-not $Unattended) {
    if (-not (Confirm-SbAction -Title $title -Heading 'Uninstall SwitchBambu?' -Text $text -Yes 'Uninstall' -No 'Cancel')) { exit }
}

# 1. Close the tray icon.
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
    Where-Object { $_.CommandLine -like '*SwitchBambu.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# 2. Finish or undo an interrupted switch.
try {
    $repaired = Repair-SbInterruptedSwitch $ctx
    if ($repaired -and $Unattended) { Write-Host $repaired }
}
catch {
    if ($Unattended) { throw }
    Show-SbMessage -Title $title -Icon attention -Heading 'Uninstall stopped' `
        -Text "$($_.Exception.Message)`n`nNothing else was changed, so nothing gets mixed up."
    exit 1
}

# 3. Remove the marker from the active folder.
if (Test-Path -LiteralPath $ctx.ActiveDir) { Remove-SbMarker $ctx.ActiveDir }
Write-SbLog $ctx 'SwitchBambu uninstalled.'

# 4. Remove shortcuts and program files.
$startup = Get-SbStartupShortcutPath
if (Test-Path -LiteralPath $startup) { Remove-Item -LiteralPath $startup -Force }
if (Test-Path -LiteralPath $startMenu) { Remove-Item -LiteralPath $startMenu -Recurse -Force }
if (Test-Path -LiteralPath $installDir) { Remove-Item -LiteralPath $installDir -Recurse -Force }

if ($Unattended) { Write-Host 'SwitchBambu has been removed.'; exit }
$done = 'Bambu Studio works as before.'
if ($repaired) { $done = "$repaired $done" }
if ($others.Count) {
    $r = Show-SbDialog -Title $title -Icon info -Heading 'SwitchBambu has been removed' `
        -Text "$done Your other profiles and backups are still in $($ctx.StateDir)." -Primary 'Close' -Secondary 'Open that folder'
    if ($r.Choice -eq 'secondary') { Start-Process explorer.exe -ArgumentList "`"$($ctx.StateDir)`"" }
}
else {
    Show-SbMessage -Title $title -Heading 'SwitchBambu has been removed' -Text $done
}
