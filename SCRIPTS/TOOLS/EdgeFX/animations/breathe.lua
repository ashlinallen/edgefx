-- Breathe: continuous uniform, hue-preserving accent intensity.
return function(c)
    local cos, pi = math.cos, math.pi
    local ar, ag, ab = c.ar, c.ag, c.ab
    local pack, brightness = c.pack, c.brightness
    local r, g, b, v
    local function prepare(t)
        local q = .18 + .82 * (.5 + .5 * cos(t * pi))
        r, g, b = ar * q, ag * q, ab * q
        v = pack(r * brightness, g * brightness, b * brightness)
    end
    return function()
        return r, g, b, v
    end, prepare
end
