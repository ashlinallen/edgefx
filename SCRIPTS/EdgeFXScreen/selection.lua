-- Screen picks use the exact model filename, independent of the installed list.
-- Keep startup independent of Studio's settings schema and pattern discovery.
local M = {}
function M.identity()
    if not model or not model.getInfo then return nil end
    local ok, info = pcall(model.getInfo)
    local name = ok and type(info) == "table" and info.filename
    if type(name) == "string" and #name > 0 and #name <= 32 then return name end
    return nil
end

local format, byte = string.format, string.byte
local function hex(ch)
    return format("%02X", byte(ch))
end
local function location(name)
    -- Hex also distinguishes case on FAT and keeps separators out of paths.
    local key = string.gsub(name, ".", hex)
    return "/SCRIPTS/TOOLS/EdgeFX/pick-" .. key .. ".cfg", "EFXPICK1," .. key .. ","
end
local function decode(raw, header)
    if not raw or string.sub(raw, 1, #header) ~= header then return nil end
    local digits = string.match(raw, "^(%d+),END\n$", #header + 1)
    if not digits or #digits > 5 then return nil end
    local id = tonumber(digits)
    if id <= 65535 and tostring(id) == digits then return id end
end

-- One extra byte beyond the longest record. Verify length even on a
-- syntactically complete read, since firmware can return a prefix on error.
local function read(path)
    local ok, f = pcall(io.open, path, "r")
    if not ok then return nil, "read" end
    if not f then
        local checked, stat = pcall(fstat, path)
        if checked and not stat then
            -- Same FatFs absence probe as Studio.
            local probed, code = pcall(rename, path, "/?")
            if probed and (code == 4 or code == 5) then return nil end
        end
        return nil, "read"
    end
    local got, raw = pcall(io.read, f, 85)
    local closed, result = pcall(io.close, f)
    if not got or type(raw) ~= "string" or not closed or result == false then return nil, "read" end
    if #raw == 85 then return raw end -- Definitely oversized. Cannot decode or replace.
    local checked, stat = pcall(fstat, path)
    if not checked or type(stat) ~= "table" or stat.size ~= #raw then return nil, "read" end
    return raw
end

function M.load(name)
    if not name or name ~= M.identity() then return nil, "model" end
    local path, header = location(name)
    local raw, err = read(path)
    if err then return nil, err end
    local id = decode(raw, header)
    if id then return id end
    local backup, why = read(path .. ".bak")
    if why then return nil, why end
    id = decode(backup, header)
    if id then return id end
    if raw or backup then return nil, "invalid" end
    return nil
end

local function write(path, raw)
    local ok, f = pcall(io.open, path, "w")
    if not ok or not f then return false, false end
    local wrote, result = pcall(io.write, f, raw)
    local closed, status = pcall(io.close, f)
    return wrote and result and closed and status ~= false and read(path) == raw, true
end

local function replace(path, raw, previous)
    local saved, opened = write(path, raw)
    if saved then return true end
    if not opened then
        -- A failed open can itself truncate. Never repeat that write.
        local current, err = read(path)
        -- Match Studio's first-create recovery. read checks the file
        -- size so a read error disguised as EOF cannot authorize removal.
        if not previous and current == "" then
            local removed, code = pcall(del, path)
            if not removed or code ~= 0 then return nil, "uncertain" end
            current, err = read(path)
        end
        if err or current ~= previous then return nil, "uncertain" end
    elseif previous then
        if not write(path, previous) then return nil, "uncertain" end
    else
        -- Reconcile a first creation once. Only remove a confirmed partial
        -- prefix we just created, never a different or unreadable record.
        local current = read(path)
        if current == raw then return true end
        if current and current == string.sub(raw, 1, #current) then
            local removed, code = pcall(del, path)
            if removed and code == 0 then return nil, "write" end
        end
        return nil, "uncertain"
    end
    return nil, "write"
end

function M.save(name, id)
    if not name or name ~= M.identity() then return nil, "model" end
    id = type(id) == "number" and math.tointeger(id)
    if not id or id < 0 or id > 65535 then return nil, "invalid" end
    local path, header = location(name)
    local desired = header .. id .. ",END\n"
    local previous, err = read(path)
    if err then return nil, err end
    if previous == desired then
        if name ~= M.identity() then return nil, "model" end
        return true
    end
    if previous and not decode(previous, header) then return nil, "invalid" end
    local bak = path .. ".bak"
    local backup, why = read(bak)
    if why then return nil, why end
    if backup and not decode(backup, header) then return nil, "invalid" end
    if previous and previous ~= backup then
        if name ~= M.identity() then return nil, "model" end
        local saved, reason = replace(bak, previous, backup)
        if not saved then return nil, reason end
    end
    local current, errorCode = read(path)
    if errorCode or current ~= previous then return nil, "read" end
    if name ~= M.identity() then return nil, "model" end
    return replace(path, desired, previous)
end
return M
