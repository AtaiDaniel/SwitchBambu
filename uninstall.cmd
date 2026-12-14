@echo off
rem Opens the SwitchBambu uninstaller window (uninstall.ps1).
rem "Bypass" only applies to this one run. "Hidden" hides the console window.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0uninstall.ps1"
