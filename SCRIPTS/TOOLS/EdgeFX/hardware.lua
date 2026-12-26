-- Layouts address decorative LEDs. EdgeTX can also expose switch LEDs.
local M = {}
local floor, min = math.floor, math.min
local unset = {} -- Private marker so even missing or invalid first colors reach checked().
local function checked(v)
    if type(v) ~= "number" or v ~= v or v < 0 or v > 0xFFFFFF or v % 1 ~= 0 then
        error("Invalid packed LED color")
    end
    return v
end

-- Hardware layout detection and LED mapping
-- ----------------------------------------------
function M.create(layout)
    local total = type(LED_STRIP_LENGTH) == "number" and LED_STRIP_LENGTH or 0
    if total ~= total or total < 0 or total == math.huge then
        total = 0
    end
    total = floor(total)
    local _, radio, major, minor, patch, osName
    if getVersion then
        _, radio, major, minor, patch, osName = getVersion()
    end
    local id = type(radio) == "string" and string.lower(radio) or ""
    -- Only the exact ID enables Auto. Keep the switch LED guard for variants.
    local tx15Prefix = string.match(id, "^tx15") ~= nil
    -- Lua indices start with the decorative group, even on boards wired
    -- switches first. Bound mapping and cleanup before constructing either.
    local decorative = BLING_LED_STRIP_LENGTH
    if decorative ~= nil then
        if type(decorative) ~= "number" or decorative < 0 or decorative % 1 ~= 0 then
            decorative = 0
        end
        total = min(total, decorative)
    elseif not tx15Prefix and layout ~= 1 and osName == "EdgeTX"
        and major == 2 and minor == 12 and patch == 5 then
        -- Stock 2.12.5 exports only the combined length. Mixed color
        -- targets from radio/src/targets/*/hal.h (see compatibility guide).
        local limits = {gx15 = 20, tx16smk3 = 20, pa01 = 4, st16 = 12,
            t15h7 = 8, v15 = 32, v12 = 1, t15pro = 1, t18h7 = 1, t22 = 1}
        total = min(total, limits[id] or total)
    end
    local n = 0
    if type(setRGBLedColor) == "function" and type(applyRGBLedColors) == "function" then
        if layout == 1 then
            if id == "tx15" then
                n = min(20, total)
            end
        elseif layout == 2 then
            n = min(20, total)
        elseif layout == 3 then
            -- Bound Generic strip mapping, cache size and per-publish work.
            -- EdgeFX applies the 128-LED cap after reading the firmware length.
            n = tx15Prefix and min(20, total) or min(total, 128)
        end
    end
    local set, apply = setRGBLedColor, applyRGBLedColors
    local direct = layout ~= 3 or tx15Prefix
    local cache = {}
    local map = not direct and {} or nil -- Both LED indices and 20-position ring samples start at zero.
    for i = 0, n - 1 do
        cache[i] = unset
        if not direct then
            map[i] = floor(i * 20 / n)
        end
    end

    -- The cache tracks our last writes, not the current physical LEDs.
    -- Force a full frame on resume and ownership heartbeats in both layouts.
    local function publishMapped(colors, force)
        local dirty = false
        for i = 0, n - 1 do
            local v = colors[map[i]]
            if force or cache[i] ~= v then
                v = checked(v)
                cache[i] = v
                dirty = true
                local red = v >> 16
                set(i, red, (v >> 8) & 255, v & 255)
            end
        end
        if dirty then
            apply()
        end
    end

    local function publishDirect(colors, force)
        -- All internal renderers supply a complete 20-element packed frame.
        -- The forced path can skip all cache comparisons.
        if force then
            for i = 0, n - 1 do
                local v = colors[i]
                v = checked(v)
                cache[i] = v
                local red = v >> 16
                set(i, red, (v >> 8) & 255, v & 255)
            end
            if n > 0 then
                apply()
            end
            return
        end
        local dirty = false
        for i = 0, n - 1 do
            local v = colors[i]
            if cache[i] ~= v then
                v = checked(v)
                cache[i] = v
                dirty = true
                local red = v >> 16
                set(i, red, (v >> 8) & 255, v & 255)
            end
        end
        if dirty then
            apply()
        end
    end

    -- Studio still owns this range until it replaces the driver. Clear
    -- only LEDs lit by its preview that the next layout cannot address.
    local function releaseFrom(first)
        local dirty = false
        for i = first, n - 1 do
            if cache[i] ~= unset and cache[i] ~= 0 then
                set(i, 0, 0, 0)
                cache[i], dirty = 0, true
            end
        end
        if dirty then apply() end
    end

    return { publish = direct and publishDirect or publishMapped, count = n, releaseFrom = releaseFrom }
end

return M
