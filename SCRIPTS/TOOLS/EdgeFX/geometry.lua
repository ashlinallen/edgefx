-- Physical ring coordinates. Positive offsets retain the historical
-- highlight convention: positive shifts a feature toward higher LED indices.
local M = {}
local floor = math.floor
function M.coordinates(rightOffset, leftOffset, mirror, discrete)
    local right, left, indices = {}, {}, {}
    local r, l = (rightOffset or 0) / 36, (leftOffset or 0) / 36
    if discrete then
        r, l = floor(r + .5), floor(l + .5)
    end
    local same = true
    for j = 0, 9 do
        local i = mirror and (10 - j) % 10 or j
        indices[j] = i
        right[j] = (j - r) % 10
        left[j] = (mirror and (j + l) or (j - l)) % 10
        if right[j] ~= left[j] then
            same = false
        end
    end
    return right, left, indices, same
end
-- Physical heights run from 0 to 6 regardless of the saved mirror setting.
-- Right and left have opposite up directions (+2.5 and -2.5 LED spacings).
function M.vertical(rightOffset, leftOffset, rain)
    local right, indices = {}, {}
    local sin = math.sin
    local tau = 2 * math.pi / 10
    local r, l = rightOffset / 36, leftOffset / 36
    -- Rain shades by height alone. Pair LEDs before rounding the angles to
    -- Lua32. Opposite angles or angles half a turn apart cancel the up sign.
    local start, step
    if rain then
        local delta, sum = leftOffset - rightOffset, leftOffset + rightOffset
        if sum % 36 == 0 then
            start, step = sum // 36, -1
        elseif delta % 36 == 0 then
            start, step = delta // 36 + 5, 1
        end
    end
    local left = start and right or {}
    for j = 0, 9 do
        right[j] = 3 - 3 * sin(((j - r) % 10) * tau)
        if start then
            indices[j] = (start + step * j) % 10
        elseif rain then
            -- Always traverse the left ring in reverse for unpaired rain.
            indices[j] = (-j) % 10
            left[j] = 3 - 3 * sin(((j + l) % 10) * tau)
        else
            indices[j] = j
            left[j] = 3 + 3 * sin(((j - l) % 10) * tau)
        end
    end
    return right, left, indices, start ~= nil
end
return M
