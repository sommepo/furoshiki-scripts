-- reader: no hooks
-- reader: title Wind -a breath of heart-
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-65464, disc version 1.01
-- reader: touch press
-- reader: buttons start triangle up down circle cross r1
--
-- The message buffer uses the game's two-byte font codes. The executable
-- keeps their Shift-JIS equivalents. The shorter log preview keeps the
-- speaker in ordinary Shift-JIS between brackets. The message itself can
-- run past the preview, so only use the preview for the name.
if reader.build_id ~= "36DA36C8" then
    error("Wind requires SLPM-65464 program 36DA36C8")
end

local function decode(raw)
    local out = {}
    if not raw or #raw % 2 ~= 0 then return end
    for k = 1, #raw, 2 do
        local a, b = raw:byte(k, k+1)
        if a >= 0xa0 then
            -- Each group has two runs of 21 slots, A..U and 0x60..0x74.
            local col
            if b >= 0x41 and b <= 0x55 then col = b-0x41
            elseif b >= 0x60 and b <= 0x74 then col = b-0x60+21
            else return end
            local i = (a-0xa0)*42+col
            if i >= 2164 then return end
            local pair = mem.read(0x29eb50 + i*2, 2)
            if not pair or #pair ~= 2 then return end
            out[#out+1] = pair
        elseif a >= 0x81 then
            out[#out+1] = raw:sub(k,k+1)
        else return end
    end
    return text.sjis(table.concat(out))
end

local function message(raw, shown)
    local builder = reader.builder()
    local ruby_cells = {}
    local at = 1
    while at <= #raw do
        local from, bar, base = raw:find("{(.-)|", at)
        local part = decode(raw:sub(at, from and from-1 or #raw))
        if not part then return end
        builder:add(part)
        if not from then break end
        local word = decode(base)
        if not word then return end
        -- A Shift-JIS trail byte can itself be 0x7d (e.g. マ).
        local start = bar + 1
        if raw:byte(start) == 0x5f then start = start + 1 end
        local to = start
        while to <= #raw and raw:byte(to) ~= 0x7d do to = to + 2 end
        if to > #raw then return end
        local reading = text.sjis(raw:sub(start, to-1)):gsub("　", "")
        builder:add_ruby(word, reading)
        ruby_cells[utf8.len(builder:text())] = (to-start)//2
        at = to + 1
    end
    local count = utf8.len(builder:text())
    if not count or count < 1 or count > shown then return end
    local preview = mem.read(0x1a35f4, 48)
    local name = preview and preview:match("^\x81\x79(.-)\x81\x7a")
    -- The window grows upwards after three rows. Quoted lines indent
    -- differently from narration. Each small reading occupies draw slots
    -- immediately after its base, without adding characters to the body.
    local cells, slot = {}, 0
    for i = 1, count do
        if slot >= shown then return end
        local p = 0x1ba6af0 + 448*slot
        local x, y = mem.f32(p), mem.f32(p+4)
        if not x or not y or not (x >= 3 and x <= 620 and y >= 3 and y <= 427) then return end
        cells[i] = {x-3, y-3, 24, 24}
        slot = slot + 1 + (ruby_cells[i] or 0)
    end
    if slot > shown then return end
    reader.emit{ text = builder:text(), ruby = builder:ruby(), window = "message",
                 speaker = name and text.sjis(name):gsub("　", "") or "" }
    reader.layout("message", { space = {640,448}, glyphs = cells })
    return true
end

local function choices(n)
    local rows, cells = {}, {}
    for i = 0, n-1 do
        local raw = mem.read(0x19dd50 + 200*i, 200)
        if not raw then return end
        raw = raw:match("^[^%z]*")
        local row = decode(raw)
        if not row or #row == 0 then return end
        if i > 0 then cells[#cells+1] = false end
        for k = 0, utf8.len(row)-1 do
            cells[#cells+1] = {40+24*k, 338+28*i, 24, 24}
        end
        rows[i+1] = row
    end
    reader.emit{ text = table.concat(rows, "\n"), channel = "choice", window = "choice" }
    reader.layout("choice", { space = {640,448}, glyphs = cells })
    return true
end

local key, frames, window
local function clear()
    if window then reader.layout(window, nil) end
    if window == "choice" then reader.cursor(nil) end
    key, window = nil, nil
end
reader.on_state_loaded(clear)
reader.on_frame(function()
    -- ff while the message log or a save, load or option screen covers the window.
    if mem.u32(0x19d9cc) == 0xff then clear(); return end
    local n = mem.u16(0x19dd38)
    local choice = n and n >= 2 and n <= 4 and mem.u16(0x19dd3c) == 3
    local shown = mem.u32(0x1c5ce88)
    if not choice and (mem.u8(0x19d96d) ~= 0 or not shown or shown == 0 or mem.u32(0x1c5ce84) ~= 1) then
        clear()
        return
    end
    local page = mem.u32(0x19f414)
    if not page or page == 0 then clear(); return end
    local id = choice and -page or page
    if key ~= id then clear(); key, frames = id, 0 end
    frames = frames + 1
    if frames < 4 then return end
    if choice then
        if not window and choices(n) then window = "choice" end
        local cursor = mem.u16(0x19dd3a)
        if window then reader.cursor(cursor and cursor < n and cursor or -1) end
    elseif not window then
        local raw = mem.read(0x19f420, 256)
        if not raw then return end
        raw = raw:match("^[^%z]*")
        if message(raw, shown) then window = "message" end
    end
end)
