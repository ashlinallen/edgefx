-- Read-only system event compositor. No channel/switch/GVAR writes.
local M = {}
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
local floor, min, max, abs = math.floor, math.min, math.max, math.abs

local function sw(name)
    if not getSwitchIndex or not getSwitchValue then
        return nil
    end
    local id = getSwitchIndex(name)
    if type(id) == "number" and id ~= 0 and getSwitchValue(id) ~= nil then
        return id
    end
end

local function source(name)
    if getFieldInfo and getValue then
        local f = getFieldInfo(name)
        if type(f) == "table" and f.id then
            return f.id
        end
    end
end

local function scaled(v, q)
    if v == 0 or q == 0 then
        return 0
    end
    return (((v >> 16) * q + 50) // 100) << 16
        | ((((v >> 8) & 255) * q + 50) // 100) << 8
        | (((v & 255) * q + 50) // 100)
end

-- Default event colors and priorities
-- ----------------------------------------
local colors = {
    [19] = { 130, 220, 255 },
    [20] = { 160, 230, 255 },
    [23] = { 100, 190, 255 },
    [24] = { 255, 220, 130 },
    [25] = { 255, 255, 255 },
    [26] = { 60, 255, 110 },
    [27] = { 255, 45, 10 },
    [28] = { 255, 130, 0 },
    [29] = { 255, 12, 0 },
    [30] = { 40, 255, 90 },
    [31] = { 80, 130, 255 },
    [32] = { 170, 90, 255 },
    [36] = { 170, 220, 255 },
    [37] = { 100, 150, 255 },
    [38] = { 80, 130, 255 },
    [39] = { 255, 170, 50 },
    [72] = { 40, 255, 90 },
    [73] = { 80, 130, 255 },
    [74] = { 100, 100, 180 }
}
-- Resolve one RGB channel of an event palette. Custom values are packed
-- in three slots; no per-frame allocation or palette lookup.
function M.paletteChannel(c, cfg, id, i)
    local selected = c[cfg.eventPaletteSlots[id]]
    if selected == cfg.customPalette and cfg.eventCustomSlots then
        local channel = (i - 2) % 3
        local packed = c[cfg.eventCustomSlots[id] + floor((i - 2) / 3)]
        return (packed >> ((2 - channel) * 8)) & 255
    end
    local palette = selected == 2 and c or selected > 2 and cfg.palettes[cfg.paletteIndex(selected)]
    return palette and palette[i] or colors[id][(i - 2) % 3 + 1]
end

-- Give each renderer an independent appearance.
function M.appearance(c, cfg, id)
    local appearance = {}
    for i = 1, 18 do appearance[i] = c[i] end
    if id then
        local selected = c[cfg.eventPaletteSlots[id]]
        if selected == cfg.customPalette and cfg.eventCustomSlots then
            -- Unpack each saved RGB triplet once when building the full palette.
            local slot = cfg.eventCustomSlots[id]
            for i = 2, 8, 3 do
                local packed = c[slot]
                appearance[i], appearance[i + 1], appearance[i + 2] =
                    (packed >> 16) & 255, (packed >> 8) & 255, packed & 255
                slot = slot + 1
            end
        elseif selected ~= 2 then
            for i = 2, 10 do appearance[i] = M.paletteChannel(c, cfg, id, i) end
        end
        appearance[1] = c[id] - 6
        appearance[13] = c[cfg.eventSpeedSlots[id]]
        appearance.eventPalette = true
    end
    if cfg.applyPower then cfg.applyPower(c, appearance, id) end
    return appearance
end

-- Direct stick/throttle cues preempt all other automatic transitions.
-- Persistent battery warnings retain priority in owner().
local priority = {
    [19] = 2,
    [20] = 2,
    [23] = 1,
    [24] = 1,
    [25] = 6,
    [26] = 3,
    [27] = 4,
    [30] = 5,
    [31] = 5,
    [32] = 1,
    [36] = 1,
    [37] = 1,
    [38] = 6,
    [39] = 6
}

-- Event engine initialization and source discovery
-- -----------------------------------------------------
function M.create(c, base, armId, tool, cfg, factory, static, suppressStartup, editorCache)
    -- Studio monitors live inputs but skips startup and lets manual previews take priority.
    local out = {}
    for i = 0, 19 do
        out[i] = 0
    end
    local idleTicks = c[21] * 100
    local idleId = idleTicks > 0 and sw("Act") or nil
    local teleId = (c[26] > 1 or c[27] > 1) and sw("Tele") or nil
    if not getSwitchValue or armId == 0 or (armId and getSwitchValue(armId) == nil) then
        armId = nil
    end
    local voltage, low, critical
    if (c[28] > 1 or c[29] > 1) and getGeneralSettings then
        local g = getGeneralSettings()
        voltage = source("tx-voltage")
        if type(g) == "table" then
            if c[28] > 1 and type(g.battWarn) == "number" then low = g.battWarn end
            if c[29] > 1 and type(g.battMin) == "number" then critical = g.battMin end
        end
    end
    local switchIds, trimIds, switchPrev, trimPrev = {}, {}, {}, {}
    -- Physical controls are value sources, not a list of boolean positions.
    -- Resolve IDs once; getValue(id) returns the current position (-1024/0/1024).
    if c[23] > 1 and getFieldInfo and getValue then
        local seen = {}
        local function addSwitch(name)
            local id = source(name) or source(string.upper(name))
            if not id or seen[id] then return end
            local info = getSwitchInfo and getSwitchInfo(id)
            if type(info) == "table" and info.type == 0 then return end
            if type(getValue(id)) == "number" then
                seen[id] = true
                switchIds[#switchIds + 1] = id
            end
        end
        for i = 97, 122 do
            addSwitch("s" .. string.char(i))
        end
        for i = 1, 16 do
            addSwitch("sw" .. i)
        end
    end
    -- Trim buttons remain boolean edges; never stop at the first logical switch.
    if c[24] > 1 and switches and getSwitchValue then
        local count = 0
        for id, name in switches() do
            count = count + 1;
            if count > 512 then
                break
            end
            if type(id) == "number" and id > 0 and id % 1 == 0 and type(name) == "string" and
                ((CHAR_TRIM and string.sub(name, 1, #CHAR_TRIM) == CHAR_TRIM) or
                 string.match(string.lower(name), "^trim") or string.match(name, "^[Tt][AERTeart][+-]$")) then
                trimIds[#trimIds + 1] = id
            end
        end
    end
    local stickIds, previous = {}, {}
    local detectMovement = c[36] > 1
    local detectNeutral = c[37] > 1
    local detectLimit = c[25] > 1
    local detectThrottle = c[38] > 1 or c[39] > 1
    local needAxes = detectMovement or detectNeutral or detectLimit
    if needAxes then
        stickIds[1] = source("ail")
        stickIds[2] = source("ele")
        stickIds[3] = source("rud")
    end
    if detectMovement or detectThrottle then
        stickIds[4] = source("thr")
    end
    -- A binding lasts for this build. Keep sampling even one bound axis through dropouts.
    local needSticks = stickIds[1] or stickIds[2] or stickIds[3] or stickIds[4]
    local samples = needSticks and {} or nil
    local firstStick = needAxes and 1 or 4
    local lastStick = (detectMovement or detectThrottle) and 4 or 3
    local fastEnabled = armId or idleId or #switchIds > 0 or #trimIds > 0 or needSticks
    local flightEnabled = c[32] > 1 and getFlightMode
    local slowEnabled = teleId or flightEnabled
    local idleScale, armedScale = c[22], c[34]
    local readSwitch, readValue = getSwitchValue, getValue
    local switchCount, trimCount = #switchIds, #trimIds
    local last, fastAt, slowAt, battAt, nextScan, activityAt
    local tele, armed, flight, battery = nil, nil, nil, 0
    local idle = false
    local level = 100
    local event, eventPri, eventEnd = 0, 0, 0
    local moving, neutral, limit, throttleLow = false, nil, nil, nil
    local lastMove, lastStickEvent = 0, -1000
    local manualPreview

    -- Build enabled renderers before the runtime starts. Switching state never
    -- opens an SD file or constructs a shader. Equal appearances share instances.
    -- Studio can preview any enabled cue, even without a live trigger.
    local function canPlay(id)
        if tool then return true end
        if id == 19 then return not suppressStartup end
        if id == 20 or id == 74 then return idleId end
        if id == 23 then return switchCount > 0 end
        if id == 24 then return trimCount > 0 end
        if id == 26 or id == 27 then return teleId end
        if id == 28 then return voltage and low end
        if id == 29 then return voltage and critical end
        if id == 30 or id == 31 or id == 72 or id == 73 then return armId end
        if id == 32 then return flightEnabled end
        -- Limit needs a known release, Neutral a known center. Both require
        -- three bound axes, even though a later sample can drop out.
        if id == 25 or id == 37 then return stickIds[1] and stickIds[2] and stickIds[3] end
        if id == 36 then return needSticks end
        return (id == 38 or id == 39) and stickIds[4]
    end
    local renderers, instances = {}, {}
    local fixed = editorCache and editorCache.fixed
    for _, id in ipairs(cfg.eventIds) do
        if c[id] > 1 and canPlay(id) then
            local appearance = fixed and fixed[id]
            local signature
            if appearance then
                signature = appearance.signature
            else
                -- Studio already has the catalog. Permanent playback needs it
                -- only for the first playable cue that uses a named palette.
                if not cfg.palettes and cfg.paletteIndex(c[cfg.eventPaletteSlots[id]]) then
                    local chunk = loadScript("/SCRIPTS/TOOLS/EdgeFX/palettes.lua", "tx")
                    cfg.palettes = assert(chunk and chunk(), "Event palettes unavailable")
                end
                appearance = M.appearance(c, cfg, id)
                signature = table.concat(appearance, ":", 1, 18)
                    .. (appearance.blendHighlight and ":Blend" or "")
                    .. (appearance.intensityCurve and ":G" .. appearance.intensityCurve or "")
                    .. (appearance.rightOffset and ":R" .. appearance.rightOffset .. ":L" .. appearance.leftOffset .. ":W" .. (appearance.highlightWidth or 0) or "")
                -- One color or event editor owns this cache. Palette 2 follows
                -- normal RGB, so it must refresh on every normal edit.
                if fixed and id ~= fixed.event and (fixed.event or c[cfg.eventPaletteSlots[id]] ~= 2) then
                    appearance.signature = signature
                    fixed[id] = appearance
                end
            end
            local renderer = instances[signature]
            -- Only the editor reuses renderers across configuration changes.
            -- Cache keys include every appearance field, so stale settings
            -- cannot survive a change. The caller replaces the cache each build.
            if not renderer and editorCache then
                renderer = editorCache.instances[signature]
                if renderer and c[id] > 6 and appearance[14] > 0 and factory.retain then
                    factory.retain(appearance)
                end
            end
            if not renderer then
                if appearance[14] == 0 then
                    appearance[1] = 20
                    renderer = static.create(appearance)
                else
                    local selectedFactory = (appearance[1] == 1 or appearance[1] == 20) and static or factory
                    renderer = selectedFactory.create(appearance)
                end
            end
            instances[signature] = renderer
            renderers[id] = renderer
        end
    end
    if editorCache then
        editorCache.instances = instances
    end
    -- Keep only runtime arbitration data. Full settings, palette metadata and
    -- construction factories are not needed after the renderers are prepared.
    local durations = {}
    for id in pairs(renderers) do
        local slot = cfg.eventDurationSlots[id]
        durations[id] = slot and c[slot] or 0
    end
    local startup = not tool and renderers[19] ~= nil
    local current, currentId, restartEvent, oldScale, fadeAt
    local result

    local function duration(id, manual)
        local ticks = durations[id] or 0
        if ticks == 0 then return manual and 300 or math.huge end
        return ticks
    end

    -- Event arbitration and state reset
    -- --------------------------------------
    local function fire(id, now, manual)
        -- Studio can explicitly preview Normal (the base renderer, ID 0).
        if not renderers[id] and not (tool and manual and id == 0) then
            -- Selecting a disabled moment releases the previous preview.
            if manual and manualPreview then
                event, manualPreview, restartEvent = 0, nil, false
            end
            return
        end
        local p = priority[id] or 6
        if not manual then
            if manualPreview then
                return
            end
            -- A latched cue yields to a later scan, but still competes by
            -- priority with other edges from this same input sample.
            if event ~= 0 and p < eventPri and (restartEvent or eventEnd ~= math.huge) then
                return
            end
        end
        event, eventPri, eventEnd = id, p, time.add(now, duration(id, manual))
        manualPreview = tool and manual
        restartEvent = true
    end

    local function reset(now)
        fastAt, slowAt, battAt, nextScan = nil, nil, nil, nil
        activityAt = now
        idle = false
        tele = nil
        armed = nil
        flight = nil
        battery = 0
        event, eventEnd, restartEvent = 0, 0, false
        manualPreview = nil
        level = 100
        moving = false
        neutral = nil
        limit = nil
        throttleLow = nil
        lastMove = now
        lastStickEvent = time.add(now, -1000)
        for i = 1, #switchIds do
            switchPrev[i] = nil
        end
        for i = 1, #trimIds do
            trimPrev[i] = nil
        end
        for i = 1, 4 do
            previous[i] = nil
        end
        current, currentId, oldScale, fadeAt = nil, nil, nil, nil
        result.nextAt = nil
    end

    -- Scheduled system and control polling
    -- -----------------------------------------
    -- Fast, slow and battery polls use 10 ms ticks: 10, 50 and 100 ticks.
    local function scan(now)
        -- Animation-only frames reuse the earliest input deadline.
        if nextScan and not time.due(now, nextScan) then return end
        local fast = fastEnabled and (fastAt and 10 - time.elapsed(now, fastAt) or 0)
        if fast and fast <= 0 then
            fastAt, fast = now, 10
            if armId then
                local a = readSwitch(armId)
                if a == nil and not manualPreview and (event == 30 or event == 31) then
                    event = 0
                elseif a ~= nil and armed ~= nil and a ~= armed then
                    -- Never let an obsolete arm transition survive a reversal.
                    if not manualPreview and (event == 30 or event == 31 or eventEnd == math.huge) then
                        event = 0
                    end
                    fire(a and 30 or 31, now)
                end
                armed = a
            end
            if idleId then
                local active = readSwitch(idleId)
                if active == true or (armed == true)
                then
                    activityAt = now
                    if idle then
                        idle = false
                        if eventEnd == math.huge and not restartEvent then
                            event = 0
                        end
                        fire(20, now)
                    end
                elseif active == false and not idle and time.elapsed(now, activityAt) >= idleTicks then
                    idle = true
                    if eventEnd == math.huge and not restartEvent then
                        event = 0
                    end
                end
            end
            local switchChanged = false
            for i = 1, switchCount do
                local v = readValue(switchIds[i])
                if type(v) == "number" and v == v and abs(v) < math.huge then
                    if switchPrev[i] ~= nil and v ~= switchPrev[i] then
                        switchChanged = true
                    end
                    switchPrev[i] = v
                else
                    switchPrev[i] = nil
                end
            end
            if switchChanged then
                fire(23, now)
            end
            for i = 1, trimCount do
                local v = readSwitch(trimIds[i])
                if v == true and trimPrev[i] == false then
                    fire(24, now)
                end
                trimPrev[i] = v
            end
            if needSticks then
                local moved, center, edge = false, true, false
                local th
                for i = firstStick, lastStick do
                    local id = stickIds[i]
                    local v = id and readValue(id)
                    if id then
                        samples[id] = v
                    end
                    if type(v) == "number" and v == v and abs(v) < math.huge then
                        if detectMovement then
                            if previous[i] and abs(v - previous[i]) >= 25 then
                                moved = true
                            end
                            previous[i] = v
                        end
                        if i < 4 then
                            local magnitude = abs(v)
                            if detectNeutral and magnitude > 60 then
                                center = false
                            end
                            if detectLimit and magnitude >= 990 then
                                edge = true
                            end
                        else
                            th = v
                        end
                    else
                        previous[i] = nil
                        if i < 4 then
                            -- An unreadable axis cannot prove center or release.
                            -- Other valid axes can still prove deflection or limit.
                            if center then center = nil end
                            if not edge then edge = nil end
                        else
                            throttleLow = nil
                        end
                    end
                end
                if detectMovement then
                    if moved then
                        lastMove = now
                        if not moving and time.elapsed(now, lastStickEvent) >= 100 then
                            fire(36, now)
                            lastStickEvent = now
                        end
                        moving = true
                    elseif time.elapsed(now, lastMove) >= 30 then
                        moving = false
                    end
                end
                if detectNeutral then
                    if neutral == false and center then
                        fire(37, now)
                    end
                    neutral = center
                end
                if detectLimit then
                    if limit == false and edge then
                        fire(25, now)
                    end
                    limit = edge
                end
                if detectThrottle and th then
                    local atMin = th <= (throttleLow and -940 or -980)
                    if throttleLow ~= nil and atMin ~= throttleLow then
                        fire(atMin and 38 or 39, now)
                    end
                    throttleLow = atMin
                end
            end
        end
        local slow = slowEnabled and (slowAt and 50 - time.elapsed(now, slowAt) or 0)
        if slow and slow <= 0 then
            slowAt, slow = now, 50
            if teleId then
                local v = readSwitch(teleId)
                if v ~= nil and tele ~= nil and v ~= tele then
                    fire(v and 26 or 27, now)
                end
                tele = v
            end
            if flightEnabled then
                local f = flightEnabled()
                if flight ~= nil and f ~= nil and f ~= flight then
                    fire(32, now)
                end
                flight = f
            end
        end
        local batt = voltage and (battAt and 100 - time.elapsed(now, battAt) or 0)
        if batt and batt <= 0 then
            battAt, batt = now, 100
            local v = readValue(voltage)
            if type(v) == "number" and v > 0 and v < math.huge then
                if critical and v <= critical + (battery == 29 and .15 or 0) then
                    battery = 29
                elseif low and v <= low + (battery == 28 and .15 or 0) then
                    battery = 28
                else
                    battery = 0
                end
            end
        end
        -- Compare remaining ticks, never absolute timestamps across clock wrap.
        nextScan = time.add(now, min(fast or math.huge, slow or math.huge, batt or math.huge))
    end
    -- Select one owner. Battery warnings override transitions; states sit below
    -- transitions. Manual previews temporarily override automatic indications.
    local function owner()
        if manualPreview then
            return event
        end
        if battery ~= 0 then
            return battery
        end
        -- Keep the editor on the selected appearance between edits.
        -- Actual battery warnings still take priority.
        if tool and result.editorPreview then return result.editorPreview end
        if event ~= 0 then
            return event
        end
        if idle and renderers[74] then
            return 74
        end
        if armed ~= nil then
            local id = armed and 72 or 73
            if renderers[id] then
                return id
            end
        end
        return 0
    end

    local function schedule(now, target, frozen)
        local n = nextScan
        if event ~= 0 or manualPreview then
            n = time.earliest(now, n, eventEnd)
        end
        if not frozen and target > 0 then
            n = time.earliest(now, n, current.nextAt or time.add(now, current.interval))
        end
        if level ~= target then
            n = time.earliest(now, n, time.add(now, 5))
        end
        result.nextAt = n
    end

    -- Only the current owner renders. Idle dimming freezes the last
    -- base frame; an explicitly configured inactive animation can keep moving.
    local function frame(now, force)
        if not last or time.elapsed(now, last) < 0 then
            reset(now)
        end
        last = now
        local deadline = result.nextAt
        if not force and deadline and not time.due(now, deadline) then
            return false
        end
        if startup then
            startup = false
            fire(19, now)
        end
        -- Release previews before polling so an edge at expiry is eligible.
        if (event ~= 0 or manualPreview) and time.due(now, eventEnd) then
            event, manualPreview, restartEvent = 0, nil, false
        end
        scan(now)
        local active = owner()
        -- IDs can share a renderer. A new owner or a replay starts its phase again.
        local switched = currentId ~= active or (restartEvent and active == event)
        restartEvent = false
        if switched then
            current, currentId = renderers[active] or base, active
            current.reset()
        end
        local target = 100
        if active == 0 or active == 72 or active == 73 or active == 74 then
            target = idle and idleScale or (armed and armedScale or 100)
        end
        local previewing = manualPreview or (tool and result.editorPreview)
        if previewing then
            target = 100
        end
        if switched and active ~= 0 and active < 72 then
            level = target -- event indications immediately own the full palette
        elseif level ~= target then
            local step = fadeAt and max(0, min(50, time.elapsed(now, fadeAt))) * 2 or 100
            if level < target then
                level = min(target, level + step)
            else
                level = max(target, level - step)
            end
        end
        fadeAt = now
        local frozen = idle and not previewing and (active == 0 or active == 73)
        local rendered = false
        local renderForce = force or switched or oldScale == 0
        if switched or (level > 0 and not frozen and
            (renderForce or not current.nextAt or time.due(now, current.nextAt))) then
            rendered = current.frame(now, renderForce, fastAt == now and samples or nil)
        end
        result.heartbeat = (frozen or level == 0) and 200 or current.heartbeat
        local repaint = force or switched or rendered or oldScale ~= level
        if repaint then
            if level == 100 then
                result.colors = current.colors
            elseif not switched and not rendered and oldScale == level and result.colors == out then
                -- Stable dimmed heartbeat reuses the previous packed output.
            else
                result.colors = out
                for i = 0, 19 do out[i] = scaled(current.colors[i], level) end
            end
            oldScale = level
        end
        schedule(now, target, frozen)
        return repaint or false
    end

    result = {
        frame = frame,
        colors = out,
        heartbeat = base.heartbeat,
        reset = function()
            last = nil
            result.nextAt = nil
        end,
        status = function()
            return armed, idle, battery, tele, owner()
        end
    }
    if tool then
        function result.test(id, now, deadline)
            result.nextAt = nil
            if not last then
                reset(now)
                last = now
            end
            fire(id, now, true)
            if deadline and manualPreview then eventEnd = deadline end
        end
        function result.previewDeadline(now)
            if manualPreview and last and time.elapsed(now, last) >= 0 then return event, eventEnd end
        end
    end
    return result
end

return M
