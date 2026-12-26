local C = (...) or assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/fcrgbmath.lua", "tx"))()
local M = {}
local matches = {
    [1] = {"Larson Scanner", 0, 4},
    [2] = {"Larson Scanner", 0, 4}, [3] = {"Larson Scanner", 0, 4},
    [7] = {"Larson Scanner", 0, 4}, [10] = {"Larson Scanner", 0, 4}, [16] = {"Larson Scanner", 0, 4},
    [11] = {"Thrust Ring", 6, 0}, [20] = {"Color (dark)", 0, 0}
}
local function bits(a, i)
    return a[i] | (a[i + 1] << 8) | (a[i + 2] << 16) | (a[i + 3] << 24)
end
local function put(a, i, v)
    for j = 0, 3 do a[i + j] = (v >> (j * 8)) & 255 end
end
local function hsv(r, g, b)
    local h, s, v = C.nearest(r, g, b)
    return {h % 256, h // 256, s, v}
end
local function entry(a, slot)
    local i = slot * 4 + 1;
    return {a[i], a[i + 1], a[i + 2], a[i + 3]}
end
local function set(a, slot, v)
    for j = 1, 4 do a[slot * 4 + j] = v[j] end
end
local function scaled(a, b, t)
    local delta = (b - a) * t
    return a + (delta < 0 and -((-delta) // 4) or delta // 4)
end
function M.throttleRGB(curve, position, scanner)
    local leg = position <= 4 and 1 or 2
    local t = position <= 4 and position or position - 4
    local a, b = curve[leg], curve[leg + 1]
    local h = scaled(a[1] + a[2] * 256, b[1] + b[2] * 256, t)
    return C.rgb(h, scaled(a[3], b[3], t), scanner and 255 or scaled(a[4], b[4], t))
end
local function curveError(curve, target, scanner)
    local total = 0
    for position = 0, 8 do
        local leg = position <= 4 and 1 or 2
        local t = position <= 4 and position or position - 4
        local a, b = target[leg], target[leg + 1]
        local ar, ag, ab = C.rgb(a[1] + a[2] * 256, a[3], scanner and 255 or a[4])
        local br, bg, bb = C.rgb(b[1] + b[2] * 256, b[3], scanner and 255 or b[4])
        local r, g, bv = M.throttleRGB(curve, position, scanner)
        total = total + (r - scaled(ar, br, t)) ^ 2 + (g - scaled(ag, bg, t)) ^ 2 + (bv - scaled(ab, bb, t)) ^ 2
    end
    return total
end

-- Keep the original first. Gray has no visible hue until the FC interpolates
-- toward a color, so try that neighbor's hue without changing the gray itself.
local function throttleChoices(target, j)
    local value = target[j]
    local h, s, v = value[1] + value[2] * 256, value[3], value[4]
    local choices = {value}
    if s == 255 then
        for i = j - 1, j + 1, 2 do
            local neighbor = target[i]
            if neighbor and neighbor[3] < 255 and (neighbor[1] ~= 0 or neighbor[2] ~= 0) then
                choices[#choices + 1] = {neighbor[1], neighbor[2], s, v}
            end
        end
    elseif (h == 0 or h == 359) and v > 0 then
        local other = h == 0 and 359 or 0
        choices[2] = {other % 256, other // 256, s, v}
    end
    return choices
end

local function throttleSlots(curve, palette, reserved)
    for center = 0, 15 do
        local ok = true
        for j = 1, 3 do
            local slot = (center + j - 2) % 16
            if reserved[slot] and not C.equal(entry(palette, slot), curve[j]) then
                ok = false
                break
            end
        end
        if ok then return {(center + 15) % 16, center, (center + 1) % 16} end
    end
end

local function throttleMatch(target, scanner, palette, reserved)
    local low, middle, high = throttleChoices(target, 1), throttleChoices(target, 2), throttleChoices(target, 3)
    local bestError, bestCurve, allocation
    -- At most 2 x 3 x 2 curves. Only improve on the original score, even
    -- when the original bytes cannot fit around protected slots.
    for _, c in ipairs(high) do
        for _, b in ipairs(middle) do
            for _, a in ipairs(low) do
                local candidate = {a, b, c}
                local error = curveError(candidate, target, scanner)
                if not bestError or error < bestError then
                    local slots = throttleSlots(candidate, palette, reserved)
                    if slots then
                        allocation, bestCurve, bestError = slots, candidate, error
                    elseif not bestError then
                        bestError = error
                    end
                end
            end
        end
    end
    return allocation, bestCurve
end

local slotMask, throttleBit = 15 << 22, 1 << 12

-- Try the existing wiring's slot assignments against the chosen effect and
-- exact HSV bytes. Throttle consumes a wrapped triplet, including both ends.
-- A shared slot must satisfy every use, even when the first use was unchanged.
local function existingSlots(plan, palette, targets, reserved)
    local required = {}
    local last
    for _, target in ipairs(targets) do
        local old, new = target.word, bits(plan.layout, target.i)
        -- Off at (0,0) with slot zero would become the layout terminator.
        if new & (~slotMask) == 0 and old & slotMask == 0 then return end
        -- Adjacent LEDs often repeat the same assignment.
        local assignment = (old >> 22) | (new & (slotMask | throttleBit))
        if assignment ~= last then
            last = assignment
            local radius = new & throttleBit ~= 0 and 1 or 0
            for offset = -radius, radius do
                local slot = ((old >> 22) + offset) % 16
                local source = ((new >> 22) + offset) % 16
                local value = bits(plan.palette, source * 4 + 1)
                if required[slot] and required[slot] ~= value then return end
                if reserved[slot] and bits(palette, slot * 4 + 1) ~= value then return end
                required[slot] = value
            end
        end
    end
    local result = C.copy(palette)
    for slot, value in pairs(required) do put(result, slot * 4 + 1, value) end
    return result
end

local function finish(plan, palette, targets, reserved)
    local slotEdits, effectEdits = 0, 0
    for _, target in ipairs(targets) do
        local old, new = target.word, bits(plan.layout, target.i)
        if (old ~ new) & (~slotMask) ~= 0 then
            effectEdits = effectEdits + 1
        elseif old ~= new then
            -- A duplicate can stay put even if other LEDs need new effects.
            if new & throttleBit == 0
                and bits(plan.palette, (old >> 22) * 4 + 1) == bits(plan.palette, (new >> 22) * 4 + 1) then
                put(plan.layout, target.i, old)
            else
                slotEdits = slotEdits + 1
            end
        end
    end
    if slotEdits > 0 then
        local alternative = existingSlots(plan, palette, targets, reserved)
        -- A palette costs one split write. Prefer a single indexed edit on a tie.
        if alternative and (slotEdits > 1 or not C.equal(plan.palette, palette) or C.equal(alternative, palette)) then
            plan.palette, slotEdits = alternative, 0
            for _, target in ipairs(targets) do
                local word = bits(plan.layout, target.i)
                put(plan.layout, target.i, (word & (~slotMask)) | (target.word & slotMask))
            end
        end
    end
    if not C.equal(plan.palette, palette) then
        plan.writes[#plan.writes + 1] = {cmd = 47, data = C.copy(plan.palette)}
    end
    if slotEdits + effectEdits == 0 then return plan end
    for _, target in ipairs(targets) do
        local i = target.i
        if bits(plan.layout, i) ~= target.word then
            local a = plan.layout
            plan.writes[#plan.writes + 1] = {cmd = 49, data = {(i - 1) // 4, a[i], a[i + 1], a[i + 2], a[i + 3]}}
        end
    end
    return plan
end

-- Independent Color slots need not be adjacent. Prefer the desired FC color,
-- then an editable slot; otherwise reference the closest existing RGB output.
local function colorSlot(palette, wanted, first, reserved, owned)
    local r, g, b = C.rgb(wanted[1] + wanted[2] * 256, wanted[3], wanted[4])
    local free, nearest, best
    for slot = first, 15 do
        local sr, sg, sb = C.rgb(C.hsv(palette, slot))
        local error = (r - sr) ^ 2 + (g - sg) ^ 2 + (b - sb) ^ 2
        if error == 0 then return slot end
        if not free and not reserved[slot] and not owned[slot] then
            free = slot
        end
        if not best or error < best then
            nearest, best = slot, error
        end
    end
    if free then
        set(palette, free, wanted);
        return free
    end
    return nearest
end

-- Blink alternates with the FC's existing special color (mode 6, index 4).
-- Different HSV entries can still produce the same visible output.
local function blinkContrast(palette, slot, background)
    local r, g, b = C.rgb(C.hsv(palette, slot))
    local br, bg, bb = C.rgb(C.hsv(palette, background))
    return r ~= br or g ~= bg or b ~= bb
end

local function newPlan(palette, layout, targets)
    return {palette = C.copy(palette), layout = C.copy(layout), writes = {}, count = #targets}
end

local function animatedLayout(profile, palette, layout, targets, reserved, dark, scanner, background)
    -- A native proposal can fail partway through. Always start from the FC snapshot.
    local plan = newPlan(palette, layout, targets)
    local roles = {2} -- Base
    if not dark and #targets >= 2 and (profile[1] ~= 1 or profile[11] == 1) then
        roles[2] = 5 -- Accent
        if #targets >= 3 and profile[11] == 1 then
            roles[3] = 8
        end -- Highlight
    end
    local groups, firstSlot = {}, {0, 0, 0}
    for n, target in ipairs(targets) do
        local group = 1 + ((n - 1) * (#roles - 1) + (#targets - 1) // 2) // math.max(1, #targets - 1)
        groups[n] = group
        -- Only dark LEDs lack an overlay to distinguish the origin from the end marker.
        if dark and target.word & 255 == 0 then
            firstSlot[group] = 1
        end
    end
    local slots, owned, contrast = {}, {}, false
    for group, offset in ipairs(roles) do
        local wanted = dark and hsv(0, 0, 0) or hsv(profile[offset], profile[offset + 1], profile[offset + 2])
        local slot = colorSlot(plan.palette, wanted, firstSlot[group], reserved, owned)
        local value = plan.palette[slot * 4 + 4]
        if dark and value ~= 0 then return nil, "No safe dark color for Off" end
        -- Larson overwrites brightness, which can turn a black stop white.
        if wanted[4] == 0 or value == 0 then scanner = false end
        contrast = contrast or blinkContrast(plan.palette, slot, background)
        slots[group], owned[slot] = slot, true
    end
    -- Pulse and Command use the FC's paired flashes. Keep a moving
    -- scanner when the existing blink background would hide every flash.
    if contrast and (profile[1] == 4 or profile[1] == 25) then scanner = false end
    if not dark and not scanner and not contrast then
        return nil, "No contrast with blink background. Change Base color."
    end
    local overlay = dark and 0 or scanner and 4 or 8
    plan.native = dark and "Color (dark)" or scanner and "Larson Scanner" or "Blink"
    for n, target in ipairs(targets) do
        put(plan.layout, target.i, (target.word & (~0x03FFFF00)) | (overlay << 12) | (slots[groups[n]] << 22))
    end
    return finish(plan, palette, targets, reserved)
end

function M.create(profile, palette, layout, modes, maxFunction, ownedRing)
    if not C.palette(palette) or not C.bytes(layout) or (#layout ~= 130 and #layout ~= 258)
        or not C.bytes(modes) or #modes ~= 144 then
        return nil, "Unsupported LED data shape"
    end
    if layout[#layout - 1] ~= 1 or layout[#layout] ~= 2 then return nil, "Existing advanced Status LED profile required; Race/Beacon would replace safety indications" end
    local reserved, targets = {}, {}
    for n = 0, 47 do
        local i = n * 3 + 1
        local mode, index = n // 6, n % 6
        if n >= 36 and n < 47 then
            mode, index = 6, n - 36
        elseif n == 47 then
            mode, index = 7, 0
        end
        if modes[i] ~= mode or modes[i + 1] ~= index then return nil, "Unknown mode/special mapping" end
        if n < 47 then
            if modes[i + 2] > 15 then return nil, "Invalid mode/special palette reference" end
            reserved[modes[i + 2]] = true
        elseif modes[i + 2] > 17 then
            return nil, "Unknown auxiliary source"
        end
    end
    local ended = false
    local outsideScanner, outsideRainbow, outsideRing = false, false, false
    local linkedOverlays = false
    for i = 1, #layout - 2, 4 do
        local word = bits(layout, i)
        if word == 0 then
            ended = true
        else
            if ended then return nil, "LED layout contains a hole; count/order cannot be established" end
            local fn, overlay, direction = (word >> 8) & 15, (word >> 12) & 1023, (word >> 26) & 63
            local slot = (word >> 22) & 15
            if fn > maxFunction or overlay > 127 then return nil, "Unknown LED function/overlay" end
            -- A verified native ring never shares its layout with an outside ring.
            local decorative = direction == 0 and ((fn == 0 and overlay & 0x70 == 0)
                or (fn == 6 and overlay == 0 and ownedRing))
            if decorative then
                linkedOverlays = linkedOverlays or overlay & 6 == 6
                targets[#targets + 1] = {i = i, word = word}
            else
                reserved[slot] = true
                if fn == 0 and overlay & 1 ~= 0 then
                    reserved[(slot + 1) % 16], reserved[(slot + 15) % 16] = true, true
                end
                if overlay & 16 ~= 0 then
                    for _, v in ipairs({0, 1, 2, 3, 4, 6, 10, 11, 13}) do reserved[v] = true end
                end
                outsideScanner = outsideScanner or overlay & 4 ~= 0
                outsideRainbow = outsideRainbow or overlay & 2 ~= 0
                outsideRing = outsideRing or fn == 6
            end
        end
    end
    if outsideScanner or outsideRainbow then
        -- An LED with both overlays ties their wiring-order indices together.
        if linkedOverlays then outsideScanner, outsideRainbow = true, true end
        local independent = {}
        for _, target in ipairs(targets) do
            local overlays = target.word >> 12
            if (outsideScanner and overlays & 4 ~= 0) or (outsideRainbow and overlays & 2 ~= 0) then
                local slot = (target.word >> 22) & 15
                reserved[slot] = true
                if overlays & 1 ~= 0 then
                    reserved[(slot + 1) % 16], reserved[(slot + 15) % 16] = true, true
                end
            else
                independent[#independent + 1] = target
            end
        end
        targets = independent
    end
    if #targets == 0 then return nil, "No independent decorative LEDs" end
    -- Native Rainbow cycles hues even on one LED. Only the fallback needs
    -- a second LED to show Accent alongside a black Base.
    local rainbow = not outsideRainbow and profile[13] ~= 0 and (profile[1] == 8 or profile[1] == 15)
    local useAccent = rainbow or (#targets >= 2 and (profile[1] ~= 1 or profile[11] == 1))
    local useHighlight = #targets >= 3 and profile[11] == 1
    local dark = profile[1] == 20 or profile[14] == 0 or (profile[2] + profile[3] + profile[4] == 0
        and (not useAccent or profile[5] + profile[6] + profile[7] == 0)
        and (not useHighlight or profile[8] + profile[9] + profile[10] == 0))
    local match = dark and matches[20] or matches[profile[1]]
    local background = modes[(36 + 4) * 3 + 3] -- special color 4, Blink background
    local scanner = #targets >= 2 and not outsideScanner and profile[13] ~= 0
    -- Rainbow replaces HSV before Larson changes brightness. Preserve each
    -- Color index and the entire palette, even if every slot is protected.
    if not dark and rainbow then
        local plan = newPlan(palette, layout, targets)
        local spotlight = profile[1] == 15 and scanner
        local effect = (spotlight and 6 or 2) << 12
        plan.native = spotlight and "Rainbow + Larson Scanner" or "Rainbow"
        for _, target in ipairs(targets) do
            put(plan.layout, target.i, (target.word & (~0x003FFF00)) | effect)
        end
        return finish(plan, palette, targets, reserved)
    end
    local function fallback()
        return animatedLayout(profile, palette, layout, targets, reserved, dark, scanner, background)
    end
    if not match or outsideScanner or outsideRainbow then return fallback() end
    local native, fn, overlay = match[1], match[2], match[3]
    -- A disarmed Thrust Ring is stationary. Keep one independent blinking
    -- LED alongside at least three ring LEDs (the rotating band is two wide).
    if (overlay == 4 and not scanner) or (fn == 6 and (#targets < 4 or profile[13] == 0 or outsideRing)) then
        return fallback()
    end
    local wantsThrottle = profile[11] == 1 and fn == 0 and not dark
    if wantsThrottle and modes[144] ~= 3 then return fallback() end
    local requested = {}
    if dark then
        requested[1] = hsv(0, 0, 0)
    else
        requested[1] = hsv(profile[2], profile[3], profile[4])
        if wantsThrottle or (overlay == 4 and profile[1] ~= 1) then
            local accent = hsv(profile[5], profile[6], profile[7])
            if wantsThrottle or not C.equal(requested[1], accent) then
                -- Throttle interpolates through the center even on a two-LED strip.
                if wantsThrottle or #targets > 2 then
                    requested[2] = hsv((profile[2] + profile[5]) // 2, (profile[3] + profile[6]) // 2,
                        (profile[4] + profile[7]) // 2)
                end
                requested[#requested + 1] = accent
            end
        end
        if fn == 6 and requested[1][4] == 0 then return fallback() end
        if overlay == 4 then
            -- Larson replaces V, so even a midpoint rounded to black can flash white.
            for _, color in ipairs(requested) do
                if color[4] == 0 then return fallback() end
            end
        end
    end
    local allocation
    if wantsThrottle then
        allocation, requested = throttleMatch(requested, overlay & 4 ~= 0, palette, reserved)
        if not allocation then return fallback() end
        overlay = overlay | 1
        native = native .. " + Color/Throttle"
    end
    local plan = newPlan(palette, layout, targets)
    plan.native = native
    if allocation then
        for j, slot in ipairs(allocation) do
            set(plan.palette, slot, requested[j])
        end
    else
        local owned = {}
        allocation = {}
        for j, value in ipairs(requested) do
            local found
            for slot = 0, 15 do
                if C.equal(entry(plan.palette, slot), value) then
                    found = slot;
                    break
                end
            end
            if found == nil then
                for slot = 0, 15 do
                    if not reserved[slot] and not owned[slot] then
                        found = slot;
                        break
                    end
                end
            end
            if found == nil then return fallback() end
            allocation[j], owned[found] = found, true;
            set(plan.palette, found, value)
        end
    end
    if fn == 6 then
        if not blinkContrast(plan.palette, allocation[1], background) then return fallback() end
        plan.native = "Thrust Ring + Blink"
    end
    local effect = (fn << 8) | (overlay << 12)
    for n, target in ipairs(targets) do
        local slot
        if wantsThrottle then
            slot = allocation[2]
        elseif #allocation == 1 then
            slot = allocation[1]
        elseif #allocation == 2 then
            slot = allocation[n]
        else
            slot = allocation[1 + ((n - 1) * 2 + (#targets - 1) // 2) // (#targets - 1)]
        end
        if fn == 6 and n == #targets then effect = 8 << 12 end -- independent Blink
        local word = (target.word & (~0x03FFFF00)) | effect | (slot << 22)
        -- Position/direction/count stay unchanged; only reviewed effect/color fields.
        if word == 0 then return fallback() end
        put(plan.layout, target.i, word)
    end
    plan.thrustRing = fn == 6
    return finish(plan, palette, targets, reserved)
end
return M
