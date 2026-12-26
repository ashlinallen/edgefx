local M = {}
local reads = {[1] = true, [2] = true, [3] = true, [5] = true, [46] = true, [48] = true, [101] = true, [119] = true, [127] = true, [160] = true}
-- MULTIPLE_MSP uses one byte per component length. Keep the jumbo layout
-- and variable build flags separate. Never embed commands with side effects.
M.identity = {1, 2, 3, 160, 119}
M.references = {127, 46}
local chunk = 33 -- two equal 40-byte CRSF frames for the 66-byte palette request
local empty = {}
local function byte(v)
    return type(v) == "number" and v % 1 == 0 and v >= 0 and v <= 255
end

function M.create(time)
    local s = {sequence = 0, active = false}
    local cmd, payload, at, sentAt, lastSent, index, rx, size, reply
    local lastSeq, trailer, drained, quietAt
    function s.open()
        s.active = true
    end
    function s.close()
        s.active = false
        cmd, payload, rx, reply = nil, nil, nil, nil
    end
    function s.request(id, data, now)
        assert(s.active and not cmd, "FC transport busy/inactive")
        if id == M.identity or id == M.references then
            data, id = id, 230
            for i = 1, #data do assert(reads[data[i]], "Forbidden nested MSP operation") end
        else
            data = data or empty
            assert(((id == 0 or reads[id] or id == 250) and #data == 0)
                or (id == 47 and #data == 64) or (id == 49 and #data == 5), "Forbidden MSP operation")
        end
        for i = 1, #data do assert(byte(data[i]), "Invalid MSP byte") end
        cmd, payload, at, index, sentAt = id, data, now, 1, nil
        if not lastSent then quietAt = now end
    end

    local function receive(frame, data)
        if frame ~= 0x29 and frame ~= 0x7B then return end
        if type(data) ~= "table" or #data > 60 then return "Malformed CRSF frame" end
        if data[1] ~= 0xEA or data[2] ~= (frame == 0x29 and 0xEC or 0xC8) then return end
        for i = 1, #data do
            if not byte(data[i]) then return "Malformed CRSF bytes" end
        end
        if frame == 0x29 then
            if cmd ~= 0 or not sentAt or reply then return "Unexpected receiver reply" end
            reply = data
            return
        end
        if #data < 3 then return "Truncated MSP status" end
        local status = data[3]
        if (status >> 5) & 3 ~= 1 then return "Unsupported MSP response version" end
        local seq = status & 15
        -- Betaflight can emit an empty continuation after an exact 57-byte
        -- boundary. Its response counter advances independently of our TX.
        if trailer and #data == 3 and status == (0x20 | ((lastSeq + 1) & 15)) then
            lastSeq, trailer = seq, false
            return
        end
        if not sentAt or reply or cmd == 0 then return "Unexpected or duplicate MSP reply" end
        local pos = 4
        if status & 0x10 ~= 0 then
            if #data < 5 then return "Truncated MSP header" end
            if rx then return data[5] == cmd and "Duplicate MSP start" or "Interrupted MSP response" end
            if data[5] ~= cmd then return "Unexpected MSP reply" end
            if status & 0x80 ~= 0 then
                -- Unknown commands and other failures share the MSP error.
                if cmd == 230 then return "FC rejected grouped read. Check FC build and MSP link" end
                return "FC rejected MSP " .. cmd
            end
            if index <= #payload then return "MSP reply before request complete" end
            size, pos = data[4], 6
            if size == 255 then
                if #data < 7 then return "Truncated jumbo header" end
                size, pos = data[6] + data[7] * 256, 8
                if size < 255 then return "Invalid jumbo length" end
            end
            if size > 258 then return "MSP payload exceeds bound" end
            rx = {}
        elseif not rx or status & 0x80 ~= 0 or #data < 4 then
            return "Unexpected MSP continuation"
        end
        if lastSeq and ((lastSeq + 1) & 15) ~= seq then return "MSP fragment error/sequence" end
        lastSeq, trailer = seq, false
        -- The declared MSP length excludes transport padding.
        local n = #rx
        for i = pos, math.min(#data, pos + size - n - 1) do
            n = n + 1
            rx[n] = data[i]
        end
        if n == size then
            trailer = #data == 60
            reply = rx
        end
    end

    -- Consume a bounded batch. Only hand over a complete reply after seeing
    -- the queue empty, so a duplicate in the same burst cannot gate a write.
    function s.poll(now)
        drained = false
        local elapsed = time.elapsed(now, at)
        if elapsed < 0 or elapsed > 500 then return nil, "FC request timeout/clock reset" end
        for _ = 1, 8 do
            local ok, frame, data = pcall(crossfireTelemetryPop)
            if not ok then return nil, "CRSF receive failed" end
            if frame == nil then
                drained = true
                if reply then
                    local result = reply
                    cmd, payload, rx, reply = nil, nil, nil, nil
                    return result, nil, sentAt
                end
                return
            end
            if quietAt then
                -- Only stale transaction traffic extends the startup guard.
                if frame == 0x29 or frame == 0x7B then quietAt = now end
            else
                local error = receive(frame, data)
                if error then return nil, error end
            end
        end
    end

    -- One push at most, including when a completed reply scheduled the next
    -- request in this callback. A busy buffer has accepted no bytes.
    function s.send(now, disarmedAt)
        if not cmd or not drained or (sentAt and index > #payload) then return end
        if quietAt and time.elapsed(now, quietAt) < 20 then return end
        if sentAt and time.elapsed(now, lastSent) < 2 then return end
        local frame, data, nextIndex
        if cmd == 0 then
            frame, data, nextIndex = 0x28, {0xEC, 0xEA}, 1
        else
            local read = reads[cmd] or cmd == 230
            frame = read and 0x7A or 0x7C
            data = {0xC8, 0xEA, 0x20 | s.sequence}
            local capacity = chunk
            if not sentAt then
                data[3], data[4], data[5] = data[3] | 0x10, #payload, cmd
                capacity = capacity - 2
            end
            nextIndex = math.min(#payload + 1, index + capacity)
            for i = index, nextIndex - 1 do data[#data + 1] = payload[i] end
            if not read then
                local age = disarmedAt and time.elapsed(time.normalize(getTime()), disarmedAt)
                -- Reserve the minimum spacing before starting a split write.
                local limit = nextIndex <= #payload and 98 or 100
                if not age or age < 0 or age > limit then return "Fresh disarmed/model check expired" end
            end
        end
        local ok, pushed = pcall(crossfireTelemetryPush, frame, data)
        -- A throwing binding may already have queued this frame.
        if not ok then return "CRSF send failed", true end
        if pushed == nil then return "CRSF telemetry unavailable" end
        if pushed ~= true then return end
        sentAt, lastSent, index, quietAt = sentAt or now, now, nextIndex, nil
        if cmd ~= 0 then s.sequence = (s.sequence + 1) & 15 end
        return nil, true
    end
    return s
end
return M
