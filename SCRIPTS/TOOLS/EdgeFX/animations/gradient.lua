-- Palette-constrained hue wheel: 240 samples (720 bytes), 80 per color segment.
-- Build once per selected palette. No table library required by the runtime.
local char = string.char
return function(c)
    local wheel = ""
    for segment = 0, 2 do
        local first = 2 + segment * 3
        local second = 2 + ((segment + 1) % 3) * 3
        local r, g, b = c[first], c[first + 1], c[first + 2]
        local dr, dg, db = c[second] - r, c[second + 1] - g, c[second + 2] - b
        -- Advance exact numerators by one channel delta per sample.
        -- The half-step bias rounds ties up even on descending ramps.
        r, g, b = r * 80 + 40, g * 80 + 40, b * 80 + 40
        for _ = 1, 4 do
            local chunk = ""
            for _ = 1, 20 do
                chunk = chunk .. char(r // 80, g // 80, b // 80)
                r, g, b = r + dr, g + dg, b + db
            end
            wheel = wheel .. chunk
        end
    end
    return wheel
end
