-- Editor-only geometry diagnostic; never writes radio calibration or SD data.
local M = {}
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
function M.create(cfg, static, draft)
    local tracking = assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/tracking.lua", "t"))()
    local a, v, r, u = tracking.sources(draft[17])
    local samples = {}
    local lab = { mode = 1 }
    local renderer, signature, fullAt, lastFrame, lastRead, lastMode
    local rightText, leftText = "Right  X --  Y --", "Left  X --  Y --"
    local function read(id)
        local n = getValue and getValue(id)
        return type(n) == "number" and n == n and math.abs(n) < math.huge and n or nil
    end
    local function value(n)
        return n and string.format("%.0f", n) or "--"
    end
    function lab.rightText()
        return rightText
    end
    function lab.leftText()
        return leftText
    end
    function lab.render(now, holdPreview)
        -- Include all geometry and power settings in the diagnostic cache key.
        local key = ((draft[cfg.rightOffset] + 180) * 361 + draft[cfg.leftOffset] + 180) * 21
            + (draft[cfg.highlightWidth] - 75) // 5
        key = key * 101 + draft[cfg.powerBrightness]
        if not renderer or (not holdPreview and key ~= signature) then
            local c = {}
            for i = 1, 18 do c[i] = draft[i] end
            c[1], c[11], c[14] = 1, 1, 40
            c[2], c[3], c[4], c[8], c[9], c[10] = 0, 0, 0, 255, 255, 255
            cfg.applyPower(draft, c)
            c.intensityCurve = nil
            renderer = static.create(c)
            lab.colors = renderer.colors
            signature, fullAt = key, nil
        end
        if lab.mode ~= lastMode then
            -- A forced publish alone still reuses the previous stick deadband.
            renderer.reset()
            lastMode, fullAt = lab.mode, nil
        end
        local fullAge = fullAt and time.elapsed(now, fullAt)
        local reassert = not fullAge or fullAge < 0 or fullAge >= renderer.heartbeat
        local frameDue = reassert or not renderer.nextAt or time.due(now, renderer.nextAt)
            or time.elapsed(now, lastFrame) < 0
        local readAge = lastRead and time.elapsed(now, lastRead)
        local labelsDue = not readAge or readAge < 0 or readAge >= 10
        local ax, vy, rx, uy
        if labelsDue or (frameDue and lab.mode == 5) then
            ax, vy, rx, uy = read(a), read(v), read(r), read(u)
        end
        if labelsDue then
            rightText = "Right  X " .. value(ax) .. "  Y " .. value(vy)
            leftText = "Left  X " .. value(rx) .. "  Y " .. value(uy)
            lastRead = now
        end
        if not frameDue then return false, false end
        if lab.mode == 5 then
            samples[a], samples[v], samples[r], samples[u] = ax or 0, vy or 0, rx or 0, uy or 0
        else
            local x = lab.mode == 2 and 1024 or lab.mode == 4 and -1024 or 0
            local y = lab.mode == 1 and 1024 or lab.mode == 3 and -1024 or 0
            samples[a], samples[v], samples[r], samples[u] = x, y, x, y
        end
        local changed = renderer.frame(now, reassert, samples)
        lastFrame = now
        if reassert then
            fullAt = now
        end
        return changed, reassert
    end
    return lab
end
return M
