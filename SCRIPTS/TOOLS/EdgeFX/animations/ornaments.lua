-- Ornaments: evergreen tree lighting with independent red and gold twinkles.
-- Each ornament owns its hue; never blend green into red or gold into red.
local periods, offsets = {}, {}
for i = 0, 19 do
    periods[i] = 3.4 + ((i * 7 + 3) % 13) * .17
    offsets[i] = ((i * 17 + 5) % 29) / 29 * periods[i]
end

return function(c)
    local floor = math.floor
    local br, bg, bb = c.br * 2.75, c.bg * 2.75, c.bb * 2.75 -- 55% of configured base
    local ar, ag, ab = c.ar, c.ag, c.ab
    local hr, hg, hb = c.gr, c.gg, c.gb
    local pack, brightness = c.pack, c.brightness
    local base = pack(br * brightness, bg * brightness, bb * brightness)
    local accent = pack(ar * brightness, ag * brightness, ab * brightness)
    local highlight = pack(hr * brightness, hg * brightness, hb * brightness)
    local hold, fade = .12, .18
    local duration = hold + fade
    local phases = {}
    local function rebase(seconds)
        for i = 0, 19 do
            -- Keep both turns so the alternating ornament color survives.
            local cs = floor(periods[i] * 200 + .5)
            phases[i] = offsets[i] + (seconds % cs * 100 % cs) / 100
        end
        return 0
    end
    rebase(0)

    return function(j, k, d, t)
        local id = j + k * 10
        local time = t + phases[id]
        local period = periods[id]
        local age = time % period
        if age >= duration then return br, bg, bb, base end

        local cycle = floor(time / period)
        local even = (id + cycle) % 2 == 0
        if age < hold then
            if even then return ar, ag, ab, accent end
            return hr, hg, hb, highlight
        end
        local q = 1 - (age - hold) / fade
        q = .25 + .75 * q * q
        if even then return ar * q, ag * q, ab * q end
        return hr * q, hg * q, hb * q
    end, nil, rebase
end
