@echo off
rem Opens the SwitchBambu installer window (install.ps1).
rem "Bypass" lets Windows run this one script; it does not change any Windows setting.
rem "Hidden" keeps PowerShell's black console window out of the way.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0install.ps1"
