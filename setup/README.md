<img align="right" src="../media/edgefx-logo-colour.svg" width="40" height="40" alt="">

# Illustrated setup guide

[Install EdgeFX](../INSTALL.md) first. Choose the model you want to set up,
back it up and keep it disarmed on the bench.

Use the touchscreen or your radio’s navigation controls. In this guide,
**ENTER** means select or press the wheel, and **RTN** means Back or Exit.
If you scanned the code in Studio, choose **Close**. Press **RTN** twice
to return to Studio Home, then once more to exit. Save any changes you
want to keep. Then, resume this guide:

## 1. Create the screen in EdgeTX

From the main view, open **UI Setup** or **Screen Settings**. On a
touchscreen, tap the EdgeTX logo to find this menu. Choose the **+** tab,
then **Add Screen**. If you already have an EdgeFX screen, open its
numbered tab instead.

Select the picture beside **Layout** and choose **Full screen**. This gives
the widget one zone covering the whole display.

![Full screen selected in the layout menu for Screen 2](images/layout.png)

Turn off **Top bar**, **Flight mode**, **Sliders**, **Trims** and **Mirror**
on this screen. All five switches should point left.

![Screen 2 with a single zone and all five switches off](images/screen-settings.png)

Choose **Setup widgets** or select the empty zone, then pick "EdgeFX Screen" from the list of widgets.

![EdgeFX Screen highlighted in the Select widget menu](images/widget.png)

Leave **Sync screensaver theme** on to use the normal LED colors when
EdgeFX RGB is running. Choose **Off** for the effect's own colors.
Leave **FPS** at **20** to start.

If you see numbers instead of labels, **Sync screensaver theme** uses
1 for On and 2 for Off. **FPS** values 0–4 mean Auto, 20, 10, 6.7 and 5
respectively. **Stick tracking** uses 0 for Off, 1 for Subtle and 2 for Direct.

![New widget with sync On, FPS 20, Speed 100, Sleep 60, Direct tracking and strength 100](images/screen-sync.png)

Press **RTN** until you're back on the main view. Let EdgeTX save the
model so Studio can find the widget.

### Choose a screensaver

Select the EdgeFX screen you created. **Press and hold the widget**, then
tap **Full screen** to open the picker. The same menu lets you revisit
**Widget settings**.

![Long press menu over Starfield with Full screen and Widget settings](images/widget-menu.png)

Scroll to preview effects. New models start on **Random**.
To try the example shown here, scroll to **Starfield**.
Check the name at the bottom, then press **ENTER** to save
for this model or **RTN** to cancel. If saving fails, the picker stays
open. Check storage before trying again.

Saving **Random** keeps random selection. A fixed choice follows the model
filename. A copy with a new filename starts with its own selection.

![Starfield in the fullscreen picker with the wheel, ENTER and RTN controls](images/picker.png)

## 2. Set up Radio integration in Studio

If you're setting up lighting, check **Model Settings → Special Functions**
and **Radio Settings → Global Functions** for competing RGB scripts first. Disable
competing scripts and keep only one enabled **edgefx** assignment.

In **Radio Settings**, open **Apps** or **Tools** and choose **EdgeFX Studio**.
Use the **SYS** key if available, or open **Radio Settings** from the
EdgeTX menu.

![Studio Home with Normal selected, Edit between the rings and the gear at bottom left](images/home.png)

Normal lighting, event cues, menu sync and the four custom profiles are
shared across models. Check the arm condition, widget and setup entries
on each model.

For everyday lighting, choose **Normal → Edit**. Tap **Preset** to try
a different look or keep **Bioluminescence**. Scroll to preview,
then press **ENTER** to choose or **RTN** to cancel. Press **RTN** to return.
The preview works before you set up the lighting script.

### Preview and save lighting

On Home, tap a moment to play it on the LEDs. Use the navigation controls to move focus
without starting playback. **Edit** opens the selected moment. Use **Events**
for all 19 cues and states. An enabled event can play while armed.

After changing Normal colors, motion or brightness, choose **Save custom
profile** to store the look immediately in one of four slots. Find it under
**Preset**. **Discard** leaves stored profiles intact. To make the draft
your everyday lighting, [save on exit](#save-and-exit).

### Check the arm switch

Open **Events** and scroll down to **Arm / disarm**. Set **Arm condition**
to the switch position that means armed for this model. The example shows
**SE down**. Use your own switch and position. With the model disarmed,
check that the line below reads **Disarmed**. This reports the radio’s
switch state only.

Studio has eight arm slots. Clearing a condition still uses a slot.
**No free model slots** leaves the previous condition or default in effect.
Cancel **Replace old arm setting?** to keep a setting shared with other
models. Verify the selected switch before adding the automatic screen rule.

![Arm condition set to SE down with the model switch reporting Disarmed](images/arm.png)

Press **RTN** to return to Home. If you changed the arm condition, press
**RTN** again, choose **Save** and reopen Studio before either setup action.

Tap the gear at bottom left for **Settings**. Under **LED Settings**,
check **LED layout**. Use automatic detection if you have a
[compatible radio](../docs/user/COMPATIBILITY.md). Otherwise select a
manual layout that matches your LEDs. Check **Max Brightness** if the
lights are dim. **Color intensity** starts at **Vivid**. An upgrade
keeps your saved curve. Press **RTN** to return to Settings.

Open **Radio integration**. **1) User setup steps** shows a QR code and
the address of this guide. Choose **Close** to return.

### Match the radio colors (optional)

Turn on **EdgeTX theme sync** to preview the normal palette on the radio's
menus. After an upgrade, if sync was already on, turn it off and back on
and save at the end. No theme export or activation is needed. This switch
is independent of **Sync screensaver theme** in the widget. Keep the
**edgefx** RGB script enabled for startup menu colors and Screen color
sharing, even when the layout has no LEDs.

![Radio integration with EdgeTX theme sync enabled and the four setup buttons](images/radio-integration.png)

If **Theme preview unavailable** appears, press **OK** or **RTN**.
You can still finish setup and save. Check the colors after restarting.

![Theme preview unavailable because shared memory is in use](images/preview-unavailable.png)

### 2) Set up EdgeFX RGB

In **Radio integration**, press **2) Set up EdgeFX RGB**. Review the free
Special Function slot Studio proposes, then choose **Add** or **Cancel**.

![RGB set up offering to add SF64 with Cancel selected](images/rgb-action.png)

**Add changes the current model immediately**, for both setup buttons.
**Discard** only cancels changes to the Studio draft. **Already set up**
means the matching entries were found and left alone. Slot numbers vary
by model. Note yours before pressing **OK**.

![RGB set up confirming SF64 and reminding you to exit and save](images/rgb-result.png)

### 3) Set up EdgeFX Screen

Press **3) Set up EdgeFX Screen**. Wait for **Checking saved screens...**.
Studio finds the screen automatically.

Check the screen number, arm condition and proposed slots. Make sure other
scripts don't use the proposed logical switch. Choose **Add** to switch
to that screen after 20 seconds of inactivity while disarmed.

![Idle screen setup proposing L64 and SF63 for Screen 2 with SE down as the arm condition](images/idle-action.png)

Check the result and press **OK**.

![Idle screen set up confirming the new logical switch and Special Function](images/idle-result.png)

### Save and exit

Press **RTN** twice to return from Radio integration to Home, then **RTN**
once more. Choose **Save** on **Exit Studio?** to keep the new colors and
settings. **Keep editing** returns to Home. With no draft changes, Studio
skips this question.

![Exit Studio with Keep editing selected beside Discard and Save](images/save.png)

## 3. Restart if prompted

If you added RGB, acknowledge **Restart required** and turn the radio off
and back on once to start the script. Screen setup and later palette edits
alone need no restart.

![Restart required after adding RGB](images/restart.png)

## Check the result

Reopen **EdgeFX Studio → Settings → Radio integration → 4) Check setup**.
Look for **Setup complete!** or review the issues at the top. Select a row
with an arrow to open the relevant settings. **Review** flags a possible
conflict. **?** means Studio couldn't verify that item.

The report checks both features. If you skipped RGB or automatic screen
switching, a prompt to add the missing function or idle rule is expected.
You can leave it out, if you don't want that feature.
Review any conflicts with existing entries.

![Check setup showing the saved widget on Screen 2, both functions, the idle rule and a simulator LED warning](images/check-setup.png)

In this example, the check reports **No LEDs in this layout**. On a radio, check
**LED Settings → LED layout** if you see this warning. Example troubleshooting process:

| EdgeTX menu | Example | What to look for |
| --- | --- | --- |
| Model Settings → Special Functions | SF64 | **ON → RGB leds → edgefx**, enabled, Repeat **On** |
| Model Settings → Logical Switches | L64 | **AND** of **!Act** and the inverse of the arm condition, delay **20 s** |
| Model Settings → Special Functions | SF63 | **L64 → Set Main Screen → 2**, enabled, Repeat **1x** |

To inspect the entries: Exit Studio; Open **Model Settings → Special Functions**.
Select the lighting row and choose **Edit** to see
the values. Studio calls this function **RGB Led**.

![SF64 with Trigger ON, Function RGB leds, Value edgefx, Repeat On and Enable on](images/rgb-function.png)

## Send to Betaflight (optional)

If you'd like, you can send your RGB palette to a connected model running Betaflight.

It is recommended that you only engage this feature on the bench with props off. Use in the field is at your own risk.

Check the [radio and module requirements](../docs/user/COMPATIBILITY.md#betaflight-radios)
and [exact Betaflight builds](../README.md#applying-rgb-led-theme-to-flight-controller-betaflight).
Read all three steps and the recovery guidance below before continuing.

1. Back up the flight controller configuration. Remove the propellers and keep the model disarmed.
   Check that **LED Strip** is enabled with an existing **Status** layout and decorative LEDs. The
   feature only works with a CRSF module and an ExpressLRS receiver.
2. Finish any pending edits, close Configurator and other clients,
   disconnect USB and power the flight controller off and back on.
3. Review **Normal → Edit** in Studio. Return to Home and choose **Send to
   Betaflight**.

![Betaflight pre-flight confirmation with Cancel selected and Apply on the right](images/betaflight.png)

**Apply** starts **Check → Send → Save**. If changes are needed, Betaflight
saves pending settings without another prompt. Stay on this screen
until the result appears. **Applied RGB to Flight Controller**
confirms acknowledgment and live readback. Then
power-cycle the controller and check the LEDs and layout in
Configurator. Save the radio draft separately.

If interrupted, don't send again. Power-cycle the flight controller on the
bench and inspect the settings read-only in Configurator before making
further changes. Studio locks further writes after an uncertain transfer.
**Save outcome unknown** means Studio could not confirm the save. Check the
LED layout and other settings against your backup before considering another transfer.

## Troubleshooting

**No saved EdgeFX widget found** — If you just added it, let EdgeTX save
the model and try again. Otherwise [create the screen](#1-create-the-screen-in-edgetx).

![Setup stopped because Studio found no saved EdgeFX widget](images/screen-missing.png)

**Multiple EdgeFX widgets** — Keep the one on your chosen screen. Remove
the extra widgets, including any in the top bar. Let EdgeTX save and run
setup again. You can keep the extra screens themselves.

![Setup stopped because both Screens 2 and 3 have an EdgeFX widget](images/screen-duplicates.png)

| Problem | What to check |
| --- | --- |
| Studio, Screen or an effect is missing | Check the [installed paths](../INSTALL.md#2-copy-the-files). Restore missing or empty files from the same ZIP and restart. Open Screen fullscreen for error details. |
| No RGB lighting | Restart once after adding RGB. Check the enabled **edgefx** function, competing scripts, LED layout and brightness. **Restart needed** only tracks the current Studio session. |
| Wrong screen or no automatic switch | Check the saved widget and all five layout switches. After moving a widget or changing the arm condition, review the existing rule and screen function. They don't follow changes automatically. |
| Setup stopped or a slot is in use | Inspect the named entries before retrying. To undo setup, remove only the functions you added, then clear the logical switch only if nothing else uses it. |
| Colors don't match | Check the two sync switches separately. Keep EdgeFX RGB running for Screen colors. Without the widget, try changing pages at startup. The Quick Menu keeps its own colors. |
| Screen plays Random | Check the saved model and effect file. Restore a missing effect and restart before saving a replacement. |
| Picker reports Save uncertain | Keep the model’s `pick-*.cfg` and `.cfg.bak` together. Check storage and reload Lua before retrying. |
| Studio read error, Save failed or Save uncertain | Preserve the files and backups in `/SCRIPTS/TOOLS/EdgeFX/`. Check storage before retrying. Reopen Studio and verify the saved settings and arm condition. See [Installation](../INSTALL.md). |
| Radio feels sluggish | Lower widget **FPS** to **10**, **6.7** or **5**. **Auto** uses each effect's own rate. See the [performance comparison](../PERFORMANCE.md). |

After correcting a problem, let EdgeTX save and run **4) Check setup** again.

[Back to EdgeFX](../README.md) · [Installation](../INSTALL.md) · [Performance](../PERFORMANCE.md)
