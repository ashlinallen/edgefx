-- toolName = EdgeFX Studio
-- TNS|EdgeFX Studio|TNE
-- SPDX-License-Identifier: GPL-2.0-only
-- Native EdgeTX LVGL configuration and physical preview.

-- EdgeTX draws the 30x30 mask in theme ink. White leaves the header visible.
local headerIcon = "/SCRIPTS/TOOLS/EdgeFX/logo.png"

local function boot()
-- Shared modules and editor state
-- ------------------------------------
    local function module(name)
        local f = loadScript("/SCRIPTS/TOOLS/EdgeFX/" .. name .. ".lua", "t")
        if f then
            return f()
        end
    end
    local cfg, engine, events, hardware = module("config"), module("engine"), module("events"), module("hardware")
    local static = module("static")
    local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
    local floor, min, max = math.floor, math.min, math.max
    local function clock()
        return time.normalize(getTime())
    end
    local c, saved, key, identity, renderer, driver, fullAt, dirty, pending, exit, section, notice, needsRebuild
    local editorCache = { instances = {} }
    local baseRenderer, baseSignature, driverLayout
    local savedCount, previewDriver
    local previewRequest, previewAt, sliderPending
    local openedAt, savePending, saveUncertain
    local exitDialog, setup
    -- Keep the one-shot native export path for a future return of the toggle.
    -- Native file export is separate from live sync.
    local restart, exportTheme = {}
    local editorFault = false
    local pageGeneration = 0
    local settingsLoadFailed, settingsNoticeShown, settingsDismissed = false, false, false
    local action
    local themeState, themePending, themeModule
-- EdgeTX closes the standalone VM on native long-EXIT without calling run.
-- Keep this guard reachable from run; only the native theme transaction may
-- be rolled back during Lua finalization, not UI, LED output or saved files.
    local themePreview = setmetatable({}, {
        __gc = function(guard)
            local transaction = guard.transaction
            guard.transaction = nil
            if transaction then
                pcall(transaction.restore, transaction)
            end
        end
    })
    local palette = 1
    local eventIndex = 1
    local eventParent = "Events"
    local ringRows, eventPage
    local profiles = { slots = {} }
    local highlightLab
    local fc = {}
    local colorIndex, colorEvent, colorParent, colorOriginal, colorTitle

    local w = LCD_W or 480
    local left = 8
    local col, cw, rowH
    local page, y, themeBackdrop
    local layout, buildingBlock
-- Only active ancestors have a return point. No saved settings or native
-- objects live in the history. Browsing an event via Check setup can
-- use all six return points (Home, Settings, Sync, Check, Events, Event).
    local navigation = { parents = {}, count = 0 }

-- Unsaved configuration and physical LED preview
-- ---------------------------------------------------
    local function appearanceRenderer(a)
        local factory = static and (a[1] == 1 or a[1] == 20 or a[14] == 0) and static or engine
        return factory.create(a)
    end

    -- Only a completed output operation leaves a cache safe to retire.
    -- If set/apply throws, bail must not retry the failed writer.
    local function writeLEDs(write, ...)
        previewDriver = nil
        write(...)
        if driver.count > savedCount then previewDriver = driver end
    end

    local function prepareBase(c)
        local appearance = events.appearance(c, cfg)
        local signature = table.concat(appearance, ":", 1, 18)
                .. (appearance.intensityCurve and ":G" .. appearance.intensityCurve or "")
                .. (appearance.rightOffset and ":R" .. appearance.rightOffset .. ":L" .. appearance.leftOffset .. ":W" .. (appearance.highlightWidth or 0) or "")
        if signature ~= baseSignature then
        -- Copy appearance only: cached renderers must never reference the draft.
            baseRenderer = appearanceRenderer(appearance)
            baseSignature = signature
        else
            if appearance[14] > 0 then
                engine.retain(appearance)
            end
        end
        if not driver or driverLayout ~= c[33] then
            local replacement = hardware.create(c[33])
            if driver and replacement.count < driver.count then
                writeLEDs(driver.releaseFrom, replacement.count)
            end
            driver = replacement
            driverLayout = c[33]
        end
    end

    -- A list preview belongs to the editor, independent of the cue's
    -- playback duration. Normal uses the base renderer (ID 0).
    local function editorPreview(s)
        if s == "Browse" then return profiles.event or 0 end
        if s == "Normal" or (s == "ColorEdit" and not colorEvent) then return 0 end
        if s == "Event" or s == "ColorEdit" then return profiles.event end
    end

    local function rebuild()
        local target = profiles.preview or c
        engine.begin()
        prepareBase(target)
        renderer = events.create(target, baseRenderer, cfg.arm(target, key, identity), true,
            cfg, engine, static, false, editorCache)
        renderer.editorPreview = editorPreview(section)
        engine.finish()
        fullAt = nil
        needsRebuild, editorCache.speedEdit = false, nil
    end

    local function cancelSave()
        if savePending then
            savePending = false
            notice = ""
        end
    end

    local function finishFCPush()
        fc.lockMessage = fc.job.lockMessage
        fc.ring = fc.job.ring
        if fc.job.failed then
            fc.result, fc.failure = nil, fc.job.message
        else
            fc.result, fc.effect = fc.job.message, fc.job.effect
        end
        fc.job, fc.progress = nil, nil
    end

    local function stopFCPush()
        fc.prompt = nil
        if fc.job then
            fc.job.cancel()
            finishFCPush()
        end
    end

    -- A profile includes normal colors, motion and brightness. Compare against
    -- the last loaded or stored values even after an edit clears its name.
    local function profileChanged(reference)
        for _, i in ipairs(cfg.profileFields(reference.legacy)) do
            if c[i] ~= reference[i] then return true end
        end
        return false
    end

    local function updateProfileSave()
        local visible = profileChanged(profiles.reference or saved)
        if visible == profiles.visible then return end
        profiles.visible = visible
        -- Hide the child as well so wheel focus skips the floating bar.
        local display = visible and lvgl.show or lvgl.hide
        display(profiles.button)
        display(profiles.bar)
    end

    local function markDirty()
        stopFCPush()
        cancelSave()
        notice = ""
        dirty = true
        needsRebuild = true
        themePending = true
        if profiles.button then updateProfileSave() end
    end

    local function mark()
        markDirty()
        editorCache.fixed, editorCache.speedEdit = nil, nil
        cfg.validatePresets(c)
        if profiles.selected and profileChanged(profiles.selected) then profiles.selected = nil end
    end

    local function put(i, v, onChange)
        if type(v) ~= "number" or v % 1 ~= 0 or not cfg.min[i] or v < cfg.min[i] or v > cfg.max[i] then
            error("Invalid setting")
        end
        if c[i] ~= v then
            c[i] = v
            if onChange then onChange() else mark() end
        end
    end

    local function update(now)
        if section == "HighlightAlignment" then
            local changed, reassert = highlightLab.render(now, sliderPending)
            if changed or reassert then
                writeLEDs(driver.publish, highlightLab.colors, reassert)
            end
            return
        end
        local force = needsRebuild and not sliderPending
        if force then
            local id, deadline
            if editorCache.speedEdit then id, deadline = renderer.previewDeadline(now) end
            rebuild()
            if deadline and not time.due(now, deadline) then renderer.test(id, now, deadline) end
        end
        force = force or not fullAt or time.elapsed(now, fullAt) < 0 or time.elapsed(now, fullAt) >= renderer.heartbeat
        if renderer.frame(now, force) then
            writeLEDs(driver.publish, renderer.colors, force)
            if force then
                fullAt = now
            end
        end
    end

    local btnInk, btnDecode
    local inkButtons, inkLabels = {}, {}
    local ui = {
        panel = COLOR_THEME_PRIMARY3, panelInk = COLOR_THEME_PRIMARY2,
        icon = {check = "\u{f00c}", edit = "\u{f304}", save = "\u{f0c7}",
            list = "\u{f00b}", play = "\u{f04b}", restore = "\u{f021}", upload = "\u{f093}",
            warning = "\u{f071}", next = "\u{f054}", events = "\u{f1eb}"}
    }
-- Choose black or white for the decoded RGB565 fill (WCAG relative
-- luminance). Only palette swatches have a known RGB888 fallback.
    local function fillInk(v, fallback)
        local decoded, r, g, b = pcall(function()
            if not btnDecode then
                local decoder = themeModule or module("radiotheme")
                btnDecode = decoder and decoder.decodeColor
            end
            return btnDecode(v)
        end)
        if not decoded or not r then
            if not fallback then return nil end
            r, g, b = fallback >> 16, (fallback >> 8) & 255, fallback & 255
        end
        local function linear(x)
            x = x / 255
            if x <= .04045 then return x / 12.92 end
            return ((x + .055) / 1.055) ^ 2.4
        end
        local l = .2126 * linear(r) + .7152 * linear(g) + .0722 * linear(b)
        if l > .179 then return BLACK end
        return WHITE
    end

    local function buttonInk(fill)
        local ok, v = pcall(lcd.getColor, fill or COLOR_THEME_PRIMARY2)
        if ok and v then return fillInk(v) end
    end

-- A same-page palette change only reflows, so recheck the live PRIMARY2
-- after each theme write and recolour existing captions if the ink flips.
-- nil keeps the current captions; there is no way to unset textColor.
    local function refreshInk()
        local nk = buttonInk()
        if nk == nil or nk == btnInk then return end
        btnInk = nk
        for _, o in ipairs(inkButtons) do
            pcall(lvgl.set, o, { textColor = nk })
        end
        for _, o in ipairs(inkLabels) do
            pcall(lvgl.set, o, { color = nk })
        end
    end

-- Preview only the normal palette, not temporary event/diagnostic colors.
-- Run outside the LVGL callbacks, alongside the physical LED preview.
-- Track the last successful handoff rather than the saved configuration:
-- multiple draft palette changes must preserve the original native colors.
    local function sameRadioTheme(a, b)
        if a[cfg.radioTheme] ~= b[cfg.radioTheme] then return false end
        if a[cfg.radioTheme] ~= 2 then return true end
        for i = 2, 10 do
            if a[i] ~= b[i] then return false end
        end
        return true
    end

    local function syncRadioTheme(target)
        themePending = false
        local isDraft = not saved or not sameRadioTheme(saved, target)
        if sameRadioTheme(themeState, target) then
            if not isDraft then
                themePreview.transaction = nil
            end
            return true
        end
        local oldEnabled = themeState[cfg.radioTheme] == 2
        local newEnabled = target[cfg.radioTheme] == 2
        local ok, applied, reason = pcall(function()
            local transaction = themePreview.transaction
            if not isDraft and transaction and transaction.saved == saved then
                return transaction:restore(true)
            end
            themeModule = themeModule or module("radiotheme")
            if not themeModule then return false end
            return themeModule.commit(themeState, target, oldEnabled, newEnabled,
                isDraft and themePreview or nil)
        end)
    -- Success writes the new colours; failure may roll back or restore
    -- them. Either way, read what is on screen now (skipped on exit).
        if not exit then
            refreshInk()
            if themeBackdrop and not editorFault then
                -- A redraw failure must not interrupt theme ownership updates.
                pcall(lvgl.hide, themeBackdrop)
                pcall(lvgl.show, themeBackdrop)
            end
        end
        if not ok or not applied then
        -- Do not overwrite a foreign shared-memory mailbox. The permanent
        -- runtime can still apply a saved theme on resume, as before.
            themeModule = nil
            return false, reason
        end
        if isDraft and themePreview.transaction then
            -- A successful Save replaces this table even if a pending
            -- edit has not yet been previewed.
            themePreview.transaction.saved = saved
        elseif not isDraft then
            themePreview.transaction = nil
        end
        local nextState = {[cfg.radioTheme] = target[cfg.radioTheme]}
        for i = 2, 10 do nextState[i] = target[i] end
        themeState = nextState
        return true
    end

-- Save, discard and restore runtime ownership
-- ------------------------------------------------
    local function leave(keep)
        pageGeneration = pageGeneration + 1
        ringRows, eventPage = nil, nil
        cancelSave()
        if not keep then
            c = cfg.copy(saved)
        end
        -- Hand the saved base frame back to the runtime without replaying an event or test pattern.
        section = "Home"
        prepareBase(c)
        baseRenderer.reset()
        baseRenderer.frame(clock(), true)
        writeLEDs(driver.publish, baseRenderer.colors, true)
        engine.clear()
        editorCache.instances, editorCache.fixed = {}, nil
        exit = true
    end

    local function saveBootTheme(target)
        local ok, verified, reason = pcall(function()
            local export = module("boottheme")
            local theme = themeModule or module("radiotheme")
            if not export or not theme then return false, "Theme module missing" end
            local written, why, created = export.save(target, theme)
            if not written then return false, why end
            if created then restart.created = true end
            return export.check(target, theme)
        end)
        if not ok then return false, string.sub(tostring(verified), 1, 120) end
        return verified, reason
    end

    local function save()
        stopFCPush()
        local now = clock()
        if time.elapsed(now, openedAt) < 0 then
            openedAt = now
        end
    -- The runtime detects a pause longer than resumeGap. Even a very fast
    -- save must meet this contract before touching the active settings file.
    -- Wait cooperatively in run(), never block or busy-loop in the UI.
        if time.elapsed(now, openedAt) < cfg.resumeGap + 10 then
            savePending = true
            notice = "Applying lighting..."
            return
        end
        savePending = false
        local stored, reason
        if saveUncertain then
            -- A read error on an explicit retry must not force an exit
            -- that could activate unconfirmed settings.
            local ok, result = pcall(cfg.save, c)
            stored = ok and result
        else
            stored, reason = cfg.save(c)
        end
        if stored then
            saveUncertain = false
            saved = cfg.copy(c)
            savedCount, previewDriver = driver.count, nil
            if themePreview.transaction and sameRadioTheme(themeState, saved) then
                themePreview.transaction = nil
            end
            dirty = false
            if saved[cfg.radioTheme] == 2 then
                -- A missing or failed cache leaves startup to the RGB runner.
                -- It must never prevent a settings save or a requested native export.
                pcall(function() cfg.saveThemeCache(saved, themeModule or module("radiotheme")) end)
            end
            if exportTheme then
            -- Export only a saved palette, never a draft or event palette.
            -- Keep the editor open on failure; no automatic retries.
                local verified, reason = saveBootTheme(saved)
                if not verified then
                    notice = "Boot theme: " .. string.sub(tostring(reason or "Export failed"), 1, 120)
                    return
                end
                restart.theme = restart.created
            end
            leave(true)
        else
            saveUncertain = saveUncertain or reason == "uncertain"
            notice = saveUncertain and "Save uncertain: check storage"
                or reason == "backup" and "Save failed. Check backup." or "Save failed: check radio storage"
        end
    end

    local function discard()
        if exitDialog then return end
        stopFCPush()
        cancelSave()
        if not dirty and not exportTheme and not saveUncertain then
            leave(false)
            return
        end
        local dialog
        local function choose(nextStep)
            return action(function()
                if not dialog or exitDialog ~= dialog then return end
                lvgl.close(dialog)
                if nextStep then nextStep() end
            end)
        end
        local width = min(w - 16, 360)
        local side = (width - 24 - 16) // 3
        local children = {
            {type = "label", x = 12, y = 12, w = width - 24, align = CENTER or 0,
                text = saveUncertain and "Settings may change or fail to load" or "Save changes before exiting?"}
        }
        local function option(text, fn)
            children[#children + 1] = {type = "button", x = 12 + (#children - 1) * (side + 8),
                y = 48, w = side, h = 36, text = text, textColor = btnInk,
                font = w < 400 and SMLSIZE or STDSIZE, press = choose(fn)}
        end
        -- Construction order sets the initial native selection.
        option("Keep editing")
        option(saveUncertain and "Exit" or "Discard", function() leave(false) end)
        option("Save", save)
        dialog = lvgl.dialog({
            title = saveUncertain and "Save uncertain" or "Exit Studio?",
            w = width, h = 132, children = children,
            close = function()
                if exitDialog == dialog then exitDialog = nil end
            end
        })
        exitDialog = dialog
    end

-- Palette selection
-- ----------------------
    local palettes = cfg.palettes
    local paletteNames = { "Custom" }
    for i = 1, #palettes do
        paletteNames[i + 1] = palettes[i][1]
    end

    local patternChoices = cfg.sortedChoices(cfg.names)
    local presetChoices = cfg.sortedChoices(cfg.presetNames)
    local paletteChoices = cfg.sortedChoices(paletteNames)
    local eventPaletteChoices = cfg.sortedChoices(cfg.eventPaletteNames)

    local function detectPalette()
        palette = 1
        for i = 1, #palettes do
            local match = true
            for j = 2, 10 do
                if c[j] ~= palettes[i][j] then
                    match = false
                    break
                end
            end
            if match and palettes[i][1] then
                palette = i + 1
                return
            end
        end
    end

-- Native LVGL control helpers
-- --------------------------------
    action = function(fn, opener, isSlider)
        local generation = pageGeneration
        return function(...) -- A queued page change retires outgoing actions even before teardown.
            if generation ~= pageGeneration or editorFault or exit or (pending and pending ~= section) then return end
            -- Buttons, choices and other explicit actions finish the current drag.
            if sliderPending and not isSlider then previewAt, sliderPending = nil, nil end
            local previous = navigation.pressed
            navigation.pressed = opener
            if not pcall(fn, ...) then
                editorFault = true
            end
            navigation.pressed = previous
        end
    end
    local function safeGet(fn, fallback)
        local generation = pageGeneration
        local last = fallback
        return function(...)
            if generation == pageGeneration and not editorFault then
                local ok, value = pcall(fn, ...)
                if ok then
                    if value ~= nil then
                        last = value
                    end
                else
                    editorFault = true
                end
            end
            return last
        end
    end
    local function go(s)
        if profiles.submission and s ~= section then return end
        stopFCPush()
        cancelSave()
        if s ~= section then
            notice = ""
        end
        pending = s
        navigation.opener = navigation.pressed
    end

-- Only conditional editor pages keep a small list of their native objects.
-- Reflow on a choice change, not on every refresh. The selected choice
-- stays alive, so LVGL retains its native focus and scroll state.
    local function control(kind, params, parent)
        local index
        if params.press or params.set then
            local active = params.active or ui.active
            if active then params.active = safeGet(active, false) end
            navigation.count = navigation.count + 1
            index = navigation.count
        end
        if type(params.press) == "function" then
            params.press = action(params.press, index)
        end
        if type(params.set) == "function" then
            local setter = params.set
            if kind == lvgl.choice then
                params.set = action(function(v)
                    if type(v) ~= "number" or v % 1 ~= 0 or not params.values[v] then
                        error("Invalid choice")
                    end
                    setter(v)
                end)
            elseif kind == lvgl.slider then
                local get = params.get
                params.set = action(function(v)
                    if type(v) ~= "number" or v % 1 ~= 0 or v < params.min or v > params.max then
                        error("Invalid slider")
                    end
                    -- Update the draft and caption now. Only a changed value
                    -- restarts the quiet interval shared by all Studio sliders.
                    if v == get() then return end
                    previewAt, sliderPending = clock(), true
                    setter(v)
                end, nil, true)
            else
                params.set = action(setter)
            end
        end
        -- Check activity before validation and debounce, even if a queued
        -- native callback arrives just after a control became disabled.
        if params.active then
            local key = params.press and "press" or "set"
            local fn = params[key]
            params[key] = function(...)
                if params.active() then return fn(...) end
            end
        end
        if type(params.get) == "function" then
            local fallback = kind == lvgl.choice and 1 or params.min or 0
            params.get = safeGet(params.get, fallback)
        end
        if type(params.text) == "function" then
            params.text = safeGet(params.text, "")
        end
        if type(params.value) == "function" then
            params.value = safeGet(params.value, "")
        end
        local object = kind(parent or page, params)
        if eventPage and eventPage.controls and index then eventPage.controls[index] = object end
        local focus = navigation.focus
        if focus and index and index <= focus.index then
            focus[index] = { object = object, block = buildingBlock, button = kind == lvgl.button }
        end
        if buildingBlock then
            local objects = buildingBlock.objects
            objects[#objects + 1] = { object, params.x, params.y - buildingBlock.start, params.y }
        end
        return object
    end

    local function returnPointIndex(target)
        local parents = navigation.parents
        for i = #parents, 1, -1 do
            if parents[i].section == target then return i end
        end
    end
    -- Save the opener's build index; native objects do not survive a page rebuild.
    local function rememberParent(target, opener)
        if not (opener and page and section) or returnPointIndex(target) then return end
        local parents = navigation.parents
        if #parents == 6 then
            table.remove(parents, 1)
        end
        local point = { section = section, index = opener }
        if section == "Check" then
            point.screen, point.issue = setup.screen, setup.issue
        end
        if type(lvgl.getScrollPos) == "function" then
            local ok, x, offset = pcall(lvgl.getScrollPos, page)
            if ok and type(x) == "number" and type(offset) == "number" then
                point.x, point.y = max(0, x), max(0, offset)
            end
        end
        parents[#parents + 1] = point
    end
    -- Returning to an ancestor also discards any skipped return points.
    local function consumeReturnPoint(target)
        local parentIndex = returnPointIndex(target)
        if not parentIndex then return end
        local parents = navigation.parents
        local point = parents[parentIndex]
        for i = #parents, parentIndex, -1 do parents[i] = nil end
        return point
    end

    local function restoreFocus()
        local focus = navigation.focus
        navigation.focus = nil
        if not focus then return end
        local target = focus[focus.index]
        if not target or not target.button or (target.block and not target.block.visible) then return end
    -- Hiding a focused LVGL object advances native focus. Hide the prefix
    -- in normal construction order, then reveal it without changing focus.
    -- Never show controls that a conditional layout already hid.
        for i = 1, focus.index - 1 do
            local entry = focus[i]
            if not entry.block or entry.block.visible then
                lvgl.hide(entry.object)
            end
        end
        for i = 1, focus.index - 1 do
            local entry = focus[i]
            if not entry.block or entry.block.visible then
                lvgl.show(entry.object)
            end
        end
    end

    -- A swipe can leave native focus on either side of the new selection.
    -- RC1 advances focus when hidden, so leave only the target visible.
    function ui.focusOnly(controls, target)
        if not lvgl.hide or not lvgl.show then return end
        for i = #controls, 1, -1 do
            if i ~= target then lvgl.hide(controls[i]) end
        end
        for i, o in ipairs(controls) do
            if i ~= target then lvgl.show(o) end
        end
    end

    local function startLayout()
        layout = { start = y }
    end

    local function block(predicate, build)
        local b = { predicate = predicate, start = y, objects = {}, visible = true }
        buildingBlock = b
        build()
        buildingBlock = nil
        b.height = y - b.start
        layout[#layout + 1] = b
    end

    local function reflow()
        if not layout then return end
        local top = layout.start
        for _, b in ipairs(layout) do
            local visible = not b.predicate or not not b.predicate()
            for _, o in ipairs(b.objects) do
                if visible then
                    local yy = top + o[3]
                    if yy ~= o[4] then
                        lvgl.set(o[1], { x = o[2], y = yy })
                        o[4] = yy
                    end
                    if not b.visible then
                        lvgl.show(o[1])
                    end
                elseif b.visible then
                    lvgl.hide(o[1])
                end
            end
            b.visible = visible
            if visible then
                top = top + b.height
            end
        end
    end

    -- lvgl.confirm has no dialog handle. Consume only the latest request
    -- once, even if a dismissed prompt calls back on the same page.
    function ui.nativeConfirm(title, message, accept, cancel, opener)
        local token = {}
        ui.nativePrompt = token
        local function choose(fn)
            local run = fn and action(fn, opener)
            return function()
                if ui.nativePrompt ~= token then return end
                ui.nativePrompt = nil
                if run then run() end
            end
        end
        return lvgl.confirm({title = title, message = message,
            confirm = choose(accept), cancel = choose(cancel)})
    end

    function ui.confirm(title, message, verb, accept, cancel, opener, width)
        if ui.dialog then return end
        if not lvgl.dialog then
            return ui.nativeConfirm(title, message, accept, cancel, opener)
        end
        width = min(w - 16, width or 384)
        local _, breaks = string.gsub(message, "\n", "")
        local compact = w < 440
        local height = min((LCD_H or 320) - 8, 112 + (breaks + 1) * 20 + (compact and 40 or 0))
        local side, top = (width - 28) // 2, height - 86
        local dialog
        local function choose(fn)
            return action(function()
                if not dialog or ui.dialog ~= dialog then return end
                ui.dialog = nil
                lvgl.close(dialog)
                if fn then fn() end
            end, opener)
        end
        dialog = lvgl.dialog({
            title = title, w = width, h = height,
            close = function()
                if dialog and ui.dialog == dialog then
                    ui.dialog = nil
                    if cancel then cancel() end
                end
            end,
            children = {
                {type = "label", x = 12, y = 8, w = width - 24, align = CENTER or 0,
                    text = message, font = compact and SMLSIZE or STDSIZE},
                {type = "button", x = 12, y = top, w = side, h = 36,
                    text = "Cancel", textColor = btnInk, press = choose(cancel)},
                {type = "button", x = width - 12 - side, y = top, w = side, h = 36,
                    text = verb, textColor = btnInk, press = choose(accept)}
            }
        })
        ui.dialog = dialog
    end

    function ui.text(text, x, yy, width, font, color, align)
        return control(lvgl.label, {x = x, y = yy, w = width, font = font or STDSIZE or 0,
            text = text, color = color, align = align})
    end

    function ui.caption(text, x, yy, width, font, align)
        local o = ui.text(text, x, yy, width, font, btnInk, align)
        inkLabels[#inkLabels + 1] = o
        return o
    end

    function ui.rect(x, yy, width, height, color, radius)
        return control(lvgl.rectangle, {x = x, y = yy, w = width, h = height,
            filled = true, rounded = radius or 0, color = color})
    end

    function ui.group(title, x, yy, width, height)
        ui.rect(x, yy, width, height, ui.panel, 6)
        ui.text(title, x + 10, yy + 4, width - 20, SMLSIZE, ui.panelInk)
    end

    function ui.info(text, x, yy, width)
        if lvgl.circle then
            control(lvgl.circle, {x = x + 7, y = yy + 10, radius = 7, filled = false, color = COLOR_THEME_PRIMARY1})
        end
        ui.text("i", x, yy + 1, 14, SMLSIZE, COLOR_THEME_PRIMARY1, CENTER)
        return ui.text(text, x + 20, yy + 2, width - 20, SMLSIZE)
    end

    function ui.button(text, fn, x, yy, width, height, secondary, active, parent, visible)
        local o = control(lvgl.button, {x = x, y = yy, w = width, h = height, text = text,
            color = secondary and ui.panel or nil, textColor = secondary and ui.panelInk or btnInk,
            font = w < 400 and SMLSIZE or STDSIZE, press = fn, active = active, visible = visible}, parent)
        if not secondary then inkButtons[#inkButtons + 1] = o end
        return o
    end

    -- RC1 applies floating to a box, but not directly to a text button.
    function ui.bar()
        local top = (lvgl.PAGE_BODY_HEIGHT or (LCD_H or 320) - 45) - 48
        local params = {x = 0, y = top, w = w, h = 48, floating = true, scrollDir = lvgl.SCROLL_NONE or 0}
        local bar = lvgl.box(page, params)
        lvgl.rectangle(bar, {x = 0, y = 0, w = w, h = 48, filled = true, color = ui.panel})
        return bar
    end

    function ui.footer(first, fn, second, other)
        local bar = ui.bar()
        local width = second and (w - 20) // 2 or w - 16
        local button = ui.button(first, fn, left, 6, width, 36, false, nil, bar)
        if second then ui.button(second, other, width + 12, 6, width, 36, false, nil, bar) end
        return bar, button
    end

    -- Home spreads the rings across its stage. Browse keeps the pair
    -- together on the right of the highlighted name.
    function ui.rings(x, yy, preview, stageRadius, gap)
        local passive = section == "Browse"
        if not lcd.RGB or (not passive and not lvgl.circle) then return end
        local radius = stageRadius or 16
        local dot = stageRadius and floor(radius * .215 + .5) or 3
        local spacing = gap and 2 * radius + gap or stageRadius and w - 2 * (x + radius) - 1 or 35
        local black = lcd.RGB(0)
        local enabled, disc, visible = true, black
        if preview and not passive then
            enabled = function() return preview.enabled end
            visible = function() return preview.active end
            local outline = stageRadius and ui.panelInk or COLOR_THEME_PRIMARY1 or black
            disc = function() return preview.enabled and black or outline end
        end
        local function circle(cx, cy, size, color, filled, shown)
            if passive then
                -- Native circles capture touch. A one-pixel line with round
                -- caps leaves the whole preview available to tap and swipe.
                lvgl.hline(page, {x = cx, y = cy, w = 1, h = 2 * size, rounded = true, color = color})
            else
                lvgl.circle(page, {x = cx, y = cy, radius = size, color = color, filled = filled, visible = shown})
            end
        end
        local row = preview or {active = true}
        local flags = {}
        row.flags = flags
        ringRows = {row, next = 1, black = black}
        for side = 0, 1 do
            local cx, cy = x + radius + side * spacing, yy + radius
            circle(cx, cy, radius, disc, enabled)
            for j = 0, 9 do
                local angle = j * .6283185307
                local r = (radius - dot - (stageRadius and 2 or 1)) * (1 - side * 2)
                local i = side * 10 + j
                flags[i] = black
                circle(cx + floor(r * math.cos(angle) + .5), cy + floor(r * math.sin(angle) + .5),
                    dot, function() return flags[i] end, true, visible)
            end
        end
    end

    local function confirmFCPush()
        if section ~= "Home" or pending or exit or fc.job or fc.dialog or ui.dialog then return end
        if fc.lockMessage then
            fc.failure = fc.lockMessage
            return
        end
        cancelSave()
        fc.prompt = nil
        local ok, job = pcall(function()
            return module("fcrgb").create(c, fc.ring)
        end)
        if not ok or type(job) ~= "table" or type(job.start) ~= "function" then
            fc.failure = "Betaflight unavailable: check the Studio installation."
            return
        end
        fc.prompt = job
        ui.confirm("Betaflight pre-flight",
            "Props off. Start with a cold-booted FC; keep it disarmed.\nNo USB/other config clients or pending FC edits.\nApply RGB configuration to FC and save?",
            "Apply", function()
                if fc.prompt ~= job then return end
                fc.prompt, fc.result, fc.effect = nil, nil, nil
                fc.job = job
                job.start()
                if job.busy then
                    pending, navigation.opener = "FC", navigation.pressed
                else
                    finishFCPush()
                end
            end, function()
                if fc.prompt == job then fc.prompt = nil end
            end, navigation.pressed, 456)
    end

    -- Let EdgeTX style ordinary labels, including hints revealed after a theme change.
    local function label(text, x, yy)
        return control(lvgl.label, { x = x or left, y = yy or y + 7, font = SMLSIZE or 0, text = text })
    end

    local function row(name, kind, params)
        label(name)
        params.x = params.x or col
        params.y = y
        params.w = kind == lvgl.toggle and 52 or cw
        params.h = rowH - 6
        control(kind, params)
        y = y + rowH
    end

    local function choice(name, i, values, offset)
        offset = offset or 0
        row(name, lvgl.choice, {
            title = name,
            values = values,
            get = function()
                return c[i] + offset
            end,
            set = function(v)
                put(i, v - offset)
            end
        })
    end

    local function colorIntensity(invalidate)
        local slot, ids = cfg.intensityCurve, { 1, 2, 4 }
        local function selected()
            return cfg.intensityModes[c[slot]]
        end
        row("Color intensity", lvgl.choice, {
            title = "Color intensity",
            values = { "Vivid", "Accurate", "Moody" },
            get = selected,
            set = function(v)
                -- Reselecting the displayed value preserves its legacy ID.
                if selected() == v then return end
                put(slot, ids[v])
                if invalidate then invalidate() end
            end
        })
    end

    local function toggle(name, i, x)
        -- Theme sync stores 1/2, other switches store 0/1.
        local off = cfg.min[i]
        row(name, lvgl.toggle, {
            x = x,
            get = function()
                return c[i] - off
            end,
            set = function(v)
                if v == true then v = 1 elseif v == false then v = 0 end
                if v ~= 0 and v ~= 1 then error("Invalid toggle") end
                if i == cfg.radioTheme and c[i] ~= off + v then setup.themeToggled = true end
                put(i, off + v)
                if section == "Power" and i == 11 then go(section) end
            end
        })
    end

-- Live event monitoring
-- --------------------------
    local eventLabels = {}
    for i = 1, #cfg.events do
        local e = cfg.events[i]
        eventLabels[e[1]] = "Active: " .. e[2]
    end

    local function eventStatus()
        local _, idle, _, _, active = renderer.status()
        local id = active
        if id and id ~= 0 then
            return eventLabels[id] or "Event active"
        end
        if idle then
            return "Idle dimming active"
        end
    end

    local function sliderChanged()
        -- Normal motion and brightness belong to custom profiles. Sliders
        -- never change the pattern or palette that identifies a named preset.
        if section == "Normal" then profiles.selected = nil end
        markDirty()
    end

-- Dynamic native labels are polled by LVGL. Allocate text only when a
-- value changes rather than concatenating strings on every firmware refresh.
    local function slider(name, i, lo, hi, suffix, step, onChange, active, x, width)
        step = step or 1
        local previous, text
        local field = x and x + 116 or col
        local start = x or (section == "Events" and 20 or left)
        ui.text(name, start, y + 8, field - start - 48, SMLSIZE)
        local function caption()
            local value = c[i]
            if previous ~= value then
                previous = value
                text = value .. (suffix or "")
            end
            return text
        end
        ui.text(caption, field - 48, y + 6, 44, STDSIZE, nil, RIGHT)
        control(lvgl.slider, {
            x = field,
            y = y + 4,
            w = width and width - 120 or cw,
            h = rowH - 8, active = active,
            min = step == 1 and lo or 0,
            max = step == 1 and hi or (hi - lo) / step,
            get = function()
                return step == 1 and c[i] or (c[i] - lo) / step
            end,
            set = function(v)
                put(i, step == 1 and v or lo + v * step, onChange or sliderChanged)
            end
        })
        if not x then y = y + rowH end
    end

-- Shared RGB888 editor. The native RGB565 picker is only a convenience
-- path; exact controls read/write the stored 8-bit channels directly.
    local function channel(i, id, target)
        target = target or c
        if id then return events.paletteChannel(target, cfg, id, i) end
        return target[i]
    end

    local function packedColor(i, id, target)
        return channel(i, id, target) * 65536 + channel(i + 1, id, target) * 256 + channel(i + 2, id, target)
    end

    -- Non-slider palette edits delay only the shared theme.
    local function deferTheme()
        if not sliderPending and c[cfg.radioTheme] == 2 then previewAt = clock() end
    end

    local function setColor(i, id, r, g, b)
        if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number"
        or r % 1 ~= 0 or g % 1 ~= 0 or b % 1 ~= 0 or min(r, g, b) < 0 or max(r, g, b) > 255 then
            error("Invalid color channels")
        end
        if r == channel(i, id) and g == channel(i + 1, id) and b == channel(i + 2, id) then return end
        colorOriginal.edited = true
        if id then
            local slot = cfg.eventCustomSlots[id]
            if c[cfg.eventPaletteSlots[id]] ~= cfg.customPalette then
                for j = 0, 2 do
                    local k = 2 + j * 3
                    c[slot + j] = packedColor(k, id)
                end
                c[cfg.eventPaletteSlots[id]] = cfg.customPalette
            end
            c[slot + floor((i - 2) / 3)] = r * 65536 + g * 256 + b
            c[cfg.eventPresetSlots[id]] = 0
            previewRequest = eventIndex
        else
            c[i], c[i + 1], c[i + 2] = r, g, b
            palette = 1
            c[cfg.normalPreset] = 0
        end
        if not id and profiles.selected and profileChanged(profiles.selected) then profiles.selected = nil end
        markDirty()
        if not id then deferTheme() end
    end

    local function colorStrip(id, colors)
        local width = (w - 24) // 3
        local textW = w < 400 and 56 or 74
        for k, name in ipairs({"Base", "Accent", "Highlight"}) do
            local i, x = 2 + (k - 1) * 3, left + (k - 1) * (width + 4)
            -- Palette and color edits rebuild this page. Only opacity changes in place.
            local value = packedColor(i, id)
            local ink = lcd.RGB and lcd.RGB(value)
            ui.button("", function()
                colorIndex, colorEvent, colorParent, colorTitle = i, id, section, name .. " color"
                -- The first event edit copies all three colors into Custom.
                -- Undo must also restore the binding and the dormant slots.
                local first = id and cfg.eventCustomSlots[id] or i
                colorOriginal = {c[first], c[first + 1], c[first + 2],
                    palette = id and c[cfg.eventPaletteSlots[id]] or palette,
                    preset = c[id and cfg.eventPresetSlots[id] or cfg.normalPreset],
                    profile = profiles.selected, dirty = dirty}
                go("ColorEdit")
            end, x, y, width, 48)
            ui.caption(name, x, y + 6, textW, w < 400 and SMLSIZE or STDSIZE, CENTER)
            ui.caption(string.format("#%06X", value), x, y + 28, textW, TINSIZE, CENTER)
            -- A passive line leaves the entire button, including the
            -- swatch, available to the native press and focus handling.
            if lvgl.hline then
                lvgl.hline(page, {x = x + textW + 4, y = y + 24, w = width - textW - 6,
                    h = 44, color = ink, opacity = function() return colors.active and 255 or 100 end})
            elseif lvgl.rectangle then
                ui.rect(x + textW + 4, y + 2, width - textW - 6, 44, ink, 2)
            end
        end
        y = y + 52
    end

    local function nativeColor(i, id, x, width)
        local red, green, blue, flags, decode
        local function swatch()
            local r, g, b = channel(i, id), channel(i + 1, id), channel(i + 2, id)
            if r ~= red or g ~= green or b ~= blue then
                red, green, blue = r, g, b
                flags = lcd.RGB(r, g, b)
            end
            return flags
        end
        if not lcd.RGB then return end
        if not lvgl.color then
            if lvgl.rectangle then
                ui.rect(x, y, width, 36, safeGet(swatch, COLOR_THEME_PRIMARY2), 4)
            end
            return
        end
        control(lvgl.color, {
            x = x, y = y, w = width, h = 36, get = swatch,
            set = function(v)
                if v == lcd.RGB(channel(i, id), channel(i + 1, id), channel(i + 2, id)) then return end
                if lcd.getColor then
                    v = lcd.getColor(v);
                    if not v then return end
                end
                if not decode then
                    local decoder = themeModule or module("radiotheme")
                    if not decoder then return end
                    decode = decoder.decodeColor
                end
                local r, g, b = decode(v)
                if r ~= nil then
                    setColor(i, id, r, g, b)
                end
            end
        })
        -- EdgeTX polls the native picker's getter only on creation. Keep a
        -- passive strip over it current during exact RGB and hex edits.
        if lvgl.hline then
            local h = min(lvgl.UI_ELEMENT_HEIGHT or 32, 36)
            lvgl.hline(page, {x = x + 2, y = y + h // 2, w = width - 4, h = h - 4,
                color = safeGet(swatch, COLOR_THEME_PRIMARY2)})
        end
    end

    -- One full-width row, with the live value beside its channel and
    -- single-step buttons either side of the native slider.
    local function exactSlider(name, lo, hi, get, set, suffix, handle)
        local narrow = w < 400
        local side = narrow and 36 or 48
        local minusX = suffix and (narrow and 138 or 164) or (narrow and 92 or 104)
        local plusX, x = w - left - side, minusX + side + 8
        local valueW = suffix and (narrow and 54 or 74) or (narrow and 38 or 44)
        local previous, text
        ui.text(name, left, y + 16, minusX - left - valueW - 8, SMLSIZE)
        ui.text(function()
            local v = get()
            if v ~= previous then
                previous, text = v, v .. (suffix or "")
            end
            return text
        end, minusX - valueW - 8, y + (narrow and 12 or 8),
            valueW, narrow and STDSIZE or MIDSIZE, nil, RIGHT)
        ui.button("-", function() set(max(lo, get() - 1)) end, minusX, y, side, 44)
        control(lvgl.slider, {
            x = x, y = y + 6, w = plusX - x - 8, h = 32, color = handle,
            min = lo, max = hi, get = get, set = set
        })
        ui.button("+", function() set(min(hi, get() + 1)) end, plusX, y, side, 44)
        y = y + (suffix and 48 or 52)
    end

    local function rgbRows(get, set)
        for k, name in ipairs({"Red", "Green", "Blue"}) do
            local handle = lcd.RGB and lcd.RGB(k == 1 and 0xFF0000 or k == 2 and 0x00FF00 or 0x0000FF)
            exactSlider(name, 0, 255, function() return get(k) end,
                function(v) set(k, v) end, nil, handle)
        end
    end

    local function exactColor()
        local i, id = colorIndex, colorEvent
        -- During this page's edits only this event (or the normal palette
        -- and its followers) can change. Release the cache on navigation.
        editorCache.fixed = { event = id }
        local hexFormat = lvgl.textEdit and "%06X" or "RGB888: #%06X"
        local last, hex
        local function exactHex()
            local r, g, b = channel(i, id), channel(i + 1, id), channel(i + 2, id)
            local v = r * 65536 + g * 256 + b
            if v ~= last then
                last = v;
                hex = string.format(hexFormat, v)
            end
            return hex
        end
        ui.text(function()
            if notice and notice ~= "" then return notice end
            if lvgl.textEdit then return "Color" end
            return exactHex()
        end, left, y, w - 16, SMLSIZE)
        y = y + 22
        local fieldW = not lvgl.textEdit and 0 or (w < 400 and 100 or 136)
        local resetX = w - left - 88
        if lvgl.textEdit then
            ui.text("#", left, y + 8, 14, STDSIZE)
            control(lvgl.textEdit, {
                x = left + 16, y = y, w = fieldW - 16, h = 36,
                length = 6,
                value = exactHex,
                set = function(v)
                    if type(v) ~= "string" or #v ~= 6 or not string.match(v, "^%x+$") then
                        notice = "Enter exactly six hex digits (RRGGBB)";
                        return
                    end
                    local n = tonumber(v, 16)
                    setColor(i, id, floor(n / 65536), floor(n / 256) % 256, n % 256)
                    notice = ""
                end
            })
        end
        nativeColor(i, id, left + fieldW, resetX - left - fieldW - 4)
        ui.button(ui.icon.restore .. " Undo", function()
            local original = colorOriginal
            if not original.edited then return end
            local first = id and cfg.eventCustomSlots[id] or i
            for j = 0, 2 do c[first + j] = original[j + 1] end
            if id then
                c[cfg.eventPaletteSlots[id]] = original.palette
                c[cfg.eventPresetSlots[id]] = original.preset
                previewRequest = eventIndex
            else
                palette, c[cfg.normalPreset], profiles.selected = original.palette, original.preset, original.profile
                deferTheme()
            end
            markDirty()
            dirty, original.edited = original.dirty, nil
        end, resetX, y, 88, 36)
        y = y + 42
        rgbRows(function(k)
            return channel(i + k - 1, id)
        end, function(k, v)
            setColor(i, id, k == 1 and v or channel(i, id),
                k == 2 and v or channel(i + 1, id),
                k == 3 and v or channel(i + 2, id))
        end)
        local function done() go(colorParent) end
        if id then
            ui.footer(ui.icon.play .. " Play event", function()
                previewAt, sliderPending = nil, nil
                previewRequest = eventIndex
            end, "Done", done)
        else
            ui.footer("Done", done)
        end
    end

-- Normal presets share one session list. Only retain profile
-- fields, not four complete settings tables. false means verified empty,
-- nil means invalid or unreadable.
    local function profileEntry(name, source)
        local entry = {name = name, legacy = source.legacy}
        for _, i in ipairs(cfg.profileFields(source.legacy)) do entry[i] = source[i] end
        return entry
    end

    -- Use temporary keys beyond the preset range, independent of missing patterns.
    local profileBase = #cfg.presets + 1
    profiles.choices = presetChoices
    local function refreshProfiles()
        local names = {}
        local selected = profiles.selected
        profiles.selected = nil
        for slot = 1, 4 do
            local entry = profiles.slots[slot]
            if entry then
                names[profileBase + slot] = "Custom: " .. entry.name
                if entry == selected then profiles.selected = entry end
            end
        end
        if next(names) then
            for key, label in pairs(cfg.presetNames) do names[key] = label end
            profiles.choices = cfg.sortedChoices(names)
            for slot, entry in pairs(profiles.slots) do
                if entry then entry.position = profiles.choices.positions[profileBase + slot] end
            end
        else
            profiles.choices = presetChoices
        end
    end

    local function readNextProfile()
        local i = profiles.nextSlot
        local ok, name, data, reason = pcall(cfg.loadProfile, i)
        profiles.slots[i] = nil
        if not ok then
            profiles.readFailed = true
        elseif data then
            profiles.slots[i] = profileEntry(name, data)
            profiles.slots[i].unreadable = reason == "patterns"
        elseif not reason then
            profiles.slots[i] = false
        end
        profiles.nextSlot = i < 4 and i + 1 or nil
        if not profiles.nextSlot then refreshProfiles() end
    end

    -- Acceptance and preview both resolve against the original draft.
    -- In particular, a legacy profile must never inherit the previous preview.
    function profiles.load(target, key, kind)
        local id = profiles.event
        if id then
            if kind == "Pattern" then
                target[id] = key + cfg.actionOffset
            elseif kind == "Palette" then
                local slot = cfg.eventPaletteSlots[id]
                if key == cfg.customPalette and target[slot] ~= key then
                    for j = 0, 2 do
                        local i = 2 + j * 3
                        target[cfg.eventCustomSlots[id] + j] = packedColor(i, id, target)
                    end
                end
                target[slot] = key
            else
                cfg.applyPreset(target, id, key - 1)
            end
            return
        end
        if kind == "Pattern" then
            target[1] = key
            return
        elseif kind == "Palette" then
            if key == 1 then
                target[cfg.normalPreset] = 0
            else
                for i = 2, 10 do target[i] = palettes[key - 1][i] end
            end
            return
        end
        local entry = profiles.slots[key - profileBase]
        if not entry then
            cfg.applyPreset(target, nil, key - 1)
        elseif not entry.unreadable then
            for _, i in ipairs(cfg.profileFields(entry.legacy)) do target[i] = entry[i] end
            target[cfg.normalPreset] = 0
        end
        return entry
    end

    function profiles.select(key, kind)
        local id = profiles.event
        if kind == "Pattern" and key == (id and c[id] - cfg.actionOffset or c[1]) then return true end
        if id and kind == "Palette" and key == c[cfg.eventPaletteSlots[id]] then return true end
        if id and kind == "Preset" and key == c[cfg.eventPresetSlots[id]] + 1 then return true end
        local entry = profiles.load(c, key, kind)
        if entry and entry.unreadable then
            pcall(ui.warning, ui, "Profile unavailable", "Check the animation files and reopen Studio.")
            return false
        end
        local normalPreset = not id and kind == "Preset"
        if normalPreset then profiles.selected = entry end
        -- A normal choice can change only the session label or profile
        -- baseline. Keep prior edits and count actual settings changes only.
        if id or dirty or c[cfg.normalPreset] ~= saved[cfg.normalPreset] or profileChanged(saved) then
            mark()
        end
        if normalPreset then
            if entry or c[cfg.normalPreset] ~= 0 then
                -- Compare the validated draft, including Solid fallback and
                -- inherited fields. Keep the stored slot intact for replacement.
                -- Plain Custom only clears the name and keeps any edits.
                profiles.reference = profileEntry(nil, c)
            end
            detectPalette()
        elseif not id and kind == "Palette" then
            palette = key
        end
        return true
    end

    -- Measure at construction or selection, never in a native text getter.
    local function fits(text, font, width, limit)
        if lcd.sizeText then
            local ok, size = pcall(lcd.sizeText, text, font)
            if ok and type(size) == "number" then return size <= width end
        end
        return #text <= limit
    end

    function profiles.swatches(b, target)
        local id = b.id
        if profiles.kind == "Pattern" then
            local name = id and (cfg.eventPaletteNames[target[cfg.eventPaletteSlots[id]]] or "Custom") or paletteNames[palette]
            b.detail = "Palette   " .. name
        else
            b.detail = "Pattern   " .. cfg.names[id and target[id] - cfg.actionOffset or target[1]]
        end
        b.effect, b.last = nil, nil
        if not lcd.RGB then return end
        for i = 2, 8, 3 do
            local rgb = packedColor(i, id, target)
            local flag = lcd.RGB(rgb)
            if b[i] ~= flag then
                b[i], b[i + 1] = flag, fillInk(flag, rgb)
            end
        end
    end

    function profiles.list(kind, id)
        if kind == "Pattern" then return patternChoices end
        if kind == "Palette" then return id and eventPaletteChoices or paletteChoices end
        return id and presetChoices or profiles.choices
    end

    function profiles.field(kind, id, x, width, current)
        local ready
        local font = SMLSIZE
        if not id and kind == "Preset" then
            ready = function() return not profiles.nextSlot end
            if profiles.selected and not fits(profiles.choices.labels[current()], SMLSIZE, width - 6, (width - 6) // 12) then
                font = safeGet(function() return profiles.selected and TINSIZE or SMLSIZE end, TINSIZE)
            end
        end
        ui.button("", function()
            profiles.kind, profiles.start, profiles.event = kind, current(), id
            go("Browse")
        end, x, y, width, 34, false, ready)
        ui.caption(function() return profiles.list(kind, id).labels[current()] end, x + 3, y + 8, width - 6, font, CENTER)
    end

    function profiles.browse()
        local kind = profiles.kind
        local choices = profiles.list(kind, profiles.event)
        local labels = choices.labels
        local height = lvgl.PAGE_BODY_HEIGHT or (LCD_H or 320) - 45
        local compact = height < 260 or w < 400
        local edge, pad = 8, compact and 10 or 16
        local width = w - 2 * edge
        local arrowH, rim = compact and 20 or 24, compact and 3 or 4
        local top, cardH = compact and 28 or 36, compact and 48 or 102
        local stripY, stripH = top + cardH + 4, compact and 52 or 58
        local sideFont = compact and SMLSIZE or STDSIZE
        local textW = width - 2 * pad - (compact and 76 or 150)
        -- A partial installation can leave only Solid and Off. Repeat
        -- short lists in the hidden wheel so there is always room for
        -- the touch controls outside the adjacent wheel destinations.
        local rows = #labels < 4 and 2 * #labels or #labels
        local middle, margin = rows // 2, rows // 4
        local b = {applied = profiles.start, choices = choices, offset = 0, controls = {},
            id = profiles.event, active = true}
        -- Applying a built-in Normal preset resets Speed even when its
        -- name still matches. Preview that reset on the first tick too.
        if kind == "Preset" and not b.id and c[cfg.normalPreset] > 0 and c[13] ~= 100 then
            b.applied = nil
        end
        profiles.browser = b
        profiles.swatches(b, c)
        local function highlight(row)
            b.row = row
            b.nearEnd = row <= margin or row > rows - margin
            local index = (row - 1) % #labels + 1
            if index == b.index then return end
            b.index = index
            local name = labels[index]
            if not compact and fits(name, MIDSIZE, textW, 18) then b.font = MIDSIZE
            elseif fits(name, STDSIZE, textW, compact and 15 or 20) then b.font = STDSIZE
            elseif fits(name, SMLSIZE, textW, compact and 17 or 23) then b.font = SMLSIZE
            else b.font = TINSIZE end
            local entry = kind == "Preset" and not profiles.event and profiles.slots[choices.ids[index] - profileBase]
            b.status = entry and entry.unreadable and "Profile unavailable" or index .. " of " .. #labels
        end
        highlight(profiles.start)
        navigation.focus = {index = b.row + (b.row > middle and 2 or 0)}

        ui.rect(edge, top, width, cardH, COLOR_THEME_FOCUS, 8)
        ui.rect(edge + rim, top + rim, width - 2 * rim, cardH - 2 * rim, ui.panel, 5)
        -- Keep the moving hit area inside the fixed frame. The label and
        -- passive line above it let swipes and presses reach the same box.
        local inset = rim + 2
        local step = cardH - 2 * inset
        -- RC1 snaps within 70 px of either end. Extend both end buttons so
        -- a single step can reach the second and penultimate choices.
        local extra = max(0, 74 - step)
        local function target(row)
            if row == 1 then return 0 end
            return (row - 1) * step + (row == rows and 2 * extra or extra)
        end
        local function scroll(_, offset)
            if b.restoring or b.stepped then return end
            highlight(max(1, min(rows, 1 + (offset - extra + step // 2) // step)))
            b.offset = offset
            b.target = target(b.row)
            if offset ~= b.target or b.moved then b.moved = clock() end
        end
        local inner = width - 2 * inset
        local box = lvgl.box(page, {
            x = edge + inset, y = top + inset, w = inner, h = step, scrollDir = lvgl.SCROLL_VER, scrollBar = false,
            scrolled = action(scroll), scrollTo = function() return 0, b.offset end
        })
        local function accept()
            if profiles.select(choices.ids[b.index], kind) then go(profiles.event and "Event" or "Normal") end
        end
        -- RC1 puts every visible button in rotary order. Keep the touch
        -- arrows away from the wheel selection, including across the wrap.
        -- The two pairs share coordinates; only the farther pair is visible.
        local function arrows(slot, visible)
            local function arrow(icon, dir, yy)
                return ui.button(icon, function()
                    highlight(b.row + dir)
                    b.target, b.stepped = target(b.row), true
                end, edge, yy, width, arrowH, false,
                    function() return visible() and labels[b.index + dir] ~= nil end, nil, visible)
            end
            b.controls[slot] = arrow("\u{f077}", -1, top - 4 - arrowH)
            b.controls[slot + 1] = arrow("\u{f078}", 1, stripY + stripH + 4)
        end
        local y = 0
        for i = 1, rows do
            if i == middle + 1 then arrows(rows + 1, function() return b.nearEnd end) end
            local h = step + ((i == 1 or i == rows) and extra or 0)
            b.controls[i] = ui.button("", accept, 0, y, inner, h, true, nil, box)
            y = y + h
        end
        arrows(rows + 3, function() return not b.nearEnd end)

        lvgl.hline(page, {x = edge + inset - 1, y = top + cardH // 2, w = inner + 2, h = step + 2, color = ui.panel})
        ui.text(function() return labels[b.index] end, edge + pad, top + (compact and 5 or 20), textW,
            safeGet(function() return b.font end, sideFont), ui.panelInk)
        ui.text(function() return b.detail end, edge + pad, top + (compact and 26 or 58), textW, sideFont, ui.panelInk)
        local radius, gap = compact and 16 or 34, compact and 4 or 6
        ui.rings(w - edge - pad - 4 * radius - gap, top + cardH // 2 - radius, b, radius, gap)

        -- Paint the outside corners first. Accent covers the inside curves
        -- so the three colors form a continuous half / quarter / quarter strip.
        if lcd.RGB then
            local half, quarter = width // 2, width // 4
            local function swatch(name, i, x, size, overlap)
                ui.rect(x + min(0, overlap), stripY, size + math.abs(overlap), stripH,
                    function() return b[i] end, overlap == 0 and 0 or 5)
                ui.text(name, x, stripY + stripH // 2 - (compact and 9 or 11), size, sideFont,
                    function() return b[i + 1] end, CENTER)
            end
            swatch("Base", 2, edge, half, 5)
            swatch("Highlight", 8, edge + half + quarter, width - half - quarter, -5)
            swatch("Accent", 5, edge + half, quarter, 0)
        end

        -- This legend sits on the page, including when live sync changes
        -- the ground to black. Use the page text role for the outlines too.
        local keyY = height - (compact and 19 or 21)
        local function key(code, caption, x, size)
            ui.rect(x, keyY - 11, size, 22, COLOR_THEME_PRIMARY1, 4)
            ui.rect(x + 1, keyY - 10, size - 2, 20, COLOR_THEME_SECONDARY3, 3)
            ui.text(code, x, keyY - 9, size, SMLSIZE, COLOR_THEME_PRIMARY1, CENTER)
            ui.text(caption, x + size + 8, keyY - (compact and 9 or 11), 56, sideFont, COLOR_THEME_PRIMARY1)
        end
        key("ENTER", "Use", w // 2 - (compact and 108 or 122), 52)
        key("RTN", "Cancel", w // 2 + (compact and 12 or 24), 40)
    end

    function profiles.tick(now)
        local b = profiles.browser
        -- After a quiet swipe, align the touch target and resume wheel
        -- navigation from the highlighted row. Wheel steps already align.
        if b.moved or b.stepped then
            local age = b.moved and time.elapsed(now, b.moved)
            if b.stepped or age < 0 or age >= 10 then
                b.offset, b.moved, b.stepped, b.restoring = b.target, nil, nil, true
                ui.focusOnly(b.controls, b.row)
                b.restoring = nil
            end
        end
        if b.index == b.applied then return end
        -- Sample the latest row during continuous scrolling. Never wait for
        -- the wheel to stop or rebuild more than once per 50 ms.
        if b.at then
            local age = time.elapsed(now, b.at)
            if age >= 0 and age < 5 then return end
        end
        b.applied, b.at = b.index, now
        local target = cfg.copy(c)
        local entry = profiles.load(target, b.choices.ids[b.index], profiles.kind)
        if not (entry and entry.unreadable) then cfg.validatePresets(target) end
        profiles.swatches(b, target)
        profiles.preview = target
        editorCache.fixed = nil
        needsRebuild = true
        if not profiles.event then themePending = true end
    end

    -- Normal and event appearances use the same compact field positions.
    -- Stack the two selectors on narrower radios for the longest palette names.
    local function appearanceFields(id)
        local index, offset = id or 1, id and cfg.actionOffset or 0
        local colors = {id = id}
        local function refresh()
            colors.effect, colors.last = nil, nil
            colors.enabled = not id or c[index] ~= 1
            colors.active = colors.enabled and c[index] ~= 20 + offset
        end
        refresh()
        local function pattern()
            if not id or c[id] ~= 1 then return c[index] - offset end
            local held = editorCache.disabled and editorCache.disabled[id]
            if held then return held.pattern end
            -- Old disabled settings have no stored pattern. Start with
            -- the event's installed default, then Pulse or built-in Solid.
            local default = cfg.defaults[id] - offset
            if patternChoices.positions[default] then return default end
            return patternChoices.positions[4] and 4 or 1
        end
        if id then
            local slot = cfg.eventPresetSlots[id]
            ui.text("Enabled", left, y + 8, 52, SMLSIZE)
            control(lvgl.toggle, {
                x = 64, y = y, w = 52, h = 34,
                get = function() return c[id] == 1 and 0 or 1 end,
                set = function(v)
                    if v == true then v = 1 elseif v == false then v = 0 end
                    if v ~= 0 and v ~= 1 then error("Invalid toggle") end
                    if (c[id] ~= 1) == (v == 1) then return end
                    -- RGB14/15 uses 1 for disabled. Pattern Off is a
                    -- separate, enabled blackout. Remember draft choices
                    -- across navigation without changing the file format.
                    if v == 0 then
                        editorCache.disabled = editorCache.disabled or {}
                        editorCache.disabled[id] = {pattern = pattern(), preset = c[slot]}
                        profiles.event = nil
                        put(id, 1)
                        previewRequest = nil
                    else
                        local selected = pattern() + offset
                        if editorCache.disabled and editorCache.disabled[id] then
                            c[slot] = editorCache.disabled[id].preset
                            editorCache.disabled[id] = nil
                        end
                        put(id, selected)
                        previewRequest = eventIndex
                    end
                    refresh()
                end
            })
            ui.rings(w - 76, y + 2, colors)
            y = y + 40
            ui.active = function() return colors.enabled end
        end
        ui.text("Preset", left, y + 8, 52, SMLSIZE)
        profiles.field("Preset", id, 64, w - 76, function()
            if not id and profiles.selected then return profiles.selected.position end
            local held = id and editorCache.disabled and editorCache.disabled[id]
            local slot = id and cfg.eventPresetSlots[id] or cfg.normalPreset
            return profiles.list("Preset", id).positions[(held and held.preset or c[slot] or 0) + 1]
        end)
        y = y + 40
        local wide = w >= 480
        local width = wide and (w - 140) // 2 or w - 76
        ui.text("Pattern", left, y + 8, 52, SMLSIZE)
        local function currentPattern() return patternChoices.positions[pattern()] end
        profiles.field("Pattern", id, 64, width, currentPattern)
        local function colorsActive() return colors.active end
        if not wide then y = y + 40 end
        local x = wide and w - width - 12 or 64
        local choices = id and eventPaletteChoices or paletteChoices
        ui.text("Palette", x - 56, y + 8, 52, SMLSIZE)
        ui.active = colorsActive
        profiles.field("Palette", id, x, width, function()
            if not id then return choices.positions[palette] end
            -- Retired palettes retain their exact colors until edited.
            return choices.positions[c[cfg.eventPaletteSlots[id]]] or choices.positions[cfg.customPalette]
        end)
        y = y + 40
        colorStrip(id, colors)
        ui.active = nil
    end

    -- EdgeTX runs the top opaque layer. Close the modal before asking
    -- Studio's run callback to scan slots, save or show the next dialog.
    local function openProfileDialog(name, targets, problem, entry)
        if profiles.dialog or profiles.submission then return end
        profiles.savedAt = nil
        local d = { name = name or "", index = 1, error = problem }
        local width, height = min(w - 24, 360), 36
        local half = (width - 32) // 2
        local function onInput(fn)
            return action(function(v)
                if profiles.dialog == d then fn(v) end
            end)
        end
        local top = (targets or problem) and 24 or 0
        local field = { x = 12, y = top + 14, w = width - 24, h = height }
        local function labelFont(text)
            if fits(text, STDSIZE, field.w, field.w // 15) then return STDSIZE end
            return fits(text, SMLSIZE, field.w, field.w // 12) and SMLSIZE or TINSIZE
        end
        if targets then
            d.hint = "Save as " .. cfg.profileName(name)
            local labels = {}
            table.sort(targets, function(a, b)
                return profiles.slots[a].position < profiles.slots[b].position
            end)
            for i, slot in ipairs(targets) do
                local label = profiles.slots[slot].name
                labels[i] = #targets == 1 and (slot .. ". " .. label) or (label .. " (" .. slot .. ")")
            end
            if #targets == 1 then
                field.type, field.text = "label", "Replace " .. labels[1] .. "?"
                field.font = labelFont(field.text)
            else
                table.insert(labels, 1, "Choose profile to replace")
                field.type, field.title, field.values = "choice", "Profile to replace", labels
                field.get = safeGet(function() return d.index end, 1)
                field.set = onInput(function(v)
                    if labels[v] then d.index, d.error = v, nil end
                end)
            end
        else
            field.type, field.length = "textEdit", 20
            field.value = safeGet(function() return d.name end, "")
            field.set = onInput(function(v)
                if type(v) == "string" then d.name, d.error = v, nil end
            end)
        end
        local children = {}
        if top > 0 then
            children[1] = {type = "label", x = 12, y = 7, w = width - 24,
                -- Selecting a slot clears the error and reveals the full name.
                font = labelFont(d.hint or d.error),
                text = safeGet(function() return d.error or d.hint or "" end, "")}
        end
        -- The first focusable child receives rotary focus, including a
        -- native text field. Put Cancel first without moving the name row.
        local buttonY = top + 64
        children[#children + 1] = {type = "button", x = 12, y = buttonY, w = half, h = height,
            text = "Cancel", textColor = btnInk, press = onInput(function() lvgl.close(d.object) end)}
        children[#children + 1] = field
        children[#children + 1] = {type = "button", x = width - 12 - half, y = buttonY, w = half, h = height,
            text = targets and "Replace" or "Save", textColor = btnInk,
            press = onInput(function()
                local submitted = {name = d.name, targets = targets, index = d.index,
                    entry = entry or profileEntry(cfg.profileName(d.name), c)}
                lvgl.close(d.object)
                profiles.submission = submitted
            end)}
        profiles.dialog = d
        d.object = lvgl.dialog({
            title = targets and "Replace profile?" or "Save custom profile",
            w = width, h = top + 148,
            close = function()
                if profiles.dialog == d then profiles.dialog = nil end
            end,
            children = children
        })
    end

    local function storeProfile()
        local d = profiles.submission
        profiles.submission = nil
        local name = d.entry.name
        if name == "" then
            openProfileDialog(d.name, nil, "Enter a name")
            return
        end
        if profiles.retry then
            -- Only another explicit Save retries storage. A failed first
            -- write can leave a partial file, so recheck all destinations.
            profiles.retry, profiles.readFailed, profiles.nextSlot = nil, nil, 1
            profiles.submission = d
            return
        end
        if profiles.readFailed then
            openProfileDialog(d.name, nil, "Read failed. Check storage.")
            profiles.retry = true
            return
        end
        local slot
        if d.targets then
            slot = d.targets[#d.targets == 1 and 1 or d.index - 1]
            if not slot then
                openProfileDialog(d.name, d.targets, "Choose a profile first", d.entry)
                return
            end
        else
            local matches, occupied = {}, {}
            for i = 1, 4 do
                local entry = profiles.slots[i]
                if entry then
                    occupied[#occupied + 1] = i
                    if cfg.profileName(entry.name) == name then matches[#matches + 1] = i end
                elseif entry == false and not slot then
                    slot = i
                end
            end
            if #matches > 0 or not slot then
                if #occupied == 0 then
                    openProfileDialog(d.name, nil, "No usable slots. Check storage.")
                    profiles.retry = true
                    return
                end
                openProfileDialog(d.name, #matches > 0 and matches or occupied, nil, d.entry)
                return
            end
        end
        local ok, stored, reason = pcall(cfg.saveProfile, slot, name, d.entry, profiles.slots[slot])
        if not ok or not stored then
            profiles.retry = true
            openProfileDialog(d.name, nil, reason == "uncertain" and "Save uncertain. Check storage."
                or reason == "backup" and "Save failed. Check backup." or "Save failed. Check storage.")
            return
        end
        profiles.slots[slot] = d.entry
        profiles.reference = d.entry
        updateProfileSave()
        refreshProfiles()
        notice = ""
        profiles.savedAt = clock()
    end

-- Event navigation
-- ----------------
    local function look(id)
        local preset = cfg.preset(c, id)
        if preset > 0 then return cfg.presets[preset][1] end
        if not id then return cfg.names[c[1]] .. " / " .. paletteNames[palette] end
        local name = cfg.actions[c[id]]
        if c[id] == 1 or c[id] == 26 then return name end
        return name .. " / " .. (cfg.eventPaletteNames[c[cfg.eventPaletteSlots[id]]] or "Custom")
    end

    -- Keep dim colors readable on black without changing the physical output.
    local function ringColor(v)
        local r, g, b = v >> 16, (v >> 8) & 255, v & 255
        local peak = max(r, g, b)
        if peak == 0 then return ringRows.black end
        if peak == 255 then return lcd.RGB(v) end
        local gain = (255 / peak) ^ (2 / 3)
        return lcd.RGB((floor(r * gain + .5) << 16) | (floor(g * gain + .5) << 8)
            | floor(b * gain + .5))
    end

    -- Neutral sticks keep previews independent of the radio's live inputs.
    local samples = setmetatable({}, {__index = function() return 0 end})
    local function updateRings(now)
        local rows = ringRows
        local top = rows.top
        rows.top = nil
        if rows.dots and not top and lvgl.getScrollPos then
            local ok, _, offset = pcall(lvgl.getScrollPos, page)
            if ok and type(offset) == "number" and offset > -math.huge and offset < math.huge then
                top = offset
            end
        end
        -- One cold start or two warm frames per run, round-robin at up to 10 Hz.
        local budget = 2
        for _ = 1, #rows do
            local row = rows[rows.next]
            if row.speedChanged and not sliderPending then
                row.speedChanged, row.effect, row.last = nil, nil, nil
            end
            local age = row.last and time.elapsed(now, row.last)
            if row.active and (not top or not row.cy or (row.cy + 18 > top and row.cy - 18 < top + rows.height))
                and (not age or age < 0 or (age >= 10 and time.due(now, row.effect.nextAt))) then
                if not row.effect then
                    if budget < 2 then return end
                    row.effect = appearanceRenderer(events.appearance(profiles.preview or c, cfg, row.id))
                    row.packed = row.packed or {}
                    if not row.flags then
                        local flags = {}
                        row.flags = flags
                        for j, dot in ipairs(rows.dots) do
                            local i = j - 1
                            flags[i] = rows.black
                            dot.color = function() return flags[i] end
                            if not lvgl.build then lvgl.circle(row.tile, dot) end
                        end
                        if lvgl.build then lvgl.build(row.tile, rows.dots) end
                    end
                    budget = budget - 1
                end
                row.last = now
                if row.effect.frame(now, false, samples) then
                    for i = 0, row.tile and 9 or 19 do
                        local v = row.effect.colors[i]
                        if row.packed[i] ~= v then
                            row.packed[i], row.flags[i] = v, ringColor(v)
                        end
                    end
                end
                budget = budget - 1
            end
            rows.next = rows.next % #rows + 1
            if budget == 0 then return end
        end
    end

    local function eventTile(i, x, yy, width)
        local e = cfg.events[i]
        local id = e[1]
        local disabled = c[id] == 1
        -- Disabled events are still editable. Keep the normal button fill
        -- under the focus border and show the state with the ring and caption.
        local tile = control(lvgl.button, {x = x, y = yy, w = width, h = 48, text = "",
            press = function()
                eventIndex, eventParent = i, "Events"
                go("Event")
            end})
        local tx = x + 8
        if lcd.RGB and lvgl.circle then
            -- Circles catch taps on RC1. Parent them to the tile so the
            -- event bubbles to its button. Native content starts at (8, 4).
            lvgl.circle(tile, {x = 18, y = 20, radius = 18, filled = not disabled,
                color = disabled and (btnInk or COLOR_THEME_PRIMARY1) or ringRows.black})
            if not disabled and c[id] ~= 26 then
                ringRows[#ringRows + 1] = {id = id, active = true, tile = tile, cy = yy + 24}
            end
            tx = x + 52
        end
        local room = x + width - tx - 6
        local summary = look(id)
        ui.text(e[2], tx, yy + 5, room, STDSIZE, btnInk)
        ui.text(summary, tx, yy + 26, room, fits(summary, SMLSIZE, room, 24) and SMLSIZE or TINSIZE, btnInk)
    end

    local function eventGroup(name, ids, settings)
        local start = y
        local columns = w >= 480 and 2 or 1
        local width = (w - 28 - 4 * (columns - 1)) // columns
        local height = 29 + ((#ids + columns - 1) // columns) * 52 + (settings and 116 or 0)
        if settings then
            eventPage.armFirst, eventPage.armTop = navigation.count + 1, y - 6
        end
        ui.group(ui.icon.events .. " " .. name, 8, y, w - 16, height)
        local top = y + 27
        if settings then
            ui.rect(14, top, w - 28, 112, COLOR_THEME_SECONDARY3, 4)
            y = top + 6
            settings()
            top = top + 116
        end
        for j, i in ipairs(ids) do
            eventTile(i, 14 + (j - 1) % columns * (width + 4), top + (j - 1) // columns * 52, width)
        end
        y = start + height + 8
    end

    local function focusArmCondition()
        ui.focusOnly(eventPage.controls, eventPage.armFirst)
        eventPage.controls = nil
        eventPage.top = eventPage.armTop
        if ringRows then ringRows.top = eventPage.armTop end
    end

    local function playEvent(i)
        previewAt, sliderPending = nil, nil
        if needsRebuild then
            rebuild()
        end
        renderer.test(i == 0 and 0 or cfg.events[i][1], clock())
        fullAt = nil
    end


-- Native configuration pages
-- -------------------------------
    local titles = {
    Home = "EdgeFX Studio",
    FC = "Betaflight RGB",
    Normal = "Normal activity / no event",
    Events = "Events",
    Settings = "Settings",
    Power = "LED Settings",
    HighlightAlignment = "Ring alignment",
    Sync = "Radio integration",
    Check = "Check setup",
}
    local function dismissibleDialog(request, title, width, height, children, button)
        local dialog
        button.type, button.textColor = "button", btnInk
        button.press = action(function()
            if dialog and request.dialog == dialog then lvgl.close(dialog) end
        end)
        children[#children + 1] = button
        dialog = lvgl.dialog({
            title = title, w = width, h = height, children = children,
            close = function()
                if request.dialog == dialog then request.dialog = nil end
            end
        })
        request.dialog = dialog
    end

    function ui.warning(request, title, message)
        if request.dialog then return end
        if not lvgl.dialog or not lvgl.close then
            local popup = lvgl.message or lvgl.confirm
            return popup({title = title, message = message})
        end
        local width = min(w - 16, 384)
        local top = string.find(message, "\n", 1, true) and 68 or 48
        dismissibleDialog(request, title, width, top + 84,
            {{type = "label", x = 12, y = 14, w = width - 24, align = CENTER or 0,
                font = width < 384 and SMLSIZE or STDSIZE, text = message}},
            {x = 12, y = top, w = width - 24, h = 36, text = "OK"})
    end

    local function openSetupGuide()
        local request = setup
        if request.dialog or request.pending then return end
        -- Keep the visible URL and QR payload identical.
        local url = "https://github.com/ashlinallen/edgefx/blob/main/setup/README.md"
        local wrapped = string.gsub(url, "/blob/", "\n/blob/")
        local advice = "Scan the code or type the link below to open the setup guide."
        if not lvgl.qrcode or not lvgl.dialog or not lvgl.close then
            local popup = lvgl.message or lvgl.confirm
            popup({title = "User setup steps", message = "Illustrated setup guide\n\n" .. wrapped})
            return
        end
        -- Reserve a four-module white quiet zone around this 37-module QR.
        local width, header = min(w - 12, 660), lvgl.UI_ELEMENT_HEIGHT or 32
        local available = (LCD_H or 320) - header - 64
        local scale = (w < 400 or available < 180) and 3 or (w >= 700 and available >= 225 and 5 or 4)
        local size, border = 37 * scale, 4 * scale
        local side = size + 2 * border
        local x, height = side + 24, scale == 3 and 30 or 36
        local link = side + 20
        dismissibleDialog(request, "User setup steps", width, header + link + 44,
            {
                {type = "rectangle", x = 12, y = 12, w = side, h = side, color = WHITE, filled = true},
                {type = "qrcode", x = 12 + border, y = 12 + border, w = size, h = size,
                    color = BLACK, bgColor = WHITE, data = url},
                {type = "label", x = x, y = scale == 3 and 20 or 52, w = width - x - 12,
                    align = CENTER or 0, font = w < 400 and SMLSIZE or 0, text = advice},
                {type = "label", x = 4, y = link, w = width - 8, h = 36,
                    align = CENTER or 0, font = SMLSIZE or 0, text = width < 416 and wrapped or url}
            }, {x = x, y = side + 12 - height, w = width - x - 12, h = height, text = "Close"})
    end

    -- Open only after setup review or model readback. Native
    -- dialogs pause run(), and dismissal must never repeat the operation.
    local function setupResult(title, message, wide)
        if not lvgl.dialog or not lvgl.close then
            local popup = lvgl.message or lvgl.confirm
            popup({title = title, message = message})
            return
        end
        local width = min(w - 12, wide and 456 or 384)
        local small = width < (wide and 456 or 384)
        local _, breaks = string.gsub(message, "\n", "")
        local lines = max(2, breaks + 1)
        local top = lines * (small and 18 or 21) + 24
        local height = small and 30 or 36
        dismissibleDialog(setup, title, width, (lvgl.UI_ELEMENT_HEIGHT or 32) + top + height + 12,
            {{type = "label", x = 12, y = 12, w = width - 24, align = CENTER or 0,
                font = small and SMLSIZE or 0, text = message}},
            {x = 12, y = top, w = width - 24, h = height, text = "OK"})
    end

    local function stopCheck()
        if setup and setup.job then
            setup.job.cancel()
            setup.job = nil
        end
    end

    local function detectScreen(request)
        request.job = request.job or module("setupcheck").detect(cfg, key, identity)
        return request.job.tick()
    end

    local function runSetup()
        local request = setup
        local kind, screen = request.pending, request.screen
        if kind == "detect" then
            local ok, done, found, problem = pcall(detectScreen, request)
            if ok and not done then return end
            stopCheck()
            if ok and found and (not request.approved or found == screen) then
                request.screen, request.pending = found, "screen"
                return
            end
            request.screen, request.pending, request.approved = nil, nil, nil
            if not ok then
                problem = "Cannot read saved screens.\nCheck the model file and retry."
            elseif found then
                problem = "Widget moved. Review setup again."
            end
            setupResult("Setup stopped", problem or
                "No saved EdgeFX widget found.\nIn Screen Settings, choose Full screen.\nAdd EdgeFX Screen and let EdgeTX\nsave the model, then try again.")
            return
        end
        stopCheck() -- A newer setup request can supersede a pending read.
        if kind == "findScreen" then kind, screen = "screen", nil end
        request.pending = nil
        local function review()
            -- A failed rollback can leave the runtime using a different arm switch.
            if saveUncertain then
                return nil, "Save uncertain. Check storage.\nReopen Studio and verify the\narm condition before setup."
            end
            request.api = request.api or module("modelsetup")
            return request.api.review(cfg, saved, c, key, identity, kind, screen)
        end
        local ok, plan, reason, shortage = pcall(review)
        local approved = request.approved
        request.approved, request.prompt = nil, nil
        if not ok or not plan then
            if shortage then request.screen = nil end
            setupResult("Setup stopped", ok and reason or "Cannot read model setup. Check EdgeTX and Studio.")
        elseif kind == "screen" and screen == nil then
            request.screen, request.pending = nil, "detect"
        elseif approved then
            local applied, message = request.api.apply(approved, plan)
            -- Model changes survive even if the Studio draft is discarded.
            if applied and plan.restart then restart.rgb = true end
            if applied then
                setupResult(kind == "rgb" and "RGB set up" or "Idle screen set up", message, kind == "screen")
            else
                setupResult("Setup stopped", message)
            end
        elseif #plan == 0 then
            setupResult("Already set up", plan.summary, kind == "screen")
        else
            request.prompt = plan
            local rgb = kind == "rgb"
            local message = rgb
                and "This will add Special Function SF" .. (plan[1].index + 1) .. "\nto launch EdgeFX as your RGBLED script."
                or "This will add " .. plan.screenText
            ui.confirm(rgb and "RGB set up" or "Idle screen setup", message, "Add", function()
                if request.prompt ~= plan then return end
                request.prompt, request.approved = nil, plan
                request.pending = rgb and kind or "detect"
                if not rgb then lvgl.show(request.checkPanel) end
            end, function()
                if request.prompt == plan then request.prompt = nil end
            end, nil, rgb and 384 or 456)
        end
    end
    local function showCheck(rows, message, targets)
        -- Only create the report once, when the bounded reader has stopped.
        lvgl.set(setup.progress, {text = message or ""})
        local focusIndex
        if not message then
            local issues, passed, notes = {}, {}, {}
            local height = 29
            -- Only this Studio session knows it added an RGB launcher. A
            -- saved function alone cannot tell us whether the radio restarted.
            if restart.rgb and rows[4] then
                rows[13] = "Check Restart needed\nTurn the radio off and on to start the lights."
            end
            -- Place the widget before linking the idle action. Optional
            -- features left off and unsaved changes are neither errors nor passes.
            for _, i in ipairs({1, 2, 3, 4, 5, 8, 9, 10, 6, 7, 11, 12, 13}) do
                local row = rows[i]
                local status, text = string.match(row or "", "^(%S+) (.+)$")
                if status == "Check" or status == "Review" or status == "?" then
                    local _, lines = string.gsub(text, "\n", "")
                    local h = 44 + max(0, lines - 1) * 18
                    local problem, fix = string.match(text, "^([^\n]+)\n?(.*)$")
                    issues[#issues + 1] = {id = i, status = status, problem = problem, fix = fix, h = h}
                    height = height + h + 4
                    rows[i] = nil
                end
            end
            for i = 1, 12 do
                local status, text = string.match(rows[i] or "", "^(%S+) (.+)$")
                if status == "OK" then
                    passed[#passed + 1] = text
                elseif status then
                    notes[#notes + 1] = rows[i]
                end
            end
            if #issues > 0 then
                local count = #issues .. (#issues == 1 and " issue" or " issues")
                setup.title = "Check setup - " .. count
                ui.group(ui.icon.warning .. " " .. string.upper(count), 8, y, w - 16, height)
                local top, x = y + 27, w < 400 and 42 or 54
                for _, item in ipairs(issues) do
                    local warning = item.status == "Check"
                    local target, id = targets[item.id], item.id
                    local width = w - x - (target and 46 or 24)
                    if target then
                        ui.button("", function()
                            setup.issue = id
                            go(target)
                        end, 14, top, w - 28, item.h)
                        if setup.issue == id then focusIndex = navigation.count end
                    else
                        ui.rect(14, top, w - 28, item.h, COLOR_THEME_PRIMARY2, 4)
                    end
                    ui.text(warning and ui.icon.warning or "?", x - 26, top + floor(item.h / 2) - 10,
                        20, STDSIZE, warning and COLOR_THEME_WARNING or btnInk, CENTER)
                    local title = item.status == "Review" and "Review " .. item.problem or item.problem
                    ui.text(title, x, top + (item.fix == "" and 12 or 4), width,
                        w < 400 and SMLSIZE or STDSIZE, btnInk)
                    if item.fix ~= "" then
                        ui.text(item.fix, x, top + 24, width, SMLSIZE, btnInk)
                    end
                    if target then
                        ui.text(ui.icon.next, w - 36, top + floor(item.h / 2) - 10, 16, STDSIZE, btnInk)
                    end
                    top = top + item.h + 4
                end
                y = y + height + 6
            else
                setup.title = "Setup complete!"
                ui.rect(8, y, w - 16, 40, ui.panel, 6)
                ui.text(ui.icon.check, 20, y + 10, 18, STDSIZE, ui.panelInk)
                ui.text(setup.title, 46, y + 6, w - 62, MIDSIZE, ui.panelInk)
                y = y + 46
            end
            for _, note in ipairs(notes) do
                ui.info(note, 8, y, w - 16)
                y = y + 24
            end
            if #passed > 0 then
                local count = w >= 480 and floor((#passed + 1) / 2) or #passed
                local column = floor((w - 52) / 2)
                local h = 41 + 21 * count
                ui.group(ui.icon.check .. " " .. #passed .. " PASSED", 8, y, w - 16, h)
                ui.rect(14, y + 27, w - 28, h - 33, COLOR_THEME_PRIMARY2, 4)
                for i, text in ipairs(passed) do
                    local x = i > count and column + 22 or 22
                    local top = y + 33 + ((i - 1) % count) * 21
                    ui.text(ui.icon.check, x, top, 16, SMLSIZE, btnInk)
                    local width = i <= count and count < #passed and column or w - x - 22
                    ui.text(text, x + 22, top, width - 22, SMLSIZE, btnInk)
                end
            end
        end
        ui.footer("Back to radio integration", function() go("Sync") end)
        -- A fresh scan can reorder or resolve an issue. Match its original
        -- ID, falling back to the safe footer if the shortcut disappeared.
        if navigation.focus then
            navigation.focus.index = focusIndex or navigation.count
            restoreFocus()
        end
    end

    local function runCheck()
        local job = setup.job
        local ok, done = pcall(job.tick)
        if ok and not done then return end
        stopCheck()
        if ok then showCheck(job.rows, nil, job.targets) else showCheck(nil, "Check failed. Reopen Studio.") end
    end

    local function warningPanel(title, hint)
        local compact = w < 460 or (LCD_H or 320) < 300
        local x = compact and 40 or 52
        ui.text(ui.icon.warning, compact and 12 or 22, compact and 16 or 26, 22,
            STDSIZE, COLOR_THEME_WARNING)
        ui.text(title, x, compact and 6 or 12, w - x - 12, compact and STDSIZE or MIDSIZE)
        ui.text(hint, x, compact and 26 or 42, w - x - 12, SMLSIZE)
        return compact and 50 or 74
    end

    -- Check and Save have no measurable fractional progress. Send advances
    -- only when the FC acknowledges a complete palette or LED write.
    local function updateFCProgress()
        local p, job = fc.progress, fc.job
        if not p or not job.total or p.saving then return end
        if job.saving then
            p.saving = true
            lvgl.set(p.sendLabel, {text = ui.icon.check .. " Send"})
            lvgl.hide(p.count)
            lvgl.show(p.save)
            reflow()
        elseif p.sent ~= job.acknowledged then
            if not p.sent then
                lvgl.set(p.check, {color = COLOR_THEME_SECONDARY1})
                lvgl.set(p.checkLabel, {text = ui.icon.check .. " Check"})
                lvgl.show(p.track)
            end
            p.sent = job.acknowledged
            lvgl.set(p.count, {text = p.sent .. " / " .. job.total})
            if p.sent > 0 then
                lvgl.set(p.fill, {w = floor(p.width * p.sent / job.total)})
                if p.sent == 1 then lvgl.show(p.fill) end
            end
        end
    end

    -- A native dialog pauses run(). Only show it once the job has stopped
    -- and Home has been rebuilt, including after a cancelled transfer.
    local function showFCResult(message, effect)
        local title = effect and "Betaflight RGB" or "Betaflight RGB stopped"
        if not lvgl.dialog or not lvgl.close then
            local popup = lvgl.message or lvgl.confirm
            popup({title = title, message = message, details = effect})
            return
        end
        local width, narrow = min(w - 12, 384), w < 400
        -- Reserve extra lines for unexpected errors, including the retry lock.
        local lines = #message <= 35 and 1 or (#message <= 68 and 2 or 5)
        if string.find(message, ": Apply cancelled.", 1, true) then
            message = string.gsub(message, ": Apply", ":\nApply")
            lines = narrow and 3 or 2
        end
        local children = {
            {type = "label", x = 12, y = effect and 6 or 14, w = width - 24,
                align = CENTER or 0, font = narrow and SMLSIZE or 0, text = message}
        }
        if effect then
            children[2] = {type = "label", x = 12, y = 26, w = width - 24,
                align = CENTER or 0, font = SMLSIZE or 0, text = effect}
        end
        local top = 28 + lines * 20
        dismissibleDialog(fc, title, width, top + 48 + max(36, lvgl.UI_ELEMENT_HEIGHT or 0), children,
            {x = 12, y = top, w = width - 24, h = 36, text = "OK"})
    end

    -- StaticImage has no tint parameter. Both transparent renders use
    -- the same artwork and follow the caption ink on each new page.
    function ui.image(name, x, yy, parent)
        local stem = "/SCRIPTS/TOOLS/EdgeFX/icons/" .. name
        local light, dark = stem .. "-white.png", stem .. "-black.png"
        lvgl.image(parent or page, {x = x, y = yy, w = 28, h = 28,
            file = safeGet(function() return btnInk == WHITE and light or dark end, dark)})
    end

    -- Only a press requests playback. Opening Home or restoring focus stays live.
    -- The event indices below follow cfg.events, not the order of its groups.
    function ui.home()
        local moments = {"Startup", "Normal", "Armed", "Low battery", "Signal lost"}
        local eventsByMoment = {1, false, 17, 8, 7}
        local narrow = w < 480
        local height = lvgl.PAGE_BODY_HEIGHT or (LCD_H or 320) - 45
        local stage = height - (narrow and 100 or 108)
        local radius = min(narrow and 36 or 65, (stage - 6) // 2)
        local center = stage // 2
        local x = 9 + 2 * radius
        local room = w - 2 * x
        local buttons, sample = {}, {}
        ui.rect(0, 0, w, stage, ui.panel)
        local function display(i)
            local index = eventsByMoment[i]
            local e = index and cfg.events[index]
            local id = e and e[1]
            sample.name = e and e[2] or titles.Normal
            sample.look = look(id)
            sample.enabled = not id or c[id] ~= 1
            sample.active = sample.enabled and (id and c[id] - cfg.actionOffset or c[1]) ~= 20
            sample.id, sample.effect, sample.last = id, nil, nil
            if not narrow and fits(sample.look, MIDSIZE, room, 16) then return MIDSIZE end
            if fits(sample.look, STDSIZE, room, narrow and 16 or 20) then return STDSIZE end
            return fits(sample.look, SMLSIZE, room, 24) and SMLSIZE or TINSIZE
        end
        local font = display(ui.moment)
        ui.rings(8, center - radius, sample, radius)
        local top = narrow and center - 41 or min(center - 28, stage - 96)
        ui.text(function() return sample.name end, x, top, room, SMLSIZE, ui.panelInk, CENTER)
        local summary = ui.text(function() return sample.look end, x, top + 17, room, font, ui.panelInk, CENTER)
        local function selectMoment(i)
            previewRequest = eventsByMoment[i] or 0
            if i == ui.moment then return end
            lvgl.set(buttons[ui.moment], {color = COLOR_THEME_PRIMARY2, textColor = btnInk})
            lvgl.set(buttons[i], {color = ui.panel, textColor = ui.panelInk})
            ui.moment = i
            lvgl.set(summary, {font = display(i)})
        end
        ui.button(ui.icon.edit .. " Edit", function()
            local index = eventsByMoment[ui.moment]
            if index then
                eventIndex, eventParent = index, "Home"
                go("Event")
            else
                go("Normal")
            end
        end, (w - 76) // 2, narrow and center + 3 or top + 58, 76, 36)

        local sizes = narrow and {56, 56, 54, 62} or {84, 82, 82, 104}
        local pos = 8
        for i, name in ipairs(moments) do
            local width = i == #moments and w - 8 - pos or sizes[i] + (w - (narrow and 320 or 480)) // 5
            if narrow and i > 3 then name = string.gsub(name, " ", "\n") end
            buttons[i] = ui.button(name, function() selectMoment(i) end, pos, stage + 8,
                width, narrow and 36 or 44, i == ui.moment)
            pos = pos + width + 4
        end
        local bar = ui.bar()
        local gear = narrow and 40 or 44
        local events = narrow and 94 or 192
        local send = 16 + gear + events
        ui.button("", function() go("Settings") end, 8, 6, gear, 36, false, nil, bar)
        ui.image("gear", 8 + (gear - 28) // 2, 10, bar)
        ui.button(ui.icon.list .. " Events", function() go("Events") end,
            12 + gear, 6, events, 36, false, nil, bar)
        ui.button(ui.icon.upload .. " Send to Betaflight", confirmFCPush, send, 6, w - 8 - send, 36, false, nil, bar)
    end

    function ui.setting(name, icon, summary, target)
        ui.button("", function() go(target) end, left, y, w - 16, 62)
        ui.image(icon, 20, y + 17)
        ui.caption(name, 60, y + 8, w - 102, w < 400 and STDSIZE or MIDSIZE)
        ui.caption(summary, 60, y + 37, w - 102, SMLSIZE)
        ui.caption(ui.icon.next, w - 32, y + 21, 16, STDSIZE)
        y = y + 66
    end

    function ui.summaries()
        local idle = c[21] == 0 and "idle off" or "idle after " .. c[21] .. " s"
        ui.leds = "Brightness " .. c[cfg.powerBrightness] .. "%, " .. idle
        ui.alignment = "Left " .. c[cfg.leftOffset] .. "°, right " .. c[cfg.rightOffset] .. "°"
        ui.sync = c[cfg.radioTheme] == 2 and "Theme sync on" or "Theme sync off"
    end

    function ui.restore()
        stopFCPush()
        ui.confirm("Restore defaults?", "Reset this draft to defaults?\nSaving resets the EdgeFX arm\ncondition for every model.", "Restore", function()
            profiles.selected, profiles.reference, editorCache.disabled = nil, nil, nil
            c = cfg.copy(cfg.defaults)
            detectPalette()
            mark()
            ui.summaries()
            notice = "Defaults restored (not saved)"
        end)
    end

    local function armSettings()
        col = w < 400 and 134 or 180
        cw = w - col - 20
        local function sameModel()
            local currentKey, currentId = cfg.modelKey()
            if not identity or not currentId then
                notice = "Model unavailable"
            elseif currentKey ~= key or currentId ~= identity then
                notice = "Model changed. Reopen Studio"
            else
                return true
            end
        end
        local function setArm(v)
            if not sameModel() then return end
            if v > 2147483647 then
                v = v - 4294967296
            end
            local changed, legacy = cfg.setArm(c, identity, v, key)
            if changed then
                mark()
            elseif legacy then
                ui.nativeConfirm("Replace old arm setting?",
                    "All slots are full. Other models sharing this old setting will lose it.",
                    function()
                        if sameModel() and cfg.setArm(c, identity, v, key, true) then mark() end
                    end)
            else
                notice = "No free model slots"
            end
        end
        if lvgl.switch and getSwitchValue then
            ui.text("Arm condition", 20, y + 8, col - 24, SMLSIZE)
            control(lvgl.switch, {
                x = col, y = y, w = cw, h = 36,
                filter = (lvgl.SW_SWITCH or 0) + (lvgl.SW_LOGICAL_SWITCH or 0) + (lvgl.SW_CLEAR or 0),
                get = function() return cfg.arm(c, key, identity) end,
                set = setArm
            })
        else
            label("Switch picker unavailable", 20)
        end
        y = y + 40
        ui.info(function()
            local a = renderer.status()
            return a == nil and "No arm condition" or (a and "Armed" or "Disarmed")
        end, 20, y, w - 40)
        y = y + 24
        col, cw = 180, w - 200
        slider("Armed brightness", 34, 0, 100, "%")
    end

    local function drawSection(s)
        if section == "Home" or s == "Home" then previewRequest = nil end
        if s ~= "ColorEdit" then colorOriginal = nil end
        if s ~= "Event" and s ~= "Browse" and s ~= "ColorEdit" then profiles.event = nil end
        local preview = editorPreview(s)
        if renderer and renderer.editorPreview ~= preview then
            -- Retire any timed Home preview and rebaseline live events on exit.
            renderer.editorPreview = preview
            renderer.reset()
            fullAt = nil
        end
        stopCheck()
        local picked = setup and setup.screen
        setup = nil
        ringRows, eventPage = nil, nil
        previewAt, sliderPending = nil, nil
        editorCache.fixed = nil
        if profiles.browser then
            if profiles.preview then
                needsRebuild = true
                if not profiles.event then themePending = true end
            end
            profiles.browser.controls = nil
            profiles.preview, profiles.browser = nil, nil
        end
        profiles.submission = nil
        profiles.bar, profiles.button, profiles.visible = nil, nil, nil
        profiles.dialog, profiles.savedAt = nil, nil
        if section == "HighlightAlignment" and s ~= "HighlightAlignment" then
            highlightLab = nil
            fullAt = nil
            renderer.reset()
        -- Draft edits already mark the renderer dirty. A read-only visit
        -- needs only a reset and a fresh frame, not a compositor rebuild.
        end
        if s == "HighlightAlignment" and section ~= s then
            local m = module("highlightlab")
            if m then
                highlightLab = m.create(cfg, static, c)
            else
                notice = "Ring alignment unavailable"
                s = "Settings"
            end
        end
        local fromCheck = section == "Check" and s == "Events"
        local point = consumeReturnPoint(s)
        navigation.count = 0
        local focusIndex = point and point.index
        navigation.focus = focusIndex and lvgl.hide and lvgl.show and { index = focusIndex } or nil
        section = s
    -- Retire callbacks before native teardown. A same-page reflow keeps them.
        pageGeneration = pageGeneration + 1
        page, layout, buildingBlock, themeBackdrop = nil, nil, nil, nil
        lvgl.clear()
        btnInk, inkButtons, inkLabels = buttonInk(), {}, {}
        ui.active = nil
        rowH = max(30, (lvgl.UI_ELEMENT_HEIGHT or 24) + 8)
        local title = s == "Browse" and ("Preview " .. profiles.kind)
            or s == "Event" and cfg.events[eventIndex][2]
            or (s == "ColorEdit" and colorTitle) or titles[s] or "EdgeFX Studio"
        local subtitle
        if s == "Browse" then
            subtitle = safeGet(function() return profiles.browser and profiles.browser.status end, "")
        elseif s == "Check" then
            setup = {screen = point and point.screen or picked, issue = point and point.issue, title = title}
            title = safeGet(function() return setup.title end, title)
            if navigation.focus then navigation.focus.index = 14 end -- all possible report links and footer
            subtitle = "Saved files may omit recent edits"
        elseif s == "Sync" then
            setup = {screen = picked}
        elseif s == "Normal" or s == "Events" or s == "Power" or s == "Settings" then
            local fallback = s == "Settings" and "EdgeFX v" .. cfg.version or ""
            subtitle = safeGet(function()
                if notice and notice ~= "" then return notice end
                return s == "Normal" and profiles.savedAt and "Profile saved" or fallback
            end, fallback)
        elseif s == "Home" or s == "Event" then
            subtitle = safeGet(function()
                if s == "Home" then
                    if notice and notice ~= "" then return notice end
                    if exportTheme then return "Exit and save to export theme" end
                    if dirty then return "Unsaved changes" end
                end
                return eventStatus() or ""
            end, "")
        end
        local scrollTo, restoredPage
        -- A report with no links focuses its pinned Back button. Start
        -- at the first issue even if native focus scrolled the body down.
        local firstReport = s == "Check" and not point and type(lvgl.getScrollPos) == "function"
        if s == "Events" then
            eventPage = {controls = fromCheck and {} or nil}
        end
        if firstReport or (point and point.x ~= nil) or (eventPage and type(lvgl.getScrollPos) == "function") then
            local generation = pageGeneration
            local x, yy = firstReport and 0 or point and point.x, firstReport and 0 or point and point.y
            scrollTo = function()
            -- The constructor polls before it returns the page and before
            -- child controls set the scrollable extent.
                if not restoredPage or pageGeneration ~= generation or editorFault then return 0, 0 end
                if s == "Check" and setup.job then return 0, 0 end
                if eventPage and eventPage.top then
                    local top = eventPage.top
                    x, eventPage.top = nil, nil
                    return 0, top
                end
                if x ~= nil then
                    local first = x
                    x = nil
                    return first, yy
                end
            -- No supported way to unregister the callback. Pass through the
            -- native position after the one restore; never pin scrolling.
                local ok, currentX, currentY = pcall(lvgl.getScrollPos, restoredPage)
                if ok and type(currentX) == "number" and type(currentY) == "number" then
                    return currentX, currentY
                end
                return 0, 0
            end
        end
        -- Restore defaults turns off sync. A pending or failed toggle can
        -- leave the draft and the last applied theme out of step.
        local restoresTheme = (s == "Home" or s == "Settings") and (c[cfg.radioTheme] == 2 or themeState[cfg.radioTheme] == 2)
        if s == "Sync" or restoresTheme or (preview == 0 and c[cfg.radioTheme] == 2) then
            -- The page handle covers only the body. Hiding and showing an
            -- empty label behind it invalidates the header and body together
            -- after a theme write without disturbing focus or scroll.
            themeBackdrop = lvgl.label({ x = 0, y = 0, w = w, h = LCD_H, text = "" })
        end
        -- Reserve native scroll space so focus can reveal the last row
        -- above the footer as well as during a touch drag.
        local footer = s == "Home" or s == "Settings" or s == "Normal" or s == "HighlightAlignment"
            or s == "ColorEdit" or s == "Check"
        local back = action(function()
            if ui.dialog then
                lvgl.close(ui.dialog)
            elseif fc.dialog then
                lvgl.close(fc.dialog)
            elseif profiles.dialog then
                lvgl.close(profiles.dialog.object)
            elseif setup and setup.dialog then
                lvgl.close(setup.dialog)
            elseif exitDialog then
                lvgl.close(exitDialog)
            elseif s == "Home" then
                discard()
            elseif s == "Check" then
                go("Sync")
            elseif s == "Event" then
                go(eventParent)
            elseif s == "ColorEdit" then
                go(colorParent)
            elseif s == "Browse" then
                go(profiles.event and "Event" or "Normal")
            elseif s == "Normal" then
                go("Home")
            elseif (s == "Events" or s == "Power") and returnPointIndex("Check") then
                go("Check")
            elseif s == "Power" or s == "Sync" or s == "HighlightAlignment" then
                go("Settings")
            else
                go("Home")
            end
        end)
        navigation.runBack = nil
        page = lvgl.page({
            borderPad = footer and {bottom = 48} or nil,
            icon = headerIcon,
            title = title,
            subtitle = subtitle,
            back = back,
            scrollDir = lvgl.SCROLL_VER or lvgl.SCROLL_ALL,
            scrollTo = scrollTo
        })
        col = floor(w * .49)
        if s == "Power" or s == "HighlightAlignment" or s == "Normal" or s == "Event" or s == "Events" then
            rowH = 40
            col = w < 400 and 156 or 168
        end
        cw = w - col - 12
        y = 6
        if s == "Home" then
            ui.home()
        elseif s == "Settings" then
            ui.summaries()
            ui.setting(titles.Power, "leds", function() return ui.leds end, "Power")
            ui.setting(titles.HighlightAlignment, "alignment", function() return ui.alignment end, "HighlightAlignment")
            ui.setting(titles.Sync, "radio", function() return ui.sync end, "Sync")
            ui.footer(ui.icon.restore .. " Restore defaults", ui.restore)
        elseif s == "Browse" then
            profiles.browse()
        elseif s == "FC" then
            -- Keep the progress dialog on the running Tool layer. Home
            -- callbacks are retired and Back still stops the transaction.
            local top = warningPanel("Keep the FC disarmed", "Stay on this screen.")
            local height = (LCD_H or 320) < 300 and 106 or 159
            ui.group(ui.icon.upload .. " BETAFLIGHT", 8, top, w - 16, height)
            ui.rect(14, top + 27, w - 28, height - 33, COLOR_THEME_PRIMARY2, 4)
            local narrow = w < 420
            local x, yy = narrow and 18 or 26, top + (height < 120 and 32 or 47)
            ui.rings(x, yy)
            x = x + (narrow and 73 or 79)
            ui.caption(function() return fc.job and fc.job.message or "" end,
                x, yy + 6, w - x - (narrow and 18 or 26), narrow and SMLSIZE or STDSIZE)
            local edge, side = narrow and 18 or 26, narrow and 68 or 88
            local sendX, saveX = edge + side + 8, w - edge - side
            local p = {width = saveX - 8 - sendX}
            fc.progress = p
            p.count = ui.caption("", saveX, yy + (narrow and 6 or 2), side,
                narrow and SMLSIZE or MIDSIZE, RIGHT)
            local short = height < 120
            local barY, barH = yy + (short and 36 or 50), short and 8 or 12
            p.check = ui.rect(edge, barY, side, barH, COLOR_THEME_SECONDARY2, 4)
            p.track = ui.rect(sendX, barY, p.width, barH, COLOR_THEME_SECONDARY2, 4)
            p.fill = ui.rect(sendX, barY, 1, barH, COLOR_THEME_SECONDARY1, 4)
            p.save = ui.rect(saveX, barY, side, barH, COLOR_THEME_SECONDARY2, 4)
            lvgl.hide(p.track)
            lvgl.hide(p.fill)
            lvgl.hide(p.save)
            local labelY = barY + barH + (short and 2 or 8)
            p.checkLabel = ui.caption("Check", edge, labelY, side, SMLSIZE)
            p.sendLabel = ui.caption("Send", sendX, labelY, p.width, SMLSIZE)
            ui.caption("Save", saveX, labelY, side, SMLSIZE)
            y = top + height + 8
            startLayout()
            block(function() return not p.saving end, function()
                ui.info("Press RTN to cancel.", floor(w / 2) - 70, y, 148)
            end)
        elseif s == "Sync" then
            toggle("EdgeTX theme sync", cfg.radioTheme, 168)
            ui.info("Matches the radio's menu colors to your palette.", 8, 46, w - 16)
            ui.group(ui.icon.list .. " SETUP", 8, 70, w - 16, 189)
            local function queue(kind)
                if setup.dialog then return end
                setup.prompt, setup.approved, setup.pending = nil, nil, kind
            end
            ui.button("1) User setup steps", openSetupGuide, 14, 97, w - 28, 36)
            ui.button("2) Set up EdgeFX RGB", function() queue("rgb") end, 14, 137, w - 28, 36)
            ui.button("3) Set up EdgeFX Screen", function()
                queue("findScreen")
                lvgl.show(setup.checkPanel)
            end, 14, 177, w - 28, 36, false, function()
                return not (setup.pending or setup.prompt or setup.dialog)
            end)
            ui.button("4) Check setup", function() go("Check") end, 14, 217, w - 28, 36)
            -- Native dialogs suspend run(), so use a floating panel during the sliced read.
            local width = min(w - 24, 340)
            local top = ((lvgl.PAGE_BODY_HEIGHT or (LCD_H or 320) - 45) - 72) // 2
            local panel = lvgl.box(page, {x = (w - width) // 2, y = top, w = width, h = 72,
                floating = true, scrollDir = lvgl.SCROLL_NONE or 0})
            lvgl.rectangle(panel, {x = 0, y = 0, w = width, h = 72, filled = true, color = ui.panelInk})
            lvgl.rectangle(panel, {x = 2, y = 2, w = width - 4, h = 68, filled = true, color = ui.panel})
            lvgl.label(panel, {x = 4, y = 24, w = width - 8, align = CENTER, color = ui.panelInk,
                text = "Checking saved screens...", font = w < 400 and SMLSIZE or STDSIZE})
            lvgl.hide(panel)
            setup.checkPanel = panel
        elseif s == "Check" then
            navigation.runBack = back
            local ok, job = pcall(function()
                return module("setupcheck").start(cfg, saved, c, key, identity, setup.screen, driver.count,
                    module, exportTheme, saveUncertain)
            end)
            if ok then setup.job = job end
            setup.progress = label("Checking setup...", 8, y)
            if not setup.job then showCheck(nil, "Check setupcheck.lua and reopen") end
        elseif s == "ColorEdit" then
            exactColor()
        elseif s == "Normal" then
            appearanceFields()
            col = w < 400 and 130 or 168
            cw = w - col - 12
            slider("Speed", 13, 25, 200, "%", nil, nil, function() return cfg.motion[c[1]].speed end)
            slider("Brightness", 14, 0, 100, "%", nil, nil, function() return c[1] ~= 20 end)
            startLayout()
            block(function() return cfg.motion[c[1]].tail end, function()
                slider("Tail length", 15, 1, 9)
            end)
            block(nil, function()
                ui.active = function() return cfg.motion[c[1]].direction == true end
                choice("Direction", 16, { "Reverse", "Forward" }, 1)
                ui.active = function() return cfg.motion[c[1]].mirror end
                toggle("Mirror rings", 12)
                ui.active = nil
            end)
            profiles.bar, profiles.button = ui.footer(ui.icon.save .. " Save custom profile", function()
                if not profiles.visible then return end
                openProfileDialog()
            end)
            updateProfileSave()
        elseif s == "HighlightAlignment" then
            row("Test direction", lvgl.choice, {
                title = "Test direction",
                values = { "Fixed up", "Fixed right", "Fixed down", "Fixed left", "Live sticks" },
                get = function()
                    return highlightLab.mode
                end,
                set = function(v)
                    highlightLab.mode = v
                end
            })
            if w >= 400 then label("Sticks") end
            local x = w >= 400 and min(176, w - 304) or left
            local half = (w - x - left) // 2
            ui.text(highlightLab.leftText, x, y + 8, half, SMLSIZE)
            ui.text(highlightLab.rightText, x + half, y + 8, half, SMLSIZE)
            y = y + rowH
            slider("Highlight width", cfg.highlightWidth, 75, 175, "%", 5)
            local function offset(name, index)
                exactSlider(name, cfg.min[index], cfg.max[index],
                    function() return c[index] end, function(v) put(index, v, markDirty) end, "°")
            end
            offset("Left offset", cfg.leftOffset)
            offset("Right offset", cfg.rightOffset)
            ui.footer(ui.icon.restore .. " Reset ring geometry", function()
                put(cfg.highlightWidth, cfg.defaults[cfg.highlightWidth])
                put(cfg.rightOffset, cfg.defaults[cfg.rightOffset])
                put(cfg.leftOffset, cfg.defaults[cfg.leftOffset])
            end, ui.icon.check .. " Apply & return", function()
                go("Settings")
            end)
        elseif s == "Events" then
            local viewport = lvgl.PAGE_BODY_HEIGHT or (LCD_H or 320) - 45
            if lcd.RGB and lvgl.circle then
                ringRows = {next = 1, black = lcd.RGB(0), dots = {}, height = viewport}
                for j = 0, 9 do
                    local angle = j * .6283185307
                    ringRows.dots[j + 1] = {type = lvgl.CIRCLE or "circle", radius = 4, filled = true,
                        x = 18 + floor(13 * math.cos(angle) + .5), y = 20 + floor(13 * math.sin(angle) + .5)}
                end
            end
            eventGroup("SYSTEM", {1, 2, 6, 7, 8, 9, 12, 19})
            eventGroup("CONTROL", {3, 4, 5, 13, 14, 15, 16})
            eventGroup("ARM / DISARM", {10, 11, 17, 18}, armSettings)
            -- RC1 snaps offsets within 70 px of the end to the bottom.
            -- Leave enough scroll range to land with the Arm heading visible.
            local extent = eventPage.armTop + viewport + 72
            if extent > y then control(lvgl.label, {x = 0, y = extent - 1, h = 1, w = 1, text = ""}) end
            if ringRows and #ringRows == 0 then ringRows = nil end
        elseif s == "Event" then
            local e = cfg.events[eventIndex]
            local id = e[1]
            appearanceFields(id)
            col, cw = 112, w - 124
            slider("Speed", cfg.eventSpeedSlots[id], 25, 200, "%", 1, function()
                -- Event timing is independent of presets and normal profiles.
                markDirty()
                editorCache.speedEdit = true
                if ringRows then ringRows[1].speedChanged = true end
                editorCache.fixed = editorCache.fixed or { event = id }
            end, function()
                local mode = c[id] - cfg.actionOffset
                return mode > 0 and cfg.motion[mode].speed
            end)
            local durationSlot = cfg.eventDurationSlots[id]
            local playW = w < 400 and 72 or 96
            local playX = w - 12 - playW
            if w < 400 then col = 76 end
            ui.text("Duration", left, y + 8, col - left - 4, SMLSIZE)
            ui.active = function() return c[id] ~= 1 end
            if durationSlot then
                local durations = { 50, 100, 200, 300, 500, 1000, 0 }
                local labels = { "0.5 s", "1 s", "2 s", "3 s", "5 s", "10 s", "Until next event" }
                -- Keep any exact saved duration selectable alongside the shortcuts.
                local ticks = c[durationSlot]
                local selected = ticks == 0 and #durations or 1
                while selected < #durations and durations[selected] < ticks do
                    selected = selected + 1
                end
                if durations[selected] ~= ticks then
                    table.insert(durations, selected, ticks)
                    table.insert(labels, selected, string.format("%d.%02d s", ticks // 100, ticks % 100))
                end
                control(lvgl.choice, {
                    title = "Duration", x = col, y = y, w = playX - col - 4, h = 34,
                    values = labels,
                    get = function() return selected end,
                    set = function(v)
                        put(durationSlot, durations[v])
                        selected = v
                    end
                })
            else
                ui.rect(col, y, playX - col - 4, 34, COLOR_THEME_DISABLED, 4)
                ui.text("While active", col + 20, y + 6, playX - col - 28, STDSIZE, buttonInk(COLOR_THEME_DISABLED))
            end
            ui.button(ui.icon.play .. " Play", function() playEvent(eventIndex) end, playX, y, playW, 34)
            ui.active = nil
        elseif s == "Power" then
            slider("Max Brightness", cfg.powerBrightness, 0, 100, "%")
            if w >= 440 then
                local half = (w - 20) // 2
                slider("Idle after", 21, 0, 300, "s", nil, nil, nil, left, half)
                slider("Dim to", 22, 0, 100, "%", nil, nil, nil, half + 12, half)
                y = y + rowH
            else
                slider("Idle after", 21, 0, 300, "s")
                slider("Dim to", 22, 0, 100, "%")
            end
            -- Give the throttle and rudder descriptions more room on narrow displays.
            if cw < 190 then
                col = floor(w * .34)
                cw = w - col - 12
            end
            colorIntensity()
            toggle("Track sticks", 11)
            ui.active = function() return c[11] == 1 end
            choice("Stick mode", 17, {
                "Automatic", "Throttle R, Rudder L", "Throttle L, Rudder L",
                "Throttle R, Rudder R", "Throttle L, Rudder R"
            }, 1)
            ui.active = nil
            choice("LED layout", 33, { "Auto (TX15)", "First 20 LEDs", "Generic strip" })
            startLayout()
            block(function() return c[11] == 0 end, function()
                ui.info("Turn on Track sticks to use Stick mode.", left, y, w - 16)
                y = y + 40
            end)
        end
        if layout then
            reflow()
        end
        if s ~= "Check" then restoreFocus() end
        restoredPage = page
        if ringRows and point then ringRows.top = point.y end
    end

-- EdgeTX tool lifecycle
-- --------------------------
    local function init()
        fc.ring = nil
        if not cfg or not engine or not events or not hardware or not lvgl then
            return
        end
        if type(getAvailableMemory) == "function" then
            local free = getAvailableMemory()
            if type(free) == "number" and free >= 0 and free < 16384 then
                error("Insufficient free heap")
            end
        end
        openedAt = clock()
        exportTheme, restart.created = false, nil
        savePending, themePending, themeModule = false, false, nil
        local loaded, result, reason = pcall(cfg.load)
        if not loaded or not result then
            settingsLoadFailed = loaded and reason or "settings"
            return
        end
        c = result
        local missingPatterns = cfg.validatePresets(c)
        saved = cfg.copy(c)
        themeState = saved
        key, identity = cfg.modelKey()
        dirty, saveUncertain = false, false
        notice = missingPatterns and "Missing patterns replaced with Solid" or ""
        exit = false
        detectPalette()
        profiles.preview = nil -- a repeated init must build the saved layout
        rebuild()
        savedCount = driver.count
        -- Studio has its own Lua state. Start automatic collection sooner
        -- and keep up with retired LVGL wrappers between page changes.
        -- No forced collection in navigation, LED updates or exit.
        if type(collectgarbage) == "function" then
            pcall(collectgarbage, "setpause", 110)
            pcall(collectgarbage, "setstepmul", 600)
        end
        profiles.nextSlot = 1
        ui.moment = 2
        drawSection("Home")
    end

-- The normal leave path has already selected the saved or discarded draft.
-- Reconcile before the firmware exposes the underlying native page.
    local function finishExit()
        if restart.dialog then return 0 end
        if restart.rgb or restart.theme then
            local reason = restart.rgb and "start RGB" or "refresh the theme list"
            if restart.rgb and restart.theme then reason = "start RGB\nand refresh the theme list" end
            local text = "After setup, you must restart your\ncontroller once to " .. reason .. "."
            if restart.theme then
                text = text .. "\nThen open SYS > Themes\nand activate EdgeFX."
            end
            local width, height = min(w - 16, 384), 36
            local body = restart.theme and 124 or 56
            -- The retired Home page can still say "Unsaved changes".
            lvgl.clear()
            restart.rgb, restart.theme = nil, nil
            local ok, dialog = pcall(lvgl.dialog, {
                title = "Restart required", w = width, h = body + height * 2 + 16,
                close = function() restart.dialog = nil end,
                children = {
                    {type = "label", x = 6, y = 6, w = width - 12, align = CENTER or 0,
                        font = w < 400 and SMLSIZE or 0, text = text},
                    {type = "button", x = 12, y = body + 4, w = width - 24, h = height,
                        text = "Got it! I'll restart my controller.", textColor = btnInk, press = function()
                            if restart.dialog and not pcall(lvgl.close, restart.dialog) then
                                editorFault = true
                            end
                        end}
                }
            })
            if ok and dialog then
                restart.dialog = dialog
                return 0
            end
        end
        stopFCPush()
        fc.ring = nil
        syncRadioTheme(c)
        return 2
    end

    local function run(event)
        if not c then
            if not lvgl and lcd and lcd.drawText then
                lcd.drawText(4, 10, "EdgeFX Studio: LVGL 2.11+ required", 0)
            end
            if event == EVT_VIRTUAL_EXIT or event == EVT_EXIT_BREAK then
                return 2
            end
            if lvgl then
                return 2
            end
            return 0
        end
        if exit then
            return finishExit()
        end
        -- With no focusable controls, RC1 can deliver RTN directly to run.
        -- Reuse page Back before the next read, unless it already queued navigation.
        if navigation.runBack and navigation.count == 0 and not pending and event
            and (event == EVT_VIRTUAL_EXIT or event == EVT_EXIT_BREAK) then
            navigation.runBack()
        end
        if pending then
            local s, opener = pending, navigation.opener
            pending = nil
            navigation.opener = nil
            if s == section then
                reflow()
            else
                rememberParent(s, opener)
                drawSection(s)
            end
        end
    -- Finish the bounded scan before deciding whether a name is new.
        if profiles.nextSlot then
            readNextProfile()
        elseif profiles.submission then
            storeProfile()
        end
        -- Keep the animation running during a drag. Round the 175 ms quiet
        -- interval up to whole 10 ms ticks. Leaving the page ends the wait.
        local now = clock()
        if previewAt then
            local age = time.elapsed(now, previewAt)
            if age < 0 then
                previewAt = now
            elseif age >= 18 then
                previewAt, sliderPending = nil, nil
            end
        end
        if previewRequest and not sliderPending then
            local i = previewRequest
            previewRequest = nil
            if section == "Home" or section == "Event" or (section == "ColorEdit" and colorEvent) then
                playEvent(i)
                now = clock() -- frame time must not precede the event start
            end
        end
        if profiles.savedAt then
            local age = time.elapsed(now, profiles.savedAt)
            if age < 0 or age >= 200 then profiles.savedAt = nil end
        end
        -- With no focusable control, RC1 delivers RTN to the standalone
        -- Tool's run() instead of the page's Back callback. Stop before
        -- polling a reply or sending another fragment.
        if section == "FC" and fc.job and event and (event == EVT_VIRTUAL_EXIT or event == EVT_EXIT_BREAK) then
            stopFCPush()
        end
        if fc.job then
            fc.job.tick(now)
            if fc.job.busy then
                updateFCProgress()
            else
                finishFCPush()
            end
        end
        if section == "FC" and not fc.job then
            drawSection("Home")
            if fc.result then showFCResult(fc.result, fc.effect or "") end
        end
        if fc.failure and section == "Home" then
            local message = fc.failure
            fc.failure = nil
            showFCResult(message)
        end
        if savePending then
            if time.elapsed(now, openedAt) < 0 then
                openedAt = now
            end
            if time.elapsed(now, openedAt) >= cfg.resumeGap + 10 then
                save()
                if exit then
                    return finishExit()
                end
            end
        end
        if profiles.browser then profiles.tick(now) end
        if themePending and not previewAt then
            local applied, reason = syncRadioTheme(profiles.preview or c)
            if setup and setup.themeToggled then
                setup.themeToggled = nil
                if not applied and not setup.pending and not setup.dialog then
                    local why = reason == "occupied" and "Shared memory is in use." or "Live colors couldn't update."
                    pcall(ui.warning, setup, "Theme preview unavailable",
                        why .. "\nContinue setup, then exit and save.")
                end
            end
        end
        if setup and setup.pending then
            runSetup()
            -- Keep the check visible through the final review, until its dialog is open.
            if not setup.pending then lvgl.hide(setup.checkPanel) end
        end
        if section == "Check" and setup.job then runCheck() end
        update(now)
        if eventPage and eventPage.controls then focusArmCondition() end
        if ringRows then updateRings(now) end
        return 0
    end

    local cleaned = false
    local function bail()
        editorFault = true
        if not cleaned then
            cleaned = true
            pcall(stopCheck)
            pcall(stopFCPush)
            fc.ring = nil
            if settingsLoadFailed and lvgl then
                pcall(lvgl.clear)
            end
            if saved and themeState then
                pcall(syncRadioTheme, saved)
            end
            if previewDriver then
                pcall(previewDriver.releaseFrom, savedCount)
                previewDriver = nil
            end
            renderer, baseRenderer, driver, highlightLab = nil, nil, nil, nil
            ringRows, eventPage = nil, nil
            pending, previewRequest, savePending = nil, nil, false
            previewAt, sliderPending = nil, nil
            navigation.parents, navigation.focus = {}, nil
            if engine then
                pcall(engine.clear)
            end
            editorCache.instances, editorCache.fixed = {}, nil
        end
        return 2
    end
-- A failed load never creates a draft or enters the editor. Build this page
-- once; idle ticks must not retry initialization, read storage or write files.
    local function settingsFailure(event)
        if settingsDismissed or event == EVT_VIRTUAL_EXIT or event == EVT_EXIT_BREAK then
            return bail()
        end
        if not settingsNoticeShown then
            pageGeneration = pageGeneration + 1
            lvgl.clear()
            btnInk, inkButtons = buttonInk(), {}
            local function dismiss()
                settingsDismissed = true
            end
            local patternFailed = settingsLoadFailed == "patterns"
            page = lvgl.page({
                icon = headerIcon,
                title = patternFailed and "Pattern check failed" or "Settings load failed",
                back = action(dismiss),
                borderPad = {bottom = 48},
                scrollDir = lvgl.SCROLL_VER or lvgl.SCROLL_ALL
            })
            local top = warningPanel(patternFailed and "An animation could not be checked."
                or "Saved settings could not be loaded.", "Nothing was changed or reset.")
            local secondWrap = w < 380 and 18 or 0
            local height = (patternFailed and 93 or 117 + (w < 460 and 18 or 0)) + secondWrap
            ui.group(ui.icon.list .. " HOW TO FIX IT", 8, top, w - 16, height)
            ui.rect(14, top + 27, w - 28, height - 33, COLOR_THEME_PRIMARY2, 4)
            local function step(number, text, offset)
                ui.caption(number, 26, top + offset, 16, STDSIZE)
                ui.caption(text, 46, top + offset + 2, w - 72, SMLSIZE)
            end
            step("1", "Exit and reopen Studio.", 35)
            step("2", patternFailed and "Still here? Copy the animation files to the radio again."
                or "Still here? Restore a backup of settings-v2.cfg.", 59)
            if not patternFailed then
                step("3", "No backup? Move settings-v2.cfg and settings-v2.cfg.bak aside.", 83 + secondWrap)
            end
            y = top + height + 8
            ui.info(patternFailed and "They go in /SCRIPTS/TOOLS/EdgeFX/animations"
                or "Both files are in /SCRIPTS/TOOLS/EdgeFX", 8, y, w - 16)
            ui.footer("Exit Studio", dismiss)
            settingsNoticeShown = true
        end
        return 0
    end
    local function safeInit()
        if editorFault or settingsLoadFailed then return end
        if not pcall(init) then
            editorFault = true
        end
    end
    local function safeRun(event)
        if editorFault then return bail() end
        if settingsLoadFailed then
            local ok, result = pcall(settingsFailure, event)
            if ok and not editorFault then return result end
            return bail()
        end
        local ok, result = pcall(run, event)
        if not ok or editorFault then return bail() end
        return result
    end
    return { init = safeInit, run = safeRun, useLvgl = true }

end
local ok, tool = pcall(boot)
if ok and type(tool) == "table" then return tool end
return {
    run = function()
        return 2
    end,
    useLvgl = true
}
