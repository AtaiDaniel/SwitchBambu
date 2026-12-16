# Changelog

## 1.2.2 (2026-12-16)

- Fixed: after **Install update**, the installer window could stay invisible, so the update never finished.
  Updating from 1.2.1 with **Check for updates** works with this version.

## 1.2.1 (2026-12-16)

- Fixed: the **Check for updates** window closed by itself a moment after it opened. Other SwitchBambu windows could
  also close if opened while a "Switched" notice was still fading. If you have 1.2.0, update by hand once (download
  the zip and run `install.cmd`); from 1.2.1 on, **Check for updates** works.

## 1.2.0 (2026-12-16)

- **A progress window while switching.** A small window above the tray shows a spinner while SwitchBambu
  switches, says when it's safe to open Bambu Studio, and ends with an **Open Bambu Studio** button. The tray menu
  waits until the switch is finished.
- **Switching is quicker to finish.** The folders are swapped first (well under a second), and the profile you
  switched away from is backed up afterwards, while Bambu Studio can already be open. Before, the backup came
  first, and opening Bambu Studio during it made the switch fail.
- If a file in the profile is briefly in use (for example by an antivirus), SwitchBambu now waits a few seconds and
  tries again. If Bambu Studio is opened during a switch, the error says so.
- If the backup after a switch fails, the switch stays done and SwitchBambu says what went wrong.
- **Check for updates...** under More options asks GitHub for the newest release and, if you click
  **Install update**, downloads it, checks it and opens its installer. This is the only time SwitchBambu goes
  online, and only when you click it; nothing about you or your profiles is sent. All of it is in the new
  `SwitchBambu.Update.ps1`.
- The installer recognises an installed copy and offers **Update** (from your version to the new one), with
  "Start with Windows" kept as it was. README has a new **Updating** section.

## 1.1.0 (2026-12-14)

- **Manage profiles** in the tray menu, with these commands for each profile:
  - **Rename...**: renames the profile and its backups. The active profile can be renamed while Bambu Studio is open.
  - **Set as default**: SwitchBambu switches to this profile when it starts with Windows, unless Bambu Studio is
    already open.
  - **Delete...**: sends a parked profile, and optionally its backups, to the Recycle Bin. The active profile can't
    be deleted.
- **Restore a backup** under Manage profiles: puts a profile back the way it was in one of its backups. The current
  state is backed up first, and an interrupted restore is undone on the next start.
- **Colour** under Manage profiles: the tray icon becomes a badge with the profile's first letter in that colour.
- SwitchBambu notices when Bambu Studio is updated and says so once, with the version it was tested with.
- The default profile shows **Default** under its name in the menu.
- The name windows say that a profile name is only a label: you log in inside Bambu Studio, and SwitchBambu never
  asks for your password.
- The **Start with Windows** shortcut now passes `-AtSignIn`, so a default profile is only applied at sign-in, not
  every time SwitchBambu is started. Reinstall, or turn **Start with Windows** off and on, to update an existing shortcut.

## 1.0.0 (2026-12-14)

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
