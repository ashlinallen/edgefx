-- Pulse: uniform, alternating base/accent illumination lobes.
-- Accent-first phase makes short event cues immediately visible.
return function()
    local cos = math.cos
    return nil, function(t)
        return 0.5 + 0.5 * cos(t * 2.5)
    end
end
