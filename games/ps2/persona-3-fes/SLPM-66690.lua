-- reader: no hooks
-- reader: title ペルソナ3フェス
-- reader: reads Dialogue, speakers, narration, system messages and choices
-- reader: version SLPM-66690
-- Persona 3 FES (Japan, standalone disc). Like Persona 3, this builds lists of glyphs
-- from Atlus messages. The speaker has a row of its own, already expanded by the game.
-- This reads message windows, not movies, the HUD or menus.

if reader.build_id ~= "232C7D72" then
    error("Persona 3 FES SLPM-66690 needs program 232C7D72, got " .. tostring(reader.build_id))
end

-- FONT0 order: ASCII, kana, symbols, JIS level 1, then the game's extra characters.
-- Blank cells include the item and battle icons. The table wraps every 128 cells.
local charset = assert(reader.data("charset"), "Persona 3 FES needs SLPM-66690.charset")
local glyph = {}
for _, cp in utf8.codes(charset) do
    if cp ~= 10 and cp ~= 13 then glyph[#glyph + 1] = utf8.char(cp) end
end

local function character(code)
    if code >= 0x20 and code < 0x7f then return string.char(code) end
    if code < 0x8080 or (code & 0x80) == 0 then return nil end
    local index = ((code >> 8) - 0x80) * 128 + (code & 0x7f)
    return glyph[index + 1]
end

local WINDOWS, SLOTS, STRIDE = 0x0095bde0, 64, 0x34
local SPEAKER, MESSAGE, PAGE, ANSWERS, SELECTED = 0x1c, 0x2c, 0x30, 0x4c, 0x56
local MAX_ROWS, MAX_CHARS = 12, 400

local function valid(p)
    return p and p >= 0x00100000 and p <= 0x02000000 - 0x60 and p % 4 == 0
end

-- A window points to the last row. Follow its head, then the rows in display order.
-- Keep the pen positions even for skipped glyphs. X and Y are in sixteenths and
-- eighths of a pixel respectively. The signed spacing differs for answers and text.
local function read_rows(last, choice)
    if not valid(last) then return end
    local r = mem.u32(last + 0x2c)
    local rows, chars = {}, {}
    while r ~= 0 do
        if not valid(r) or #rows >= MAX_ROWS then return end
        local count = mem.u32(r + 0x18)
        if not count or count > MAX_CHARS then return end
        rows[#rows + 1] = {
            x = mem.s32(r + 4) / 16, y = mem.s32(r + 8) / 8,
            spacing = string.unpack("b", mem.read(r + 3, 1)), count = count,
        }
        local c = mem.u32(r + 0x1c)
        while c ~= 0 do
            if not valid(c) or #chars >= MAX_CHARS then return end
            chars[#chars + 1] = { code = mem.u16(c), advance = mem.s32(c + 0x0c) }
            c = mem.u32(c + 0x28)
        end
        r = mem.u32(r + 0x28)
    end

    -- Row counts decide the breaks. A leading space can be linked to the previous row.
    local out, cells, at = {}, {}, 0
    for i, row in ipairs(rows) do
        if choice and i > 1 then
            out[#out + 1] = "\n"
            cells[#cells + 1] = false
        end
        local x, leading = row.x, not choice
        for _ = 1, row.count do
            at = at + 1
            local c = chars[at]
            if not c then return end
            local step = c.advance + row.spacing
            local ch = character(c.code)
            if ch and not (leading and (ch == " " or ch == "　" or (at == 1 and ch == ">"))) then
                leading = false
                out[#out + 1] = ch
                cells[#cells + 1] = { x, row.y + 7, step, 22 }
            end
            x = x + step
        end
    end
    if at == #chars and at > 0 and #out > 0 then
        return table.concat(out), { space = { 640, 448 }, glyphs = cells }, #rows
    end
end

-- Index layouts by slot. A closed window keeps its old rows and slots get reused.
local shown, cursor = {}, nil
local function drop(name)
    if shown[name] then
        reader.layout(name, nil)
        shown[name] = nil
    end
end

local function show(name, w, last, choice)
    if not valid(last) then return drop(name) end
    local tail = mem.u32(last + 0x20)
    if not valid(tail) then return drop(name) end
    local message = mem.u32(w + MESSAGE)
    local old = shown[name]
    if old and old.window == w and old.message == message and old.tail == tail then
        return old.rows
    end

    drop(name)
    local line, layout, rows = read_rows(last, choice)
    if not line then return end
    local speaker
    if not choice then speaker = read_rows(mem.u32(w + SPEAKER), false) end
    reader.emit{ text = line, speaker = speaker, window = name,
                 channel = choice and "choice" or "dialogue" }
    reader.layout(name, layout)
    shown[name] = { window = w, message = message, tail = tail, rows = rows }
    return rows
end

local function window(slot, w, flags)
    local line, choices = "message" .. slot, "choice" .. slot
    local last = mem.u32(w + PAGE)
    -- Pages are laid out before the first character appears. State 4 waits for
    -- input. Auto-advancing pages can stay in 3, with the last glyph fully opaque
    -- at tick 8. Its counter is a halfword, even on long pauses.
    -- The prompt stays on screen while the answers open (0x14) and while
    -- the cursor is up (0x20 bit). Keep its layout across both transitions.
    local ready = flags == 4 or flags == 0x14 or (flags & 0x20) ~= 0
    if flags == 3 and valid(last) then
        local tail = mem.u32(last + 0x20)
        ready = valid(tail) and mem.u16(tail + 2) >= 8
    end
    if ready then show(line, w, last, false) else drop(line) end

    if (flags & 0x20) ~= 0 then
        local count = show(choices, w, mem.u32(w + ANSWERS), true)
        if count then
            local index = mem.u16(w + SELECTED)
            return index < count and index or -1
        end
    else
        drop(choices)
    end
end

reader.on_state_loaded(function()
    shown, cursor = {}, nil
    reader.cursor(nil)
end)

reader.on_frame(function()
    local slots = mem.read(WINDOWS, SLOTS * STRIDE)
    local active, selected = {}, nil
    if slots and #slots == SLOTS * STRIDE then
        for i = 0, SLOTS - 1 do
            local w = string.unpack("<I4", slots, i * STRIDE + 0x0c + 1)
            if valid(w) then
                local flags = mem.u16(w)
                -- Bit 1 of the second byte is set while the box is displayed.
                if (flags & 0x200) ~= 0 and (flags & 0xff) ~= 0 then
                    active["message" .. i], active["choice" .. i] = true, true
                    selected = window(i, w, flags & 0xff) or selected
                end
            end
        end
    end
    for name in pairs(shown) do
        if not active[name] then drop(name) end
    end
    if selected ~= cursor then
        reader.cursor(selected)
        cursor = selected
    end
end)
