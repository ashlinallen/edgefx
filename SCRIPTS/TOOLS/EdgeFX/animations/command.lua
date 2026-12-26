-- Command: standby, synchronization gates and two alert pulses.
return function(c)
    local min, max, abs, sin, pi = math.min, math.max, math.abs, math.sin, math.pi
    local br, bg, bb = c.br * 2.5, c.bg * 2.5, c.bb * 2.5
    local ar, ag, ab, gr, gg, gb = c.ar, c.ag, c.ab, c.gr, c.gg, c.gb
    local smooth = c.smooth
    local distances = {}
    for i = 0, 9 do
        local right, left = c.coordsR[i], c.coordsL[i]
        distances[right] = min(right, 10 - right)
        distances[left] = min(left, 10 - left)
    end
    local pack, brightness = c.pack, c.brightness
    local head, power, r, g, b, packed

    -- Fade through black between standby and the active color.
    local function color(q, red, green, blue)
        if q <= .5 then
            local f = smooth(1 - 2 * q)
            return br * f, bg * f, bb * f
        end
        local f = smooth(2 * q - 1)
        return red * f, green * f, blue * f
    end

    local function prepare(t)
        local age = t % 4.8
        if age < 1.2 then
            local standby = 1 - .28 * sin(pi * age / 1.2) ^ 2
            r, g, b = br * standby, bg * standby, bb * standby
        elseif age < 3.2 then
            local u = (age - 1.2) / 2
            head = 5 * u
            power = smooth(min(1, u * 6, (1 - u) * 6))
            return
        else
            -- Two 0.8-second soft pulses, not strobing.
            local pulse = sin(pi * ((age - 3.2) / .8)) ^ 2
            r, g, b = color(pulse, gr, gg, gb)
        end
        -- Uniform phases still need raw channels for tracked highlights.
        head = nil
        packed = pack(r * brightness, g * brightness, b * brightness)
    end

    local function shade(j)
        if not head then
            return r, g, b, packed
        end
        local distance = distances[j]
        local q = power * smooth(max(0, 1 - abs(distance - head) / 1.7))
        return color(q, ar, ag, ab)
    end
    return shade, prepare
end
