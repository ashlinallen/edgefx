-- Editor-only native theme export. Never loaded by the permanent runtime.
-- New export only; existing legacy/custom themes and radio selections stay untouched.
local M = {}
local path = "/THEMES/EdgeFX/theme.yml"
-- Only inspect folders if a file is missing. Existing files use the same
-- io.open/read/write/close sequence as the settings saver.
local function ensureDirectory(p)
    if type(mkdir) ~= "function" then return true end
    local ok, result = pcall(mkdir, p)
    -- FatFs: 0 = success, 8 = already exists. No date/stat dependency.
    if ok and (result == 0 or result == 8) then return true end
    return false, "mkdir " .. p .. ": " .. tostring(result)
end
local heading = "---\nsummary:\n  name: EdgeFX\n  author: EdgeFX Studio\n  info: EdgeFX Studio managed palette\ncolors:\n"
local names = {"PRIMARY1", "PRIMARY2", "PRIMARY3", "SECONDARY1", "SECONDARY2", "SECONDARY3",
    "FOCUS", "EDIT", "ACTIVE", "WARNING", "DISABLED", "QM_BG", "QM_FG"}
local function detail(stage, err)
    return stage .. ": " .. string.sub(tostring(err), 1, 100)
end
local function read(p, allowEmpty)
    local opened, f, why = pcall(io.open, p, "r")
    if not opened then return nil, detail("Read open", f) end
    if not f then
        -- Check for an existing but unreadable file before treating it as
        -- missing. Do not truncate a file whose existence is uncertain.
        if type(fstat) == "function" then
            local ok, st = pcall(fstat, p)
            if not ok then return nil, detail("File stat", st) end
            if st then return nil, "Existing file unreadable" end
        end
        -- As in config.readSettings, FatFs checks the source before rejecting
        -- the invalid destination. Only NO_FILE and NO_PATH prove absence.
        local ok, status = pcall(rename, p, "/?")
        if ok and (status == 4 or status == 5) then return nil, nil end
        return nil, detail("File state unknown", why or status)
    end
    local ok, raw = pcall(io.read, f, 1201)
    local closed, result = pcall(io.close, f)
    if not closed or result == false then return nil, detail("Read close", result) end
    if not ok or type(raw) ~= "string" then return nil, detail("Read data", raw) end
    -- EdgeTX also returns an empty string on a FatFs read error.
    if raw == "" and not allowEmpty then return nil, "empty or unreadable" end
    -- A short read can hide custom text after an otherwise managed palette.
    local statOk, stat = pcall(fstat, p)
    if not statOk or type(stat) ~= "table" or stat.size ~= #raw then return nil, "Incomplete read" end
    return raw, nil
end
local function writeOpened(path, file, raw)
    local writeOk, writeResult, writeError = pcall(io.write, file, raw)
    local closeOk, closeResult = pcall(io.close, file)
    if not writeOk then return false, detail("Write data", writeResult) end
    if writeResult == nil or writeResult == false then
        return false, detail("Write data", writeError or "failed")
    end
    if not closeOk or closeResult == false then return false, detail("Write close", closeResult) end
    local readback, readError = read(path)
    if readError then return false, "Verify: " .. readError end
    if readback ~= raw then return false, "Verify: contents differ" end
    return true
end
local function write(path, raw)
    local openOk, file, openError = pcall(io.open, path, "w")
    if not openOk then return false, detail("Write open", file) end
    if not file then return false, detail("Write open", openError or "unavailable") end
    local ok, why = writeOpened(path, file, raw)
    return ok, why, true
end
local function succeeded(fn, ...)
    local ok, status = pcall(fn, ...)
    return ok and status == 0
end
local function cleanupCreation(target, opened)
    if not opened then
        -- FatFs may have created the file without returning a handle.
        -- Require an empty read and matching size before removing it.
        local current, err = read(target, true)
        if err then return false end
        if not current then return true end
        if current ~= "" then return false end
    end
    return succeeded(del, target)
end
-- Create only at a confirmed vacant path. For rotation, FatFs rename refuses
-- an occupied destination, so a leftover recovery file is never overwritten.
local function create(target, raw, rotate)
    if type(del) ~= "function" then return false, "Cleanup unavailable" end
    local previous = target .. ".prev"
    if rotate and not succeeded(rename, target, previous) then
        return false, "Cannot preserve .bak as .bak.prev"
    end
    local ok, why, opened = write(target, raw)
    if ok then
        if rotate and not succeeded(del, previous) then return false, "Check .bak.prev" end
        return true
    end
    if not cleanupCreation(target, opened) then
        if rotate then return false, "Check .bak and .bak.prev" end
        if opened then return false, "Check incomplete " .. target end
        return false, "write failed. Check " .. target .. " and move only a new empty file aside before retrying."
    end
    if rotate and not succeeded(rename, previous, target) then return false, "Restore .bak.prev" end
    return false, why
end
local function owned(raw)
    if type(raw) ~= "string" or #raw > 1200 or string.sub(raw, 1, #heading) ~= heading then return false end
    local rest = string.sub(raw, #heading + 1)
    for i = 1, #names do
        local line = "  " .. names[i] .. ": 0x"
        if string.sub(rest, 1, #line) ~= line or not string.match(string.sub(rest, #line + 1, #line + 6), "^%x%x%x%x%x%x$")
            or string.sub(rest, #line + 7, #line + 7) ~= "\n" then
            return false
        end
        rest = string.sub(rest, #line + 8)
    end
    return rest == ""
end
local function encode(c, theme)
    -- Never accept unvalidated values for the native theme file.
    for i = 2, 10 do
        local v = c[i]
        if type(v) ~= "number" or v ~= v or v < 0 or v > 255 or v % 1 ~= 0 then return nil, "Invalid palette" end
    end
    local ok, colors = pcall(theme.colors, c)
    if not ok or type(colors) ~= "table" then return nil, detail("Palette calculation", colors) end
    -- Require all 13 roles, including both quick-menu colors. Black is valid.
    local lines = {heading}
    for i = 1, #names do
        local v = colors[i]
        if type(v) ~= "number" or v ~= v or v < 0 or v > 0xFFFFFF or v % 1 ~= 0 then return nil, "Invalid theme color" end
        lines[i + 1] = string.format("  %s: 0x%06X\n", names[i], v)
    end
    local raw = table.concat(lines)
    if not owned(raw) then return nil, "Invalid theme data" end
    return raw
end
-- Explicit one-shot verification. No background polling or file writes.
function M.check(c, theme)
    local expected, why = encode(c, theme)
    if not expected then return false, why end
    local actual, reason = read(path)
    if reason then return false, "Theme " .. reason end
    if not actual then return false, "theme.yml missing" end
    if not owned(actual) then return false, "Theme file not managed" end
    if actual ~= expected then return false, "Theme file differs from saved palette" end
    return true
end
function M.save(c, theme)
    local raw, why = encode(c, theme)
    if not raw then return false, why end
    local old, reason = read(path)
    if reason then return false, "Theme " .. reason end
    if old == raw then return true end
    if old and not owned(old) then return false, "Existing theme not managed" end
    if not old then
        local ok, why = ensureDirectory("/THEMES")
        if not ok then return false, why end
        ok, why = ensureDirectory("/THEMES/EdgeFX")
        if not ok then return false, why end
        local created, err = create(path, raw)
        if not created then return false, "Theme " .. err end
        return true, nil, true -- Newly created. EdgeTX must discover it.
    end
    local backup, err = read(path .. ".bak")
    if err then return false, "Backup " .. err end
    if backup and not owned(backup) then return false, "Existing backup not managed" end
    if backup ~= old then
        local ok, why = create(path .. ".bak", old, backup ~= nil)
        if not ok then return false, "Backup " .. why end
    end
    local written, why, opened = write(path, raw)
    if written then return true end
    -- One rollback attempt only, using the verified previous bytes.
    if opened then
        local restored = write(path, old)
        if not restored then return false, "Theme " .. why .. "; restore .bak" end
    elseif read(path) ~= old then
        -- FatFs can truncate before open fails. Without a handle, do not
        -- overwrite uncertain contents. The verified backup still holds old.
        return false, "Write open failed. Check theme.yml against .bak"
    end
    return false, "Theme " .. why
end
return M
