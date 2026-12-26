-- Discovery retains only metadata. The application loads on first create.
-- SPDX-License-Identifier: GPL-2.0-only
local metadata, application, loadError
local ok, value = pcall(function()
    return assert(loadScript("/SCRIPTS/EdgeFXScreen/options.lua", "tx"), "EdgeFX Screen metadata missing")()
end)
if ok and type(value) == "table" and type(value.options) == "table" then
    metadata = value
else
    loadError = "EdgeFX Screen metadata unavailable"
end
-- During normal boot EdgeTX builds all the saved layouts before the RGB
-- script runs. Try the saved palette once, before the first home view paints.
local function earlyTheme()
    -- Uptime is a best-effort guard against first adding the widget later.
    local now = getTime()
    if now < 0 or now > 1000 or not lcd.getColor or not lcd.setColor
        or not getShmVar or not setShmVar or not getUsage then return end
    if getUsage() > 10 or (getAvailableMemory and getAvailableMemory() < 65536) then return end
    for slot = 1, 7 do
        if getShmVar(slot) ~= 0 then return end
    end
    -- Never load the settings schema or solve a palette in a widget callback.
    local cache = assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/themecache.lua", "t"))()
    local colors = cache.load()
    if not colors or getUsage() > 75 then return end
    local theme = assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/radiotheme.lua", "t"))()
    theme.applyCached(colors)
end
-- EdgeTX retains each returned table until the native widget is removed.
-- Hiding a screen must not release ownership or start a second scene.
local owner = setmetatable({}, {__mode = "v"})
local duplicate = "EdgeFX already running. Keep one widget."
local function create(zone, options)
    if owner[1] then
        return {zone = zone, waiting = options or {}, startupError = duplicate}
    end
    local first = not application
    if not application and not loadError then
        local loaded, api = pcall(function()
            return assert(loadScript("/SCRIPTS/EdgeFXScreen/main.lua", "tx"), "EdgeFX Screen application missing")(metadata)
        end)
        if loaded and type(api) == "table" and type(api.create) == "function"
            and type(api.update) == "function" and type(api.refresh) == "function" and type(api.background) == "function"
            and type(api.restore) == "function" then
            application = api
        else
            loadError = "EdgeFX Screen application unavailable"
        end
    end
    if application then
        -- The application catches initialization errors per instance. Keep the
        -- factory available and leave later runtime faults to its own guards.
        local w = application.create(zone, options)
        if w.failed then
            w.startupError = "EdgeFX Screen initialization failed"
        else
            owner[1] = w
            if first then pcall(earlyTheme) end
            application.restore(w)
        end
        return w
    end
    return {zone = zone, failed = true, error = loadError}
end
local function fits(message, font, width, height)
    if type(lcd.sizeText) == "function" then
        local ok, tw, th = pcall(lcd.sizeText, message, font)
        if ok and type(tw) == "number" and type(th) == "number" and tw > 0 and th > 0 then
            return tw <= width and th <= height
        end
    end
    -- Conservative small-font estimate when native measurement is unavailable.
    return #message * 10 <= width and 20 <= height
end
local function refresh(widget, event, ...)
    if type(widget) ~= "table" then return end
    if widget.waiting and not owner[1] then
        -- The original was removed and collected. Keep the native context
        -- table and use the most recent options, without repeating boot work.
        local ready = application.create(widget.zone, widget.waiting)
        widget.waiting, widget.startupError = nil, nil
        for k, v in pairs(ready) do widget[k] = v end
        if widget.failed then
            widget.startupError = "EdgeFX Screen initialization failed"
        else
            owner[1] = widget
            application.restore(widget)
        end
    end
    if application and not widget.startupError then return application.refresh(widget, event, ...) end
    if event ~= nil and (event == EVT_VIRTUAL_EXIT or event == EVT_EXIT_BREAK)
        and lcd and type(lcd.exitFullScreen) == "function" then
        if pcall(lcd.exitFullScreen) then return end
    end
    local message = widget.startupError or widget.error
    if not message or not lcd or type(lcd.drawText) ~= "function" then return end
    -- Fullscreen callbacks include event 0 and retain the original widget zone.
    local x, y, width, height = 0, 0, LCD_W, LCD_H
    if event == nil then
        local z = widget.zone
        if type(z) ~= "table" then return end
        x, y, width, height = z.x, z.y, z.w, z.h
    end
    if type(x) ~= "number" or type(y) ~= "number" or type(width) ~= "number" or type(height) ~= "number"
        or x < 0 or y < 0 or width <= 0 or height <= 0 or x % 1 ~= 0 or y % 1 ~= 0
        or (LCD_W and x + width > LCD_W) or (LCD_H and y + height > LCD_H) then return end
    local font = SMLSIZE or 0
    if not fits(message, font, width, height) then
        message = "Error"
        if not fits(message, font, width, height) then return end
    end
    lcd.drawText(x, y, message, font)
end
-- EdgeTX stores the factory name, not its folder or translated menu label.
return {
    name = "EdgeFX",
    translate = function(key)
        return key == "EdgeFX" and "EdgeFX Screen" or key
    end,
    options = metadata and metadata.options or {},
    create = create,
    refresh = refresh,
    update = function(w, o)
        if type(w) ~= "table" then return end
        if w.waiting then
            w.waiting = o or {}
        elseif application then
            return application.update(w, o)
        end
    end,
    background = function(w)
        if application and type(w) == "table" and not w.waiting then return application.background(w) end
    end
}
