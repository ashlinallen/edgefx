-- EdgeFX Studio: EdgeTX RGB special-function entry point.
-- SPDX-License-Identifier: GPL-2.0-only
local ok, runtime = pcall(function()
    local chunk, reason = loadScript("/SCRIPTS/TOOLS/EdgeFX/runtime.lua", "t")
    if not chunk then error(reason or "cannot load runtime.lua", 0) end
    local result, detail = chunk()
    if type(result) ~= "table" or type(result.run) ~= "function" then
        error(detail or "runtime.lua must return a table with run()", 0)
    end
    return result
end)
if ok then return runtime end

local message = "EdgeFX Studio runtime unavailable"
if type(runtime) == "string" and runtime ~= "" then message = message .. ": " .. runtime end
return {
    run = function()
        error(message, 0)
    end
}
