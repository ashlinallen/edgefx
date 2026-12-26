-- Global EdgeTX theme. No IO or frame rendering; startup verification is caller-scheduled.
-- Runtime and editor transfer the native-color snapshot at save time.
-- No shared-memory access between theme operations.
local M = {}
local ids = { COLOR_THEME_PRIMARY1, COLOR_THEME_PRIMARY2, COLOR_THEME_PRIMARY3,
    COLOR_THEME_SECONDARY1, COLOR_THEME_SECONDARY2, COLOR_THEME_SECONDARY3,
    COLOR_THEME_FOCUS, COLOR_THEME_EDIT, COLOR_THEME_ACTIVE,
    COLOR_THEME_WARNING, COLOR_THEME_DISABLED }
local floor = math.floor
local function nativeColor(v)
    return type(v) == "number" and v % 1 == 0 and v >= -2147483648 and v <= 4294967295
end
local original, applied, signature
local function available()
    if not lcd or type(lcd.getColor) ~= "function" or type(lcd.setColor) ~= "function"
        or type(lcd.RGB) ~= "function" then
        return false
    end
    for i = 1, 11 do
        if type(ids[i]) ~= "number" then return false end
    end
    return true
end
-- The provider returns a fresh 13-role table. Live ownership still covers
-- the original 11 roles; QM_BG/QM_FG are exported by boottheme.lua only.
-- The editor also loads this module only to decode native colors; avoid
-- allocating the color provider until a shared theme is actually requested.
local colorProvider
function M.colors(c)
    colorProvider = colorProvider or assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/themecolors.lua", "tx"))()
    return colorProvider(c)
end
-- Slots 1..7: six packed pairs of native RGB565 values plus a tagged
-- checksum of the native snapshot and applied theme. Slots 8..12 remain
-- reserved for screensaver synchronization. Refuse occupied foreign slots.
local FIRST_SLOT, LAST_PAIR_SLOT, CHECKSUM_SLOT = 1, 6, 7
local emptyPacket = {0, 0, 0, 0, 0, 0, 0}
local packet
local function readPacket()
    if type(getShmVar) ~= "function" or type(setShmVar) ~= "function" then return nil end
    local ok, p = pcall(function()
        local t = {}
        for i = FIRST_SLOT, CHECKSUM_SLOT do
            local v = getShmVar(i)
            if not nativeColor(v) or v > 2147483647 then return nil end
            t[i] = v
        end
        return t
    end)
    return ok and p or nil
end
local function samePacket(a, b)
    if not a or not b then return false end
    for i = FIRST_SLOT, CHECKSUM_SLOT do
        if a[i] ~= b[i] then return false end
    end
    return true
end
-- Step zero invalidates the checksum. A throwing setter may already have
-- written its slot, and a silent failure must stop publication too.
local function writePacket(p, undo)
    for step = 0, p[CHECKSUM_SLOT] == 0 and LAST_PAIR_SLOT or CHECKSUM_SLOT do
        local i = step == 0 and CHECKSUM_SLOT or step
        local v = step == 0 and 0 or p[i]
        if not undo or step == CHECKSUM_SLOT or undo[i] ~= v then
            if not pcall(setShmVar, i, v) then return step end
            local ok, value = pcall(getShmVar, i)
            if not ok or value ~= v then return step end
        end
    end
end
-- The failed slot may hold either value. Earlier writes must have landed,
-- and every later slot must still match the pre-operation snapshot.
local function matchesPrefix(live, before, after, failed, count)
    for i = 1, count do
        local written = i <= failed and live[i] == after[i]
        local untouched = i >= failed and live[i] == before[i]
        if not written and not untouched then return false end
    end
    return true
end
local function replacePacket(before, after)
    if not samePacket(readPacket(), before) then return false end
    if samePacket(before, after) then return true end
    local step = writePacket(after)
    if not step and samePacket(readPacket(), after) then return true end
    -- Only repair an exact prefix of this write. Never claim a foreign
    -- partial packet on a later callback, even if its checksum is zero.
    local live = readPacket()
    if not live or samePacket(live, before) then return false end
    if not step then
        if not samePacket(live, after) then return false end
    else
        local tag = live[CHECKSUM_SLOT]
        if tag ~= 0 and (step ~= CHECKSUM_SLOT or tag ~= after[CHECKSUM_SLOT]) then return false end
        if not matchesPrefix(live, before, after, step, LAST_PAIR_SLOT) then return false end
    end
    writePacket(before, live)
    return false
end
-- Derive the flag layout from firmware RGB black/white instead of assuming
-- the RGB565 bits occupy the low word (EdgeTX versions may differ).
local function encoding()
    local black, white = lcd.RGB(0), lcd.RGB(0xFFFFFF)
    local mask = black ~ white
    if mask == 0 then return nil end
    local shift = 0
    while (mask & 1) == 0 and shift < 32 do
        mask = mask >> 1;
        shift = shift + 1
    end
    if mask ~= 0xFFFF then return nil end
    return black, shift
end
local function word(v, black, shift)
    local n = ((v ~ black) >> shift) & 0xFFFF
    if (black ~ (n << shift)) ~= v then return nil end
    return n
end
-- Decode picker flags using the same firmware layout as snapshot recovery.
function M.decodeColor(v)
    if not nativeColor(v) then return nil end
    local black, shift = encoding()
    if not black then return nil end
    local n = word(v, black, shift)
    if not n then return nil end
    return floor((n >> 11) * 255 / 31 + .5), floor(((n >> 5) & 63) * 255 / 63 + .5), floor((n & 31) * 255 / 31 + .5)
end
local function checksum(p, targets, black, shift)
    local h = 0x39B79D
    for i = FIRST_SLOT, LAST_PAIR_SLOT do
        h = ((h ~ (p[i] & 0xFFFF)) * 16777619) & 0xFFFFFF
        h = ((h ~ ((p[i] >> 16) & 0xFFFF)) * 16777619) & 0xFFFFFF
    end
    for i = 1, 11 do
        local v = word(targets[i], black, shift)
        if not v then return nil end
        h = ((h ~ v) * 16777619) & 0xFFFFFF
    end
    return 0x52000000 | h
end
local function palette(c, cached)
    local target = cached or M.colors(c)
    for i = 1, 11 do
        target[i] = lcd.RGB(target[i])
        if not nativeColor(target[i]) then return nil end
    end
    return target
end
local function adopt(c, p)
    if not p or (p[CHECKSUM_SLOT] & 0xFF000000) ~= 0x52000000 then return false end
    local black, shift = encoding()
    if not black then return false end
    local target = palette(c)
    if not target or checksum(p, target, black, shift) ~= p[CHECKSUM_SLOT] then return false end
    local native = {}
    for i = 1, 11 do
        local n = (p[(i + 1) // 2] >> (((i - 1) % 2) * 16)) & 0xFFFF
        native[i] = black ~ (n << shift)
    end
    original, applied, signature, packet = native, target, table.concat(c, ":", 2, 10), p
    return true
end
local function makePacket(native, target)
    local black, shift = encoding()
    if not black then return nil end
    local p = {0, 0, 0, 0, 0, 0}
    for i = 1, 11 do
        local n = word(native[i], black, shift)
        if not n then return nil end
        local j = (i + 1) // 2
        p[j] = p[j] | (n << (((i - 1) % 2) * 16))
    end
    p[CHECKSUM_SLOT] = checksum(p, target, black, shift)
    if p[CHECKSUM_SLOT] then return p end
end
local function readColors()
    local colors = {}
    for i = 1, 11 do
        local ok, value = pcall(lcd.getColor, ids[i])
        if not ok or not nativeColor(value) then return nil end
        colors[i] = value
    end
    return colors
end
local function sameColors(a, b)
    if not a or not b then return false end
    for i = 1, 11 do
        if a[i] ~= b[i] then return false end
    end
    return true
end
local function writeColors(from, to)
    for i = 1, 11 do
        if from[i] ~= to[i] then
            if not pcall(lcd.setColor, ids[i], to[i]) then return i end
            local ok, value = pcall(lcd.getColor, ids[i])
            if not ok or value ~= to[i] then return i end
        end
    end
end
local function changeColors(current, target)
    local failed = writeColors(current, target)
    if not failed then return true end
    -- Recover just this operation, including a setter that threw after
    -- writing. The saved native baseline may predate several previews.
    local live = readColors()
    if live and matchesPrefix(live, current, target, failed, 11) then
        writeColors(live, current)
    end
    return false
end

-- One different role can indicate a new manual selection. Keep the whole
-- palette together, including colors shared with the previous theme.
local function baseline(current)
    return sameColors(current, applied) and original or current
end
function M.restore()
    if not original or not available() then return false end
    local current = readColors()
    if not current or not changeColors(current, baseline(current)) then return false end
    local cleared = not packet or replacePacket(packet, emptyPacket)
    original, applied, signature, packet = nil, nil, nil, nil
    return cleared
end
function M.apply(c, verify)
    if not available() then return false end
    local nextSignature = table.concat(c, ":", 2, 10)
    if not verify and signature == nextSignature then return true end
    -- On resume, adopt the editor's native baseline before verifying colors.
    if signature ~= nextSignature then
        local p = readPacket()
        if not adopt(c, p) and not packet and samePacket(p, emptyPacket) then packet = p end
    end
    local current = readColors()
    if not current then return false end
    local native = baseline(current)
    local target = signature == nextSignature and applied or palette(c)
    if not target then return false end
    local nextPacket = packet and makePacket(native, target)
    if not changeColors(current, target) then return false end
    -- The permanent runtime can operate without a shared mailbox.
    original, applied, signature = native, target, nextSignature
    if nextPacket and replacePacket(packet, nextPacket) then
        packet = nextPacket
        return true, true
    end
    return true, false
end

local function snapshot()
    local handoff = readPacket()
    local colors = handoff and readColors()
    if colors then return {colors = colors, handoff = handoff} end
end
local function sameSnapshot(a, b)
    return a and b and samePacket(a.handoff, b.handoff) and sameColors(a.colors, b.colors)
end
local function rollbackPreview(transaction, explicit)
    local before, after = transaction.before, transaction.after
    if not available() then return false end
    local live = snapshot()
    if not live or not samePacket(live.handoff, after.handoff) then return false end
    -- A manual selection supersedes our colors. Explicit discard can
    -- still return our mailbox. Native close requires both to match.
    local owned = sameColors(live.colors, after.colors)
    if not owned and not explicit then return false end
    if owned and not changeColors(after.colors, before.colors) then return false end
    if not samePacket(before.handoff, after.handoff) and not replacePacket(after.handoff, before.handoff) then
        -- Keep the restored colors. A lost packet cannot guard a draft.
        return false
    end
    return true
end

local function commit(old, c, oldEnabled, newEnabled, preview, cached)
    if not available() then return false end
    local before = snapshot()
    if not before then return false end
    if oldEnabled then
        if not adopt(old, before.handoff) then return false end
    elseif not samePacket(before.handoff, emptyPacket) then
        return false, "occupied"
    end
    local native = oldEnabled and baseline(before.colors) or before.colors
    local target, handoff = native, emptyPacket
    if newEnabled then
        target = palette(c, cached)
        handoff = target and makePacket(native, target)
        if not handoff then return false end
    end
    if not changeColors(before.colors, target) then return false end
    -- Studio must hand off the baseline or undo the live preview.
    if not replacePacket(before.handoff, handoff) then
        if sameColors(readColors(), target) then writeColors(target, before.colors) end
        return false
    end
    -- The widget hands ownership to the runner and drops this module immediately.
    if cached then return true end
    if preview then
        local after = {colors = target, handoff = handoff}
        local live = snapshot()
        if not live then
            -- A transient read failure may still permit an immediate,
            -- ownership-checked rollback. Never accept an unguarded draft.
            rollbackPreview({before = before, after = after})
            return false
        end
        if not sameSnapshot(live, after) then return false end
        local previous = preview.transaction
        if previous and samePacket(before.handoff, previous.after.handoff) then
            if sameColors(before.colors, previous.after.colors) then before.colors = previous.before.colors end
            before.handoff = previous.before.handoff
        end
        preview.transaction = {before = before, after = after, restore = rollbackPreview}
    end
    if newEnabled then
        original, applied, signature, packet = native, target, table.concat(c, ":", 2, 10), handoff
    else
        original, applied, signature, packet = nil, nil, nil, nil
    end
    return true
end
M.commit = commit
function M.applyCached(colors)
    return commit(nil, nil, false, true, nil, colors)
end
return M
