-- Synchronization sequence: violet armor, neutral activation pulse,
-- paired accent circuits. Complete RGB vectors never crossfade.
return function(c)
    local min, sin, pi = math.min, math.sin, math.pi
    local br, bg, bb = c.br * 2.5, c.bg * 2.5, c.bb * 2.5
    local ar, ag, ab = c.ar, c.ag, c.ab
    local gr, gg, gb = c.gr, c.gg, c.gb
    local basePacked = c.pack and c.pack(br * c.brightness, bg * c.brightness, bb * c.brightness)
    local head, energy, r, g, b, width
    local function prepare(t)
        local age = t % 3.6
        if age < .8 then
            head, width = 0, 1.9
            energy = sin(age / .8 * pi) ^ 2
            r, g, b = gr, gg, gb
        elseif age < 2.8 then
            local u = (age - .8) / 2
            head, width = u * 5, 2.1
            -- A full-strength sweep, smoothly enabled/disabled at the ends.
            local fade = min(1, u * 8, (1 - u) * 8)
            energy = fade * fade * (3 - 2 * fade)
            r, g, b = ar, ag, ab
        else
            energy = 0
        end
    end
    local function shade(j)
        if energy == 0 then return br, bg, bb, basePacked end
        if j > 5 then j = 10 - j end
        local distance = j - head
        if distance < 0 then distance = -distance end
        if distance >= width then return br, bg, bb, basePacked end
        local q = 1 - distance / width
        q = q * q * (3 - 2 * q) * energy
        -- Through-black handoff keeps violet and green from turning pale.
        if q == 0 then return br, bg, bb, basePacked end
        if q <= .5 then
            local f = 1 - 2 * q
            f = f * f * (3 - 2 * f)
            return br * f, bg * f, bb * f
        end
        local f = 2 * q - 1
        f = f * f * (3 - 2 * f)
        return r * f, g * f, b * f
    end
    return shade, prepare
end
