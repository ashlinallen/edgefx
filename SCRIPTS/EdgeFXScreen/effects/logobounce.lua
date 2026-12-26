-- Logo Bounce. Position units are centiseconds of unsteered travel.
local context = ...
local lcd = context and context.lcd or lcd
local math = context and context.math or math
local usage = context and context.getUsage or getUsage
local rgb, fill = lcd.RGB, lcd.drawFilledRectangle
local pattern, bitmap = lcd.drawBitmapPattern, lcd.drawBitmap
local min, max, floor, abs = math.min, math.max, math.floor, math.abs
local byte, rep = string.byte, string.rep
local folder = "/IMAGES/edgefx"
local capacity = 16

-- Half-open x spans on a 64x64 grid, four rows per line. Derived from
-- the EdgeFX mark with a narrow gap between F and X for one ink.
local rows = {
    "\023\064", "\022\062", "\021\061", "\020\060",
    "\019\059", "\018\058", "\017\057", "\016\056",
    "\015\055", "\014\027", "\013\026", "\012\025",
    "\011\024", "\010\023\029\053", "\009\022\028\052", "\008\021\027\051",
    "\007\020\026\050", "\006\019\025\049", "\005\018\024\048", "\004\017\023\047",
    "\003\016\022\046", "\002\015\021\034", "\001\014\020\031", "\000\013\019\029",
    "\000\012\018\027", "\000\011\017\025\028\032\057\060", "\000\010\016\024\027\034\055\062", "\000\009\015\024\027\035\053\063",
    "\000\009\014\023\026\037\052\063", "\000\009\013\023\026\038\050\064", "\000\009\013\023\026\039\049\064", "\000\009\013\024\029\040\048\064",
    "\000\009\013\023\031\041\047\060", "\000\009\013\022\032\042\046\059", "\000\009\013\029\033\043\045\057", "\000\009\013\031\034\056",
    "\000\009\013\031\034\055", "\000\009\013\032\035\054", "\000\009\013\033\036\053", "\000\009\013\033\037\052",
    "\000\009\013\032\038\051", "\000\009\013\031\038\050", "\000\009\013\030\039\050", "\000\009\013\021\039\050",
    "\000\009\013\021\038\051", "\000\009\013\021\037\052", "\000\009\013\021\036\053", "\000\009\013\021\036\054",
    "\000\009\013\021\035\055", "\000\009\013\021\034\056", "\000\009\013\021\033\043\045\057", "\000\009\013\021\032\042\046\058",
    "\000\009\013\021\031\041\047\060", "\000\009\013\021\030\040\048\062", "\000\009\013\021\028\039\049\064", "\000\008\013\021\026\038\050\064",
    "\000\007\013\020\026\037\051\063", "\000\006\013\019\026\036\053\063", "\000\005\013\018\027\034\054\062", "\000\004\013\017\028\033\056\061",
    "\000\003\013\016", "\000\002\013\015", "\000\001\013\014", "\000\001\013\014",
}

local function rowAt(y, side)
    return rows[1 + (y * 64) // side]
end

-- EdgeTX MaskBitmap has two little-endian dimensions and one opacity byte
-- per pixel. Build it only at initialization. Palette switches reuse the mask.
local function makeMask(side)
    local data = {string.char(side, 0, side, 0)}
    for y = 0, side - 1 do
        local row = rowAt(y, side)
        local line, last = "", 0
        for i = 1, #row, 2 do
            local a, b = byte(row, i, i + 1)
            a, b = (a * side + 32) // 64, (b * side + 32) // 64
            line = line .. rep("\0", a - last) .. rep("\255", b - a)
            last = b
        end
        data[y + 2] = line .. rep("\0", side - last)
    end
    return table.concat(data)
end

-- Optional masked PNGs carry a 30x30 A8 plane immediately after IHDR.
-- Read it directly to avoid repeated native Bitmap.toMask allocations.
local maskEnd = 41 + 30 * 30
local function logoMask(data, side)
    local out = {string.char(side, 0, side, 0)}
    if side == 30 then return out[1] .. string.sub(data, 42) end

    -- Nearest-neighbor sampling. Process six source pixels at a time so
    -- each column fits a single gsub capture number. For example, %1%1%2
    -- repeats the first pixel twice before copying the second.
    local starts, columns = {}, {"", "", "", "", ""}
    for i = 1, side do
        local src = ((2 * i - 1) * 15) // side
        starts[i] = 42 + src * 30
        local group = 1 + src // 6
        columns[group] = columns[group] .. "%" .. (1 + src % 6)
    end
    local sub, gsub, row = string.sub, string.gsub, {}
    for y = 1, side do
        local pos = starts[y]
        if pos == starts[y - 1] then
            out[y + 1] = out[y]
        else
            for group = 1, 5 do
                row[group] = gsub(sub(data, pos, pos + 5), "(.)(.)(.)(.)(.)(.)", columns[group])
                pos = pos + 6
            end
            out[y + 1] = table.concat(row)
        end
    end
    return table.concat(out)
end

-- Check the file and IHDR bounds before asking the native decoder to allocate.
-- A failed Bitmap.open or resize can still return a truthy 0x0 handle.
local function artwork(side, path)
    local info = fstat(path)
    if not info or ((info.attrib or 0) & 16) ~= 0 or info.size < 45 or info.size > 81920 then return end
    local file = io.open(path, "r")
    if not file then return end
    local count = min(info.size, maskEnd)
    local ok, header = pcall(io.read, file, count)
    local closed = io.close(file)
    if not ok or closed == false or not header or #header ~= count
        or string.sub(header, 1, 16) ~= "\137PNG\r\n\26\n\0\0\0\13IHDR"
        or string.sub(header, 17, 19) ~= "\0\0\0" or string.sub(header, 21, 23) ~= "\0\0\0" then return end
    local w, h, format = byte(header, 20), byte(header, 24), byte(header, 26)
    if w < 1 or h < 1 or w > 128 or h > 128 or min(w, h) * side < max(w, h) or byte(header, 25) ~= 8
        or (format ~= 2 and format ~= 6) then return end
    -- Allow for overlapping RGBA decode and native pixels, or both resize
    -- buffers, above Screen's normal admission floor. This is a lower bound.
    local free = getAvailableMemory and getAvailableMemory()
    if type(free) == "number" and free >= 0
        and free < 16384 + max(6 * w * h, 2 * (w * h + side * side)) then return end
    if pattern and string.sub(header, 38, 41) == "efXM" then
        if w ~= 30 or h ~= 30 or info.size < maskEnd + 4 or string.sub(header, 34, 37) ~= "\0\0\3\132" then return end
        return logoMask(header, side), side, side, true
    end
    local image = Bitmap.open(path)
    if not image then return end
    local iw, ih = Bitmap.getSize(image)
    if iw ~= w or ih ~= h then return end
    local longest = max(w, h)
    if longest ~= side then
        -- The firmware fits inside this box, truncating the scaled pixels.
        -- Round the short edge up so it cannot shrink the long edge as well.
        w, h = (w * side + longest - 1) // longest, (h * side + longest - 1) // longest
        image = Bitmap.resize(image, w, h)
        if not image then return end
        iw, ih = Bitmap.getSize(image)
        if iw ~= w or ih ~= h then return end
    end
    return image, w, h
end

local function ink(p)
    return rgb(p >> 16, (p >> 8) & 255, p & 255)
end

local function palette(s, theme)
    if theme then
        s.colors = {ink(theme.primary), ink(theme.accent)}
        s.dark = theme.primary == 0 and theme.accent == 0
    else
        s.colors = {rgb(0, 235, 255), rgb(255, 43, 162), rgb(154, 255, 30),
            rgb(255, 133, 28), rgb(173, 95, 255), rgb(255, 217, 44)}
        s.dark = false
    end
end

local function show(s, image, w, h, tint)
    s.image, s.bw, s.bh, s.tint = image, w, h, tint
    s.sx, s.sy = (s.w - w) / 520, (s.h - h) / 400
end

local function fallback(s, canLoad)
    if canLoad then
        local ok, image, w, h, tint = pcall(artwork, s.side, "/IMAGES/efxbnc.png")
        if ok and image then return show(s, image, w, h, tint) end
    end
    show(s, nil, s.side, s.side)
    if pattern then
        s.mask = makeMask(s.side)
        if context and context.profile then context.profile:declareBitmap(s.mask, s.side, s.side) end
    elseif s.side == 64 then
        s.spans = rows
    else
        -- The rectangle fallback scales the same span endpoints as makeMask.
        -- Store them once in the original two-byte format at this logo size.
        local side = s.side
        local scale = {}
        for n = 0, 64 do scale[string.char(n)] = string.char((n * side + 32) // 64) end
        s.spans = {}
        for j = 0, side - 1 do
            s.spans[j + 1] = string.gsub(rowAt(j, side), ".", scale)
        end
    end
end

local function scan(s)
    local ok, iter = pcall(dir, folder)
    if ok and type(iter) == "function" then
        s.iter, s.bag = iter, {}
        if not s.current then s.used = {} end
    end
end

local function init(w, h, _, theme)
    local side = max(1, min(64, w // 2, h // 2, max(16, floor(min(w, h) / 5 + .5))))
    local s = {w = w, h = h, side = side, px = 160, py = 200, dx = 1, dy = 1,
        color = 0, flash = 0, white = rgb(255, 255, 255)}
    -- Use the built-in artwork when rendering with an isolated context.
    local canLoad = not context and bitmap and Bitmap and Bitmap.open and Bitmap.getSize and fstat and io
    if canLoad and dir then scan(s) end
    if not s.iter then fallback(s, canLoad) end
    palette(s, theme)
    return s
end

-- Keep the stock set in memory. Larger folders refill a bounded shuffle bag
-- as entries are consumed, then reopen the directory for another pass.
local function prepare(s)
    if s.reload and not s.iter then
        s.reload = nil
        scan(s)
    end
    if not s.iter then return true end
    if #s.bag >= capacity or (usage and usage() >= 75) then return s.image ~= nil end
    -- At most eight directory entries and one decode per callback.
    for i = 1, 8 do
        local ok, name = pcall(s.iter)
        if not ok or not name then
            s.iter = nil
            if not s.image then fallback(s, true) end
            return true
        end
        if s.current and name == s.current.name then
            -- A large folder wrapped. Put this one back after the next hit.
            s.defer = true
        elseif type(name) == "string" and string.sub(name, 1, 1) ~= "."
            and string.lower(string.sub(name, -4)) == ".png" and not string.find(name, "[/\\:]") then
            local loaded, image, w, h, tint = pcall(artwork, s.side, folder .. "/" .. name)
            if loaded and image then
                local logo = {image = image, w = w, h = h, name = name, tint = tint}
                if not s.current then
                    s.current = logo
                    show(s, image, w, h, tint)
                else
                    s.reload = nil
                    -- Count the current logo too. Stop caching played logos
                    -- once a full pass no longer fits in memory.
                    if s.used and #s.bag + #s.used + 1 >= capacity then s.used = nil end
                    s.bag[#s.bag + 1] = logo
                end
            end
            break
        end
    end
    return s.image ~= nil
end

local function change(s)
    local bag, used = s.bag, s.used
    if #bag == 0 then
        if s.iter or not used or #used == 0 then return end
        -- Start the next shuffle with the current image still excluded.
        s.bag, s.used = used, bag
        bag = used
    end
    local n = #bag
    local i = math.random(n)
    local nextLogo = bag[i]
    bag[i] = bag[n]
    bag[n] = nil
    -- On the first hit of a new round 'used' is now the live bag, so the
    -- previous logo becomes eligible only after its replacement is picked.
    if used then
        used[#used + 1] = s.current
    elseif s.defer then
        bag[n], s.defer = s.current, nil
    elseif n == 1 then
        s.reload = true
    end
    s.current = nextLogo
    show(s, nextLogo.image, nextLogo.w, nextLogo.h, nextLogo.tint)
end

-- At most one wall per axis in a capped Screen update. Keep overshoot and
-- report actual contact time, so two ordinary hits in one step stay separate.
local function move(p, direction, speed, limit, ticks)
    local distance = direction > 0 and limit - p or p
    local over = speed * ticks - distance
    if over < -.0001 then return p + direction * speed * ticks, direction end
    local wall = direction > 0 and limit or 0
    return wall - direction * max(0, over), -direction, distance / speed
end

local function advance(s, dt, input, elapsed)
    if dt <= 0 then return end
    if s.flash > 0 then s.flash = s.flash - (elapsed or dt) end
    local vx, vy = 1, 1
    if input then
        -- Bias travel toward the right stick without reversing at mid-screen.
        vx, vy = 1 + .55 * input.rx * s.dx, 1 - .55 * input.ry * s.dy
    end
    local ticks = dt * 100
    local tx, ty
    s.px, s.dx, tx = move(s.px, s.dx, vx, 520, ticks)
    s.py, s.dy, ty = move(s.py, s.dy, vy, 400, ticks)
    if not tx and not ty then return end
    s.corner = tx and ty and abs(tx - ty) < .001
    local hits = tx and ty and not s.corner and 2 or 1
    if s.current then
        for i = 1, hits do change(s) end
    end
    s.color = (s.color + hits) % 6
    s.flash = .15
    if s.image then
        -- Anchor the glint to the last impact, even after a long update.
        s.wallX, s.wallY = nil, nil
        if tx and (not ty or tx >= ty or s.corner) then
            s.wallX = s.dx > 0 and 0 or s.w - 1
            s.hitY = floor((s.py - s.dy * vy * (ticks - tx)) * s.sy + .5)
        end
        if ty and (not tx or ty >= tx or s.corner) then
            s.wallY = s.dy > 0 and 0 or s.h - 1
            s.hitX = floor((s.px - s.dx * vx * (ticks - ty)) * s.sx + .5)
        end
    end
end

local function draw(s, x, y)
    if s.dark or (usage and usage() >= 75) then return end
    local xx, yy = x + floor(s.px * s.sx + .5), y + floor(s.py * s.sy + .5)
    local lit = s.flash > .0001 -- ignore the float32 remainder of three 50 ms steps
    local color = s.corner and lit and s.white or s.colors[1 + s.color % #s.colors]
    if s.image then
        if s.tint then
            pattern(s.image, xx, yy, color)
        else
            bitmap(s.image, xx, yy)
        end
        if lit then
            if s.wallX then fill(x + s.wallX, y + s.hitY, 1, s.bh, color) end
            if s.wallY then fill(x + s.hitX, y + s.wallY, s.bw, 1, color) end
        end
    elseif s.mask then
        pattern(s.mask, xx, yy, color)
    else
        -- Same silhouette on displays without the tintable bitmap API.
        local spans = s.spans
        for j = 0, s.bw - 1 do
            if j % 8 == 0 and usage and usage() >= 75 then return end
            local row = spans[j + 1]
            for i = 1, #row, 2 do
                local a, b = byte(row, i, i + 1)
                if b > a then fill(xx + a, yy + j, b - a, 1, color) end
            end
        end
    end
end

return {step = 5, init = init, prepare = prepare, advance = advance, draw = draw, setPalette = palette, initSetsPalette = true}
