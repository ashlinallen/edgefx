<img align="right" src="media/edgefx-logo-colour.svg" width="40" height="40" alt="">

# EdgeFX performance

EdgeFX is designed to keep decorative lighting and screen effects lightweight.

**Tested radio:** RadioMaster TX15 · EdgeTX 3.0.0 RC1 · December 24–25, 2026

## At a glance

- **RGB:** Active LED patterns added **2.97–6.41 percentage points** of CPU
  above the RGB test baseline, including the resident EdgeFX RGB engine.
- **Screen:** The default 20 Hz setting added **2.17–30.22 points** over a clear-only widget.
  **27 of 43 screensavers** added less than 15 points with both neutral and
  moving sticks.
- **Screen in Auto** added **2.00–30.22 points** over its own clear-only control.
- **Screen + RGB in Auto** averaged **35.57%** whole-radio CPU in the lighter
  example and **63.40%** in the heavier one.

![In the fullscreen tests, added CPU ranged from 2.97–6.41 points for RGB including its engine and 2.17–30.22 for Screen at fixed 20 Hz. Flying Copters with Solid averaged 35.57% CPU and peaked at 37%. Orrery with Electric Aura averaged 63.40% and peaked at 66%.](media/tx15-performance.png)

## Understanding the numbers

**Whole-radio CPU** is the total CPU usage reported by EdgeTX. **Added CPU**
is the difference, in percentage points (pp), between a workload and its
matching control. For example, Solid at 37.00% with neutral sticks added
2.97 pp over the 34.03% opening reading.
Screen uses the surrounding clear-only windows as its reference. RGB uses
the baseline before its engine was loaded.

**Free heap** is the lowest sampled amount of memory available from the
shared EdgeTX heap during the measurement. Native code and other scripts
also use that space. These figures cannot tell you how much memory a
single effect needs.

The Screen tests used a 480 × 320 fullscreen widget at 100% Speed with
the Monitor overlay off. The controls below include measurement overhead, which would be
absent in real-world use.

| Reference workload | Mean whole-radio CPU |
| --- | ---: |
| Empty fullscreen widget, Auto | 24.49% |
| Clear-only fullscreen widget, Auto | 29.66% |
| Empty fullscreen widget, fixed 20 Hz | 24.74% |
| Clear-only fullscreen widget, fixed 20 Hz | 30.18% |
| RGB test baseline before loading the RGB engine | 34.03% |
| Idle EdgeFX RGB engine | 36.00–37.00% |

## Screensavers (Screen)

| Effect | Added CPU (pp), neutral / moving | Mean radio CPU, neutral / moving | Peak CPU | Lowest free heap |
| --- | ---: | ---: | ---: | ---: |
| Logo Bounce | +2.17 / +2.17 | 32.33% / 32.33% | 33% | 3.18 MiB |
| Flying Copters | +2.78 / +3.00 | 33.11% / 33.33% | 35% | 3.18 MiB |
| Circuitry | +4.34 / +4.78 | 34.67% / 35.11% | 36% | 3.18 MiB |
| Truchet | +5.00 / +5.34 | 35.33% / 35.67% | 36% | 3.19 MiB |
| Starfield | +5.89 / +6.00 | 36.22% / 36.33% | 37% | 3.20 MiB |
| Dot Tunnel | +6.50 / +6.50 | 36.44% / 36.44% | 38% | 3.20 MiB |
| Hyperspace | +6.67 / +6.56 | 37.00% / 36.89% | 37% | 3.20 MiB |
| Triad | +6.50 / +6.84 | 36.44% / 36.78% | 38% | 3.17 MiB |
| Kaleidoscope | +7.45 / +7.67 | 37.78% / 38.00% | 39% | 3.20 MiB |
| Double Helix | +7.39 / +7.72 | 37.33% / 37.67% | 38% | 3.20 MiB |
| Field | +8.00 / +7.56 | 38.33% / 37.89% | 39% | 3.20 MiB |
| Phosphor | +8.34 / +5.11 | 38.67% / 35.44% | 39% | 3.18 MiB |
| Pulsar Waveforms | +7.89 / +8.56 | 38.00% / 38.67% | 39% | 3.19 MiB |
| Vector Balls | +8.61 / +8.61 | 38.56% / 38.55% | 39% | 3.20 MiB |
| Pursuit Curves | +8.67 / +8.67 | 39.00% / 39.00% | 41% | 3.19 MiB |
| Hypotrochoid | +8.72 / +8.84 | 38.67% / 38.78% | 40% | 3.18 MiB |
| Pendulum Wave | +8.89 / +8.89 | 39.00% / 39.00% | 39% | 3.20 MiB |
| Wormhole | +8.78 / +9.00 | 39.11% / 39.33% | 40% | 3.20 MiB |
| Noids | +8.78 / +10.00 | 39.11% / 40.33% | 41% | 3.17 MiB |
| Tide | +10.50 / +10.50 | 40.67% / 40.67% | 41% | 3.18 MiB |
| Angel | +10.34 / +11.00 | 40.67% / 41.33% | 45% | 3.19 MiB |
| Photon Billiards | +11.00 / +11.11 | 41.33% / 41.44% | 42% | 3.20 MiB |
| Phase Portrait | +10.05 / +11.50 | 40.22% / 41.67% | 42% | 3.19 MiB |
| Digital Rain | +11.23 / +11.56 | 41.56% / 41.89% | 43% | 3.19 MiB |
| Mystify | +11.67 / +12.00 | 42.00% / 42.33% | 46% | 3.20 MiB |
| Wave Lattice | +12.11 / +11.89 | 42.44% / 42.22% | 43% | 3.20 MiB |
| Sonar | +14.00 / +13.56 | 44.11% / 43.67% | 45% | 3.20 MiB |
| Stage Wash | +15.00 / +14.56 | 45.11% / 44.67% | 50% | 3.19 MiB |
| Snow | +14.50 / +15.06 | 44.67% / 45.22% | 46% | 3.19 MiB |
| Modular String Art | +15.61 / +15.83 | 45.56% / 45.78% | 47% | 3.20 MiB |
| Attractor | +15.72 / +15.94 | 45.89% / 46.11% | 47% | 3.17 MiB |
| Op Art | +16.33 / +16.11 | 46.44% / 46.22% | 48% | 3.20 MiB |
| Doyle Spiral | +16.45 / +15.22 | 46.78% / 45.55% | 49% | 3.19 MiB |
| Sacred Geometry | +16.11 / +16.67 | 46.44% / 47.00% | 47% | 3.20 MiB |
| Saturn | +16.72 / +16.72 | 46.67% / 46.67% | 48% | 3.17 MiB |
| Lissajous | +16.83 / +16.39 | 46.78% / 46.33% | 47% | 3.19 MiB |
| Parallax Strata | +17.22 / +18.11 | 47.33% / 48.22% | 49% | 3.20 MiB |
| Arc Gap | +16.05 / +18.95 | 46.22% / 49.11% | 50% | 3.19 MiB |
| Waterfall | +13.22 / +20.78 | 43.33% / 50.89% | 52% | 3.17 MiB |
| Rain | +20.83 / +21.61 | 51.00% / 51.78% | 55% | 3.19 MiB |
| Drip | +21.67 / +21.11 | 51.78% / 51.22% | 54% | 3.19 MiB |
| Cybernetic Iris | +21.72 / +21.83 | 51.67% / 51.78% | 52% | 3.20 MiB |
| Orrery | +26.78 / +30.22 | 56.89% / 60.33% | 63% | 3.19 MiB |

## RGB lighting

Added CPU includes the resident EdgeFX RGB engine and active effect, relative
to the 34.03% RGB test baseline before loading the engine. The idle engine
accounted for about 1.97–2.97 points by this measure. The benchmark has
measurement overhead and uses the effect engine rather than isolating the
complete production background script.  Against the idle engine with matching
stick input, the 28 active patterns added **0.53–3.94 pp**.

| Effect        | Added CPU incl. engine (pp), neutral / moving | Mean radio CPU, neutral / moving | Peak CPU | Lowest free heap |
| ------------- | ---------------------------------------------:| --------------------------------:| --------:| --------------------:|
| Off | +2.30 / +2.74 | 36.33% / 36.78% | 37% | 3.11 MiB |
| Solid | +2.97 / +4.97 | 37.00% / 39.00% | 39% | 3.12 MiB |
| Thrust | +3.97 / +5.19 | 38.00% / 39.22% | 40% | 3.11 MiB |
| Police | +4.85 / +5.30 | 38.89% / 39.33% | 40% | 3.11 MiB |
| Pulse | +4.74 / +5.30 | 38.78% / 39.33% | 40% | 3.11 MiB |
| Ornaments | +4.63 / +5.41 | 38.67% / 39.44% | 40% | 3.11 MiB |
| Sparkle | +4.41 / +5.41 | 38.44% / 39.44% | 40% | 3.11 MiB |
| Chase | +4.85 / +5.74 | 38.89% / 39.78% | 40% | 3.11 MiB |
| Sync | +4.97 / +5.74 | 39.00% / 39.78% | 40% | 3.11 MiB |
| Warp | +4.97 / +5.74 | 39.00% / 39.78% | 40% | 3.11 MiB |
| Runner | +4.30 / +5.85 | 38.33% / 39.89% | 40% | 3.11 MiB |
| Breathe | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Comet | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Command | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Corona | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Eclipse | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Fusion | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Monoeye | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Orbit | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Radar | +4.97 / +5.97 | 39.00% / 40.00% | 40% | 3.11 MiB |
| Angel | +5.08 / +5.97 | 39.11% / 40.00% | 40% | 3.11 MiB |
| Ember | +4.97 / +6.08 | 39.00% / 40.11% | 41% | 3.11 MiB |
| Aurora | +4.97 / +6.19 | 39.00% / 40.22% | 41% | 3.11 MiB |
| Digital Rain | +4.97 / +6.19 | 39.00% / 40.22% | 41% | 3.11 MiB |
| Prism | +5.74 / +6.19 | 39.78% / 40.22% | 41% | 3.10 MiB |
| Rainbow | +5.30 / +6.19 | 39.33% / 40.22% | 41% | 3.10 MiB |
| Wave | +5.19 / +6.19 | 39.22% / 40.22% | 41% | 3.11 MiB |
| Caustic | +5.97 / +6.30 | 40.00% / 40.33% | 41% | 3.11 MiB |
| Electric Aura | +5.97 / +6.41 | 40.00% / 40.44% | 41% | 3.11 MiB |

## Using Screen and RGB simultaneously

| Screen + RGB           | Screen (RGB idle) | Screen + RGB | Added RGB CPU | Peak CPU |
| ---------------------- | -----------------:| ------------:| -------------:| --------:|
| Flying Copters + Solid | 33.62% | **35.57%** | +1.95 pp | 37% |
| Orrery + Electric Aura | 58.62% | **63.40%** | +4.78 pp | 66% |

With Screen in Auto, turning on RGB added **1.95 pp** for Flying Copters
and **4.78 pp** for Orrery over the same scene with RGB idle.

If the radio feels sluggish at 20 Hz, lower **FPS** in the Screen widget settings.

## RGB reference scripts

These are benchmarks of the built-in EdgeTX RGB ring control scripts
[Bback](https://github.com/EdgeTX/edgetx-sdcard/blob/v2.12.0/sdcard/bw128x64/SCRIPTS/RGBLED/Bback.lua)
and [rainbw](https://github.com/EdgeTX/edgetx-sdcard/blob/v2.12.0/sdcard/bw128x64/SCRIPTS/RGBLED/rainbw.lua),
for comparison to EdgeFX's RGB control scripts. The results show a
comparable resource impact. The TX15 SD card also includes `prpl2`.

| Script       | Neutral sticks | Moving sticks | Added CPU (pp), neutral / moving | Peak CPU |
| ------------ | --------------:| -------------:| --------------------------------:| --------:|
| `Bback` | 39.00% | 39.00% | +4.97 / +4.97 | 39% |
| `rainbw` | 39.11% | 39.00% | +5.08 / +4.97 | 40% |
| `prpl2` | 38.33% | 40.00% | +4.30 / +5.97 | 40% |

## Other popular EdgeTX widgets

For the purposes of comparison, I benchmarked the performance of several popular EdgeTX widgets separately on the TX15 with live Betaflight/ExpressLRS telemetry on EdgeTX `3.0.0.1rc1`.
Each widget had its own empty page for measurement.

| Widget                                                                                    | Empty page mean / peak | Widget mean / peak | Added CPU |
| ----------------------------------------------------------------------------------------- | ----------------------:| ------------------:| ---------:|
| [GPS Widget (no GPS fix)](https://github.com/moschotto/OpenTX_GPS_Telemetry)              | 35.62% / 39%           | 64.15% / 67%       | +28.54 pp |
| [ExpressLRS Telemetry Widget (fullscreen)](https://github.com/ExpressLRS/ElrsTelemWidget) | 43.82% / 61%           | 73.95% / 76%       | +30.13 pp |
| [EdgeDeck (fullscreen FLY)](https://github.com/ehpankaj/EdgeDeck)                         | 44.95% / 75%           | 99.51% / 100%      | +54.56 pp |

Figures are whole-radio CPU. Added CPU is in percentage points (pp) over
each widget's empty-page control. For example, EdgeDeck hit 100% CPU in 77 of 78 samples.

As you can see, EdgeFX has a comparable or lower resource footprint than many popular EdgeTX widgets.

[Back to EdgeFX](README.md)
