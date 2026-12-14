# Icons

| File | Used for |
|---|---|
| `app.ico` | Start menu and startup shortcuts. Replace it with your own `.ico` file under the same name. |
| `tray.ico` | The tray icon for every profile (16x16 and 32x32). Replace it with your own `.ico` under the same name. |
| `<ProfileName>.ico` *(optional)* | If present, the tray shows this icon while that profile is active, for example `Home.ico` or `Work.ico`. |

Both icons were made from `docs/images/app-icon.png`. If you delete `tray.ico` and add no per-profile icons,
SwitchBambu draws a coloured badge with the active profile's first letter instead, using a grey "?" when no profile is active.

If you change these after installing, run `install.cmd` again, or copy them into
`%LOCALAPPDATA%\Programs\SwitchBambu\assets\icons`. Then restart SwitchBambu.

Tips: tray icons look best at 16x16 and 32x32. Shortcut icons should also include 48x48 and 256x256.
