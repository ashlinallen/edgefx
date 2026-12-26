# <img align="right" src="media/edgefx-logo-colour.svg" width="40" height="40" alt=""> EdgeFX

**EdgeFX 1.0.0-alpha.1** · Pre-release

**[Download the official ZIP](https://github.com/ashlinallen/edgefx/releases/download/v1.0.0-alpha.1/EdgeFX-v1.0.0-alpha.1.zip)** · [Installation](INSTALL.md) · [Illustrated setup guide](setup/README.md)

EdgeFX is a tool for coordinating your EdgeTX Theme colors, radio lighting,
interactive screensavers, and Betaflight RGB.

Here’s **Digital Rain** on Screen and the stick rings, alongside the
**Matrix** palette.

| [RGB · 29 lighting options](docs/user/rgb/README.md)                                                       | [Screen · 43 screensavers](docs/user/screen/README.md)                                                        | [UI themes · 33 palettes](docs/user/themes/README.md)                                                            |
|:----------------------------------------------------------------------------------------------------------:|:-------------------------------------------------------------------------------------------------------------:|:----------------------------------------------------------------------------------------------------------------:|
| [![Green bands chasing around both TX15 stick rings](media/rgb/digital-rain.gif)](docs/user/rgb/README.md) | [![Green characters falling down the TX15 screen](media/screen/digital-rain.gif)](docs/user/screen/README.md) | [![Studio Home with green Matrix rings and Edit focused](media/themes/matrix.png)](docs/user/themes/README.md) |

Open a gallery to see the full range of effects and colors.

## Before you fly

All my testing has been against a RadioMaster TX15 on the bench. EdgeFX has seen
**no flight time**. This is alpha software and comes with **no warranty**.

- **Back up your radio storage and Betaflight configuration first.**
- Check your setup on the bench before flying.
- Fly in a safe area and build confidence gradually.
- **Seriously, you are an early alpha tester. Back your stuff up and fly somewhere safe.**

## Compatibility

EdgeFX is designed for color-screen EdgeTX radios with Lua LVGL and widget
support. Screensavers adapt to the available display area, but the **RadioMaster TX15**
is the only radio I've tested. Visual quality and performance on
other display resolutions have not been verified.

Radio lighting control requires supported RGB LEDs and a compatible LED layout
(Auto is currently TX15-only, but RGB LEDs on other radios may work with a
compatible manual layout). I will continue to expand radio compatibility as userbase expands.

### Applying RGB LED theme to Flight Controller (Betaflight)

Your radio needs an ExpressLRS receiver link through one CRSF module.
It accepts these exact Betaflight builds:

| Version           | Build                |
| ----------------- | -------------------- |
| 4.5.5             | `4adbd3e`            |
| 4.6.0 development | `63a22f4`, `1c7e3cb` |
| 2025.12.2         | `79065c9`            |

**Betaflight's LED Strip feature must be enabled, with the LED strip profile set to Status (not Race or Beacon).** Check the LEDs and configuration after a power cycle. Read the [bench instructions](setup/README.md#send-to-betaflight-optional) before using it.

## Get started

1. Use the **official ZIP** linked above. The [EdgeFX 1.0 Alpha 1 release](https://github.com/ashlinallen/edgefx/releases/tag/v1.0.0-alpha.1) lists its SHA-256 checksum. Don't use GitHub’s **Source code** archives.
2. Follow [Installation](INSTALL.md) for a new install or an upgrade. The ZIP includes a quick start in `README.md`.
3. Open the [Illustrated setup guide](setup/README.md) to choose a screensaver, set up lighting and check the result.

## Join the community

[**Join the EdgeFX Discord server**](https://discord.gg/cBH2NcKFt9) to get help with setup, share your radio's themes and lighting, report bugs, and suggest features. I'd love to hear about your experience with EdgeFX, especially if you're trying it on a radio other than the TX15.

## Resource usage

As a 20-year software engineer by trade, performance was a primary concern of mine. Benchmarking was performed at every step of the development process.

In short:
- The 28 active RGB patterns added **2.97–6.41 percentage points** of CPU. That is on-par (or better) than the RGB control scripts included with EdgeTX.
- At the default 20 Hz, the 43 tested effects added **2.17–30.22 percentage points** over a clear-only widget, with **27 of 43 effects** adding under 15 points in both tested stick-input conditions. That is comparable to other popular EdgeTX widgets, and significantly lower than some.

Below are the whole-radio readings and deltas. Your specific model, telemetry and other scripts can change the totals.

| Workload | Mean whole-radio CPU | Added CPU |
| --- | ---: | ---: |
| Empty fullscreen widget (Auto, observer active) | 24.49% | — |
| Clear-only fullscreen (Auto) | 29.66% | +5.17 pp vs. empty widget |
| Empty fullscreen widget (20 Hz, observer active) | 24.74% | — |
| Clear-only fullscreen (20 Hz) | 30.18% | +5.43 pp vs. empty widget |
| RGB test baseline before loading the engine | 34.03% | — |
| EdgeFX RGB idle (engine loaded, no pattern) | 36.00–37.00% | +1.97 to +2.97 pp |
| EdgeFX Solid RGB, neutral sticks | 37.00% | +2.97 pp |
| EdgeFX Pulse RGB, neutral sticks | 38.78% | +4.74 pp |
| Edge**TX** and TX15 RGB reference scripts `Bback`, `rainbw` and `prpl2` (neutral sticks) | 38.33–39.11% | +4.30 to +5.08 pp |
| EdgeFX active RGB patterns | 37.00–40.44% | +2.97 to +6.41 pp |
| EdgeFX Screen effects (Auto) | 31.67–59.89% | +2.00 to +30.22 pp |
| EdgeFX Screen effects (FPS: 20, default) | 32.33–60.33% | +2.17 to +30.22 pp |

See [Performance](PERFORMANCE.md) for more information about EdgeFX resource utilization and benchmarking.

## License

EdgeFX is licensed under the [GNU General Public License version 2 only](LICENSE)
(`GPL-2.0-only`). See [NOTICE](NOTICE) for attribution and third-party material.
