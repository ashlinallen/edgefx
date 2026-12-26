-- Centisecond timestamps are uint32 in firmware and signed int32 in Lua.
local M = {}
local integer = math.tointeger
function M.valid(v)
    return type(v) == "number" and integer(v) ~= nil
end
function M.normalize(v)
    local tick = type(v) == "number" and integer(v)
    if not tick then
        error("Invalid EdgeFX clock")
    end
    return tick
end
-- Convert integral floats before arithmetic to preserve single ticks.
-- Lua32 integer addition and subtraction wrap at the signed tick boundary.
-- Differences are unambiguous within half a counter cycle (248.55 days).
function M.elapsed(now, previous)
    return (now & 0xffffffff) - (previous & 0xffffffff)
end
function M.add(now, ticks)
    if ticks == math.huge then return ticks end
    return (now & 0xffffffff) + (ticks & 0xffffffff)
end
function M.due(now, deadline)
    -- Keep the same signed tick arithmetic as elapsed in these hot comparisons.
    return deadline ~= math.huge and (now & 0xffffffff) - (deadline & 0xffffffff) >= 0
end
function M.earliest(now, a, b)
    if a == math.huge then return b end
    if b == math.huge then return a end
    now = now & 0xffffffff
    return (a & 0xffffffff) - now <= (b & 0xffffffff) - now and a or b
end
return M
