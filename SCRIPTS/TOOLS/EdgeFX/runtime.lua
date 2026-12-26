-- EdgeFX Studio runtime; native UI is not loaded here.

-- Load shared modules without loading the editor
-- ---------------------------------------------------
local function module(name)
    local chunk, reason = loadScript("/SCRIPTS/TOOLS/EdgeFX/" .. name .. ".lua", "tx")
    if chunk then
        return chunk()
    end
    return nil, reason
end
local initialConfig, settingsError = module("settings")
if not initialConfig then error(settingsError or "settings.lua unavailable", 0) end
local hardware, hardwareError = module("hardware")
if not hardware then error(hardwareError or "hardware.lua unavailable", 0) end
local timeChunk, timeError = loadScript("/SCRIPTS/edgefxtime.lua", "tx")
if not timeChunk then error(timeError or "edgefxtime.lua unavailable", 0) end
local time = timeChunk()

-- Only these storage functions survive ordinary runtime execution.
-- Full validation tables are released after a reload. Editor metadata is never loaded.
local readSettings, modelKey, path = initialConfig.readSettings, initialConfig.modelKey, initialConfig.path
local renderer, driver, signature, last, fullAt, key, identity, wakeAt
local resumeGap = initialConfig.resumeGap
local clock = getTime
local link, nextLink, linkBase, linkAccent, linkHighlight
local radioTheme, themeFailed, linkFailed
-- Verify once after one second in case EdgeTX loaded its theme after the first RGB callback.
local themeAt, themeColors
local function applyRadioTheme(c, verify)
    if themeFailed then return end
    local ok = pcall(function()
        radioTheme = radioTheme or module("radiotheme")
        if not radioTheme then
            error("Theme unavailable")
        end
        radioTheme.apply(c, verify)
    end)
    if not ok then
        themeFailed = true
    end
end
-- Optional module setup and packing share one failure boundary on reload.
local function prepareLink(c)
    local writer = link or module("screenlink")
    if type(writer) ~= "table" or type(writer.pack) ~= "function"
        or type(writer.send) ~= "function" or type(writer.clear) ~= "function"
        or not time.valid(writer.interval) or writer.interval <= 0 then
        return nil
    end
    linkBase = writer.pack(c[2], c[3], c[4])
    linkAccent = writer.pack(c[5], c[6], c[7])
    linkHighlight = writer.pack(c[8], c[9], c[10])
    return writer
end

-- Configuration reload and renderer construction
-- ---------------------------------------------------
local function reload(now)
    local raw, unknown
        raw, unknown = readSettings(path)
    local k, current = modelKey()
    local publishPalette = k ~= 0
    -- Even a layout with no LEDs owns a loaded configuration and palette.
    local sameModel = driver ~= nil and k == key and current == identity
    if sameModel and (unknown or raw == signature) then
        return
    end
    if unknown then error("Cannot confirm settings file is absent") end
    if type(getAvailableMemory) == "function" then
        local free = getAvailableMemory()
        if type(free) == "number" and free >= 0 and free < 16384 then
            error("Insufficient free heap for RGB initialization")
        end
    end
    local cfg = initialConfig or module("settings")
    initialConfig = nil
    if not cfg then
        error("Settings unavailable")
    end
    local c
        c = cfg.decodeFile(raw, path, sameModel)
    if not c then
        if sameModel then -- Keep the last good settings only for the same model.
            return
        end
        c = cfg.loadFallback(raw)
    end
    driver = hardware.create(c[33])
    local nextRenderer
    if driver.count > 0 then
        cfg.sanitizePatterns(c)
        -- Load only the renderer needed by this profile. Do not retain its factory.
        local factory, static
        -- Share axis IDs and immutable Pulse channels for this build only.
        local build = c[11] == 1 and {}
        local function make(appearance)
            if appearance[1] == 1 or appearance[1] == 20 or appearance[14] == 0 then
                static = static or assert(module("static"))
                return static.create(appearance, build)
            end
            factory = factory or assert(module("engine"))
            return factory.create(appearance, build)
        end
        local appearance = {}
        for i = 1, 18 do appearance[i] = c[i] end
        cfg.applyPower(c, appearance)
        local base = make(appearance)
        local arm = cfg.arm(c, k, current)
        -- With no cues or idle timer, arming only affects the brightness scale.
        local enabled = c[21] > 0 or (arm ~= 0 and c[34] ~= 100)
        if not enabled then
            for id in pairs(cfg.eventPaletteSlots) do
                if c[id] > 1 then
                    enabled = true
                    break
                end
            end
        end
        nextRenderer = base
        if enabled and appearance[14] > 0 then
            local events = module("events")
            if not events then
                error("Event engine unavailable")
            end
            local shared = { create = make }
            nextRenderer = events.create(c, base, arm, false, cfg, shared, shared, sameModel)
            cfg.palettes = nil
        end
        -- Only the renderers survive this build. Drop their factories before theme setup.
        factory, static, build = nil, nil, nil
    end
    -- Screen owns the per-widget choice. Publish independently of legacy settings.
    if link and not sameModel then
        if not pcall(link.clear, key) then
            link = nil;
            linkFailed = true
        end
    end
    nextLink = nil
    if not linkFailed and publishPalette
        and type(getShmVar) == "function" and type(setShmVar) == "function" then
        local ok, writer = pcall(prepareLink, c)
        if ok and writer then
            link = writer
        else
            link, linkFailed = nil, true
        end
    end
    -- Apply at first runtime execution and on saved settings changes, even
    -- when LED output is Off. Only cold runtime start schedules verification.
    if c[cfg.radioTheme] == 2 then
        applyRadioTheme(c, false)
        if key == nil and not themeFailed then
            themeAt = time.add(now, 100)
        end
        if themeAt then
            themeColors = themeColors or {}
            for i = 2, 10 do themeColors[i] = c[i] end
        end
    else
        themeAt, themeColors = nil, nil
        if radioTheme then
            pcall(radioTheme.restore)
            radioTheme = nil
        end
    end
    renderer = nextRenderer
    signature = raw
    key, identity = k, current
    fullAt = nil
end

-- Runtime lifecycle and scheduled rendering
-- ----------------------------------------------
local function reset()
    last = nil
    fullAt = nil
    wakeAt = nil
    nextLink = nil
    if renderer then
        renderer.reset()
    end
end

local function run()
    local now = time.normalize(clock())
    if last == now then return end
    local elapsed = last and time.elapsed(now, last)
    if elapsed and elapsed < 0 then
        reset()
        elapsed = nil
        if themeAt then
            themeAt = time.add(now, 100)
        end
    end
    local resumed = not elapsed or elapsed > resumeGap
    last = now
    if not resumed and wakeAt and not time.due(now, wakeAt) then return end
    -- The standalone editor pauses permanent scripts. A save is only
    -- committed after a pause longer than resumeGap. No periodic SD reads.
    if resumed then
        reload(now)
    end
    -- Independent of the LED driver, including a zero-LED configuration.
    if themeAt and (themeFailed or time.due(now, themeAt)) then
        applyRadioTheme(themeColors, true)
        themeAt, themeColors = nil, nil
    end
    local sharing = link and link.available and key ~= 0
    if sharing and (not nextLink or time.due(now, nextLink)) then
        nextLink = time.add(now, link.interval)
        if not pcall(link.send, key, linkBase, linkAccent, linkHighlight, now) then
            link, linkFailed = nil, true
        end
        sharing = link and link.available
    end
    if renderer then
        local force = not fullAt or time.elapsed(now, fullAt) >= renderer.heartbeat or resumed
        -- All renderer deadlines include event/input polls, not just animations.
        -- Never bypass a forced ownership heartbeat or a lifecycle resume.
        local due = renderer.nextAt
        if force or not due or time.due(now, due) then
            if renderer.frame(now, force) then
                driver.publish(renderer.colors, force)
                if force then
                    fullAt = now
                end
            end
        end
        wakeAt = time.earliest(now, renderer.nextAt or now, fullAt and time.add(fullAt, renderer.heartbeat) or now)
    else
        wakeAt = math.huge
    end
    -- The earliest deadline includes ownership, event/input work and palette
    -- publication. Between deadlines the callback only checks the clock.
    if sharing then
        wakeAt = time.earliest(now, wakeAt, nextLink)
    end
    if themeAt then
        wakeAt = time.earliest(now, wakeAt, themeAt)
    end
end

-- A fault in the cosmetic runtime is terminal for this instance. Do not
-- retry construction or touch hardware in the failure handler.
local failed = false
local function reportFailure(message)
    error("EdgeFX Studio stopped: " .. tostring(message), 0)
end
local function stop(message)
    failed = true
    renderer, driver, initialConfig, link, radioTheme, themeColors = nil, nil, nil, nil, nil, nil
    wakeAt, themeAt = nil, nil
    reportFailure(message)
end
local function safeRun()
    if failed then return end
    local ok, message = pcall(run)
    if not ok then
        stop(message)
    end
end
local function safeReset()
    if failed then return end
    local ok, message = pcall(reset)
    if not ok then
        stop(message)
    end
end
local result = { init = safeReset, run = safeRun, background = safeReset }
return result
