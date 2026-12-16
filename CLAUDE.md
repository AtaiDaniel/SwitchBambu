# CLAUDE.md — Bambu Studio Account Switcher

## The problem

Bambu Studio (the PC slicer for Bambu Lab 3D printers) can only be logged in to **one Bambu account at a time**. Many people have printers on more than one account, most often a personal printer at home and printers on a company or lab account at work. Today their only options are:

- log out and log back in every time they switch, or
- give up on cloud printing for one account and print by USB / SD card.

Bambu has not added an account switcher, despite a long-running forum thread asking for it. Users have shared rough `.bat` scripts there that swap the settings folder, which shows the approach works and that people want it.

## The idea

Bambu Studio keeps its login and settings in its user data folder (on Windows, `%APPDATA%\BambuStudio`). If each account gets its own copy of that folder, switching accounts just means swapping which folder is active and restarting the app.

This project turns that trick into a **small, polished, trustworthy tool** with a **system tray icon** for switching between named profiles (e.g. "Home", "Work", "Lab") in one click.

## Who it's for

Regular Bambu Lab users, not developers. Assume the user is comfortable installing a slicer but has never opened PowerShell. Everything they need should be in the README, in plain language.

## Guiding principles

These matter more than any specific implementation detail.

1. **Easy to use.** Install in a few steps. Switching accounts should be a right-click and a click. The user should always be able to tell which profile is active.
2. **Trustworthy.** The tool handles login tokens, so users must be able to read and understand what it does before they run it.
   - Ship as a **readable script** (PowerShell is the intended choice: it ships with Windows and needs nothing installed). **No required `.exe`** and no compiled binaries in the repo.
   - **No network access, except "Check for updates" when the user clicks it.** Everything else only moves local folders. The update check talks only to GitHub over HTTPS, sends nothing about the user, never runs on its own (no startup check, no timer), and lives entirely in `SwitchBambu.Update.ps1` so it is easy to audit. (Decided December 2026, so updates can be installed from the app.)
   - Keep it small, well-commented and easy to audit. No downloaded dependencies.
   - Profile data (which contains login tokens) lives in the user's AppData, **never** inside the repo folder.
3. **Safe.** It must never lose a user's login, presets or settings.
   - Handle Bambu Studio already running: close it cleanly, and ask before closing if that could lose unsaved work.
   - Back up before changing any file, and recover gracefully if a swap was interrupted. (A switch only renames folders, which changes no file; the profile switched away from is backed up right after the swap, so opening Bambu Studio can't collide with a long backup. Restoring a backup, which does replace files, backs up first.)
   - Don't overwrite an existing profile by accident.
4. **Neat.** It should look and feel like a finished little product, not a forum snippet: the tray icon, the repo, and the README.

## Desired experience (not a spec)

Roughly, the user should be able to:

- See a tray icon that shows which profile is active.
- Right-click it to see their profiles, with the active one marked, and click another to switch (the tool closes Studio, swaps, and reopens it).
- Create a new profile, either from the current login or as a fresh one to log in to a different account.
- Launch Bambu Studio with the current profile, open the profiles folder, and optionally start the tool with Windows.
- Uninstall cleanly and get back to a normal single-account Bambu Studio.

Use your judgment on the exact menu, structure, file layout, naming, and how the tray is implemented. Feel free to improve on this list.

## Scope

- **Windows first.** macOS / Linux are out of scope for now, but don't make choices that rule them out later.
- **Orca Slicer support** (same folder-swap approach, its own data folder) is a nice-to-have if it fits cleanly.
- Only one account is active at a time. Running two accounts side by side is out of scope for v1.

## Things to verify, not assume

- Check what Bambu Studio actually stores and where, so that swapping the data folder really switches the account (e.g. whether the network plugin or anything else keeps login state outside that folder). Document what was found.
- Bambu Studio updates may change this. Make failures obvious and safe rather than silent.

## README requirements

The README is a core part of the project, not an afterthought. It should be **detailed but simple**, written for a non-technical Bambu user:

- What the tool does and why, in a couple of sentences, with a hero image.
- A short **"Is this safe?"** section: what the script touches, that it makes no network calls except the update check you click, where profiles are stored, and how to read the script yourself.
- **Step-by-step installation**, with nothing skipped (downloading, any PowerShell / execution-policy prompts explained in plain words, creating the shortcut or autostart).
- **First-time setup walkthrough**: saving your current account as a profile, adding a second account, switching between them. Use screenshots at each step.
- Everyday use.
- Uninstall and how to get back to normal.
- Troubleshooting / FAQ (e.g. "I switched but I'm still logged in to the old account", "Studio was updated and something broke", "Where are my profiles?").
- A clear note that this is an unofficial community tool, not affiliated with Bambu Lab.

## Images and visual placeholders

I want the repo to look neat, and I will replace the images myself later.

- Put all README images in one obvious folder (e.g. `docs/images/`).
- Create a **placeholder image for every screenshot or visual the README references**: a hero/banner, the tray icon, the tray menu, each setup step, etc. Simple blank or labeled placeholders are fine (e.g. a gray box with the image's name and intended size).
- Use clear, descriptive file names so it's obvious which real screenshot goes where.
- Keep it easy for me to swap them: same filename, drop in the real image, done. Add a short note (in the images folder or a contributing section) listing each placeholder and what it should show.
- Tray icons should also be easy to replace with my own artwork.

## Repo hygiene

- Include a license (MIT unless there's a reason otherwise), a `.gitignore`, and a short changelog.
- Make sure nothing that could hold account data can end up committed.
- Keep the code commented for readers who are auditing it, not just maintaining it.
