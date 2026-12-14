# Changelog

## 1.0.0 (unreleased)

First version, named SwitchBambu.

- Tray icon showing the active profile, with a right-click menu to switch.
- Profiles are swapped by renaming folders, with a backup before every switch.
- Bambu Studio is closed politely (never force-closed) and reopened after a switch.
- Interrupted switches are finished or undone on the next start.
- SB app and tray icons, and README screenshots.
- Dark SwitchBambu theme for every window and the tray menu: dark title bars, green primary buttons, rounded
  corners, and a menu with a green row for the active profile. Falls back to plain Windows dialogs if the
  theme can't load.
- Installer and uninstaller are now windows instead of a console; "Start with Windows" is a checkbox.
- Left-click the tray icon for a compact list of profiles to switch quickly. The right-click menu is shorter:
  backups, folders, the log and "Start with Windows" are under **More options**.
- Installer and uninstaller (no admin rights needed). Uninstalling keeps all profiles and backups.
- Backups skip Bambu Studio's downloaded printer error-code library (`hms`), so a switch takes about
  2 seconds instead of up to 40, during which the tray was unresponsive.
- An unfinished backup (`.zip.partial`, left if SwitchBambu is closed while zipping) is removed by the next backup.
- Tested on a real PC (Bambu Studio 02.09.02.65, Windows 11). What Studio stores outside its data folder is
  documented in docs/HOW-IT-WORKS.md.
