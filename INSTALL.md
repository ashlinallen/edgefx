<img align="right" src="media/edgefx-logo-colour.svg" width="40" height="40" alt="">

# Install EdgeFX

## 1. Get the package and back up

Check [compatibility](docs/user/COMPATIBILITY.md) first.
[Download the official ZIP](https://github.com/ashlinallen/edgefx/releases/download/v1.0.0-alpha.1/EdgeFX-v1.0.0-alpha.1.zip)
from [EdgeFX 1.0 Alpha 1](https://github.com/ashlinallen/edgefx/releases/tag/v1.0.0-alpha.1).
Skip the **Source code** archives. Extract the ZIP on your computer.
It contains `README.md`, `LICENSE`, `NOTICE`, `SCRIPTS/`, `WIDGETS/` and
`IMAGES/edgefx/`. After installing, check for `1.0.0-alpha.1` in Studio Settings.

Keep the model disarmed. Connect the radio by USB and choose **USB Storage**,
or use a card reader with the radio off. Find the active storage containing
your radio's scripts, models and settings. This may be internal storage or
an SD card. If you're unsure which it is, stop before copying.

Back up the entire active storage to your computer, including models,
settings, calibration, scripts, profiles, artwork and themes.
**Upgrading?** Record each model's screen, effect name and widget settings.
Keep the previous package and its matching backup for rollback.

## 2. Copy the files

Merge **SCRIPTS**, **WIDGETS** and **IMAGES** into the root of
the active storage. Keep the existing folders and unrelated files. If your
computer offers to replace a whole folder, cancel and copy its contents
instead. Keep all the files from this build together.

Check these paths on the radio. There should be no extra ZIP folder or
second `SCRIPTS` folder in the path.

| Look for | What it contains |
| --- | --- |
| `/SCRIPTS/TOOLS/EdgeFX/` | Studio's `main.lua`, `logo.png`, `icons/`, `animations/` and supporting files |
| `/SCRIPTS/RGBLED/edgefx.lua` | Lighting script |
| `/SCRIPTS/edgefxtime.lua` | Shared timing code |
| `/SCRIPTS/EdgeFXScreen/` | Screen's `main.lua`, `options.lua`, `selection.lua`, `effects/` and supporting files |
| `/WIDGETS/EdgeFX/main.lua` | Widget entry |
| `/IMAGES/edgefx/` | 15 PNG designs for Logo Bounce |

Keep your own artwork and the `THEMES` folder intact. Keep the README
and license files on your computer.

On upgrade, replace only known EdgeFX files. Back up and remove only matching
`.luac` files beside updated scripts. Keep `settings-v2.cfg`, `profile*.cfg`,
`pick-*.cfg`, `theme.cfg` and backups under `/SCRIPTS/TOOLS/EdgeFX/`.
Leave any older settings folders in place. Check the arm condition, lighting
and screen choice on each model. Never rename settings to convert formats.

## 3. Restart and set up EdgeFX

Safely eject the storage and disconnect USB, or reinsert the card with the
radio off. Turn the radio off and back on. Check for **EdgeFX Studio** in
**Radio Settings → Apps** or **Tools** and **EdgeFX Screen** in the widget selector.

**[Illustrated setup guide](setup/README.md)**

Already set up? Keep the widget, check its options and run **4) Check setup**.
If you previously chose an effect in Widget settings, [save it once per model](setup/README.md#choose-a-screensaver).
If something looks wrong, [check the installation](setup/README.md#troubleshooting)
before resetting anything. To go back, preserve your current files and restore
your previous package and matching storage backup together.

[Back to EdgeFX](README.md)
