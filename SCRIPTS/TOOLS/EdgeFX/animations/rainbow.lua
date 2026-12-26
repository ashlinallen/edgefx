-- Rainbow: rotating spectrum or palette-constrained hue wheel.
return function(context)
    local wheel = context.hue
    local byte, floor = string.byte, math.floor
    local size = #wheel // 3
    local step = context.direction * size / 10
    local scale = size / 6
    local phase

    -- Compute the shared hue phase once per frame, not once per LED.
    local function prepare(t)
        phase = floor(t * 1.5 * scale + 0.5) % size
    end

    local function shade(j)
        -- Quantize before integer modulo: floating modulo can round a
        -- negative near-zero phase to size and index past the wheel.
        local i = (floor(phase + j * step) % size) * 3 + 1
        local r, g, b = byte(wheel, i, i + 2)
        return r * 0.55, g * 0.55, b * 0.55
    end

    return shade, prepare
end
