local function module(name, ...)
    return assert(loadScript("/SCRIPTS/TOOLS/EdgeFX/" .. name .. ".lua", "tx"), "FC palette module missing")(...)
end
local colors, transport = module("fcrgbmath"), module("fcrgbtransport")
local planner = module("fcrgbplan", colors)
local time = assert(loadScript("/SCRIPTS/edgefxtime.lua", "tx"))()
local M = {}
local discovery = {0, 1, 2, 3, 5, 160, 119, 48, 127, 46, 101}
local verify = {0, transport.identity, 5, 48, transport.references, 101}
local moduleFields = {"Type", "subType", "modelId", "firstChannel", "channelsCount"}
-- Exact colorlcd FLAVOUR values reported by getVersion(). Values are
-- the first supported 2.12 patch. Simulator IDs have a separate -simu suffix.
local radios = {
    gx10 = 6, gx15 = 3, tx15 = 0, tx16s = 0, tx16smk3 = 0,
    t15 = 0, t15h7 = 5, t15pro = 0, t16 = 0, t18 = 0, t18h7 = 5, t22 = 2,
    el18 = 0, nb4p = 0, nv14 = 0, pa01 = 0, pl18 = 0, pl18ev = 0, pl18u = 0, st16 = 0,
    v12 = 3, v15 = 5, v16 = 0, x10 = 0, x10express = 0, x12s = 0,
    c14 = 3, f16 = 0, h17 = 5
}
local externalOnly = {nb4p = true, nv14 = true, pl18 = true, pl18ev = true, st16 = true}
local function text(a, first, last)
    local s = ""
    for i = first, last do s = s .. string.char(a[i]) end
    return s
end
-- MSP_FC_VERSION: the pre-calendar build returned just three bytes; the
-- calendar release appends a length-prefixed version string.
local builds455 = {["4adbd3e"] = true}
local builds46 = {["63a22f4"] = true, ["1c7e3cb"] = true}
local buildsCalver = {["79065c9"] = true}
local ledContracts = {
    [46] = {statusBytes = 24, maxFunction = 6}, -- 4.5.5: ends at CPU temperature
    [47] = {statusBytes = 25, maxFunction = 9}, -- adds the rate-profile count
}
local function reviewedBuilds(a, apiMinor)
    if apiMinor == 46 then
        if #a == 3 and a[1] == 4 and a[2] == 5 and a[3] == 5 then return builds455 end
        return nil
    end
    if #a == 3 and a[1] == 4 and a[2] == 6 and a[3] == 0 then return builds46 end
    if #a == 13 and a[1] == 25 and a[2] == 12 and a[3] == 2 and a[4] == 9
        and text(a, 5, 13) == "2025.12.2" then
        return buildsCalver
    end
end
local function readContext(expected)
    if type(getVersion) ~= "function" or type(crossfireTelemetryPush) ~= "function"
        or type(crossfireTelemetryPop) ~= "function" or not model
        or type(model.getInfo) ~= "function" or type(model.getModule) ~= "function" then
        return nil, "FC palette requires EdgeTX CRSF bindings"
    end
    local _, radio, major, minor, patch, os = getVersion()
    local minimum = radios[radio]
    if not minimum then return nil, "FC push requires a supported physical EdgeTX color radio" end
    -- RC1 reports the numeric 3.0.0 tuple, not its release tag.
    local supported = (major == 2 and minor == 12 and type(patch) == "number" and patch % 1 == 0 and patch >= minimum)
        or (major == 3 and minor == 0 and patch == 0)
    if not supported or os ~= "EdgeTX" then
        return nil, "FC push requires EdgeTX 2.12." .. minimum .. " or later 2.12.x, or 3.0.0"
    end
    local info = model.getInfo()
    if type(info) ~= "table" or type(info.filename) ~= "string" or info.filename == ""
        or type(info.name) ~= "string" then
        return nil, "Model identity unavailable"
    end
    if expected and (radio ~= expected[1] or major ~= expected[2] or minor ~= expected[3] or patch ~= expected[4]
        or info.filename ~= expected.filename or info.name ~= expected.name) then
        return nil, "Radio model/link changed"
    end
    -- Ring ownership compares the entire array, including radio and firmware.
    local key = expected or {radio, major, minor, patch, filename = info.filename, name = info.name}
    local count, crsfSlot = 0
    for i = 0, 1 do
        local m = model.getModule(i)
        if type(m) ~= "table" then return nil, "Module identity unavailable" end
        if m.Type == 5 then
            count, crsfSlot = count + 1, i
        end
        for j, field in ipairs(moduleFields) do
            if type(m[field]) ~= "number" or m[field] % 1 ~= 0 then return nil, "Module identity unavailable" end
            local n = 4 + i * #moduleFields + j
            if expected then
                if expected[n] ~= m[field] then return nil, "Radio model/link changed" end
            else
                key[n] = m[field]
            end
        end
    end
    if count ~= 1 then return nil, "Exactly one CRSF module is required" end
    if externalOnly[radio] and crsfSlot == 0 then return nil, "This radio requires an external CRSF module" end
    return key
end
local function context(expected)
    -- Losing a model API after a write still needs the job's failure
    -- message and retry lock. Let Studio finish the dialog normally.
    local ok, key, why = pcall(readContext, expected)
    if not ok then return nil, "Radio model/link unavailable" end
    return key, why
end
local function receiver(a)
    if #a < 18 or a[1] ~= 0xEA or a[2] ~= 0xEC then return false end
    local stop
    for i = 3, #a do
        if a[i] == 0 then
            stop = i;
            break
        end
    end
    -- The software version is part of the session identity, not a capability flag.
    return stop ~= nil and #a == stop + 14 and text(a, stop + 1, stop + 4) == "ELRS"
end
local function status(a, boxes, baseSize)
    if #a < baseSize or a[16] > 15 or #a ~= baseSize + a[16] then return nil, "Unsupported MSP_STATUS shape" end
    if a[22 + a[16]] ~= 0 then return nil, "FC reboot/config state is not clean" end
    local arm
    for i = 1, #boxes do
        if boxes[i] == 0 then
            if arm then return nil, "Ambiguous ARM identity" end
            arm = i - 1
        end
    end
    if arm == nil or arm >= 32 then return nil, "ARM permanent ID missing" end
    return a[7 + arm // 8] & (1 << (arm % 8)) ~= 0
end
function M.create(c, ring)
    -- Capture the draft and local link at preflight. No RF traffic until start.
    local s = {busy = false}
    local profile = {}
    for i = 1, 18 do profile[i] = c[i] end
    local modelKey, contextError = context()
    if ring and modelKey and modelKey.filename == ring.modelKey.filename and modelKey.name == ring.modelKey.name
        and colors.equal(modelKey, ring.modelKey) then
        s.ring = ring
    end
    local t = transport.create(time)
    local stage = "ready"
    local chain, step, plan
    local sample = {}
    local ledContract
    local lastTick, armAt, operationAt, writing
    local writeIndex, editSent, saveSent = 0, false, false
    local function finish(message)
        s.busy, s.message, stage = false, message, "done"
        t.close()
    end
    local function fail(why)
        s.failed = true
        local outcome = saveSent and "Save outcome unknown" or editSent and "Not saved; volatile edits may remain" or "RGB not applied"
        finish(outcome .. ": " .. why)
        if editSent or saveSent then
            s.ring = nil
            s.lockMessage = s.message .. ". Check the FC before retrying."
            s.message = s.lockMessage
        end
    end
    function s.cancel()
        if stage ~= "done" then
            fail("Apply cancelled")
        end
    end
    local function readSnapshot(now)
        armAt = nil
        stage, step, chain = "read", 1, plan and verify or discovery
        t.request(0, nil, now)
    end
    function s.start()
        if stage ~= "ready" then return end
        local key, why = context(modelKey)
        if not modelKey or key ~= modelKey then
            s.ring = nil
            fail(contextError or why or "Radio model/link changed");
            return
        end
        s.busy, s.message = true, "Checking Betaflight and LED layout..."
        local now = time.normalize(getTime())
        t.open()
        operationAt, lastTick = now, now
        readSnapshot(now)
    end
    local invalidGroup = "Invalid grouped MSP readback. Check FC build and MSP link"
    local function validate(cmd, a)
        -- The transport checks every byte. After discovery, compare the
        -- grouped reads directly with the validated (and ACK-adjusted) rows.
        if type(cmd) == "table" then
            local pos = 1
            for _, id in ipairs(cmd) do
                local expected = sample[id]
                if a[pos] ~= #expected then return invalidGroup end
                for i = 1, #expected do
                    if a[pos + i] ~= expected[i] then
                        if id == 119 or cmd == transport.references then return "Full palette/reference readback mismatch" end
                        return "FC/receiver identity changed"
                    end
                end
                pos = pos + #expected + 1
            end
            if pos ~= #a + 1 then return invalidGroup end
            return
        end
        if plan and cmd ~= 101 then
            if not colors.equal(sample[cmd], a) then
                return cmd == 48 and "Full palette/reference readback mismatch" or "FC/receiver identity changed"
            end
            return
        end
        if cmd == 0 then
            if not receiver(a) then return "Invalid ExpressLRS receiver DeviceInfo" end
        elseif cmd == 1 then
            ledContract = ledContracts[a[3]]
            if #a ~= 3 or a[1] ~= 0 or a[2] ~= 1 or not ledContract then return "Expected MSP API 1.46 or 1.47" end
        elseif cmd == 2 then
            if #a ~= 4 or text(a, 1, 4) ~= "BTFL" then return "Not Betaflight" end
        elseif cmd == 3 then
            if not reviewedBuilds(a, sample[1][3]) then return "Expected matching API and 4.5.5, 4.6.0 or 2025.12.2 version reply" end
        elseif cmd == 5 then
            if #a < 26 or (#a - 26) % 2 ~= 0 then return "Invalid firmware build revision reply" end
            local rev = text(a, 20, 26)
            if not reviewedBuilds(sample[3], sample[1][3])[rev] then
                return "Unverified firmware build revision " .. string.gsub(rev, "[^%w]", "?")
            end
        elseif cmd == 160 then
            if #a ~= 12 then return "Invalid FC UID" end
            local nonzero = false
            for i = 1, 12 do
                if a[i] ~= 0 then
                    nonzero = true
                end
            end
            if not nonzero then return "FC UID unavailable" end
        elseif cmd == 119 then
            if #a < 1 or #a > 32 then return "Unsupported BOXIDS page" end
        elseif cmd == 46 then
            if not colors.palette(a) then return "Invalid full HSV palette" end
        elseif cmd == 48 then
            if #a ~= 130 and #a ~= 258 then return "Unsupported LED layout" end
        elseif cmd == 127 then
            if #a ~= 144 then return "Unsupported LED mode/special mapping" end
        elseif cmd == 101 then
            local armed, why = status(a, sample[119], ledContract.statusBytes)
            if armed == nil then return why end
            if armed then return "FC is ARMED" end
        end
    end
    -- The final reply in both chains is STATUS. Queue time bounds the
    -- sample age even when the link or foreground delays processing it.
    local function complete(now, statusAt)
        if not plan then
            local why
            plan, why = planner.create(profile, sample[46], sample[48], sample[127], ledContract.maxFunction,
                s.ring ~= nil)
            if not plan then return fail(why) end
            readSnapshot(now) -- confirm identity and baseline before the first mutation
            return
        end
        if saveSent then
            -- Only a save ACK followed by a complete matching readback grants ownership.
            s.ring = plan.thrustRing and {modelKey = modelKey, sample = sample} or nil
            s.effect = plan.native
            finish("Applied RGB to Flight Controller")
            return
        elseif writeIndex < #plan.writes then
            writeIndex = writeIndex + 1
            writing = plan.writes[writeIndex]
            s.message = "Applying RGB to Betaflight..."
            s.total, s.acknowledged = #plan.writes, writeIndex - 1
        else
            -- Both outcomes require the complete live match, including
            -- all protected references checked by the verification chain.
            if not colors.equal(plan.palette, sample[46]) or not colors.equal(plan.layout, sample[48]) then
                fail("Final RGB match differs");
                return
            end
            if #plan.writes == 0 then
                -- A global save could commit unrelated pending FC edits.
                return finish("Already matches; nothing saved.")
            end
            writing = {cmd = 250, data = {}}
            s.saving, s.message = true, "Saving RGB to Betaflight..."
        end
        stage, armAt = "write", statusAt
        t.request(writing.cmd, writing.data, now)
    end
    local function accept(data, now, sentAt)
        if stage == "write" then
            if #data ~= 0 then
                fail("Invalid write acknowledgment");
                return
            end
            if writing.cmd == 47 then
                sample[46] = writing.data
            elseif writing.cmd == 49 then
                local i = writing.data[1] * 4 + 1
                for j = 1, 4 do sample[48][i + j - 1] = writing.data[j + 1] end
            end
            -- A fragmented request counts once, only after the FC's empty ACK.
            -- The separate global save still requires final live verification.
            if writing.cmd ~= 250 then s.acknowledged = writeIndex end
            readSnapshot(now);
            return
        end
        local cmd = chain[step]
        local error = validate(cmd, data)
        if error then
            s.ring = nil
            fail(error);
            return
        end
        if not plan and cmd ~= 101 then
            -- Compare every discovery row except transient STATUS before reusing a ring.
            if s.ring and not colors.equal(s.ring.sample[cmd], data) then s.ring = nil end
            sample[cmd] = data
        end
        step = step + 1
        if step > #chain then
            complete(now, sentAt)
        else
            t.request(chain[step], nil, now)
        end
    end
    function s.tick(now)
        if not s.busy then return end
        now = time.normalize(now)
        local key, why = context(modelKey)
        if key ~= modelKey then
            s.ring = nil
            fail(why or "Radio model/link changed");
            return
        end
        local elapsed = time.elapsed(now, operationAt)
        if elapsed < 0 or elapsed > 30000 then
            fail("Operation time bound exceeded");
            return
        end
        local gap = time.elapsed(now, lastTick)
        if gap < 0 or gap > 100 then
            fail("Foreground interrupted/clock reset");
            return
        end
        lastTick = now
        local data, error, sentAt = t.poll(now)
        if error then return fail(error) end
        if data then accept(data, now, sentAt) end
        if not s.busy then return end
        local sendError, possiblySent = t.send(now, armAt)
        if possiblySent and stage == "write" then
            if writing.cmd == 250 then saveSent = true else editSent = true end
        end
        if sendError then return fail(sendError) end
    end
    return s
end
return M
