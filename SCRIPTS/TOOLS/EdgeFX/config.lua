-- Editor-only configuration facade. The permanent runtime loads settings.lua instead.
local function module(name)
    local chunk = loadScript("/SCRIPTS/TOOLS/EdgeFX/" .. name .. ".lua", "tx")
    if chunk then
        return chunk()
    end
end

local M = assert(module("settings"))

-- Checked against the product version during packaging.
M.version = "1.0.0-alpha.1"

-- Display labels and event metadata never enter the permanent runtime.
M.names = {
    "Solid",
    "Chase",
    "Comet",
    "Pulse",
    "Orbit",
    "Fusion",
    "Wave",
    "Rainbow",
    "Sparkle",
    "Radar",
    "Thrust",
    "Aurora",
    "Ember",
    "Warp",
    "Prism",
    "Runner",
    "Angel",
    false, -- retired pattern 18
    "Police",
    "Off",
    "Corona",
    "Caustic",
    "Eclipse",
    "Sync",
    "Command",
    "Monoeye",
    "Digital Rain",
    "Breathe",
    "Electric Aura",
    "Ornaments"
}

-- Editor-only motion relevance. Hidden settings retain their saved values.
-- Mirror UI relevance is not a renderer override; see engine.lua for physical orientation policy.
M.motion = {}
local speed = { [1] = false, [11] = false, [20] = false }
local tail = { [2] = true, [3] = true, [10] = true, [14] = true }
local direction = { [2] = true, [3] = true, [5] = true, [6] = true, [7] = true,
    [8] = true, [10] = true, [12] = true, [14] = true, [15] = true, [17] = true, [21] = true, [22] = true, [23] = true, [27] = true }
for i = 1, #M.names do
    M.motion[i] = { speed = speed[i] ~= false, tail = tail[i], direction = direction[i],
        mirror = i ~= 1 and i ~= 4 and i ~= 19 and i ~= 20 and i ~= 24 and i ~= 25
            and i ~= 27 and i ~= 28 and i ~= 29 and i ~= 30 }
end
M.actions = { [1] = "Disabled" }
for id, name in ipairs(M.names) do
    M.actions[id + 6] = name
end
M.events = {
    { 19, "Controller startup" },
    { 20, "Activity resumed" },
    { 23, "Switch changed" },
    { 24, "Trim pressed" },
    { 25, "Stick limit" },
    { 26, "Telemetry connected" },
    { 27, "Telemetry lost" },
    { 28, "Low radio battery" },
    { 29, "Critical radio battery" },
    { 30, "Arm command" },
    { 31, "Disarm command" },
    { 32, "Radio flight mode" },
    { 36, "Stick movement" },
    { 37, "Stick neutral" },
    { 38, "Throttle minimum" },
    { 39, "Throttle rising" },
    { 72, "Armed state" },
    { 73, "Disarmed state" },
    { 74, "Inactive state" }
}

-- Attach display names to a private palette table for the editor.
M.palettes = assert(module("palettes"))
local paletteNames = {
    "Fire and Ice",
    "Purple",
    "Blue",
    "Green",
    "Yellow",
    "Orange",
    "Pink",
    "White",
    "Sapphire",
    "Mecha-01",
    "Angel",
    false, -- palette 12 remains readable for saved event colors only
    "Neon",
    "Police",
    "Ember",
    "Aurora",
    "Christmas",
    "Halloween",
    "Mecha-02",
    "Mecha-79",
    "Powerscale",
    "Magical Girl",
    "Corona",
    "Bioluminescence",
    "Eclipse",
    "Mecha-00",
    "Mecha-Saza",
    "Mecha-Zak",
    "Matrix",
    "Glacier",
    false, -- retired palette 31
    "Stormy",
    "Sakura",
    "Wasabi",
    "Ultraviolet",
}
-- Editor-only development invariants: do not silently truncate newly added IDs.
assert(#paletteNames == #M.palettes and #M.palettes + 3 == M.paletteMax, "Palette schema/catalog mismatch")
M.eventPaletteNames = { "Event default", "Normal palette" }
for i = 1, #paletteNames do
    M.palettes[i][1] = paletteNames[i]
    M.eventPaletteNames[M.eventPaletteId(i)] = paletteNames[i]
end

M.eventPaletteNames[M.customPalette] = "Custom"

-- Curated looks: {label, pattern ID, named palette ID}. Append-only IDs.
-- Named normal presets start at 100% speed; event timing remains user-owned.
M.presets = {
    { "Ember", 13, 15 },
    { "Fire and Ice", 2, 1 },
    { "Mecha-01", 24, 10 },
    { "Angel", 17, 11 },
    false, -- retired preset 5
    { "Police", 19, 14 },
    { "Aurora", 12, 16 },
    { "Powerscale", 29, 21 },
    { "Magical Girl", 9, 22 },
    { "Sapphire Radar", 10, 9 },
    { "Neon Orbit", 5, 13 },
    { "Corona", 21, 23 },
    { "Bioluminescence", 22, 24 },
    { "Eclipse", 23, 25 },
    { "Christmas", 30, 17 },
    { "Halloween", 7, 18 },
    { "Mecha-02", 14, 19 },
    { "Mecha-79", 3, 20 },
    { "Mecha-00", 24, 26 },
    { "Mecha-Saza", 26, 27 },
    { "Mecha-Zak", 26, 28 },
    { "Matrix", 27, 29 },
}
M.presetNames = { "Custom" }

local catalog = assert(module("patterncatalog"))
assert(#M.names == M.patternMax and catalog.maxId == M.patternMax, "Pattern schema/catalog mismatch")
local failedPaths
M.availablePatterns, failedPaths = catalog.scan()
for id, present in pairs(M.availablePatterns) do
    if not present then
        M.names[id], M.actions[id + 6] = nil, nil
    end
end
for i, preset in ipairs(M.presets) do
    if preset and M.availablePatterns[preset[2]] then
        M.presetNames[i + 1] = preset[1]
    end
end
-- Only check failed probes for selected patterns. A temporary open failure
-- must not turn a saved choice into a writable Solid replacement.
local function patternsReadable(c)
    if not next(failedPaths) then return true end
    local absent = {}
    local function usable(id)
        local path = failedPaths[id]
        if not path or absent[path] then return true end
        absent[path] = M.confirmAbsent(path)
        return absent[path]
    end
    if not usable(c[1]) then return false end
    for _, id in ipairs(M.eventIds) do
        if c[id] > M.actionOffset and not usable(c[id] - M.actionOffset) then return false end
    end
    return true
end

local loadSettings = M.load
function M.load()
    local c = loadSettings()
    if not patternsReadable(c) then return nil, "patterns" end
    return c
end

local sanitize = M.sanitizePatterns
function M.sanitizePatterns(c)
    return sanitize(c, function(id)
        return M.availablePatterns[id]
    end)
end

function M.preset(c, id)
    local slot = id and M.eventPresetSlots[id] or M.normalPreset
    local index = c[slot] or 0
    local preset = M.presets[index]
    if not preset or not M.availablePatterns[preset[2]] then return 0 end
    if id then
        if c[id] ~= preset[2] + 6 or c[M.eventPaletteSlots[id]] ~= M.eventPaletteId(preset[3]) then return 0 end
    else
        if c[1] ~= preset[2] then return 0 end
        for i = 2, 10 do
            if c[i] ~= M.palettes[preset[3]][i] then return 0 end
        end
    end
    return index
end

function M.applyPreset(c, id, index)
    local slot = id and M.eventPresetSlots[id] or M.normalPreset
    local preset = M.presets[index]
    if preset and not M.availablePatterns[preset[2]] then
        preset = nil
    end
    c[slot] = preset and index or 0
    if not preset then return end
    if id then
        c[id], c[M.eventPaletteSlots[id]] = preset[2] + 6, M.eventPaletteId(preset[3])
    else
        c[1], c[13] = preset[2], 100
        for i = 2, 10 do c[i] = M.palettes[preset[3]][i] end
    end
end

function M.validatePresets(c)
    local missingPatterns = M.sanitizePatterns(c)
    c[M.normalPreset] = M.preset(c)
    for _, id in ipairs(M.eventIds) do
        c[M.eventPresetSlots[id]] = M.preset(c, id)
    end
    return missingPatterns
end

-- Sort labels only; all persisted pattern, palette and preset IDs are stable.
-- A choice maps its displayed position back to the original index.
function M.sortedChoices(names)
    local ids, labels, positions = {}, {}, {}
    for i, name in pairs(names) do
        if type(i) == "number" and type(name) == "string" then
            ids[#ids + 1] = i
        end
    end
    table.sort(ids, function(a, b)
        local first, second = string.lower(names[a]), string.lower(names[b])
        return first < second or (first == second and a < b)
    end)
    for i, id in ipairs(ids) do labels[i], positions[id] = names[id], i end
    return { labels = labels, ids = ids, positions = positions }
end

-- Editor-only settings mutation and SD writes.
local armEnd = M.armEnd
local readSettings = M.readSettings

-- FatFs can truncate before returning an open error. Never reopen for
-- writing. Only a verified empty file at a previously absent path is ours.
local function checkFailedOpen(path, previous, limit)
    local ok, raw = pcall(M.readRaw, path, limit)
    if not ok then return false end
    if not raw then return previous == nil and M.confirmAbsent(path) end
    if not M.fileSizeMatches(path, raw) then return false end
    if previous then return raw == previous end
    if raw ~= "" then return false end
    local removed, result = pcall(del, path)
    return removed and result == 0 and M.confirmAbsent(path)
end

local function writeVerified(path, desired, previous, cache, firstSettings)
    if previous == desired then return true end
    local function writeAndReadBack(raw)
        local openOk, file = pcall(io.open, path, "w")
        if not openOk or not file then return false, false end
        local writeOk, writeResult = pcall(io.write, file, raw)
        local closeOk, closeResult = pcall(io.close, file)
        if not writeOk or not writeResult or not closeOk or closeResult == false then return false, true end
        -- Readback errors must take the same bounded rollback path as a mismatch.
        local readOk, readback = pcall(M.readRaw, path, cache and cache.limit)
        return readOk and readback == raw, true
    end
    local saved, opened = writeAndReadBack(desired)
    if saved then return true end
    if not opened then
        if cache then
            if not previous then checkFailedOpen(path, nil, cache.limit) end
        elseif not checkFailedOpen(path, previous) then
            return false, "uncertain"
        end
    elseif previous then
        -- A complete new primary can still win on reload if restoration failed.
        if not writeAndReadBack(previous) and not cache then return false, "uncertain" end
    elseif cache then
        pcall(del, path) -- First creation at a confirmed absent path.
    else
        -- A complete first write would win over defaults or a recovered
        -- backup on resume. Reconcile once without repeating the write.
        local ok, raw = pcall(M.readRaw, path)
        if ok and raw and M.fileSizeMatches(path, raw) then
            if raw == desired then return true end
            -- Keep partial bytes for diagnosis. On a fresh card even an
            -- empty settings file blocks default loading until recovery.
            if not firstSettings and #raw < #desired and raw == string.sub(desired, 1, #raw) then return false end
            return false, "uncertain"
        end
        -- Only this newly created file is ours to remove.
        local removed, result = pcall(del, path)
        if not removed or result ~= 0 then return false, "uncertain" end
    end -- One rollback; failure remains visible.
    return false
end

-- Backup failure stops the save before the primary is opened for writing.
local function writeBackup(path, raw, previous)
    local saved, reason = writeVerified(path, raw, previous)
    return saved, reason and "backup"
end

-- Called only after the primary save succeeds. The derived cache is disposable.
function M.saveThemeCache(c, theme)
    local cache = assert(module("themecache"))
    local path = cache.path
    local previous = M.readRaw(path, cache.limit)
    if previous then
        if #previous >= cache.limit or not cache.owned(previous)
            or not M.fileSizeMatches(path, previous) then return false end
    elseif not M.confirmAbsent(path) or type(del) ~= "function" then
        return false
    end
    local desired = cache.encode(M.encode(c), theme.colors(c))
    if not desired then return false end
    return writeVerified(path, desired, previous, cache)
end

function M.save(a)
    local desired = M.encode(a)
    if not M.decode(desired) then
        return false
    end
    local previous, primaryUnconfirmed = readSettings(M.path)
    -- A prefix can itself be a valid record. Verify before claiming a
    -- no-op or rotating it over the last good backup.
    if primaryUnconfirmed or (previous and not M.fileSizeMatches(M.path, previous)) then return false end
    if previous == desired then
        return true
    end
    local valid = M.decode(previous) ~= nil
    local backupPath = M.path .. ".bak"
    local backup, backupUnconfirmed = readSettings(backupPath)
    if backupUnconfirmed then return false end
    -- Check the backup length without decoding another full settings table.
    if backup and not M.fileSizeMatches(backupPath, backup) then return false end
    if valid then -- Never overwrite a good backup with a corrupt primary.
        local saved, reason = writeBackup(backupPath, previous, backup)
        if not saved then return false, reason end
    end
    return writeVerified(M.path, desired, previous, nil, previous == nil and backup == nil)
end

function M.setArm(c, identity, v, key, replaceLegacy)
    -- A hash alone cannot prove ownership. Leave legacy entries available
    -- to other models and store this model's explicit override separately.
    if type(identity) ~= "string" then
        return false
    end
    local free, legacy
    for i = 40, armEnd, 2 do
        if c[i] == identity then
            c[i + 1] = v
            return true
        end
        if c[i] == key and key ~= 0 and not legacy then legacy = i end
        if c[i] == 0 and not free then
            free = i
        end
    end
    if not free and replaceLegacy then free = legacy end
    if not free then return false, legacy ~= nil end
    c[free] = identity
    c[free + 1] = v
    return true
end

-- Named animation profiles
-- ----------------------------
-- EFXLOOK2 appends the normal Base, Accent and Highlight channels.
local motion = { 1, 11, 12, 13, 14, 15, 16, 17 }
M.profileSlots = {}
for i, slot in ipairs(motion) do M.profileSlots[i] = slot end
for i = 2, 10 do M.profileSlots[#M.profileSlots + 1] = i end

function M.profileFields(legacy)
    return legacy and motion or M.profileSlots
end

local function encodeProfile(c, legacy)
    local s = legacy and "EFXLOOK1" or "EFXLOOK2"
    for _, index in ipairs(M.profileFields(legacy)) do
        local value = c[index]
        local v = type(value) == "number" and math.tointeger(value)
        if not v or v < M.min[index] or v > M.max[index] then return nil end
        s = s .. "," .. v
    end
    return s .. ",END\n"
end

local function decodeProfile(raw)
    local legacy = string.sub(raw, 1, 9) == "EFXLOOK1,"
    if not legacy and string.sub(raw, 1, 9) ~= "EFXLOOK2," then return nil end
    local slots = M.profileFields(legacy)
    local c = M.copy(M.defaults)
    local n = 0
    for value in string.gmatch(string.sub(raw, 10, -6), "[^,]+") do
        n = n + 1
        local index = slots[n]
        if not index or not string.match(value, "^%d+$") then return nil end
        c[index] = tonumber(value)
    end
    -- The encoder checks slot bounds and emits canonical integer text.
    if n ~= #slots or encodeProfile(c, legacy) ~= raw then
        return nil
    end
    c.legacy = legacy
    return c
end

local function readProfile(path, saving)
    local raw, unknown = readSettings(path)
    if unknown then error("Cannot confirm profile is absent") end
    if not raw then return nil end
    -- Check even a decodable prefix. Oversized files may use backup
    -- recovery, but a prefix must never become rollback data.
    if (saving or #raw < 1201) and not M.fileSizeMatches(path, raw) then
        error("Incomplete profile read")
    end
    local split = string.find(raw, "\n", 1, true)
    if split and split > 1 and split <= 21 then
        local name = string.sub(raw, 1, split - 1)
        -- Keep the exact spelling for replacement checks, but never rotate
        -- an unreadable label over a recoverable backup.
        if string.find(name, "%c") or M.profileName(name) == "" then return raw end
        local c = decodeProfile(string.sub(raw, split + 1))
        if c then return raw, name, c end
    end
    return raw
end

function M.loadProfile(slot)
    local path = M.directory .. "profile" .. slot .. ".cfg"
    local invalid = false
    for _, p in ipairs({path, path .. ".bak"}) do
        local raw, name, c = readProfile(p)
        if c then
            local failed = failedPaths[c[1]]
            if failed and not M.confirmAbsent(failed) then return name, c, "patterns" end
            return name, c
        end
        if raw then invalid = true end
    end
    return "Profile " .. slot, nil, invalid and "Profile invalid: check radio storage" or nil
end

function M.profileName(name)
    local clean = string.gsub(name, "[^%w _%-]", "")
    clean = string.sub(string.gsub(clean, "^ +", ""), 1, 20)
    return (string.gsub(clean, " +$", ""))
end

-- Inline saves pass the verified selection (false for empty). Check it
-- again before even opening the backup for writing.
function M.saveProfile(slot, name, c, expected)
    local payload = encodeProfile(c)
    if not payload then return false end
    name = M.profileName(name)
    if name == "" then
        name = "Profile " .. slot
    end
    local path = M.directory .. "profile" .. slot .. ".cfg"
    local old, validName = readProfile(path, true)
    local raw = name .. "\n" .. payload
    if expected == nil and old == raw then return true end
    local backupPath = path .. ".bak"
    local backup, backupName = readProfile(backupPath, true)
    if expected == false then
        if old or backup then return false end
    elseif expected then
        local current = validName and old or backupName and backup
        if current ~= expected.name .. "\n" .. encodeProfile(expected, expected.legacy) then return false end
    end
    if old == raw then return true end
    if validName then
        local saved, reason = writeBackup(backupPath, old, backup)
        if not saved then return false, reason end
    end
    -- The primary must still match the bytes we just backed up.
    local current, unknown = readSettings(path)
    if unknown or current ~= old or (current and not M.fileSizeMatches(path, current)) then return false end
    return writeVerified(path, raw, old)
end

return M
