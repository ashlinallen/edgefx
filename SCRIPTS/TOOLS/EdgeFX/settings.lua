-- Runtime settings schema and persistence. EFX3 adds exact model identities.
local M = {}
-- Stable persisted schema limits, independent of which optional files exist.
-- Check against the catalog and full palette table when adding IDs (see audit tests).
M.patternMax, M.actionOffset, M.paletteMax = 30, 6, 38
local actionMax = M.patternMax + M.actionOffset

-- Animation IDs and persisted settings schema
-- ------------------------------------------------
-- Appearance slots 1–18:
-- 1: animation; 2–4: base RGB; 5–7: accent RGB; 8–10: highlight RGB.
-- 11: track sticks; 12: mirror; 13: speed; 14: brightness; 15: tail.
-- 16: direction; 17: stick mode; 18: retired snap-right slot (reserved).
-- The three parallel arrays must retain identical slot ordering.
-- Bioluminescence (preset 13, Caustic pattern 22, palette 24) without loading the editor catalog.
M.defaults = { 22, 3, 20, 70, 0, 225, 150, 125, 95, 255, 1, 1, 100, 80, 3, 1, 0, 0 }
M.min = { 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 0, 1, 0, 0, 0 }
M.max = { M.patternMax, 255, 255, 255, 255, 255, 255, 255, 255, 255, 1, 1, 200, 100, 9, 1, 4, 0 }

local defaults, minimum, maximum = M.defaults, M.min, M.max
local function add(v, lo, hi)
    local n = #defaults + 1
    defaults[n] = v
    minimum[n] = lo
    maximum[n] = hi
end

-- Event settings and model-specific arming slots
-- ---------------------------------------------------
-- 19 startup,20 wake,21 idle seconds,22 idle brightness,23 switches,24 trims,
-- 25 stick limit,26 telemetry up,27 telemetry down,28 low battery,29 critical,
-- 30 arm,31 disarm,32 flight mode,33 layout,34 armed brightness,35 retired,
-- 36 movement,37 neutral,38 throttle low,39 throttle rising,40 onward model arm slots.
add(1, 1, actionMax)
add(1, 1, actionMax)
add(60, 0, 300)
add(15, 0, 100)
for i = 23, 32 do
    add(1, 1, actionMax)
end
add(1, 1, 3)
add(100, 0, 100)
add(1, 0, 1) -- Preserve both legacy EFX2/3 values in slot 35. Playback ignores it.
for i = 36, 39 do
    add(1, 1, actionMax)
end
-- Eight arm slots. Numeric keys are legacy hashes, strings identify exact models.
for i = 1, 8 do
    add(0, 0, 16777212)
    add(0, -32767, 32767)
end

-- Palette 1 uses the original event tint; 2 explicitly uses the normal palette.
-- Above 2, ID 28 selects Custom and the other IDs select named palettes.
local armEnd = #M.defaults
M.armEnd = armEnd
M.eventPaletteSlots = {}
-- Persisted event palette IDs; do not reorder these.
local stateIds = { 72, 73, 74 } -- armed, disarmed, inactive
M.eventIds = { 19, 20, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 36, 37, 38, 39 }
for _, id in ipairs(M.eventIds) do
    M.eventPaletteSlots[id] = #M.defaults + 1
    add(1, 1, M.paletteMax) -- 35 palette slots, two built-in choices and Custom
end

-- Persistent states, event speeds and transition durations.
-- IDs 2–6 are retired; IDs 7–36 are unified animation IDs + 6.
for _ = 1, #stateIds do
    add(1, 1, actionMax) -- disabled/inherit by default
end
for _, id in ipairs(stateIds) do
    M.eventPaletteSlots[id] = #M.defaults + 1
    add(2, 1, M.paletteMax)
end
M.eventSpeedSlots, M.eventDurationSlots = {}, {}
for _, id in ipairs(stateIds) do M.eventIds[#M.eventIds + 1] = id end
for _, id in ipairs(M.eventIds) do
    M.eventSpeedSlots[id] = #M.defaults + 1
    add(100, 25, 200)
end
for _, id in ipairs(M.eventIds) do
    if id ~= 28 and id ~= 29 and id < 72 then
        M.eventDurationSlots[id] = #M.defaults + 1
        add(100, 0, 1000) -- hundredths of a second; 0 = until next event/state change
    end
end

-- Global brightness ceiling, independent of animation profiles.
local brightnessSlot = #M.defaults + 1
add(100, 0, 100)
M.powerBrightness = brightnessSlot
add(1, 1, 6) -- Preserve legacy EFX2/3 slot 112 on load and save. Playback ignores it.

-- The settings format reserves four constant slots.
for _ = 1, 4 do add(1, 1, 1) end

local intensitySlot = #M.defaults + 1
add(1, 1, 6)
M.intensityCurve = intensitySlot
-- Keep EFX2/3 values intact. Resolve Linear, 1.4/1.8 and 2.2/2.6/3.0
-- to Vivid, Accurate and Moody respectively for both Studio and playback.
M.intensityModes = { 1, 2, 2, 3, 3, 3 }

-- Physical ring phase offsets, independent of profiles/LCD.
local rightOffsetSlot, leftOffsetSlot = #M.defaults + 1, #M.defaults + 2
add(2, -180, 180)
add(2, -180, 180)
M.rightOffset, M.leftOffset = rightOffsetSlot, leftOffsetSlot

-- Global highlight width, in percent of the original Gaussian sigma.
local highlightWidthSlot = #M.defaults + 1
add(75, 75, 175)
M.highlightWidth = highlightWidthSlot
-- Accepted TX15 defaults, not mandatory values.

-- Per-action custom palette (three packed RGB888 colors) and
-- editor preset identity. Existing numeric IDs and slot positions remain stable.
M.customPalette = 28 -- preserve existing custom ID; later named IDs start at 29
-- Named palette positions and persistent event selections differ after Custom.
function M.eventPaletteId(index)
    return index + (index >= 26 and 3 or 2)
end
function M.paletteIndex(selected)
    if selected <= 2 or selected == M.customPalette then return nil end
    return selected - (selected > M.customPalette and 3 or 2)
end
M.eventCustomSlots, M.eventPresetSlots = {}, {}
M.normalPreset = #M.defaults + 1
add(13, 0, 32)
for _, id in ipairs(M.eventIds) do
    M.eventPresetSlots[id] = #M.defaults + 1
    add(0, 0, 32)
    M.eventCustomSlots[id] = #M.defaults + 1
    for i = 1, 3 do
        add(0, 0, 16777215)
    end
end

-- Preserve the legacy EFX2/3 field for rollback. Screen now owns sync.
M.screenSync = #M.defaults + 1
add(1, 1, 2)
M.radioTheme = #M.defaults + 1
add(1, 1, 2) -- 1 native, 2 live theme sync

-- Startup and reset defaults use current event action IDs.
local function eventDefault(id, action, speed, duration, base, accent, highlight)
    M.defaults[id] = action
    M.defaults[M.eventPaletteSlots[id]] = M.customPalette
    M.defaults[M.eventSpeedSlots[id]] = speed
    local slot = M.eventDurationSlots[id]
    if slot then
        M.defaults[slot] = duration
    end
    slot = M.eventCustomSlots[id]
    M.defaults[slot], M.defaults[slot + 1], M.defaults[slot + 2] = base, accent, highlight
end
-- Controller startup: Aurora preset, default speed and one-second duration.
M.defaults[19] = 12 + M.actionOffset
M.defaults[M.eventPaletteSlots[19]], M.defaults[M.eventPresetSlots[19]] = M.eventPaletteId(16), 7
eventDefault(20, 10, 200, 50, 0x000000, 0x00B878, 0x00E89A) -- wake: brief teal pulse
eventDefault(23, 10, 200, 50, 0x000000, 0xC58D00, 0xFFD000) -- switch: gold confirmation
eventDefault(25, 10, 200, 50, 0x000000, 0x0000C0, 0x0000FF) -- stick limit: blue pulse
eventDefault(26, 10, 100, 100, 0x000000, 0x00B000, 0x00FF00) -- telemetry connected: green pulse
eventDefault(27, 34, 175, 200, 0x500000, 0xC00000, 0xFF0000) -- telemetry lost: red breathing
eventDefault(28, 34, 75, nil, 0x704000, 0xE08000, 0xFFA000) -- low battery: slow amber breathing
eventDefault(29, 34, 175, nil, 0x800000, 0xE00000, 0xFF0000) -- critical battery: faster pure red breathing
-- Arm command: Custom preset, Pulse with the named White palette.
M.defaults[30], M.defaults[M.eventPaletteSlots[30]] = 10, M.eventPaletteId(8)
M.defaults[M.eventSpeedSlots[30]], M.defaults[M.eventDurationSlots[30]] = 150, 50
eventDefault(31, 10, 100, 100, 0x000000, 0x0060D0, 0x008CFF) -- disarm: blue cooldown
eventDefault(38, 10, 200, 50, 0x000000, 0x7800B0, 0xA000E0) -- throttle minimum: violet cooldown
eventDefault(39, 10, 200, 50, 0x000000, 0x009080, 0x00D8C0) -- throttle rising: teal pulse
eventDefault(72, 17, 100, nil, 0x000028, 0x00A0D0, 0x00C8FF) -- armed: cool throttle-responsive gauge

local actionSlots = {}
for _, id in ipairs(M.eventIds) do actionSlots[id] = true end

-- Apply limits only when constructing shaders, never on each LED frame.
function M.applyPower(c, appearance, eventId)
    appearance[14] = math.min(appearance[14], c[brightnessSlot] or 100)
    appearance[18] = 0
    appearance.rightOffset = c[rightOffsetSlot] or M.defaults[rightOffsetSlot]
    appearance.leftOffset = c[leftOffsetSlot] or M.defaults[leftOffsetSlot]
    if appearance[11] == 1 then
        appearance.highlightWidth = c[highlightWidthSlot] or M.defaults[highlightWidthSlot]
    end
    -- Status/event indications retain the previous highlight composition.
    -- The override is for decorative profiles, not higher-priority cues.
    local decorative = eventId == nil or eventId == 73 or eventId == 74
    appearance.blendHighlight = not decorative
    -- All transient cues and the armed state stay linear. Normal,
    -- disarmed and inactive decorative lighting may use the chosen curve.
    local curve = M.intensityModes[c[intensitySlot]] or 1
    if curve > 1 and decorative then
        appearance.intensityCurve = curve
    else
        appearance.intensityCurve = nil
    end
end

-- Settings serialization and SD-card persistence
-- ---------------------------------------------------
-- Studio and the lighting runtime share this storage path.
M.directory = "/SCRIPTS/TOOLS/EdgeFX/"
M.path = M.directory .. "settings-v2.cfg"
M.settingsTag, M.exactSettingsTag = "EFX2,", "EFX3,"
-- Shared lifecycle threshold, in 10 ms ticks; not a persisted setting.
M.resumeGap = 100

function M.copy(a)
    local b = {}
    for i = 1, #M.defaults do
        b[i] = a[i] or M.defaults[i]
    end
    return b
end

-- Each of eight keys can grow from eight digits to a tag and 64 hex
-- digits (1080 + 8 * 57). Profiles and reports keep their original reads.
local readLimit = 1537
function M.encode(a)
    local prefix = M.settingsTag
    for i = 40, armEnd, 2 do
        if type(a[i]) == "string" then
            prefix = M.exactSettingsTag
            break
        end
    end
    return prefix .. table.concat(a, ",", 1, #M.defaults) .. ",END\n"
end

function M.decode(s)
    if type(s) ~= "string" or #s >= readLimit or string.sub(s, -5) ~= ",END\n" then
        return nil
    end
    local prefix = string.sub(s, 1, #M.settingsTag)
    if prefix ~= M.settingsTag and prefix ~= M.exactSettingsTag then return nil end
    local count, a = #M.defaults, {}
    local lo, hi, decimal = M.min, M.max, tonumber
    local i = 0
    for v in string.gmatch(string.sub(s, #prefix + 1, -6), "[^,]+") do
        i = i + 1
        if i > count then return nil end
        -- Parse integers directly. The exact encode comparison below rejects
        -- whitespace, leading zeros, overflow and other noncanonical forms.
        local n = decimal(v, 10)
        if n then
            if n < lo[i] or n > hi[i] then return nil end
            if actionSlots[i] and n > 1 and n <= M.actionOffset then return nil end
            if i == highlightWidthSlot and n % 5 ~= 0 then return nil end
            a[i] = n
        elseif prefix == M.exactSettingsTag and i >= 40 and i <= armEnd and i % 2 == 0
            and string.match(v, "^[FN][0-9A-F]+$") then
            if #v > 65 or #v % 2 == 0 then return nil end
            for j = 40, i - 2, 2 do
                if a[j] == v then return nil end
            end
            a[i] = v
        else
            return nil
        end
    end
    if i ~= count or M.encode(a) ~= s then
        return nil
    end
    return a
end

local primaryPath, backupPath = M.path, M.path .. ".bak"
local function readRaw(path, limit)
    local f = io.open(path, "r")
    if not f then
        if type(fstat) == "function" and fstat(path) then
            error("Existing settings file unreadable")
        end
        return nil
    end
    local settings = path == primaryPath or path == backupPath
    local ok, s = pcall(io.read, f, limit or (settings and readLimit or 1201))
    local closed, closeResult = pcall(io.close, f)
    if not ok or type(s) ~= "string" or (not closed or closeResult == false) then
        error("Settings read failed")
    end
    return s
end
M.readRaw = readRaw

-- FatFs read errors can look like EOF, including an empty string.
function M.fileSizeMatches(path, raw)
    local ok, stat = pcall(fstat, path)
    return ok and type(stat) == "table" and stat.size == #raw
end

local function confirmAbsent(path)
    -- EdgeTX 2.12.5/3.0 RC1 hide the FatFs result from open/stat. FatFs
    -- checks the rename source first, then rejects '?' before any mutation.
    -- Only FR_NO_FILE (4) or FR_NO_PATH (5) confirms absence.
    if type(rename) ~= "function" then return false end
    local ok, result = pcall(rename, path, "/?")
    return ok and (result == 4 or result == 5)
end
M.confirmAbsent = confirmAbsent

-- Keep this reader independent of M so the runtime can release the schema.
function M.readSettings(path)
    local raw = readRaw(path)
    if raw ~= nil then return raw end
    return nil, not confirmAbsent(path)
end

-- Missing optional animation files do not invalidate the settings format.
-- Use Solid for normal and event appearances, including critical warnings.
function M.sanitizePatterns(c, available)
    local cache = {}
    if not available then
        local catalog = assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/patterncatalog.lua", "t"))()
        available = catalog.available
    end
    local function has(id)
        if cache[id] == nil then
            cache[id] = available(id)
        end
        return cache[id]
    end
    local changed = false
    if not has(c[1]) then
        c[1], c[M.normalPreset], changed = 1, 0, true
    end
    for _, id in ipairs(M.eventIds) do
        if c[id] > 6 and not has(c[id] - 6) then
            c[id], c[M.eventPresetSlots[id]], changed = 7, 0, true
        end
    end
    return changed
end

-- Even a valid record may be a short read ending exactly at END.
function M.decodeFile(raw, path, keepPrevious)
    -- A full buffer already proves the file exceeds the settings limit.
    if raw and #raw < readLimit and not M.fileSizeMatches(path, raw) then
        if keepPrevious then return nil end
        error("Incomplete settings read")
    end
    return M.decode(raw)
end

-- Only after a malformed or confirmed absent primary. Reuse the first read.
function M.loadFallback(raw)
    local backup, unknownBackup = M.readSettings(backupPath)
    if unknownBackup then
        error("Cannot confirm settings backup is absent")
    end
    local c = M.decodeFile(backup, backupPath)
    if c then return c end
    if raw ~= nil or backup ~= nil then
        error("RGB settings invalid: restore a valid settings file")
    end
    return M.copy(M.defaults)
end

function M.load()
    local raw, unknown = M.readSettings(M.path)
    if unknown then error("Cannot confirm settings file is absent") end
    return M.decodeFile(raw, M.path) or M.loadFallback(raw)
end

-- Model-specific arming assignments
-- --------------------------------------
function M.modelKey()
    if not model or not model.getInfo then
        return 0
    end
    local ok, info = pcall(model.getInfo)
    if not ok or type(info) ~= "table" then return 0 end
    local name = info.filename or info.name
    if type(name) ~= "string" or name == "" then
        return 0
    end
    local h = 1
    for i = 1, #name do
        h = (h * 31 + string.byte(name, i)) % 16777212
    end
    -- The first result remains the Screen protocol key. Keep filenames
    -- distinct from fallback display names, including punctuation and case.
    if #name > 32 then return h + 1 end
    local exact = string.gsub(name, ".", function(ch)
        return string.format("%02X", string.byte(ch))
    end)
    return h + 1, (info.filename and "F" or "N") .. exact
end

-- TX15 models without an explicit arm assignment default to SE down.
local tx15 = false
if getVersion then
    local _, target = getVersion()
    tx15 = type(target) == "string" and string.match(string.lower(target), "^tx15") ~= nil
end

function M.arm(c, key, identity)
    if key == 0 then
        return 0
    end
    local legacy
    for i = 40, armEnd, 2 do
        if identity and c[i] == identity then return c[i + 1] end
        if c[i] == key and legacy == nil then legacy = c[i + 1] end
    end
    if legacy ~= nil then return legacy end
    -- Resolve on this firmware instead of persisting a guessed switch index.
    -- An explicit per-model zero remains an opt-out from the default.
    if tx15 and getSwitchIndex and getSwitchValue and CHAR_DOWN then
        local id = getSwitchIndex("SE" .. CHAR_DOWN)
        if type(id) == "number" and id > 0 and getSwitchValue(id) ~= nil then return id end
    end
    return 0
end

return M
