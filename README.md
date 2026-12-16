<p align="center">
  <img src="docs/images/hero-banner.jpg" alt="SwitchBambu: switch Bambu Studio between your Bambu accounts from the tray" width="100%">
</p>

<h1 align="center">SwitchBambu</h1>

<p align="center"><b>Never log out of Bambu Studio again.</b><br>
Switch Bambu Studio between your Bambu Lab accounts with one click from the Windows tray.</p>

---

Bambu Studio can only be logged in to one Bambu account at a time. If you have a printer at home on your own account and printers at work or school on another, you normally have to log out and log back in every time you switch.

SwitchBambu keeps a separate copy of Bambu Studio's settings for each account (we call them **profiles**, for example *Home* and *Work*). Right-click the tray icon, pick a profile, and Bambu Studio reopens already logged in to that account, with that account's printers and presets.

> **Unofficial tool, use at your own risk.** SwitchBambu is a free community project. It is not made, endorsed or supported by Bambu Lab, and it comes with no warranty. See the [disclaimer](#disclaimer).

## Contents

- [Is this safe?](#is-this-safe)
- [Install](#install)
- [First-time setup](#first-time-setup)
- [Everyday use](#everyday-use)
- [Updating](#updating)
- [Uninstall](#uninstall)
- [Troubleshooting and FAQ](#troubleshooting-and-faq)
- [For the curious: how it works](#for-the-curious-how-it-works)
- [Replacing the images and icons](#replacing-the-images-and-icons)
- [Disclaimer](#disclaimer)

## Is this safe?

Your Bambu Studio folder holds your login, so you should know exactly what touches it. Here's what SwitchBambu does:

- **It only renames folders on your own computer.** Switching profiles means renaming one folder out of the way and renaming another one into its place. Nothing is copied over anything, and a profile is only deleted when you choose **Delete** for it. Even then it goes to the Recycle Bin, so you can restore it.
- **It goes online only when you click Check for updates.** Then, and only then, it asks GitHub (this website) for the newest version, and downloads it if you click **Install update**. Nothing about you, your profiles or your Bambu account is sent. There is no automatic update check, no tracking and no telemetry, and it never reads or sends your password or login token. All the internet code is in one short file, [`SwitchBambu.Update.ps1`](SwitchBambu.Update.ps1).
- **It makes a backup with every switch.** Each time you switch, it zips the profile you switched away from (settings and login) into a backup folder, right after moving it aside. It keeps the 10 newest backups for each profile.
- **It won't touch files Bambu Studio is using.** If Bambu Studio is open, SwitchBambu asks before closing it. It closes it the normal way, so Studio can ask you to save your work. It never force-closes Studio.
- **It recovers from interruptions.** If your PC shuts off in the middle of a switch, SwitchBambu finishes or undoes that switch the next time it starts.
- **Every action is written to a log**, which you can open from the tray menu.

**Where your data lives** (nothing is ever stored in the download folder):

| What | Where |
|---|---|
| The active profile (what Bambu Studio uses) | `%APPDATA%\BambuStudio` |
| Your other profiles | `%APPDATA%\SwitchBambu\Profiles\BambuStudio\<name>` |
| Backups | `%APPDATA%\SwitchBambu\Backups\BambuStudio` |
| Log | `%APPDATA%\SwitchBambu\SwitchBambu.log` |
| The program itself | `%LOCALAPPDATA%\Programs\SwitchBambu` |

**Read it yourself.** SwitchBambu is a set of plain-text files, with no `.exe` and nothing hidden. You can open any of them in Notepad:

- [`SwitchBambu.Core.ps1`](SwitchBambu.Core.ps1) does all the file work. It's about 1,000 lines, and much of that is comments and explanations. Start here.
- [`SwitchBambu.ps1`](SwitchBambu.ps1) is the tray icon and its menu.
- [`SwitchBambu.Update.ps1`](SwitchBambu.Update.ps1) is **Check for updates**, the only part that uses the internet, and only when you click it.
- [`install.ps1`](install.ps1) and [`uninstall.ps1`](uninstall.ps1) are the installer and uninstaller.
- [`SwitchBambu.UI.ps1`](SwitchBambu.UI.ps1) and [`SwitchBambu.Theme.cs`](SwitchBambu.Theme.cs) only draw the dark windows and menu. They don't touch any files. The `.cs` file is C# source code, because Windows can only draw custom buttons and menus that way. Windows' built-in compiler turns it into code in memory each time SwitchBambu starts, so no program file is shipped or downloaded. If that ever fails, SwitchBambu uses plain Windows dialogs instead and keeps working.

## Install

You need Windows 10 or 11, and Bambu Studio installed and logged in to at least one account. You don't need admin rights.

> **Tested with:** Bambu Studio **02.09.02.65** on Windows 11, in December 2026. Other versions will probably work too, but haven't been checked. You can see your version in Bambu Studio's **Help** menu, under **About**.

**1. Download SwitchBambu.** On this GitHub page, click the green **Code** button, then **Download ZIP**.

<img src="docs/images/install-01-download-zip.jpg" alt="GitHub Code button with Download ZIP" width="700">

**2. Unblock the zip.** Windows marks downloaded files as "from the internet". Unblocking now prevents extra warnings later:
   1. Find `SwitchBambu-main.zip` in your **Downloads** folder.
   2. Right-click it and choose **Properties**.
   3. At the bottom of the **General** tab, tick **Unblock**, then click **OK**.

   If you don't see an Unblock box, the file is already fine.

<img src="docs/images/install-02-unblock-zip.png" alt="Zip file Properties dialog with Unblock ticked" width="400">

**3. Extract it.** Right-click the zip, choose **Extract All...**, then click **Extract**. A folder opens with the SwitchBambu files.

**4. Run the installer.** Double-click **`install.cmd`**.

<img src="docs/images/install-03-extract-and-run.jpg" alt="Extracted folder with install.cmd highlighted" width="700">

> **"Windows protected your PC"?** Windows shows this blue box for any script it doesn't recognise. Click **More info**, then **Run anyway**.
>
> <img src="docs/images/install-04-smartscreen.png" alt="Windows protected your PC dialog, More info, Run anyway" width="450">

> **Did a black window flash up?** The installer is a PowerShell script. `install.cmd` starts it with the option "ExecutionPolicy Bypass", because by default Windows doesn't run PowerShell scripts at all. This doesn't change any Windows setting, and it only applies to this one run. The black console window closes by itself.

**5. Click Install.** The SwitchBambu installer window opens. Leave **Start SwitchBambu with Windows** ticked if you want the tray icon to start automatically, then click **Install**. You can change this later from the tray menu.

<img src="docs/images/install-05-installer-window.png" alt="Installer window asking about starting with Windows" width="420">

**6. Click Finish.** SwitchBambu is now in your Start menu, and its icon appears in the tray next to the clock. If you don't see the icon, click the small **^** arrow. You can delete the downloaded zip and folder now.

<img src="docs/images/tray-icon.png" alt="SwitchBambu icon in the Windows tray" width="400">

## First-time setup

### 1. Name the account you're logged in to now

The first time SwitchBambu starts, a **Welcome to SwitchBambu** window asks you to name the account Bambu Studio is logged in to right now. Type something like **Home** and click **Save**.

This doesn't move or change anything. SwitchBambu just remembers which account this is.

<img src="docs/images/setup-01-welcome.png" alt="Welcome to SwitchBambu window, with Home typed as the profile name" width="420">

The SB icon in the tray is SwitchBambu. Hover over it to see which profile is active, for example **SwitchBambu: Home**. In its right-click menu, the active profile is the green row with a tick.

### 2. Add your second account

1. Right-click the tray icon and choose **New profile for another account...**.
2. Type a name, for example **Work**, and click **Create**.
3. When asked **Switch to 'Work' now?**, click **Switch now**.

<img src="docs/images/setup-03-new-profile.png" alt="New profile for another account, typing Work" width="420">

If Bambu Studio is open, SwitchBambu asks before closing it: click **Close & Switch**. If you have unsaved work, Studio asks you about it as usual.

<img src="docs/images/setup-04-close-studio-prompt.png" alt="SwitchBambu asking to close Bambu Studio" width="420">

Bambu Studio then opens as if it were freshly installed, logged out. Go through its short welcome screens, then **log in with your second account**. You only need to do this once. From now on, SwitchBambu remembers this login.

<img src="docs/images/setup-05-login-second-account.jpg" alt="Bambu Studio opening logged out, logging in to the second account" width="700">

> The new profile starts with Bambu Studio's default settings. Printers, presets and preferences from your other account aren't copied, because each account keeps its own.

### 3. Switch back

Right-click the tray icon and click **Home**. Bambu Studio closes, switches, and reopens logged in to your Home account.

<img src="docs/images/setup-06-switch-profile.png" alt="Tray menu with the mouse on Home" width="350">

You can add as many profiles as you like.

## Everyday use

**To switch quickly, left-click the tray icon.** A small list of your profiles opens, with the active one marked in green. Click another profile to switch to it.

While it switches, a small window above the tray shows its progress. The switch itself takes about a second; the window says when you can open Bambu Studio, and SwitchBambu finishes the backup in the background. When it's done, the window shows **Open Bambu Studio** and then disappears by itself.

**For everything else, right-click the tray icon** to see this menu:

<img src="docs/images/tray-menu.png" alt="The SwitchBambu tray menu" width="350">

| Menu item | What it does |
|---|---|
| **Your profiles** | The active one has a green dot and a tick. Click any other profile to switch to it: SwitchBambu closes Bambu Studio (after asking), switches, and reopens it. |
| **New profile for another account...** | Adds a profile for another Bambu account. |
| **Manage profiles** | One entry per profile, each with **Rename...**, **Colour**, **Restore a backup**, **Set as default** and **Delete...** (see below). |
| **Launch Bambu Studio** | Opens Bambu Studio with the active profile. |
| **More options** | Opens a small submenu with the items below. |
| &nbsp;&nbsp;**Back up current profile now** | Makes an extra backup zip of the active profile. |
| &nbsp;&nbsp;**Open backups folder** | Shows your backup zips. |
| &nbsp;&nbsp;**Open profiles folder** | Shows where your other profiles are kept. |
| &nbsp;&nbsp;**View log** | Opens the list of everything SwitchBambu has done. |
| &nbsp;&nbsp;**Check for updates...** | Asks GitHub whether there's a newer SwitchBambu, and installs it if you want. See [Updating](#updating). |
| &nbsp;&nbsp;**Start SwitchBambu with Windows** | Turns automatic start on or off. A tick means it's on. |
| **Quit SwitchBambu** | Closes the tray icon. Bambu Studio keeps working with whichever profile is active. |

### Manage profiles

- **Rename...** changes only the name. The account, printers and settings stay as they are, and the profile's backups are renamed with it. You can rename the active profile too, even with Bambu Studio open.
- **Colour** gives the profile its own colour. While it's active, the tray icon becomes a small badge with the profile's first letter in that colour, so you can see at a glance which account you're on. The profile's dot in the menu takes the colour too. **SB logo** goes back to the normal icon.
- **Restore a backup** lists the profile's backups, newest first. Pick one to put the profile back the way it was then: login, printers, presets and settings. SwitchBambu first backs up the profile as it is now, so you can undo a restore by restoring that newest backup. If the profile is the active one, Bambu Studio is closed first (after asking) and reopened afterwards.
- **Set as default** picks the profile SwitchBambu switches to when you sign in to Windows, for example **Work** on your work PC. It needs **Start SwitchBambu with Windows** to be on, and SwitchBambu offers to turn that on. If Bambu Studio is already open at sign-in, SwitchBambu leaves it alone. The default profile shows **Default** under its name in the menu.
- **Delete...** removes a profile, including its Bambu login, and optionally its backups. Everything goes to the Windows **Recycle Bin**, so you can restore it from there. You can't delete the active profile: switch to another one first.

You can open Bambu Studio any way you like: the Start menu, a desktop shortcut, or double-clicking a `.3mf` file. It always uses the active profile.

## Updating

1. Right-click the tray icon, choose **More options**, then **Check for updates...**.
2. SwitchBambu asks GitHub for the newest version. If you already have it, it says **You have the latest version**.
3. If there's a newer one, a window shows what's new. Click **Install update**. SwitchBambu downloads it from GitHub, checks it, and opens its installer.
4. In the installer, click **Update**. It closes the running SwitchBambu, replaces the program files and starts the new version.

SwitchBambu never checks by itself: only when you click **Check for updates...**.

Your profiles, backups, colours and default profile are kept. They're stored in `%APPDATA%\SwitchBambu`, which the installer doesn't touch. Bambu Studio's files aren't touched either.

**Updating by hand** works too, for example if you use a version from before 1.2.0, which has no **Check for updates**: download SwitchBambu again the same way as the first time (see [Install](#install), steps 1 to 3), then double-click **`install.cmd`**. The installer sees that SwitchBambu is already installed and offers **Update**.

## Uninstall

1. Optional: switch to the profile you want to keep using. That one stays as your normal Bambu Studio login.
2. Open the **Start** menu, find **SwitchBambu**, and click **Uninstall SwitchBambu**. You can also double-click `uninstall.cmd` in the downloaded folder.
3. Click **Uninstall**.

<img src="docs/images/uninstall-01-start-menu.png" alt="Start menu, SwitchBambu, Uninstall SwitchBambu" width="500">

Bambu Studio now works exactly like a normal single-account install, using the profile that was active.

**Your other profiles and backups are not deleted.** They stay in `%APPDATA%\SwitchBambu`, and the uninstaller offers to open that folder. Delete it yourself once you're sure you don't need them.

## Troubleshooting and FAQ

**I switched, but Bambu Studio is still logged in to the old account.**
Bambu Studio was probably still open during the switch. That can happen if it was started again right away, or if a second copy was running. Close Bambu Studio fully (check the tray for its icon too), then switch again from the SwitchBambu menu. If only the Home or MakerWorld pages show the old account, close Bambu Studio and delete the folder `%LOCALAPPDATA%\BambuStudio\WebView2Cache`. That folder is only a cache of those web pages, and Studio rebuilds it. If it keeps happening, check the log for errors (right-click the tray icon, **More options**, **View log**) and [open an issue](../../issues).

**A switch failed with "a file in it is open in another program".**
Windows won't rename a folder while a program has a file inside it open. SwitchBambu waits a few seconds and tries again, then stops without changing anything. Usually Bambu Studio was opened again during the switch, or another program (an antivirus, a backup or sync tool, or an Explorer window inside the folder) was using the folder. Close Bambu Studio, wait a moment, and switch again; restarting the PC also clears it. To see which program it is: press **Win+R**, type `resmon`, press Enter, open the **CPU** tab and type `BambuStudio` in the **Associated Handles** search box. Don't open Bambu Studio until the switch has worked; if it started with default settings in the meantime, use **Manage profiles**, the profile, **Restore a backup** to get them back.

**I opened Bambu Studio while SwitchBambu was switching.**
The switch itself takes about a second, so this rarely matters. If Studio was opened in that second, SwitchBambu stops and says so, and nothing is changed: close Studio and switch again. Once the progress window says you can open Bambu Studio, it's safe, even though the backup is still being made.

**The new profile asks me to log in every time.**
Make sure you finished logging in, then let Bambu Studio sync before closing it. SwitchBambu keeps whatever Bambu Studio saved when it closed.

**Bambu Studio was updated and something broke.**
SwitchBambu notices when Bambu Studio is updated and tells you once, with the version it was tested with. SwitchBambu is built to stop safely instead of guessing. If a switch fails, you get a message saying nothing was changed, with details in the log. To go back to an earlier state, use **Manage profiles**, the profile, then **Restore a backup**. Your last backups are in the backups folder: each zip is a copy of `%APPDATA%\BambuStudio` without the large folders Bambu Studio re-creates by itself (`plugins`, `log`, `cache` and `hms`). Please [open an issue](../../issues) and include the end of the log.

**Where are my profiles?**
The active one is always `%APPDATA%\BambuStudio`. The others are in `%APPDATA%\SwitchBambu\Profiles\BambuStudio`, one folder per profile. To get there, right-click the tray icon and choose **More options**, then **Open profiles folder**. You can also paste `%APPDATA%\SwitchBambu` into the Explorer address bar.

**Can I rename or delete a profile?**
Yes: right-click the tray icon, choose **Manage profiles**, then the profile. See [Manage profiles](#manage-profiles). A deleted profile is in the Recycle Bin. To get it back, restore it from there, then restart SwitchBambu.

**SwitchBambu said a switch was interrupted.**
This happens if Windows shut down in the middle of a switch. SwitchBambu checks the folders and finishes or undoes the switch automatically. If it can't tell what happened, it changes nothing and names the folders to check.

**Can I use two accounts at the same time?**
Not yet. Only one profile is active at a time.

**Does it work with Orca Slicer or the Bambu Studio beta?**
Not yet. Only the regular Bambu Studio is supported for now. Orca Slicer support is planned.

**Does it work on macOS or Linux?**
Not yet. SwitchBambu is Windows only for now.

**Do I need to keep SwitchBambu running?**
No. You only need it running to switch profiles. Bambu Studio always uses whichever profile was active last.

## For the curious: how it works

Bambu Studio keeps everything about your account in one folder: `%APPDATA%\BambuStudio`. That includes the login (`BambuNetworkEngine.conf`), settings (`BambuStudio.conf`), presets (`user\`) and the network plugin (`plugins\`).

SwitchBambu keeps one such folder per account. When you switch, it renames the active folder into its profiles folder and renames the chosen profile into `%APPDATA%\BambuStudio`. A small `SwitchBambu-profile.txt` file inside each folder records its name. Renaming changes no files, so the swap takes well under a second. Afterwards, SwitchBambu zips the profile it just moved aside into the backups folder. Bambu Studio never uses that folder, so it can already be open while the backup is made.

See [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) for what we checked in Bambu Studio's source code and why this switches the account.

Developers can run the tests, which use a temporary folder, never touch real data and don't use the internet:

```powershell
powershell -ExecutionPolicy Bypass -File tests\Core.Tests.ps1
powershell -ExecutionPolicy Bypass -File tests\Update.Tests.ps1
```

Add `-Online` to the second one to also ask GitHub for the newest release for real.

**Publishing an update:** raise `$SbVersion` in `SwitchBambu.Core.ps1`, add a matching section to `CHANGELOG.md`, push to `main`, then publish a GitHub release tagged with the same version (for example `v1.3.0`). **Check for updates** offers the newest release, and refuses a download whose version doesn't match its tag.

## Replacing the images and icons

- **README images:** every image is in [`docs/images/`](docs/images/). To replace one, save the new image under the same file name. [docs/images/README.md](docs/images/README.md) lists what each one should show.
- **Tray icons:** see [assets/icons/README.md](assets/icons/README.md). Replace `tray.ico` with your own, or add one icon per profile, such as `Work.ico`.

## Disclaimer

- **Unofficial.** SwitchBambu is an independent community tool. It is not made, endorsed or supported by Bambu Lab, and it is not affiliated with Bambu Lab in any way.
- **Use at your own risk.** SwitchBambu is provided "as is", without warranty of any kind, as the [MIT license](LICENSE) says. The authors are not responsible for lost settings, presets or logins, for problems with your Bambu account or printers, or for any other damage from using it.
- **Bambu Studio may change.** SwitchBambu works by swapping Bambu Studio's settings folder. It was tested with Bambu Studio 02.09.02.65. A later update could change how that folder works. SwitchBambu is built to stop safely when something looks wrong, but it can't promise to keep working with every future version.
- **Keep your own backup.** SwitchBambu makes a backup with every switch, but before you first use it, it's a good idea to copy `%APPDATA%\BambuStudio` somewhere safe yourself.
- **Don't ask Bambu Lab for help with it.** Bambu Lab support can't help with SwitchBambu. If something goes wrong, please [open an issue](../../issues) here instead.

## License

[MIT](LICENSE). Bambu Lab, Bambu Studio and Bambu Handy are trademarks of Bambu Lab. This project is not affiliated with Bambu Lab.
