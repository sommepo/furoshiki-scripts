-- reader: no hooks
-- reader: title CHAOS;HEAD NOAH
-- reader: reads Dialogue, narration, furigana and the chat room
-- reader: version PCSG00434, 1.00
-- reader: touch press
--
-- CHAOS;HEAD NOAH (5pb. / Nitroplus, PS Vita, 2014), PCSG00434 1.00, eboot.bin module NID 49BF73A7.
-- Notes: docs/reader/games/pcsg00434-chaos-head-noah.md.
--
-- The engine is rUGP, not the one of the other games of the series on the Vita. Everything is read
-- once a frame from the game's memory; there are no hooks. The addresses in the comments are
-- Vita3K's, where the data segment is at 0x811A6000.
--
-- The message box is one object, for the window at the bottom and for the lines in the middle of the
-- screen. It keeps a log of 512 messages and the number of the one on screen. A message is a list of
-- 16-bit values: Shift-JIS from 0x20 on, commands below. The box also has the rows that the game
-- broke the message into, with the number of the last character and the width of each. The text is
-- complete from the first character typed; the rows after a row break come when the typing is there.
-- An empty message means that the box is off the screen.
--
-- The chat room is an object of its own, found through the game's tree of objects. It has its
-- lines as strings, the newest first, and draws them with a font whose characters differ in width,
-- so the rows are broken here by the game's own rule. An object that puts it on the screen says
-- whether it is there; the lines stay after it is gone.
--
-- Left out on purpose: the chat of the online game that the characters play, with "＞" after the
-- names. It is the same object, with a font size of its own.
--
-- There is no choice in words: a delusion trigger is answered with the right stick, and a question
-- with pictures of YES and NO.
--
-- Not read: films, words in pictures (the YES and NO of a question among them), the notice that a
-- word was added to the TIPS, the TIPS, the menus, the message log.

local BUILD = "49BF73A7"
if reader.build_id ~= BUILD then
    error("this script is for CHAOS;HEAD NOAH, PCSG00434 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local segment = reader.module("data")
local DATA = segment and segment.base or (reader.base + 0x1A6000)

-- The message box, and the way to it.
local ROOT = DATA + 0x46BAC          -- 0x811ECBAC, pointer
local ROOT_BOX = 0xC4                -- pointer to a reference to the box
local BOX_CLASS = reader.base + 0x1A4144
local BOX_STATE = 0x3C
local UNDER_ANOTHER = 0x40000         -- in BOX_STATE: another window is over the message box
local BOX_PLACE = 0x50               -- 4 x i16: x, y, width, height
local BOX_ALIGNED = 0x2148           -- u8, 1 while rows are centred in the box
local BOX_ROWS = 0x2154              -- pointer to the rows, then to their end
local ROW_SIZE, ROW_LAST, ROW_WIDTH = 8, 2, 6 -- in a row: its last character's number, its width
local ROWS_MAX = 16
local LEFT, TOP = 80, 17             -- the first character in the box
local STEP, FONT = 45, 36            -- from row to row, height of a character
local PITCH = 34                     -- width of a character
local SPACE = { 1280, 720 }

local BOX_HIDDEN = 0x431             -- u8, 1 while the player has hidden the window
local COVERED = DATA + 0x36E60       -- 0x811DCE60, 1 while the menu or one of its screens is up

-- The log of messages in the box.
local BOX_LOG = 0xA218               -- pointer
local BOX_SHOWN = 0xA230             -- number of the message on screen, from the start of the game
local LOG_ENTRIES, ENTRY_SIZE = 512, 0x34
local ENTRY_NAME, ENTRY_TEXT, ENTRY_RUBY = 0x0C, 0x28, 0x2C
local TEXT_MAX = 2048

local T_ROW, T_PART = 1, 10          -- a new row, a part begins (its number follows)
local FULL_SPACE = 0x8140
local ZERO_STAYS = 60                -- frames
local FULL_ROW = 28 * 34             -- a row that broke by itself is at least this wide; 32 fit
local HOLD = 8                       -- frames a text stands before it is read; skipping is faster

local function pointer(address)
    local p = mem.u32(address)
    return p and p >= 0x80000000 and p < 0x90000000 and p % 4 == 0 and p or nil
end

local function message_box()
    local root = pointer(ROOT)
    local ref = root and pointer(root + ROOT_BOX)
    local box = ref and pointer(ref)
    return box and mem.u32(box) == BOX_CLASS and box or nil
end

-- Whether a screen is over the game. The TIPS opened with L set only the box's bit, and the message
-- log only COVERED.
local function covered(box)
    return mem.u32(COVERED) ~= 0 or mem.u32(box + BOX_STATE) & UNDER_ANOTHER ~= 0
end

-- The top of the message box. The game sets it to 0 for a moment whenever it draws in the box, on
-- most frames while a message is typed out. The height stays, so the top last seen with that height
-- is taken then. A 0 for a height not seen before is taken only when it stays.
local box_top = { zeros = 0, by_height = {} }

local function read_box_top(box)
    local place = box and mem.read(box + BOX_PLACE, 8)
    if not place then return end
    local _, y, _, h = string.unpack("<i2i2i2i2", place)
    if y ~= 0 then
        box_top.by_height[h], box_top.zeros = y, 0
    else
        box_top.zeros = box_top.zeros + 1
        y = box_top.by_height[h] or box_top.zeros > ZERO_STAYS and 0 or nil
    end
    box_top.now, box_top.last = y, y or box_top.last
end

-- The characters of a message: each one's text, and before which of them a new row is asked for.
local function characters(raw)
    local out, breaks, i = {}, {}, 1
    while i < #raw do
        local v = string.unpack("<I2", raw, i)
        if v == T_PART then
            i = i + 2
        elseif v == T_ROW then
            breaks[#out + 1] = true
        elseif v >= 0x20 then
            out[#out + 1] = v
        end
        i = i + 2
    end
    return out, breaks
end

local function char_of(v)
    return text.sjis(v > 0xFF and string.char(v >> 8, v & 0xFF) or string.char(v))
end

-- A cell for every character, from the rows the game broke the message into. A row that would begin
-- with a wide space is drawn without it. While a message is typed out the game makes the rows again
-- on every frame, so a read can find the first ones alone, and what comes after a row break in the
-- text has no rows until the typing is there. So the number of characters with a cell is returned
-- too. Nil while the rows are another message's: they must end at the end, at a break or with a full
-- row.
local function cells_of(box, values, breaks)
    local first, last = pointer(box + BOX_ROWS), pointer(box + BOX_ROWS + 4)
    if not first or not last or last <= first or last - first > ROWS_MAX * ROW_SIZE then return nil end
    local rows = mem.read(first, last - first)
    local x0, _, w0 = string.unpack("<i2i2i2", mem.read(box + BOX_PLACE, 6))
    local y0 = box_top.now
    if not y0 then return nil end
    local centred = mem.u8(box + BOX_ALIGNED) == 1
    local cells, from, full = {}, 1, false
    for r = 0, #rows // ROW_SIZE - 1 do
        local to = string.unpack("<I2", rows, r * ROW_SIZE + ROW_LAST + 1)
        local width = string.unpack("<I2", rows, r * ROW_SIZE + ROW_WIDTH + 1)
        if to < from or to > #values then return nil end
        local drawn = to - from + 1
        full = width >= FULL_ROW
        local left = x0 + (centred and (w0 - width) // 2 or LEFT)
        if values[from] == FULL_SPACE and width <= (drawn - 1) * PITCH then
            cells[from] = false
            from, drawn = from + 1, drawn - 1
        end
        for n = from, to do
            local pitch = width / drawn
            cells[n] = { left + (n - from) * pitch, y0 + TOP + r * STEP, pitch, FONT }
        end
        from = to + 1
    end
    if from <= #values and not (from > 1 and (breaks[from] or full)) then return nil end
    return cells, from - 1
end

-- The readings of a message, "word:reading;" for each. One that begins with "$" is a link to the
-- TIPS and one with "%" is a command: neither is drawn over the word.
local function readings(written, list)
    local spans = {}
    for word, reading in list:gmatch("([^:;]+):([^;]+)") do
        local first = not reading:find("^[$%%]") and written:find(word, 1, true)
        if first then
            spans[#spans + 1] = { text.len(written:sub(1, first - 1)), text.len(word), reading }
        end
    end
    return spans
end

local line = { parts = {} }

local function hide()
    if not line.up then return end
    for _, p in ipairs(line.parts) do reader.layout(p.window, nil) end
    line.up = nil
end

local function show()
    if line.up then return end
    for _, p in ipairs(line.parts) do reader.layout(p.window, p.layout) end
    line.up = true
end

-- Whether the characters begin with those, and go on.
local function starts_with(values, those)
    if not those or #values <= #those then return false end
    for n = 1, #those do
        if values[n] ~= those[n] then return false end
    end
    return true
end

-- The cells of rows that the typing has reached since, in every part on the screen.
local function more_cells(cells, placed)
    for _, part in ipairs(line.parts) do
        local more = false
        for glyph, n in pairs(part.waiting) do
            if n <= placed then
                part.layout.glyphs[glyph], part.waiting[glyph], more = cells[n] or false, nil, true
            end
        end
        if more then reader.layout(part.window, part.layout) end
    end
    line.placed = placed
end

local function message(box)
    if not box or covered(box) or mem.u8(box + BOX_HIDDEN) ~= 0 then
        hide()
        line.now = nil
        return
    end
    local log = pointer(box + BOX_LOG)
    local number = log and mem.u32(box + BOX_SHOWN)
    local entry = log and log + number % LOG_ENTRIES * ENTRY_SIZE
    local block = entry and pointer(entry + ENTRY_TEXT)
    local count = block and mem.u16(block) or 0
    if count < 3 or count > TEXT_MAX then hide(); return end
    local raw = mem.read(block + 4, count * 2)
    if not raw then hide(); return end
    if raw ~= line.now or number ~= line.now_number then
        line.now, line.now_number, line.frames = raw, number, 0
        line.values_now, line.breaks_now = characters(raw)
        -- A press can add to the message: what it adds is a text of its own, and the rest stays. Any
        -- other message takes the one before off the screen, before the new one is ready.
        line.adds = line.number == number and starts_with(line.values_now, line.values)
        if not line.adds then hide() end
    end
    line.frames = line.frames + 1
    if line.adds then show() end
    if line.frames < HOLD then return end
    local values, breaks = line.values_now, line.breaks_now
    if line.raw == raw and line.number == number then
        show()
        if line.placed == #values then return end
        local cells, placed = cells_of(box, values, breaks)
        if cells and placed > line.placed then more_cells(cells, placed) end
        return
    end
    local cells, placed = cells_of(box, values, breaks)
    if not cells then return end
    local from = line.adds and #line.values + 1 or 1
    while values[from] == FULL_SPACE do from = from + 1 end
    if from <= #values and placed < from then return end  -- the added part has no rows yet
    if not line.adds then line.parts = {} end
    more_cells(cells, placed)
    line.raw, line.number, line.values = raw, number, values
    if from > #values then return end
    local out, glyphs, waiting = {}, {}, {}  -- waiting: the characters without rows, by their glyph
    for n = from, #values do
        if breaks[n] and n > from then
            out[#out + 1] = "\n"
            glyphs[#glyphs + 1] = false
        end
        local c = char_of(values[n])
        out[#out + 1] = c
        for _ = 1, text.len(c) do
            glyphs[#glyphs + 1] = cells[n] or false
            if n > placed then waiting[#glyphs] = n end
        end
    end
    local name = mem.cstr(mem.u32(entry + ENTRY_NAME), 64) or ""
    local ruby = mem.cstr(mem.u32(entry + ENTRY_RUBY), 512) or ""
    local written = table.concat(out)
    local window = #line.parts == 0 and "message" or "message" .. #line.parts + 1
    reader.emit{ text = written, window = window, id = text.hash(number .. ":" .. from .. ":" .. raw),
                 speaker = #name > 0 and text.sjis(name) or nil, ruby = readings(written, text.sjis(ruby)) }
    local layout = { space = SPACE, glyphs = glyphs }
    reader.layout(window, layout)
    line.parts[#line.parts + 1] = { window = window, layout = layout, waiting = waiting }
    line.up = true
end

-- The chat window.
--
-- The game's objects are in a tree. A node has the one before it in its parent, its parent, a table
-- of its children, an ID and the object. An object has the address of its node's pointer to it.
local NODE_BEFORE, NODE_PARENT, NODE_CHILDREN, NODE_ID, NODE_OBJECT = 0x04, 0x0C, 0x10, 0x20, 0x2C
local CHILDREN_LAST = 0x30           -- in the table: the last child
local CHILDREN_MAX = 200
local CHAT_PATH = { 0xA2FC7EF1, 0xA2FCA1FF, 0xA2FCA1FE } -- IDs, from two above the message box

local SHOWN_BY_PATH = { 0xA2FC7E3E, 0xA2FC7F87, 0xA2FC82BB } -- the object that puts it on the screen
local CHAT_CLASS = reader.base + 0x1A15F0
local SHOWN = 0x184                  -- in that object: reference, EMPTY while it is off the screen
local CHAT_FULL = 20                 -- lines it keeps; with so many, SHOWN may be EMPTY on the screen
local EMPTY = DATA + 0x1D644         -- 0x811C3644, what a reference to nothing has
local CHAT_PLACE = 0x1C              -- 4 x i16: x, y, width, height
local CHAT_GAP = 0x24                -- u32, between two entries
local CHAT_FONT = 0x30               -- reference
local CHAT_ROW_GAP = 0x40            -- u16, under a row
local CHAT_SIZE = 0x42               -- u16, font size of its own: 0 in the chat room, 26 in the online game
local CHAT_ENTRIES = 0x4C            -- pointer to strings, the newest first, then their number
local CHAT_MAX = 64

local FONT_CACHE = 0x48              -- reference
local FONT_SIZE = 0x4C               -- 2 x i16: height, space between characters
local CACHE_LISTS = 0x4C             -- 256 lists, by a character's first byte
local GLYPH_LOW, GLYPH_WIDTH = 6, 7  -- u8: the second byte, the width
local GLYPHS_MAX = 256
-- Characters that do not begin a row: one of them may stand past the right edge.
local HANGS = {}
for _, c in utf8.codes("、。，．・？！っッぁぃぅぇぉゃゅょゎァィゥェォャュョヮヵヶー‐～―」』】）〕］｝〉》＞≫’”゛゜") do
    HANGS[utf8.char(c)] = true
end

local function child(node, id)
    local children = pointer(node + NODE_CHILDREN)
    local at = children and pointer(children + CHILDREN_LAST)
    for _ = 1, CHILDREN_MAX do
        if not at or mem.u32(at + NODE_ID) == id then return at end
        at = pointer(at + NODE_BEFORE)
    end
end

local function tree_node(box, path)
    local at = pointer(box + 4)
    at = at and pointer(at - NODE_OBJECT + NODE_PARENT)
    at = at and pointer(at + NODE_PARENT)
    for _, id in ipairs(path) do at = at and child(at, id) end
    return at
end

local function in_pixels(size) return size * 4 // 3 end

local widths = {}
local function width_of(font, v)
    if widths.font ~= font then widths = { font = font } end
    if widths[v] then return widths[v] end
    local size, space = string.unpack("<i2i2", mem.read(font + FONT_SIZE, 4))
    local width
    if v == 0x20 then
        width = in_pixels(size) // 2 + space
    elseif v == FULL_SPACE then
        width = in_pixels(size) + space
    else
        local cache = pointer(font + FONT_CACHE)
        cache = cache and pointer(cache)
        local at = cache and pointer(cache + CACHE_LISTS + (v >> 8) * 4)
        for _ = 1, GLYPHS_MAX do
            if not at then return 1 end
            if mem.u8(at + GLYPH_LOW) == v & 0xFF then break end
            at = pointer(at)
        end
        width = mem.u8(at + GLYPH_WIDTH) + (v == 0x815C and -1 or space)
    end
    widths[v] = in_pixels(width)
    return widths[v]
end

-- An entry, broken into rows as the game does it: its text, the place of each character from the
-- entry's own top, and the number of its rows.
local function entry_of(chat, raw)
    local chars, i = {}, 1
    while i <= #raw do
        local b = raw:byte(i)
        local wide = (b >= 0x81 and b <= 0x9F or b >= 0xE0 and b <= 0xFC) and i < #raw
        if b ~= 13 then
            chars[#chars + 1] = { v = wide and b << 8 | raw:byte(i + 1) or b, s = raw:sub(i, i + (wide and 1 or 0)) }
        end
        i = i + (wide and 2 or 1)
    end
    local out, places, x, row, count, hung = {}, {}, 0, 0, 0, false
    for _, c in ipairs(chars) do
        if c.v == 10 then
            x, row, count, hung = 0, row + 1, 0, false
            out[#out + 1], places[#places + 1] = "\n", false
        else
            local s, width = text.sjis(c.s), width_of(chat.font, c.v)
            if x + width >= chat.w and count > 0 then
                if hung or not HANGS[s] then x, row, count, hung = 0, row + 1, 0, false else hung = true end
            end
            out[#out + 1] = s
            for _ = 1, text.len(s) do places[#places + 1] = { x, row, width } end
            x, count = x + width, count + 1
        end
    end
    local written = table.concat(out)
    -- "Name：words". A notice of the room has a colon too, in its second row.
    local colon = written:find("：", 1, true)
    local name = colon and written:sub(1, colon - 1)
    if name and #name > 0 and text.len(name) <= 12 and not name:find("\n", 1, true) then
        written = written:sub(#name + #"：" + 1)
        table.move(places, text.len(name) + 2, #places + text.len(name) + 1, 1)
    else
        name = nil
    end
    return { raw = raw, text = written, speaker = name, places = places, rows = row + 1 }
end

local chat = { entries = {}, count = 0 }

-- The entries there are, the newest first. Those that were there before are kept, with their windows.
local function chat_entries(at, count)
    local list = mem.read(at, count * 4)
    if not list then return end
    local raws = {}
    for n = 1, count do raws[n] = mem.cstr(string.unpack("<I4", list, n * 4 - 3), 512) or "" end
    local old, new = chat.entries, count
    for shift = 0, count - 1 do
        local same = #old > 0
        for n = 1, math.min(#old, count - shift) do
            if old[n].raw ~= raws[n + shift] then same = false; break end
        end
        if same then new = shift; break end
    end
    local entries = {}
    for n = 1, count do
        entries[n] = n > new and old[n - new] or entry_of(chat, raws[n])
    end
    for n = count - new + 1, #old do
        if old[n].window then reader.layout(old[n].window, nil) end
    end
    chat.entries = entries
end

-- The layout of an entry with its top at y; nil when nothing of it is in sight above the bottom.
local function chat_layout(entry, y, bottom)
    local glyphs, any = {}, false
    for n, p in ipairs(entry.places) do
        local top = p and y + p[2] * chat.row
        if p and top + chat.height / 2 <= bottom then
            glyphs[n] = { chat.x + p[1], top, p[3], math.min(chat.height, bottom - top) }
            any = true
        else
            glyphs[n] = false
        end
    end
    return any and { space = SPACE, glyphs = glyphs } or nil
end

-- Off the screen, the entries are kept: those still there when it is back are not read again.
local function chat_hide()
    if not chat.up then return end
    for _, e in ipairs(chat.entries) do
        if e.window then reader.layout(e.window, nil) end
    end
    chat.up, chat.now = nil, nil
end

local function chat_window(box)
    if not box then chat.on = nil; chat_hide(); return end
    if chat.box ~= box or not chat.node or not chat.by then
        chat.box, chat.node = box, tree_node(box, CHAT_PATH)
        chat.by = tree_node(box, SHOWN_BY_PATH)
        if not chat.node then return end
    end
    local at = pointer(chat.node + NODE_OBJECT)
    if not at or mem.u32(at) ~= CHAT_CLASS then chat.on = nil; chat_hide(); return end
    -- The window has a reference to this object too, but a load does not bring that back.
    local by = chat.by and pointer(chat.by + NODE_OBJECT)
    local list, count = pointer(at + CHAT_ENTRIES), mem.u32(at + CHAT_ENTRIES + 4)
    if by and mem.u32(by + SHOWN) ~= EMPTY then
        chat.on = true
    elseif count == 0 then
        chat.on = nil
    elseif count ~= CHAT_FULL then
        chat.on = false
    elseif chat.on == nil then
        chat.on = true  -- no lines before, now a full window: a save that was made there
    end
    -- The same object shows the chat of the online game that the characters play. That one is left out
    -- on purpose.
    if mem.u16(at + CHAT_SIZE) ~= 0 then chat.on = nil; chat_hide(); return end
    if not chat.on or covered(box) then chat_hide(); return end
    local font = pointer(at + CHAT_FONT)
    font = font and pointer(font)
    if not list or count == 0 or count > CHAT_MAX or not font then chat_hide(); return end
    local x, y, w, h = string.unpack("<i2i2i2i2", mem.read(at + CHAT_PLACE, 8))
    -- The message box covers what is under it.
    local bottom = y + h
    if line.up and box_top.last then bottom = math.min(bottom, box_top.last) end
    local now = mem.read(list, count * 4) .. bottom
    if now == chat.now then return end
    chat.now, chat.up = now, true
    chat.font, chat.x, chat.w = font, x, w
    chat.height = in_pixels(mem.u16(font + FONT_SIZE))
    chat.row = chat.height + mem.u16(at + CHAT_ROW_GAP)
    chat_entries(list, count)
    local gap, places = mem.u32(at + CHAT_GAP), {}
    for n, e in ipairs(chat.entries) do
        places[n] = chat_layout(e, y, bottom)
        y = y + e.rows * chat.row + gap
    end
    -- From the oldest to the newest, as they were written.
    for n = count, 1, -1 do
        local e = chat.entries[n]
        if places[n] and not e.window and #e.text > 0 then
            chat.count = chat.count % CHAT_MAX + 1
            e.window = "chat" .. chat.count
            reader.emit{ text = e.text, speaker = e.speaker, window = e.window, id = "chat:" .. text.hash(e.raw) }
        end
        if e.window then reader.layout(e.window, places[n]) end
    end
end

reader.on_frame(function()
    local box = message_box()
    read_box_top(box)
    message(box)
    chat_window(box)
end)
