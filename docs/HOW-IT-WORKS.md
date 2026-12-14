# How SwitchBambu works, and why it switches the account

This page records what was checked in Bambu Studio's source code before
SwitchBambu was written, so you can verify it yourself. The checks were made on
14 December 2026 against [bambulab/BambuStudio](https://github.com/bambulab/BambuStudio)
at commit `211e4497`.

## Where Bambu Studio keeps your data

- **One data folder.** On Windows, the data folder is `wxStandardPaths::GetUserDataDir()`, which is
  `%APPDATA%\BambuStudio`. See `GUI_App::init_app_config` in
  [`src/slic3r/GUI/GUI_App.cpp`](https://github.com/bambulab/BambuStudio/blob/master/src/slic3r/GUI/GUI_App.cpp).
  Two things can change it: the `--datadir` command-line option, or a folder named `configuration` next to the program
  (portable mode). See [`src/BambuStudio.cpp`](https://github.com/bambulab/BambuStudio/blob/master/src/BambuStudio.cpp).
- **App settings** are in `BambuStudio.conf` in that folder (`AppConfig.cpp`).
- **Presets** are in `user\<your user id>\` in that folder.
- **The network plugin** (the closed-source part that talks to Bambu's cloud) is loaded from `plugins\` in that folder
  (`NetworkAgent.cpp`). Bambu Studio also gives the plugin the same data folder for its own config:
  `m_agent->set_config_dir(data_dir())` in `GUI_App.cpp`.
- **The login.** The plugin saves your cloud session (token, refresh token, user id, region) to
  `BambuNetworkEngine.conf` in the data folder. The file is encrypted with a fixed key built into the plugin, not with
  your Windows account. That means the file stays valid after it's moved or renamed on the same PC. Source:
  [danielwoz/BambuSlicerKeySaver](https://github.com/danielwoz/BambuSlicerKeySaver), `src/bambu_conf_decrypt.cpp`.
- **The "only one copy at a time" lock** is kept under `cache\` in the data folder.

The open-source part of Bambu Studio doesn't store login data in Windows Credential Manager or in the
registry. The plugin is closed source, so this can't be proven from the code. What we see in practice
matches it, though: replacing the data folder switches the account. That's how people have been doing it
by hand for years. See the [Bambu forum thread](https://forum.bambulab.com/t/multiple-account-logins-in-bambu-studio-and-bambu-handy/6119?page=4),
and the macOS tools [bamboo-switch](https://github.com/c0ryd/bamboo-switch) and
[multi-bam-boo](https://github.com/hacksr00t/multi-bam-boo).

## What we found on a real PC

Checked on 14 December 2026 with Bambu Studio 02.09.02.65 on Windows 11, by switching between two real accounts:

- **Windows Credential Manager:** no Bambu entries.
- **Registry:** there is no `HKCU\Software\Bambu*` key. The only Bambu entries are Start menu tiles and the `.3mf`
  file association, which hold no account data.
- **`%LOCALAPPDATA%\BambuStudio\WebView2Cache`:** this is the cache of the built-in web view that shows the
  login page, the Home page and MakerWorld. SwitchBambu does not switch it. It was empty until a new account was
  logged in. After that it held encrypted `bambulab.com` cookies (`token`, `refreshToken`) for the account that
  logged in last. Those cookies did **not** change which account Studio showed: after switching back, the Home
  page, printers, presets and recent files all belonged to the right account. Bambu Studio sets the web session
  from its own login in `BambuNetworkEngine.conf`.

  If a future Studio version starts trusting those cookies instead, you would see the web pages show the wrong
  account after a switch. If that happens, close Studio and delete `%LOCALAPPDATA%\BambuStudio\WebView2Cache`,
  which is only a cache, and please open an issue.

## Why rename instead of copy or `--datadir`

- **Renaming is all-or-nothing.** Renaming a folder on the same drive either fully happens or doesn't happen at all.
  It's instant, and it can't leave a half-copied folder behind. `System.IO.Directory.Move` also refuses to
  overwrite an existing folder.
- **Everything keeps working.** The active account always lives at the normal location, so the Start menu,
  desktop shortcuts and double-clicking `.3mf` files all use it. With `--datadir`, only the shortcuts
  SwitchBambu made would use the chosen account.

## If Bambu Studio changes

If a future version keeps login data somewhere else, a switch might not change the account. When a switch
goes wrong, SwitchBambu stops and says so, with details in the log. It never guesses. If you notice this,
please open an issue.
