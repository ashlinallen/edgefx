-- Derived startup data only. Bump the version if role order or generation changes.
-- 10-byte header, 11 RGB888 words, 6 checksum digits, LF and up to 1536 settings bytes.
local M = {path = "/SCRIPTS/TOOLS/EdgeFX/theme.cfg", limit = 1620}
local header = "EFXTHEME4\n"
local function checksum(colors)
    local h = 0x454658
    for i = 1, 11 do h = ((h ~ colors[i]) * 16777619) & 0xFFFFFF end
    return string.format("%06X", h)
end

function M.encode(raw, colors)
    local parts = {header}
    for i = 1, 11 do
        local v = colors[i]
        if type(v) ~= "number" or v < 0 or v > 0xFFFFFF or v % 1 ~= 0 then return nil end
        parts[i + 1] = string.format("%06X", v)
    end
    return table.concat(parts) .. checksum(colors) .. "\n" .. raw
end

function M.owned(data)
    -- Studio can replace older versions on Save. Only apply the current one.
    local prefix = string.sub(data, 1, #header)
    return prefix == header or prefix == "EFXTHEME3\n" or prefix == "EFXTHEME2\n" or prefix == "EFXTHEME1\n"
end

local function read(path, limit)
    local f = io.open(path, "r")
    if not f then return end
    local ok, data = pcall(io.read, f, limit)
    local closed, result = pcall(io.close, f)
    if ok and closed and result ~= false and type(data) == "string" and #data < limit then
        local stat = fstat(path)
        if stat and stat.size == #data then return data end
    end
end

function M.load()
    local data = read(M.path, M.limit)
    if not data or string.sub(data, 1, #header) ~= header then return end
    -- The cache contains the exact validated primary, never a backup or a draft.
    local raw = read("/SCRIPTS/TOOLS/EdgeFX/settings-v2.cfg", 1537)
    if not raw or string.sub(raw, -7) ~= ",2,END\n"
        or string.sub(data, #header + 73) ~= "\n" .. raw then return end
    local packed = string.sub(data, #header + 1, #header + 66)
    if #packed ~= 66 or not string.match(packed, "^%x+$") then return end
    local colors = {}
    for i = 1, 11 do colors[i] = tonumber(string.sub(packed, i * 6 - 5, i * 6), 16) end
    if checksum(colors) == string.sub(data, #header + 67, #header + 72) then return colors end
end
return M
