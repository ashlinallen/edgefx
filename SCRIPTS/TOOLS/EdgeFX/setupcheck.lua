-- On-demand snapshot. Live model functions and saved EdgeTX YAML have
-- different lifetimes. Never infer the selected theme from preview colors.
local M = {}
local pass, fix, unknown = "OK ", "Check ", "? "

-- fstat returns nothing for both a missing file and an I/O error.
-- Keep nil for an inconclusive check, false for confirmed absence.
local function fileSize(cfg, path)
    local ok, stat = pcall(fstat, path)
    if not ok then return nil end
    if stat == nil and cfg.confirmAbsent(path) then return false end
    local size = type(stat) == "table" and stat.size
    if type(size) == "number" and size >= 0 and size % 1 == 0 then return size end
end

local function matches(row, rule)
    for k, v in pairs(rule) do
        if row[k] ~= v then return false end
    end
    return true
end

local function lighting(api, last, armReady)
    local runner, free, index, sf, existing = api.inspectRGB(last)
    if runner then
        if index then return pass .. "SF" .. index .. " ON / RGB Led / edgefx" end
        if not free then return fix .. "No free Special Function.\nFree a slot for Set up EdgeFX RGB." end
        if not armReady then
            return fix .. "No RGB function for edgefx.\nVerify the saved arm condition\nand check Global Functions."
        end
        return fix .. "No RGB function for edgefx.\nCheck Global Functions first.\nPress 2) Set up EdgeFX RGB.", "Sync"
    end
    if not sf then return unknown .. "RGB support unavailable.\nCheck firmware and LED Settings." end
    local slot = "SF" .. index
    if sf.name ~= "edgefx" then
        return "Review " .. slot .. " uses " .. (sf.name == "" and "no RGB script" or sf.name)
            .. ".\nUse only edgefx for RGB Led."
    end
    if existing then
        return fix .. slot .. " duplicates SF" .. existing .. ".\nKeep one edgefx assignment."
    end
    local changes = {}
    if sf.active ~= 1 then
        changes[#changes + 1] = slot .. " is disabled.\nUse one RGB script across\nSpecial and Global Functions."
    end
    if sf.switch ~= last + 1 then changes[#changes + 1] = slot .. " needs Switch set to ON." end
    if sf.repetition ~= 0 then changes[#changes + 1] = slot .. " needs Repeat set to ON." end
    if #changes == 0 then return fix .. slot .. " differs from setup.\nUse ON / RGB Led / edgefx." end
    return fix .. "Special Functions\n" .. table.concat(changes, "\n")
end

local function reviewShortcut(j)
    if not j.idleSlot then return nil end
    local text = j.shortcuts or "SF" .. j.idleSlot .. " switches screens on idle."
    return "Review " .. text .. "\nCheck before Screen setup."
end

local function idle(j, api, last, arm, name)
    local act = getSwitchIndex("ACT")
    assert(LS_FUNC_AND and FUNC_SET_SCREEN and act and act == SWITCH_COUNT - 2)
    local rule = arm and api.idleRule(act, arm)
    if rule then rule.state = nil end -- current truth value is not part of the configuration
    local valid, candidate, first = {}, {}
    for n = 1, 64 do
        local ls = model.getLogicalSwitch(n - 1)
        if ls.func == LS_FUNC_AND and (ls.v1 == -act or ls.v2 == -act) then
            candidate[n] = true
            if rule and matches(ls, rule) then valid[n], first = true, first or n end
        end
    end
    local index, logical, action, duplicate, more, disabled
    for n = 1, 64 do
        local sf = model.getCustomFunction(n - 1)
        if sf.func == FUNC_SET_SCREEN then
            local linked = sf.switch - last + 64
            if candidate[linked] or sf.switch == -act then
                if sf.active == 0 then
                    disabled = n
                elseif duplicate then
                    more = true
                elseif index then
                    duplicate = n
                else
                    index, logical, action = n, linked, sf
                end
            end
        end
    end
    j.idleSlot = index
    if duplicate then
        j.shortcuts = "SF" .. index .. (more and ", SF" or " and SF") .. duplicate .. (more and " and more" or "")
            .. "\nswitch screens on idle."
    end
    -- Discovery is independent of the saved arm condition. Only validate against it once saved.
    if not rule then
        j.rows[6] = unknown .. "Idle action needs a saved\narm condition. Verify after saving."
        j.rows[7] = reviewShortcut(j)
        return
    end
    local ls = candidate[logical] and logical or first
    if ls and valid[ls] then
        j.rows[6] = pass .. "L" .. ls .. " idle 20s while disarmed"
    elseif ls then
        local row = model.getLogicalSwitch(ls - 1)
        local changes = {}
        if row.v1 ~= rule.v1 or row.v2 ~= rule.v2 then
            changes[#changes + 1] = "Use AND with !ACT and the\ninverse of " .. name .. "."
        end
        if row.delay ~= rule.delay then
            changes[#changes + 1] = string.format("Delay is %gs. Set it to 20s.", row.delay / 10)
        end
        if row.duration ~= 0 then changes[#changes + 1] = "Set Duration to 0." end
        if row["and"] ~= 0 then changes[#changes + 1] = "Clear the extra AND switch." end
        if row.persistent ~= false then changes[#changes + 1] = "Turn off Persistent." end
        j.rows[6] = fix .. "L" .. ls .. " idle rule\n" .. table.concat(changes, "\n")
    else
        j.rows[6] = fix .. "No 20s disarmed idle rule."
        j.missingRule = not index
    end
    if duplicate then
        j.rows[7] = fix .. j.shortcuts .. "\nKeep one."
    elseif not index then
        if disabled then
            j.rows[7] = fix .. "Idle action SF" .. disabled .. " disabled.\nUse only with a rule for\n20s idle while disarmed\nand the widget screen."
        else
            j.rows[7] = fix .. "Missing screen action."
            j.missingAction = true
        end
    elseif not candidate[logical] then
        j.rows[7] = fix .. "SF" .. index .. " ignores the arm switch.\nUse the disarmed idle rule."
    elseif not valid[logical] then
        j.rows[7] = fix .. "SF" .. index .. " uses L" .. logical .. ".\nCorrect L" .. logical .. " before use."
    else
        local target = action.value
        local slot = "SF" .. index
        if not target or target < 1 or target > 10 then
            j.rows[7] = fix .. slot .. " has an invalid screen.\nSelect the widget screen."
        elseif not matches(action, api.screenAction(target)) then
            j.rows[7] = fix .. slot .. " screen action differs.\nUse Set Main Screen, Repeat 1x."
        else
            j.sf, j.target = slot, target
            j.rows[7] = pass .. slot .. " uses L" .. logical .. " for Screen " .. target
            if j.picked and j.picked ~= target then
                j.rows[7] = fix .. slot .. " targets Screen " .. target .. ".\nLast review: Screen " .. j.picked
                    .. ". Match\nboth to the widget screen."
            end
        end
    end
end

-- Only follow the paths emitted by the EdgeTX YAML writer. Zone options
-- belong to widgets and must never be mistaken for layout options.
local function line(s, text)
    if string.sub(text, 1, 1) ~= " " then
        s.section = string.match(text, "^([%w_]+):")
        s.page, s.gf, s.rgb = nil, nil, nil
        if s.section == "currModelFilename" then
            s.radioSettings = string.match(text, '^currModelFilename: *"[^"]+"%s*$') ~= nil
        elseif s.section == "selectedTheme" then
            s.theme = string.match(text, '^selectedTheme: *"([^"]*)"%s*$')
        elseif s.section == "screenData" then
            assert(not s.screens)
            s.screens = {}
        end
    elseif s.radio and s.section == "customFn" then
        if string.sub(text, 4, 4) ~= " " then
            s.gf = tonumber(string.match(text, "^   (%d+):"))
            s.rgb = nil
        elseif s.gf and string.match(text, "^      func: RGB_LED%s*$") then
            s.rgb = "pending"
            -- A later slot's valid definition cannot clear an earlier missing one.
            s.unresolvedRGB = s.unresolvedRGB + 1
        elseif s.rgb and string.match(text, "^      def:") then
            if s.rgb == "defined" then
                -- Conflicting definitions cannot establish a disabled slot.
                s.unresolvedRGB = s.unresolvedRGB + 1
                return
            end
            s.rgb = "defined"
            local enabled, repeatMode = string.match(text, '^      def: *"[^,"]*,([01]),(%w%w)"%s*$')
            if repeatMode ~= "On" and repeatMode ~= "1x" then return end
            s.unresolvedRGB = s.unresolvedRGB - 1
            if enabled == "0" then return end
            if not s.global then s.global = "GF" .. (s.gf + 1)
            elseif not s.second then s.second = "GF" .. (s.gf + 1)
            else s.more = true end
        end
    elseif not s.radio and s.section == "topbarData" then
        if string.sub(text, 4, 4) ~= " " then
            s.topZones = string.match(text, "^   zones:")
        elseif s.topZones and string.match(text, '^         widgetName: *"EdgeFX"%s*$') then
            s.topWidget = true
        end
    elseif not s.radio and s.section == "screenData" then
        local spaces, key, value = string.match(text, "^( *)([%w_]+): *(.-)%s*$")
        if not key then return end
        local depth = #spaces
        local page = s.page
        if depth == 3 then
            local n = tonumber(key)
            assert(n and n < 10 and not s.screens[n + 1])
            s.layout, s.area = nil, nil
            s.page = {options = {}}
            s.screens[n + 1] = s.page
        elseif page then
            if depth == 6 then
                if key == "LayoutId" then page.layout = value end
                s.layout = key == "layoutData"
                s.area = nil
            elseif s.layout and depth == 9 then
                s.area, s.index = key, nil
            elseif depth == 12 then
                s.index, s.value = tonumber(key), false
            elseif s.area == "zones" and depth == 15 and key == "widgetName" and value == '"EdgeFX"' then
                assert(s.index)
                if page.widget then page.duplicate = true end
                page.widget = s.index
            elseif s.area == "options" and s.index and s.index < 5 then
                if depth == 15 then s.value = key == "value" end
                if s.value and depth == 18 and key == "boolValue" then
                    page.options[s.index + 1] = value
                end
            end
        end
    end
end

local function close(s)
    if not s.file then return end
    local file = s.file
    s.file = nil
    local closed, result = pcall(io.close, file)
    return closed and result ~= false
end

-- Read one bounded chunk per run. EdgeTX can return "" on a read error,
-- so require the exact stat size before accepting even an early match.
local function read(s)
    if not s.file then
        local size = fstat(s.path).size
        assert(size > 0 and size <= 131072)
        s.file = assert(io.open(s.path, "r"))
        s.left, s.size, s.tail = size, size, ""
    end
    local n = math.min(2048, s.left)
    local raw = io.read(s.file, n)
    assert(type(raw) == "string" and #raw == n)
    s.left = s.left - n
    raw = s.tail .. raw
    if s.left == 0 then raw = raw .. "\n" end
    local pos = 1
    while true do
        local stop = string.find(raw, "\n", pos, true)
        if not stop then break end
        line(s, string.sub(raw, pos, stop - 1))
        pos = stop + 1
    end
    s.tail = string.sub(raw, pos)
    assert(#s.tail <= 1024)
    if s.left > 0 then return false end
    assert(close(s) and fstat(s.path).size == s.size)
    return true
end

-- Verified against the TX15 Full screen switches. Missing options are
-- unknown, not evidence that the switch is on.
local options = {"Top bar", "Flight mode", "Sliders", "Trims", "Mirror"}
local function optionNames(names)
    -- Keep the longest line within the 320-pixel display's text column.
    if #names < 3 or (LCD_W or 480) >= 480 then return table.concat(names, ", ") end
    return table.concat(names, ", ", 1, 2) .. ",\n" .. table.concat(names, ", ", 3)
end

local function layout(page, n)
    local where = "Screen " .. n
    if not page.layout then return unknown .. where .. " layout unreadable.\nVerify Full screen in EdgeTX." end
    if page.layout ~= "Layout1x1" then
        return fix .. where .. " uses another layout.\nChoose Full screen and assign\nthe EdgeFX Screen widget."
    end
    if page.widget ~= 0 then return fix .. where .. " has the wrong zone.\nAssign EdgeFX to the only zone." end
    local enabled, missing = {}, {}
    for i, name in ipairs(options) do
        local value = page.options[i]
        if value == "1" then enabled[#enabled + 1] = name
        elseif value ~= "0" then missing[#missing + 1] = name end
    end
    if #enabled == 0 and #missing == 0 then return pass .. "Full screen, all 5 options off" end
    local text = (#enabled > 0 and fix or unknown) .. where .. " settings"
    if #enabled > 0 then text = text .. "\nTurn off " .. optionNames(enabled) .. "." end
    if #missing > 0 then text = text .. "\nUnreadable. Check that these\nare off in EdgeTX.\n" .. optionNames(missing) .. "." end
    return text
end

local function modelScan()
    local file = model.getInfo().filename
    if not string.match(file, "^[^/\\:]+%.yml$") then return end
    return setmetatable({path = "/MODELS/" .. file}, {__gc = close})
end

-- Count assignments, including two zones on one page. A top bar widget
-- can own the renderer but can never be an idle destination.
local function destination(scan)
    local found
    for n = 1, 10 do
        local page = scan.screens[n]
        if page and page.widget then
            if found or page.duplicate then
                local where = found and "Screens " .. found .. " and " .. n or "Screen " .. n
                return nil, "Multiple EdgeFX widgets on\n" .. where .. ". Keep only one\nin Screen Settings."
            end
            found = n
        end
    end
    if scan.topWidget then
        return nil, "Remove EdgeFX from the top bar.\nKeep only one full-screen widget."
    end
    return found
end

local function current(cfg, key, identity)
    local k, id = cfg.modelKey()
    return id and id == identity and k == key and string.sub(id, 1, 1) == "F"
end

function M.detect(cfg, key, identity)
    assert(current(cfg, key, identity))
    local scan = assert(modelScan())
    local job = {}
    function job.cancel() close(scan) end
    function job.tick()
        if not read(scan) then return false end
        if not current(cfg, key, identity) then return true, nil, "Model changed. Reopen Studio." end
        assert(scan.screens)
        return true, destination(scan)
    end
    return job
end

local function reportScreen(j, scan)
    local screens = scan.screens
    if not screens then return end
    local found, problem = destination(scan)
    if problem then
        j.rows[9] = fix .. problem
        return
    end
    local n = j.target or j.picked or found
    local page = screens[n]
    if not n then
        -- An enabled idle shortcut can block setup even on an RGB-only
        -- model. It may be intentional, so leave its rule to the user.
        j.rows[6], j.rows[8] = nil, nil
        -- Keep the unavailable action warning if the live scan failed.
        if j.liveOK then j.rows[7] = reviewShortcut(j) end
        j.rows[9] = "Off No saved EdgeFX screen"
    elseif page and page.widget then
        j.rows[9] = pass .. "Saved EdgeFX widget on Screen " .. n
        j.rows[10] = layout(page, n)
        -- Only suggest setup after finding a unique widget and ruling out
        -- an enabled shortcut that would block adding the idle action.
        local advice = "\nPress 3) Set up EdgeFX Screen."
        if j.missingRule then j.rows[6] = j.rows[6] .. advice end
        if j.missingAction then
            j.rows[7] = j.rows[7] .. advice
            j.targets[7] = "Sync"
            if j.missingRule then j.targets[6] = "Sync" end
        end
    elseif found then
        local action = j.sf and "Point " .. j.sf .. " to Screen " or "Use Screen "
        j.rows[9] = fix .. "Widget on Screen " .. found .. ", not " .. n .. ".\n" .. action .. found .. "."
        j.rows[10] = layout(screens[found], found)
    else
        local where = "Screen " .. n .. " has no EdgeFX widget."
        j.rows[9] = fix .. where .. "\nIn Screen Settings, choose\nFull screen. Add EdgeFX Screen."
    end
end

function M.start(cfg, saved, c, key, identity, picked, leds, module, exportTheme, saveUncertain)
    local rows = {}
    local j = {rows = rows, targets = {}, picked = picked and picked > 0 and picked or nil}
    local function live()
        local api = module("modelsetup")
        local last = getSwitchIndex("L64")
        assert(last and last == SWSRC_LAST and not model.getCustomFunction(64))
        local arm = cfg.arm(c, key, identity)
        local name = arm ~= 0 and math.abs(arm) <= last and getSwitchName(arm)
        local ready = not saveUncertain and name and name ~= "" and arm == cfg.arm(saved, key, identity)
        if saveUncertain then
            rows[2] = unknown .. "Saved arm condition unknown.\nVerify it after reopening Studio."
        elseif ready then
            rows[2] = pass .. "Arm condition " .. name
        elseif name and name ~= "" then
            rows[2] = fix .. "Arm condition changed.\nExit and save, then reopen Studio."
        else
            rows[2] = fix .. "Arm condition missing.\nSet it in Arm / disarm, then exit and save."
            j.targets[2] = "Events"
        end
        rows[4], j.targets[4] = lighting(api, last, ready)
        idle(j, api, last, ready and arm, name)
    end
    local function files()
        local rgb = fileSize(cfg, "/SCRIPTS/RGBLED/edgefx.lua")
        if rgb == false or rgb == 0 then
            rows[3] = fix .. (rgb == 0 and "Empty" or "Missing") .. " edgefx.lua.\nRestore /SCRIPTS/RGBLED/edgefx.lua."
        elseif rgb and leds == 0 then
            rows[3] = fix .. "No LEDs in this layout\nCheck LED Settings > LED layout."
            j.targets[3] = "Power"
        elseif rgb then
            rows[3] = pass .. "RGB script, " .. leds .. " LEDs"
        end
        local problems, unreadable = {}, nil
        for _, path in ipairs({"/WIDGETS/EdgeFX/main.lua", "/SCRIPTS/EdgeFXScreen/main.lua",
                "/SCRIPTS/EdgeFXScreen/options.lua", "/SCRIPTS/EdgeFXScreen/selection.lua"}) do
            local size = fileSize(cfg, path)
            if size == nil then
                unreadable = path
            elseif size == false or size == 0 then
                local problem = size == 0 and "Empty" or "Missing"
                problems[#problems + 1] = problem .. " Screen file. Restore\n" .. path
            end
        end
        if #problems > 0 then
            if unreadable then problems[#problems + 1] = "Cannot verify\n" .. unreadable end
            rows[8] = fix .. table.concat(problems, "\n")
        elseif not unreadable then
            rows[8] = pass .. "Screen files installed"
        end
    end
    local function export()
        local size = fileSize(cfg, "/THEMES/EdgeFX/theme.yml")
        if size == nil then return end
        if size == false then
            rows[11] = fix .. "No theme file found.\nExit and save to export the theme."
            return
        end
        local verified, reason = module("boottheme").check(c, module("radiotheme"))
        if verified then
            rows[11] = pass .. "Theme file matches palette"
        elseif reason == "Theme file differs from saved palette" then
            rows[11] = fix .. "Theme colors differ.\nExit and save to update the file."
        elseif size == 0 or reason == "Theme file not managed" then
            rows[11] = fix .. "Unrecognized EdgeFX theme.\nBack up and move the existing\n/THEMES/EdgeFX/theme.yml\nbefore you exit and save."
        end
    end
    rows[1] = saveUncertain and unknown .. "Save uncertain.\nCheck storage and reopen Studio."
        or cfg.encode(c) == cfg.encode(saved) and pass .. "No pending setting changes" or "Exit and save to keep draft changes"
    rows[2] = unknown .. "Arm condition unavailable.\nVerify it in Arm / disarm."
    rows[3] = unknown .. "RGB files unreadable.\nCheck /SCRIPTS/RGBLED."
    rows[4] = unknown .. "RGB function unavailable.\nCheck Special Functions for\nON / RGB Led / edgefx."
    rows[5] = unknown .. "Global Functions unreadable.\nCheck SYS for other RGB scripts."
    rows[6] = unknown .. "Idle rule unavailable.\nCheck Logical Switches for\n20s idle while disarmed."
    rows[7] = unknown .. "Screen action unavailable.\nCheck Set Main Screen in\nSpecial Functions."
    rows[8] = unknown .. "Screen files unreadable.\nCheck the EdgeFX installation."
    rows[9] = unknown .. "Saved screen unreadable.\nCheck the widget and layout\nin Screen Settings."
    if exportTheme then
        rows[11] = unknown .. "Theme file unreadable.\nCheck /THEMES/EdgeFX/theme.yml."
        rows[12] = unknown .. "Saved theme unavailable.\nVerify EdgeFX in SYS > Themes."
    else
        rows[11] = c[cfg.radioTheme] == 2 and pass .. "Live theme sync enabled" or "Off EdgeTX theme sync"
    end
    local scan = setmetatable({radio = true, unresolvedRGB = 0, path = "/RADIO/radio.yml"}, {__gc = close})
    local phase = 0
    function j.cancel() close(scan) end
    local function changed()
        for i = 1, 12 do rows[i] = nil end
        rows[1] = identity and string.sub(identity, 1, 1) == "F" and fix .. "Model changed. Reopen Studio."
            or unknown .. "Model file unavailable.\nSelect a model. Reopen Studio."
        return true
    end
    function j.tick()
        if phase == 0 and not current(cfg, key, identity) then return changed() end
        phase = phase + 1
        if phase == 1 then j.liveOK = pcall(live) return false end
        if phase == 2 then pcall(files) return false end
        if phase == 3 and exportTheme then pcall(export) return false end
        local success, done = pcall(read, scan)
        if success and not done then return false end
        if not success then close(scan) end
        if not current(cfg, key, identity) then return changed() end
        if scan.radio then
            if success then
                if scan.global then
                    local slots = scan.global .. (scan.second and ", " .. scan.second or "")
                    rows[5] = "Review " .. slots .. (scan.more and " and more" or "")
                        .. " use" .. (scan.second and "" or "s") .. " RGB.\nIn SYS > Global Functions,\navoid competing RGB scripts."
                elseif scan.radioSettings and scan.unresolvedRGB == 0 then
                    rows[5] = pass .. "No saved global RGB actions"
                end
                if exportTheme and scan.theme then
                    rows[12] = scan.theme == "EdgeFX" and pass .. "Saved theme is EdgeFX"
                        or fix .. "EdgeFX is not selected.\nIn SYS > Themes, long-press\nEdgeFX and choose Set Active."
                end
            end
            local nextScan = modelScan()
            if not nextScan then return true end
            scan = nextScan
            return false
        end
        if success then reportScreen(j, scan) end
        return true
    end
    return j
end
return M
