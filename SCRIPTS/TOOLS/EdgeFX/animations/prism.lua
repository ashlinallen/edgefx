-- Prism: rotating hue wheel under a moving spotlight.
return function(context)
    local wheel = context.hue
    local byte, floor = string.byte, math.floor
    local size = #wheel // 3
    local step = context.direction * size / 10
    local scale = size / 6
    local phase

    -- Compute the shared hue phase once per frame, not once per LED.
    local function prepare(t)
        phase = floor(t * 1.7 * scale + 0.5) % size
    end

    local function shade(j, k, d, t, p)
        local h = (p - j * d) % 10
        if h > 5 then h = 10 - h end
        local q = 0.12
        if h < 2.7 then
            q = 0.12 + 0.88 * (1 - h / 2.7)
        end

        -- Quantize before integer modulo: floating modulo can round a
        -- negative near-zero phase to size and index past the wheel.
        local i = (floor(phase + j * step) % size) * 3 + 1
        local r, g, b = byte(wheel, i, i + 2)
        return r * q, g * q, b * q
    end

    return shade, prepare
end
