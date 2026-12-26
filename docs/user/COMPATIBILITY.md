<img align="right" src="../../media/edgefx-logo-colour.svg" width="40" height="40" alt="">

# Hardware and firmware compatibility

The **RadioMaster TX15** (480 × 320) is the only radio with recorded EdgeFX
bench tests, on EdgeTX 2.12.5 and 3.0.0 RC1. The [TX15 measurements](../../README.md#resource-usage)
cover specific workloads on earlier builds.
Check the radio's About screen to distinguish RC1 from other builds
reporting 3.0.0. Other color radios meeting the requirements below may
work, but their performance and LED layouts have not been verified.

| Feature | Requirements |
| --- | --- |
| Studio | EdgeTX color radio with native Lua LVGL support and enough free Lua memory |
| Screen | Color LCD, Lua widgets and a zone of at least 64 × 48 pixels for animation. Saving a selection requires a model filename and writable EdgeFX settings storage. |
| Radio RGB | Supported RGB LEDs and a compatible layout. Auto recognizes the TX15; other layouts need manual selection and verification. |
| Betaflight LED theme | Compatible radio, EdgeTX version, ExpressLRS receiver link and supported Betaflight build (see below). Radio RGB LEDs are not required. |

See the [Illustrated setup guide](../../setup/README.md) for setup and
troubleshooting. When available, Screen checks that `getAvailableMemory()`
reports at least 16 KiB before loading or initializing an effect. TX15 RC1
reports shared free heap. This threshold cannot guarantee that an effect will fit.

On TX15, all layouts use at most the two ten-LED rings. On RC1, manual
layouts also respect the decorative LED count reported by EdgeTX on other
radios. **First 20 LEDs** uses up to 20 positions. **Generic strip** scales
the pattern across up to 128. On older firmware the reported total may
include switch LEDs. Verify the decorative range before enabling a manual
layout. Ring order and orientation can differ even with the same count.

## Betaflight radios

The optional Studio action to apply a theme to Betaflight accepts the
following **29 EdgeTX radio IDs**. The minimum applies to EdgeTX 2.12.x.
EdgeTX 3.0.0, including RC1, is also accepted. This list is specific to
the Betaflight action. Verify the result on your own setup after a power cycle.

| Radios | Exact EdgeTX IDs | Minimum 2.12 version |
| --- | --- | --- |
| RadioMaster TX15, TX16S family and TX16S MK3 | `tx15`, `tx16s`, `tx16smk3` | 2.12.0 |
| RadioMaster GX15 | `gx15` | 2.12.3 |
| RadioMaster GX10 | `gx10` | 2.12.6 |
| Jumper T15, T15 Pro, T16 and T18 | `t15`, `t15pro`, `t16`, `t18` | 2.12.0 |
| Jumper T22 | `t22` | 2.12.2 |
| Jumper T15-H7 and T18-H7 | `t15h7`, `t18h7` | 2.12.5 |
| Flysky EL18, PA01 and PL18U | `el18`, `pa01`, `pl18u` | 2.12.0 |
| Flysky NB4+, NV14, PL18, PL18EV and ST16 **(external CRSF only)** | `nb4p`, `nv14`, `pl18`, `pl18ev`, `st16` | 2.12.0 |
| FrSky X10/X10S, Express variants and X12S | `x10`, `x10express`, `x12s` | 2.12.0 |
| HelloRadioSky V16 and FatFish F16 | `v16`, `f16` | 2.12.0 |
| HelloRadioSky V12 and iFlight Commando14 | `v12`, `c14` | 2.12.3 |
| HelloRadioSky V15 and SenduWing H17 | `v15`, `h17` | 2.12.5 |

Exactly one model module must use CRSF with an ExpressLRS receiver.
Use a compatible external module when the internal RF cannot do this.
See [EdgeTX's supported radio notes](https://edgetx.org/supportedradios/)
for module requirements. Check the [supported Betaflight builds](../../README.md#applying-rgb-led-theme-to-flight-controller-betaflight).

Use the Betaflight theme tool only on the bench, with your model disarmed
and props removed. Back up your configuration first. These supported radio
IDs have not all been physically tested.

[Back to EdgeFX](../../README.md)
