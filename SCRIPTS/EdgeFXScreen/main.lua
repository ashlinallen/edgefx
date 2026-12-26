-- EdgeFX Screen for EdgeTX.
-- SPDX-License-Identifier: GPL-2.0-only
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
local metadata = ... or assert(loadScript("/SCRIPTS/EdgeFXScreen/options.lua", "tx"))()
local options, names, titles, ids, count = metadata.options, metadata.names, metadata.titles, metadata.ids, metadata.count
local positions, choiceOffset = metadata.positions, metadata.choiceOffset
local fpsPeriods = metadata.fpsPeriods
local stickFactory, stickUnavailable
local function readSticks(w)
    if not stickFactory and not stickUnavailable then
        local chunk = loadScript("/SCRIPTS/EdgeFXScreen/sticks.lua")
        if chunk then
            local ok, m = pcall(chunk);
            if ok then
                stickFactory = m
            end
        end
        if not stickFactory then
            stickUnavailable = true
        end
    end
    if not stickFactory then return nil end
    if not w.input then
        w.input = stickFactory.create()
    end
    return stickFactory.sample(w.input, w.sticks, w.sensitivity)
end
local function rawStickSample(w)
    if stickUnavailable or w.sticks == 0 or w.sensitivity == 0 then return nil end
    local ok, value = pcall(readSticks, w)
    if ok then return value end
    stickUnavailable = true;
    stickFactory = nil;
    w.input = nil
    return nil
end
local stickSample=rawStickSample
local nextKey, prevKey = EVT_VIRTUAL_NEXT, EVT_VIRTUAL_PREV
local incKey, decKey = EVT_VIRTUAL_INC, EVT_VIRTUAL_DEC
local rightKey, leftKey = EVT_ROT_RIGHT, EVT_ROT_LEFT
local exitKey, exitBreak, exitFullScreen = EVT_VIRTUAL_EXIT, EVT_EXIT_BREAK, lcd.exitFullScreen
local enterKey = EVT_VIRTUAL_ENTER or EVT_ENTER_BREAK
local small = SMLSIZE or 0
local floor, min, max, random = math.floor, math.min, math.max, math.random
local fill, text, readClock = lcd.drawFilledRectangle, lcd.drawText, getTime
local function clock()
    return time.normalize(readClock())
end
local black, white = BLACK, WHITE
local getIndex, getSwitch = getSwitchIndex, getSwitchValue
-- One dedicated screensaver widget per model is the intended use. Keep the
-- random choice through setup-driven recreation in the same Lua VM.
local lastRandom
local link, themeFactory, themeUnavailable
local function loadModule(...)
    local ok, chunk = pcall(loadScript, ...)
    if not ok or not chunk then return end
    local loaded, module = pcall(chunk)
    if loaded and type(module) == "table" then return module end
end
if type(getShmVar) == "function" then
    local reader = loadModule("/SCRIPTS/EdgeFXScreen/screenlink.lua", "tx")
    if reader and reader.available and type(reader.receive) == "function"
        and time.valid(reader.interval) and reader.interval > 0 then
        link = reader
    end
end
local function number(v, d, a, b)
    v = tonumber(v)
    if not v or v ~= v then
        v = d
    end
    return max(a, min(b, v))
end
-- Decode native choice ordinals at the configuration boundary only.
-- An invalid saved ordinal falls back to Auto or Off.
local function choicePosition(v, limit)
    v = tonumber(v)
    if not v or v ~= v or v < choiceOffset or v > limit + choiceOffset or v ~= floor(v) then return 0 end
    return v - choiceOffset
end
local function updateSceneOptions(w, speed, sleep, sync)
    if w.sleep ~= sleep then
        w.active, w.nextPoll, w.sleeping = nil, nil, false
    end
    w.speed, w.sleep = speed, sleep
    if sync ~= nil and w.sync ~= sync then
        w.sync, w.linkAt, w.paletteStart = sync, nil, nil
    end
end
-- Keep the requested ID even if the file is temporarily absent. Only the
-- effective choice is Random in that case. Never persist the fallback.
local function setChoice(w, id)
    w.savedId = id
    local choice = positions[id] and id or 0
    if w.choice == choice then return end
    w.id, w.effect, w.state, w.error = nil, nil, nil, nil
    w.input, w.pendingFrame = nil, nil
    w.selectNew = w.choice ~= nil and choice == 0
    w.active, w.nextPoll, w.sleeping = nil, nil, false
    w.preview, w.previewReturn, w.choice = nil, nil, choice
end
local selection
-- The entry calls this once per new owner after the early theme check.
local function restore(w)
    if w.savedId ~= nil then return end
    selection = selection or loadModule("/SCRIPTS/EdgeFXScreen/selection.lua", "tx")
    if not selection then w.pickError = "module"; return end
    local ok, name = pcall(selection.identity)
    if not ok or not name then w.pickError = "model"; return end
    w.modelFile = name
    local read, id, reason = pcall(selection.load, name)
    if not read then w.pickError = "read"
    elseif id then setChoice(w, id)
    else w.pickError = reason end
end
local function update(w, o)
    if type(o) ~= "table" then
        o = {}
    end
    local fps = o.FPS ~= nil and choicePosition(o.FPS, #fpsPeriods - 1) or w.fps
        or (options[2][3] - choiceOffset)
    if w.fps ~= fps then
        w.preview, w.cadencePeriod = nil, nil
    end
    w.fps, w.framePeriod = fps, fpsPeriods[fps + 1]
    -- A changed native slot can arrive as zero before defaults are parsed.
    local speed = o.Speed == 0 and 100 or number(o.Speed, w.speedPct or 100, 25, 200)
    local sleep = number(o.Sleep, w.sleepSec or 60, 0, 300)
    local tracking = o["Stick tracking"]
    local sticks = tracking ~= nil and choicePosition(tracking, 2) or w.sticks or (options[5][3] - choiceOffset)
    local strength = tonumber(o["Stick strength"])
    -- A trip through percent and back can move a Lua32 float by one bit.
    local sensitivity = w.sensitivity or 1
    if strength and strength == strength then
        sensitivity = max(0, min(100, strength)) * 0.01
    end
    if w.sticks ~= sticks or w.sensitivity ~= sensitivity then
        w.input = nil;
        w.preview = nil
    end
    w.sticks, w.sensitivity = sticks, sensitivity
    -- A direct application caller may supply a stable ID. Native updates
    -- only carry the other settings and never reset the model selection.
    if o.EffectId ~= nil or w.choice == nil then setChoice(w, o.EffectId) end
    w.speedPct, w.sleepSec = speed, sleep
    local sync = o["Sync screensaver theme"]
    if sync ~= nil then sync = sync ~= 2 end
    updateSceneOptions(w, speed * 0.01, sleep * 100, sync)
    -- Keep the browsed effect when only its live settings change.
    if w.preview then updateSceneOptions(w.preview, w.speed, w.sleep, w.sync) end
end
local function create(zone, o)
    -- Keep the former Mystify default in effect initialization.
    local w = {zone = zone, faults = {}, trails = 6, sync = true}
    if getIndex and getSwitch then
        local act = getIndex("ACT")
        if act and act ~= 0 then
            w.act = act
        end
    end
    update(w, o)
    return w
end
local function pick(w, reroll)
    if count == 0 then return nil end
    if count == 1 then return ids[1] end
    if w.choice ~= 0 then return w.choice end
    local previous = w.id or lastRandom
    if previous and not positions[previous] then
        previous = nil
    end
    if previous and not reroll then return previous end
    local index
    if previous then
        index = random(1, count - 1)
        if index >= positions[previous] then
            index = index + 1
        end
    else
        index = random(1, count)
    end
    local id = ids[index]
    lastRandom = id
    return id
end
local function failEffect(w, message, detail, phase)
    if w.id then
        w.faults = w.faults or {}
        w.faults[w.id] = message
    end
    w.state, w.effect, w.pendingFrame, w.input = nil, nil, nil, nil
    w.error = message
    w.errorDetail = detail and string.sub(tostring(detail), 1, 128) or nil
    w.errorPhase = phase
end
-- The startup threshold is a free heap heuristic.
local EFFECT_HEAP_MIN = 16384
local function lowHeap() -- Loading the factory can eat into the scene's heap headroom.
    if type(getAvailableMemory) ~= "function" then return false end
    local ok, free = pcall(getAvailableMemory)
    return ok and type(free) == "number" and free >= 0 and free < EFFECT_HEAP_MIN
end
local function selectEffect(w, id)
    if w.id == id and w.effect then return end
    w.state, w.effect, w.error, w.id = nil, nil, nil, id
    w.errorDetail, w.errorPhase = nil, nil
    w.pendingFrame, w.input = nil, nil
    w.cadencePeriod = nil
    if not id then return end
    if w.faults and w.faults[id] then -- Do not retry a failed effect on each refresh.
        w.error = w.faults[id];
        return
    end
    if lowHeap() then
        failEffect(w, "Insufficient free heap");
        return
    end
    local ok, e = pcall(function()
        local path="/SCRIPTS/EdgeFXScreen/effects/" .. names[id] .. ".lua"
        local chunk = loadScript(path)
        if chunk then
            return chunk()
        end
    end)
    if not ok or type(e) ~= "table" or type(e.init) ~= "function"
        or type(e.advance) ~= "function" or type(e.draw) ~= "function"
        or type(e.step) ~= "number" or e.step ~= e.step or e.step <= 0 or e.step == math.huge then
        failEffect(w, "Effect unavailable; restart after changing files", not ok and e or nil, "load")
        return
    end
    w.effect = e
end
local function activity(w)
    if not w.act then return nil end
    local active = getSwitch(w.act)
    if active == true or active == 1 then return true end
    if active == false or active == 0 then return false end
    return nil
end
local function paletteColor(v)
    return type(v) == "number" and v >= 0 and v <= 0xffffff and v == floor(v)
end
local function pollTheme(w, now, resumed)
    local ok, b, a
    if w.sync and link and not themeUnavailable then
        if not resumed and w.linkAt then
            local age = time.elapsed(now, w.linkAt)
            -- During boot recheck the marker once per visible tick. A repaint
            -- in the same tick must keep waiting without another read.
            if age == 0 then return w.paletteStart ~= nil end
            if age > 0 and age < link.interval and not w.paletteStart then return end
        end
        w.linkAt = now
        local _, unpublished
        ok, b, a, _, unpublished = pcall(link.receive, nil, now)
        if not ok then
            themeUnavailable = true;
            b, a = nil, nil
        elseif unpublished and w.paletteStart then
            local elapsed = time.elapsed(now, w.paletteStart)
            if elapsed >= 0 and elapsed < link.interval then return true end
        end
    elseif not w.theme then
        return
    end
    if b ~= nil and not themeFactory then
        themeFactory = loadModule("/SCRIPTS/EdgeFXScreen/theme.lua")
        if not themeFactory or type(themeFactory.create) ~= "function" then
            themeUnavailable = true;
            b, a = nil, nil
        end
    end
    if b ~= w.themeBase or a ~= w.themeAccent then
        local theme
        if b ~= nil then
            local ok, t = pcall(themeFactory.create, b, a)
            if ok and type(t) == "table" and t.base == b and t.sourceAccent == a
                and paletteColor(b) and paletteColor(a)
                and paletteColor(t.primary) and paletteColor(t.accent) and paletteColor(t.highlight)
                and type(t.shade) == "function" and type(t.ramp) == "function" then
                theme = t
            else
                -- Other scenes drop their cached palette on their next refresh.
                themeUnavailable, b, a = true, nil, nil
            end
        end
        w.themeBase, w.themeAccent = b, a
        w.theme = theme
        if w.state and w.effect and w.effect.setPalette then
            w.effect.setPalette(w.state, w.theme)
        end
    end
end
local function textFits(label, font, width, height)
    if type(lcd.sizeText) == "function" then
        local ok, tw, th = pcall(lcd.sizeText, label, font)
        if ok and type(tw) == "number" and type(th) == "number" and tw > 0 and th > 0 then
            return tw <= width and th <= height
        end
    end
    return #label * 10 <= width and height >= 20
end
local function renderFrame(w, x, y, width, height, now, resumed)
    if w.width ~= width or w.height ~= height then
        w.width, w.height, w.state = width, height, nil
        w.pendingFrame = nil
    end
    w.seen = now
    if resumed or not w.active then
        w.last, w.active, w.nextPoll = now, now, now
        w.cadenceAt = now
        w.sleeping, w.sleepAt, w.input = false, nil, nil
    end
    if w.sleep > 0 and w.act and time.due(now,w.nextPoll) then
        w.nextPoll = time.add(now, w.sleeping and 50 or 25)
        local active = activity(w)
        if active ~= false then
            -- Unknown ACT also wakes the screen. Discard time spent asleep.
            if w.sleeping then
                w.last, w.cadenceAt = now, now;
                w.input = nil
            end
            if active then w.active = now end
            w.sleeping, w.sleepAt = false, nil
        elseif time.elapsed(now, w.active) >= w.sleep then
            w.sleeping = true;
            w.sleepAt = w.sleepAt or now
        end
    end
    if w.sleeping then
        w.input = nil
        -- Give short sleeps a grace period; then free the selected effect's
        -- geometry and code. Keep its ID, and never load files while asleep.
        if w.effect and w.sleepAt and time.elapsed(now, w.sleepAt) >= 3000 then
            w.state, w.effect, w.pendingFrame, w.theme, w.themeBase, w.themeAccent, w.linkAt = nil, nil, nil, nil, nil, nil, nil
        end
        fill(x, y, width, height, black);
        return
    end
    if w.effect and w.faults and w.faults[w.id] then
        failEffect(w, w.faults[w.id])
    end
    if not w.effect and not w.error and w.id then
        selectEffect(w, w.id)
    end
    if w.error or not w.effect then
        fill(x, y, width, height, black)
        local label = count == 0 and "No effects" or "Effect unavailable"
        local font = width >= 128 and 0 or small
        if not textFits(label, font, width - 4, height - 4) then
            label, font = "Error", small
            if not textFits(label, font, width - 4, height - 4) then return end
        end
        text(x + 2, y + 2, label, white + font)
        return
    end
    local waiting = pollTheme(w, now, resumed)
    if w.paletteStart then
        if waiting then
            fill(x, y, width, height, black)
            return
        end
        w.paletteStart = nil
    end
    -- Clock ticks are integral, including when an optional effect requests a
    -- fractional Auto step. Rebase when the effective cadence changes.
    local period = w.framePeriod
    if not period or period == 0 then period = math.ceil(w.effect.step) end
    if w.cadencePeriod ~= period then
        w.cadencePeriod = period
        w.last, w.cadenceAt = now, now
    end
    if w.state and w.effect.prepare then
        local ok, ready = pcall(w.effect.prepare, w.state)
        if not ok or type(ready) ~= "boolean" then
            failEffect(w, "Effect preparation failed", ready, "prepare")
            return
        end
        if not ready then -- Do not count preparation time as simulation time.
            w.last, w.cadenceAt = now, now
            fill(x, y, width, height, w.state.background or black)
            return
        end
    end
    -- Only late callbacks need separate actual and scheduled intervals.
    local ticks, phase
    if w.state and not w.pendingFrame then
        ticks = time.elapsed(now, w.last)
        phase = w.last == w.cadenceAt and ticks or time.elapsed(now, w.cadenceAt)
    end
    if not w.state then
        if lowHeap() then
            failEffect(w, "Insufficient free heap");
            return
        end
        -- Optional fourth argument lets an effect build its initial palette
        -- directly from the live theme, avoiding a duplicate default ramp.
        local ok, state = pcall(w.effect.init, width, height, w.trails, w.theme)
        if not ok or type(state) ~= "table" then
            failEffect(w, "Effect initialization failed", state, "init")
            fill(x, y, width, height, black)
            return
        end
        w.state = state
        if w.theme and w.effect.setPalette and not w.effect.initSetsPalette then
            w.effect.setPalette(w.state, w.theme)
        end
        w.last, w.cadenceAt = now, now
        if w.id ~= 1 then
            -- Split initialization and the initial projection into separate callbacks.
            w.pendingFrame = true
            fill(x, y, width, height, w.state.background or black)
            return
        end
    elseif w.pendingFrame then
        w.pendingFrame = nil
        local input = stickSample(w)
        local ready = w.effect.advance(w.state, 0, input, 0)
        w.last, w.cadenceAt = now, now
        if ready == false and w.effect.prepare then
            w.pendingFrame = true
            fill(x, y, width, height, w.state.background or black)
            return
        end
    -- A lower FPS limits geometry updates, not mandatory native repainting.
    -- Explicit FPS applies equally to all effects. Never catch up in a loop.
    elseif ticks > 0 and phase >= period then
        local dt = min(ticks, 50) * 0.01 * w.speed -- Seconds; cap real time at 0.5 s.
        -- Preserve the requested phase across early/late callbacks while dt
        -- still measures time since the actual advance. Carry at most one
        -- period of lateness; larger stalls rebase instead of building debt.
        w.cadenceAt = phase - period > period and now or time.add(w.cadenceAt, period)
        w.last = now
        local input = stickSample(w)
        -- Bounded time modulation; do not increase the callback cadence.
        if input and w.effect.stickSpeed ~= false then
            dt = min(1, dt * (1 + .45 * input.ly))
        end
        local ready = w.effect.advance(w.state, dt, input, ticks * .01)
        if ready == false and w.effect.prepare then
            w.pendingFrame = true
            fill(x, y, width, height, w.state.background or black)
            return
        end
    end
    if not w.effect.opaque then
        fill(x, y, width, height, w.state.background or black)
    end
    w.effect.draw(w.state, x, y)
end
-- One protected boundary per frame; never wrap individual drawing calls.
local function render(w, x, y, width, height, now, resumed)
    local alreadyFailed = w.error ~= nil
    local ok, err = pcall(renderFrame, w, x, y, width, height, now, resumed)
    if not ok then
        if alreadyFailed then
            error("Screen fallback failed")
        end
        failEffect(w, "Effect stopped after an error", err, "advance_or_draw")
        -- The next refresh displays the error; do not retry native drawing
        -- in the same callback after a failed native API call.
        return false
    end
    return true
end
local function normalRefresh(w, returning)
    local z = w.zone
    if type(z) ~= "table" then return end
    local x, y, width, height = z.x, z.y, z.w, z.h
    if type(x) ~= "number" or type(y) ~= "number" or type(width) ~= "number" or type(height) ~= "number"
        or x ~= x or y ~= y or width ~= width or height ~= height or x < 0 or y < 0 or width <= 0 or height <= 0
        or x % 1 ~= 0 or y % 1 ~= 0 or width % 1 ~= 0 or height % 1 ~= 0 or width > 4096 or height > 4096
        or (LCD_W and x + width > LCD_W) or (LCD_H and y + height > LCD_H) then
        return
    end
    if width < 64 or height < 48 then
        fill(x, y, width, height, black);
        return
    end
    local now = clock()
    local gap = w.seen and time.elapsed(now, w.seen)
    local resumed = not gap or gap < 0 or gap > 100
    -- The home view can paint before RGB runs. Only on its first visible
    -- refresh during boot, allow one publication interval before using defaults.
    if not gap and not returning and w.sync and now >= 0 and now < 1000 then
        w.paletteStart = now
    end
    -- A refresh gap alone is NOT a page-entry signal. Only reselect Random
    -- after a long absence while the native activity switch is inactive.
    -- The existing 20-second inactivity trigger meets this threshold.
    local reroll = not returning and w.choice == 0 and w.id and gap and gap >= 1000
        and activity(w) == false
    if count > 0 and (not w.id or w.selectNew or reroll or (not w.sleeping and not w.effect and not w.error)) then
        selectEffect(w, pick(w, w.selectNew or reroll))
        w.selectNew = nil
    end
    render(w,x,y,width,height,now,resumed or returning)

end

local function wheel(event)
    if event == 0 then return 0 end
    if event == nextKey or event == incKey or event == rightKey then return 1 end
    if event == prevKey or event == decKey or event == leftKey then return -1 end
    return 0
end
local pickErrors = {
    module = "Picker file missing",
    model = "Check model and reload",
    read = "Cannot read saved effect",
    invalid = "Check effect save files",
    write = "Save failed - check SD",
    uncertain = "Save uncertain - reload"
}
-- Keep the verified SD transaction separate from effect rendering.
local function savePreview(w, p)
    local id = p.random and 0 or p.id
    if selection and w.modelFile and w.pickError ~= "uncertain" then
        local ok, saved, reason = pcall(selection.save, w.modelFile, id)
        if ok and saved then
            setChoice(w, id)
            w.pickError, w.preview, w.previewReturn = nil, nil, true
            if exitFullScreen then exitFullScreen() end
            return
        end
        w.pickError = ok and reason or "uncertain"
    end
    local message = pickErrors[w.pickError] or pickErrors.model
    fill(0, LCD_H - p.fontHeight - 6, LCD_W, p.fontHeight + 6, black)
    text(5, LCD_H - p.fontHeight - 3, message, white + small)
end
-- Preview has its own temporary state. Only an explicit picker save commits.
local function previewRefresh(w, event)
    local now = clock()
    local p = w.preview
    if event == exitKey or event == exitBreak then
        -- Keep a marker until the first normal refresh, including if the
        -- radio returns to a different main page after leaving fullscreen.
        w.preview = nil
        w.previewReturn = true
        if exitFullScreen then
            exitFullScreen()
        end
        return
    end
    if not p then
        p = {speed = w.speed, trails = w.trails, sync = w.sync,
            sleep=w.sleep, act=w.act, sticks=w.sticks, sensitivity=w.sensitivity, faults=w.faults, framePeriod=w.framePeriod}
        w.preview = p
        local ok, _, fh = pcall(lcd.sizeText, "M", small)
        if not ok or type(fh) ~= "number" or fh ~= fh or fh < 1 or fh > 64 then
            fh = 12
        end
        p.fontHeight = floor(fh)
        local id = w.id or (w.choice ~= 0 and w.choice) or (positions[lastRandom] and lastRandom) or (count > 0 and ids[random(1, count)] or nil)
        p.random = w.choice == 0
        selectEffect(p, id)
    end
    local direction = wheel(event)
    local save = enterKey and event == enterKey
    if direction ~= 0 and count > 0 then
        local index = ((p.random and 0 or positions[p.id] or 0) + direction) % (count + 1)
        p.random = index == 0
        selectEffect(p, ids[index] or ids[random(1, count)])
        p.active, p.nextPoll, p.sleeping = now, now, false
    end
    local gap = p.seen and time.elapsed(now, p.seen)
    local resumed = not gap or gap < 0 or gap > 100
    local width, height = LCD_W, LCD_H
    if type(width) ~= "number" or type(height) ~= "number" or width % 1 ~= 0 or height % 1 ~= 0
        or width <= 0 or height <= 0 or width > 4096 or height > 4096 then
        return
    end
    if width < 64 or height < 48 then fill(0,0,width,height,black); return end
    local fh = p.fontHeight
    if save and p.ready and width >= 220 and height >= 56 + 2 * fh then
        return savePreview(w, p)
    end
    p.ready = false
    local bar = 2*fh+8
    -- The control strip is opaque; never render geometry underneath it.
    local renderHeight = height - bar
    if renderHeight < 48 then fill(0,0,width,height,black); return end
    if not render(p,0,0,width,renderHeight,now,resumed) then return end
        if p.sleeping or not p.id or width < 220 then
            fill(0, height - bar, width, bar, black)
        else
            p.ready = not p.error
            fill(0, height - bar, width, bar, black)
            text(5, height - bar + 2, p.random and "Random" or titles[p.id], white + small)
            local hint = p.error and "Wheel browse  RTN cancel" or pickErrors[w.pickError] or
                (p.random and w.savedId and w.savedId ~= w.choice and "Missing effect - using Random") or
                (enterKey and "Wheel browse  ENTER save  RTN cancel" or "Wheel browse  RTN cancel")
            if p.hint ~= hint or p.hintViewport ~= width then
                p.hint, p.hintViewport = hint, width
                local ok, tw = pcall(lcd.sizeText, hint, small)
                p.hintText = hint
                if ok and type(tw) == "number" and tw > width - 10 then
                    if hint == "Wheel browse  ENTER save  RTN cancel" then
                        p.hintText = "ENTER save  RTN cancel"
                    elseif hint == "Missing effect - using Random" then
                        p.hintText = "Missing - using Random"
                    end
                    if p.hintText ~= hint then ok, tw = pcall(lcd.sizeText, p.hintText, small) end
                end
                p.hintWidth = ok and type(tw) == "number" and tw == tw and tw >= 0 and tw <= width - 10 and tw or nil
            end
            if p.hintWidth then
                text(5, height - fh - 3, p.hintText, white + small)
            end
            local labelId = p.random and 0 or p.id
            if p.labelId ~= labelId or p.labelViewport ~= width then
                p.labelViewport = width
                p.label = ((positions[labelId] or 0) + 1) .. "/" .. (count + 1)
                local ok, tw = pcall(lcd.sizeText, p.label, small)
                p.labelId = labelId
                p.labelWidth = ok and type(tw) == "number" and tw == tw and tw >= 0 and tw <= width - 10 and tw or nil
            end
            local tw = p.labelWidth
            if tw then
                text(width - tw - 5, height - bar + 2, p.label, white + small)
            end
        end
end

local function refresh(w, event)
    if event ~= nil then
        previewRefresh(w, event)
        return
    end
    -- Handles both short EXIT and the firmware's long EXIT escape.
    local returning = w.preview ~= nil or w.previewReturn
    if returning then
        w.preview, w.previewReturn = nil, nil
    end
    normalRefresh(w, returning)
end
-- EdgeTX invokes background for hidden widgets. Do no animation there;
-- release inactive geometry and factory closures once after a long absence.
-- Keep the selected ID and configuration; reload only on the next visible use.
local function background(w)
    if w.preview then w.preview, w.previewReturn = nil, true elseif not w.effect and not w.theme then return end
    local seen = w.preview and w.preview.seen or w.seen
    if not seen then return end
    local now = clock()
    if time.elapsed(now, seen) < 0 or time.elapsed(now, seen) >= 3000 then
        w.state, w.effect, w.pendingFrame, w.preview = nil, nil, nil, nil
        w.theme, w.themeBase, w.themeAccent, w.linkAt, w.input = nil, nil, nil, nil, nil
    end
end
local function stopWidget(w)
    local fullscreen = w.preview ~= nil
    w.failed = true
    w.state, w.effect, w.preview, w.input, w.theme = nil, nil, nil, nil, nil
    -- A quarantined widget no longer processes preview input. Release the
    -- native fullscreen view now, so a Lua fault cannot strand its owner there.
    if fullscreen and type(exitFullScreen) == "function" then
        pcall(exitFullScreen)
    end
end
local function safeCreate(zone, o)
    local ok, w = pcall(create, zone, o)
    if ok then return w end
    return {zone = zone, failed = true}
end
local function guard(fn)
    return function(w, ...)
        if type(w) ~= "table" then return end
        if w.failed then
            -- Retain an explicit exit if the first native exit was unavailable
            -- or failed. Do not resume rendering.
            local event = ...
            if fn == refresh and event ~= nil and (event == exitKey or event == exitBreak)
                and type(exitFullScreen) == "function" then
                pcall(exitFullScreen)
            end
            return
        end
        local ok, err = pcall(fn, w, ...)
        if not ok then
            w.failureDetail = string.sub(tostring(err), 1, 160);
            stopWidget(w)
        end
    end
end
return {create = safeCreate, restore = restore, update = guard(update),
    refresh = guard(refresh), background = guard(background)}
