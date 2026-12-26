-- Stable pattern IDs. Source checks occur only at configuration load.
local M = {}
M.files = {
    [2] = "chase",
    [3] = "comet",
    [4] = "pulse",
    [5] = "orbit",
    [6] = "fusion",
    [7] = "wave",
    [8] = "rainbow",
    [9] = "sparkle",
    [10] = "radar",
    [11] = "thrust",
    [12] = "aurora",
    [13] = "ember",
    [14] = "warp",
    [15] = "prism",
    [16] = "runner",
    [17] = "angel",
    -- ID 18 is retired. Ignore stale copies of its optional module.
    [19] = "police",
    [21] = "corona",
    [22] = "caustic",
    [23] = "eclipse",
    [24] = "sync",
    [25] = "command",
    [26] = "monoeye",
    [27] = "digitalrain",
    [28] = "breathe",
    [29] = "electricaura",
    [30] = "ornaments",
}
local maxId = 20 -- Solid (1) and Off (20) have no source file.
for id in pairs(M.files) do
    if id > maxId then
        maxId = id
    end
end
M.maxId = maxId
local directory = "/SCRIPTS/TOOLS/EdgeFX/animations"
local function exists(name)
    local f = io.open(directory .. "/" .. name .. ".lua", "r")
    if not f then return false end
    io.close(f)
    return true
end
function M.available(id, present)
    local probe = present or exists
    if id == 1 or id == 20 then return true end
    local file = M.files[id]
    if not file or not probe(file) then return false end
    if id == 8 or id == 15 then return probe("hue") and probe("gradient") end
    return true
end
-- Studio checks every registered source once per scan. EdgeTX dir() can
-- stop early on read errors and returns directory names as well as files.
-- The permanent runtime checks only the patterns referenced by settings.
function M.scan()
    local checked, failed, unavailable = {}, {}, nil
    local function present(name)
        if checked[name] == nil then checked[name] = exists(name) end
        if not checked[name] then unavailable = directory .. "/" .. name .. ".lua" end
        return checked[name]
    end
    local available = {}
    for id = 1, maxId do
        unavailable = nil
        available[id] = M.available(id, present)
        failed[id] = unavailable
    end
    return available, failed
end
return M
