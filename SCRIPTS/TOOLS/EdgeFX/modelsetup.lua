-- Loaded only on request. EdgeTX model setters replace the entire row and
-- mark the active model dirty. Never use them to probe for available slots.
local M = {}
local blankSF = {switch = 0, func = 0, active = 0, repetition = 0, value = 0, mode = 0, param = 0}
local blankLS = {func = 0, v1 = 0, v2 = 0, v3 = 0, ["and"] = 0, delay = 0, duration = 0,
    state = false, persistent = false}

local function same(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    return true
end

local function rgbFunction()
    if FUNC_RGB_LED then return FUNC_RGB_LED end
    -- Stock 2.12.5 omits this Lua constant. dataconstants.h places
    -- FUNC_DISABLE_AUDIO_AMP between FUNC_SET_SCREEN and FUNC_RGB_LED.
    local _, _, major, minor, patch, os = getVersion()
    if os == "EdgeTX" and major == 2 and minor == 12 and patch == 5
        and FUNC_DISABLE_TOUCH and FUNC_SET_SCREEN == FUNC_DISABLE_TOUCH + 1 then
        return FUNC_SET_SCREEN + 2
    end
end

-- Switch positions and mixer sources are separate number spaces. Reserve
-- references even on disabled lines, including an inverted switch or source.
local function references(last, sourceLast, arm)
    local used = {}
    local function position(v)
        local n = math.abs(v) - last + 64
        if n > 0 and n <= 64 then used[n] = true end
    end
    local function source(v)
        local n = math.abs(v) - sourceLast + 64
        if n > 0 and n <= 64 then used[n] = true end
    end
    local function lines(count, read)
        local remaining = 64
        for channel = 0, 31 do
            local size = count(channel)
            assert(size >= 0 and size <= remaining and size % 1 == 0)
            remaining = remaining - size
            for line = 0, size - 1 do
                local item = read(channel, line)
                position(item.switch)
                source(item.source)
                -- Source-valued fields are offset by +/-1024 by api_model.cpp.
                if math.abs(item.weight) >= 1024 then source(math.abs(item.weight) - 1024) end
                if math.abs(item.offset) >= 1024 then source(math.abs(item.offset) - 1024) end
                if math.abs(item.curveValue) >= 1024 then source(math.abs(item.curveValue) - 1024) end
            end
        end
    end
    position(arm)
    lines(model.getInputsCount, model.getInput)
    lines(model.getMixesCount, model.getMix)
    for i = 0, 8 do position(model.getFlightMode(i).switch) end
    for i = 0, 2 do position(model.getTimer(i).switch) end
    return used, position, source
end

local function availableSwitch(used, position, source)
    local empty = {}
    for n = 1, 64 do
        local ls = model.getLogicalSwitch(n - 1)
        local f = assert(ls.func)
        if f == 0 then
            empty[n] = same(ls, blankLS)
        else
            position(ls["and"])
            if f == LS_FUNC_AND or f == LS_FUNC_OR or f == LS_FUNC_XOR or f == LS_FUNC_STICKY then
                position(ls.v1)
                position(ls.v2)
            elseif f == LS_FUNC_EDGE then
                position(ls.v1)
            elseif f ~= LS_FUNC_TIMER then
                source(ls.v1)
                if f == LS_FUNC_EQUAL or f == LS_FUNC_GREATER or f == LS_FUNC_LESS then source(ls.v2) end
            end
        end
    end
    for n = 64, 1, -1 do
        if empty[n] and not used[n] then return n end
    end
end

local function add(plan, n, desired, blank, get, set)
    plan[#plan + 1] = {index = n - 1, desired = desired, blank = blank, get = get, set = set}
end

local unavailable = "Model setup unavailable on this firmware."
local noFunction = "Need 1 free Special Function slot. Found 0.\n"

local function rgbConflict(n, sf, existing)
    return nil, "Check RGB Led at SF" .. n .. ". Use one enabled ON / edgefx / Repeat ON.", n, sf, existing
end

-- Shared read-only inspection for the review and the setup checklist.
function M.inspectRGB(last)
    local rgb, on = rgbFunction(), getSwitchIndex("ON")
    if not rgb or not setRGBLedColor or not applyRGBLedColors or on ~= last + 1 then
        return nil, unavailable
    end
    local runner = {func = rgb, switch = on, name = "edgefx", active = 1, repetition = 0}
    local free, lighting, mismatch
    for n = 64, 1, -1 do
        local sf = model.getCustomFunction(n - 1)
        if sf.func == rgb then
            if string.lower(sf.name) == "edgefx" then
                if lighting then return rgbConflict(n, sf, lighting) end
                lighting = n
                -- Check lower slots for other writers before suggesting a repair.
                if not same(sf, runner) then mismatch = sf end
            elseif sf.active ~= 0 then
                return rgbConflict(n, sf)
            end
        elseif not free and same(sf, blankSF) then
            free = n
        end
    end
    if mismatch then return rgbConflict(lighting, mismatch) end
    return runner, free, lighting
end

local function rgbResult(slot, added)
    local entry = "Special Function SF" .. slot
    if added then
        return "Added " .. entry .. " to run\nEdgeFX as your RGBLED script."
            .. "\nIt controls the radio's RGB lights.\nFinish setup, then exit and save."
    end
    return entry .. " is set to run\nEdgeFX as your RGBLED script"
        .. "\nto control the radio's RGB lights.\nNo changes were needed."
end

local function reviewRGB(plan, last)
    local runner, free, lighting = M.inspectRGB(last)
    if not runner then return nil, free end
    if not lighting then
        if not free then return nil, noFunction .. "Model unchanged." end
        add(plan, free, runner, blankSF, model.getCustomFunction, model.setCustomFunction)
        plan.restart = true
    end
    plan.summary = lighting and rgbResult(lighting, false) or "Add SF" .. free .. " ON / RGB Led / edgefx"
    return plan
end

function M.idleRule(act, arm)
    return {func = LS_FUNC_AND, v1 = -act, v2 = -arm, ["and"] = 0, v3 = 0,
        delay = 200, duration = 0, state = false, persistent = false}
end

function M.screenAction(screen)
    return {func = FUNC_SET_SCREEN, active = 1, repetition = 0, value = screen, mode = 0, param = 0}
end

local function screenDescription(logical, display, screen, name)
    if (LCD_W or 480) >= 480 then
        return "Logical Switch L" .. logical .. " and Special Function SF" .. display .. "."
            .. "\nAfter 20 seconds idle while disarmed, the radio"
            .. "\nswitches to Screen " .. screen .. " for the EdgeFX screensaver."
            .. "\nArm condition: " .. name
    end
    return "Logical Switch L" .. logical
        .. "\nand Special Function SF" .. display .. "."
        .. "\nAfter 20 seconds idle while disarmed,"
        .. "\nthe radio switches to Screen " .. screen
        .. "\nfor the EdgeFX screensaver."
        .. "\nArm condition: " .. name
end

local function reviewScreen(plan, last, screen, name)
    local sourceLast, act = getSourceIndex("L64"), getSwitchIndex("ACT")
    -- Both inspected color builds have 16 trainer sources between L64 and CH1.
    if not FUNC_SET_SCREEN or not LS_FUNC_AND or type(model.setLogicalSwitch) ~= "function"
        or not act or act ~= SWITCH_COUNT - 2 or not sourceLast or sourceLast ~= MIXSRC_CH1 - 17
        or MAX_OUTPUT_CHANNELS ~= 32 or model.getLogicalSwitch(64) then
        return nil, unavailable
    end
    local arm = plan.arm
    local idle = M.idleRule(act, arm)
    local jump = M.screenAction(screen)
    local used, position, source = references(last, sourceLast, arm)
    local free, display, logical, conflict
    for n = 64, 1, -1 do
        local sf = model.getCustomFunction(n - 1)
        position(sf.switch)
        -- Adjust GV modes 1 and 2 are Source and Source Raw. A constant
        -- with the same numeric value as a source does not reference it.
        if sf.func == FUNC_PLAY_VALUE or sf.func == FUNC_VOLUME or sf.func == FUNC_BACKLIGHT
            or (sf.func == FUNC_ADJUST_GVAR and (sf.mode == 1 or sf.mode == 2)) then source(sf.value) end
        if not free and same(sf, blankSF) then
            free = n
        elseif sf.func == FUNC_SET_SCREEN and sf.active ~= 0 then
            local index = sf.switch - last + 64
            local ls = index >= 1 and index <= 64 and model.getLogicalSwitch(index - 1)
            if sf.switch == -act or (ls and ls.func == LS_FUNC_AND and (ls.v1 == -act or ls.v2 == -act)) then
                -- Check the existing target against the saved widget after detection.
                jump.switch, jump.value = sf.switch, sf.value
                -- Match the configured rule regardless of its current truth value.
                idle.state = ls and ls.state == true
                if display or not ls or not same(ls, idle) or not same(sf, jump)
                    or sf.value < 1 or sf.value > 10 then
                    conflict = "Check existing inactivity action at SF" .. n .. " before setup."
                else
                    display, logical = n, index
                end
            end
        end
    end

    if not display then
        logical = availableSwitch(used, position, source)
        if not free or not logical then
            local shortage = free and "" or noFunction
            if not logical then shortage = shortage .. "No unused logical switch available.\n" end
            return nil, shortage .. "Model unchanged.", true
        end
    end
    if conflict then return nil, conflict end
    if screen == nil then return plan end -- Live preflight before reading the saved model.
    if screen < 1 or screen > 10 or screen % 1 ~= 0 then
        return nil, "Check the EdgeFX widget in Screen Settings."
    end
    if display and screen ~= jump.value then
        return nil, "Check existing inactivity action at SF" .. display .. " before setup."
    end

    plan.screenText = screenDescription(logical, display or free, screen, name)
    if display then
        plan.summary = "Already using\n" .. plan.screenText
        return plan
    end
    jump.switch = last - 64 + logical
    add(plan, logical, idle, blankLS, model.getLogicalSwitch, model.setLogicalSwitch)
    add(plan, free, jump, blankSF, model.getCustomFunction, model.setCustomFunction)
    plan.summary = "Add L" .. logical .. " idle 20s unless armed (" .. name .. ")\n"
        .. "Add SF" .. free .. " L" .. logical .. " to Screen " .. screen .. " once"
    return plan
end

function M.review(cfg, saved, draft, key, identity, kind, screen)
    local k, id = cfg.modelKey()
    if not id or string.sub(id, 1, 1) ~= "F" or identity ~= id or key ~= k then
        return nil, "Check the current model and reopen Studio."
    end
    local last = getSwitchIndex("L64")
    if not last or last ~= SWSRC_LAST or type(model.setCustomFunction) ~= "function"
        or model.getCustomFunction(64) then return nil, unavailable end
    local arm = cfg.arm(saved, k, id)
    local name = arm ~= 0 and math.abs(arm) <= last and getSwitchName(arm)
    if not name or name == "" then return nil, "Set and save Arm condition in Arm / disarm first." end
    local plan = {identity = id, arm = arm, modelKey = cfg.modelKey, kind = kind}
    local result, reason, shortage
    if kind == "rgb" then
        result, reason = reviewRGB(plan, last)
    elseif kind == "screen" then
        result, reason, shortage = reviewScreen(plan, last, screen, name)
    else
        return nil, unavailable
    end
    if not result then return nil, reason, shortage end
    if arm ~= cfg.arm(draft, k, id) then return nil, "Save the new arm condition and reopen Studio." end
    if getSwitchValue(arm) ~= false then return nil, "Check the arm condition and disarm before setup." end
    return result
end

local function check(row, value)
    return same(row.get(row.index), value)
end

local function sameModel(plan)
    local _, id = plan.modelKey()
    return id == plan.identity
end

local function write(plan, row)
    if not sameModel(plan) or getSwitchValue(plan.arm) ~= false or not check(row, row.blank) then return false end
    row.attempted = true
    row.set(row.index, row.desired)
    return sameModel(plan) and check(row, row.desired)
end

local function restore(plan, row)
    if not row.attempted then return true end
    if not sameModel(plan) then return false end
    local current = row.get(row.index)
    if same(current, row.blank) then return true end
    -- Never clear a different or unreadable assignment during recovery.
    if not same(current, row.desired) then return false end
    row.set(row.index, row.blank)
    return check(row, row.blank)
end

function M.apply(approved, plan)
    if approved.kind ~= plan.kind or approved.identity ~= plan.identity or approved.arm ~= plan.arm
        or approved.summary ~= plan.summary or #approved ~= #plan then
        return false, "Setup changed. Review it again."
    end
    for i, row in ipairs(plan) do
        local old = approved[i]
        if old.index ~= row.index or not same(old.desired, row.desired) then
            return false, "Setup changed. Review it again."
        end
    end
    for i, row in ipairs(plan) do
        local ok, verified = pcall(write, plan, row)
        if not ok or not verified then
            local restored = true
            for j = i, 1, -1 do
                local read, cleared = pcall(restore, plan, plan[j])
                if not read or not cleared then restored = false end
            end
            if restored then return false, "Setup stopped. No new entries remain." end
            return false, "Check these entries before retrying.\n" .. plan.summary
        end
    end
    if #plan == 0 then return true, plan.summary end
    if plan.kind == "rgb" then return true, rgbResult(plan[1].index + 1, true) end
    return true, "Added " .. plan.screenText
end
return M
