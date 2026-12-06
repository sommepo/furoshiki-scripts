-- reader: no hooks
-- reader: title 魔法使いの夜 (Witch on the Holy Night)
-- reader: reads Narration and dialogue, with furigana
-- reader: version Base game (version 1.0.0)
-- reader: touch game
-- 魔法使いの夜 (Mahoutsukai no Yoru, TYPE-MOON / Aniplex), Switch, 2022. Written for main build
-- FF8CD99C42AA0B840CAD07E1010471467AFD1F5A (the base game, 1.0.0).
--
-- The game is a novel on the whole screen: each paragraph is set on a grid of rows and columns
-- over the picture, the earlier paragraphs of the page stay on it dimmed, and the page is cleared
-- now and then. Its text objects are in a table of main; two of them (indexes 4 and 5) take turns
-- holding the paragraph being read, as the script's own UTF-8 text with control bytes (ruby, row
-- breaks the game has already put in, repeated dashes), and where the paragraph's last character
-- ends. This profile reads them once a frame, reports a paragraph once it has stayed for a few
-- frames (a skip shows one a frame), reports only the new part when the game adds to the
-- paragraph after a press, and works out where each character is from the grid, anchored on the
-- paragraph's end. Of the two slots, the one whose object is opaque and whose text came last is
-- the paragraph on screen (a slot's earlier paragraph is drawn from a copy); nothing is read while neither is
-- (text hidden with B or -, the backlog) or while the system menu is open. The game shows no
-- speaker's name and has no choices. Notes: docs/reader/games/mahoyo.md.

local BUILD = "FF8CD99C42AA0B840CAD07E101047146"
if reader.build_id:sub(1, #BUILD) ~= BUILD then
    error("this profile is for the base game 1.0.0 (main build " .. BUILD .. "), the game is build " ..
          tostring(reader.build_id))
end
local base = reader.base

-- Data (offsets into main).
local OBJECTS = 0x12BC238     -- std::vector of the text objects: begin, end
local SLOTS = { 4, 5 }        -- the two objects that take turns with the paragraph being read
local MENU_SLOT = 2           -- the system menu's text object

-- In a text object.
local ALPHA = 0x280           -- float: how opaque the object is drawn (1 while it is read)
local MENU_FLAGS = 0x314      -- the menu's object: bit 0x40000000 while the system menu is open
local MENU_OPEN = 0x40000000
local RAW = 0xD8A0            -- the paragraph, as the script gives it, zero-ended
local RAW_MAX = 0x1000
local END_X, END_Y = 0x18AA0, 0x18AA4   -- floats: where the last character ends (x) and its row (y)

-- The grids the game lays its text on, in its own units: the pixels of the picture it draws,
-- 1280x720 in handheld mode and 1920x1080 docked, where the type is a little smaller.
local HANDHELD = {
    width = 1280,
    x = 141.333,   -- left edge of the first column
    y = 73.929,    -- the first row's y as the game keeps it
    pitch = 36.667, -- column to column (34 pixels of glyph and 2.667 of spacing)
    row = 56.983,  -- row to row
    top = 8,       -- a glyph's top below its row's y
    h = 34,        -- a glyph's height
    rows = 9,
}
local DOCKED = {
    width = 1920,
    x = 272.0,
    y = 156.69,
    pitch = 48.4,
    row = 77.39,
    top = 10.56,
    h = 44.9,
    rows = 9,
}

local STEADY = 8              -- frames a paragraph must stay the same before it counts
local HIDDEN_FOR = 2          -- frames the text must be away before what is placed is withdrawn

---------------------------------------------------------------------------------------------
-- The script's control bytes

-- What 0x0D (a character repeated) stands for, by the code point that follows its count.
local REPEATED = { [0x0152] = "―", [0x00BC] = "■" }

-- Decodes a paragraph: a list of pieces { text = ..., ruby = reading or nil } and row breaks
-- ({ br = true }), in order.
local function pieces_of(raw)
    local out = {}
    local i, n = 1, #raw
    local plain = {}
    local function flush()
        if #plain > 0 then out[#out + 1] = { text = table.concat(plain) }; plain = {} end
    end
    while i <= n do
        local c = raw:byte(i)
        if c >= 0x20 then
            local len = c < 0x80 and 1 or c < 0xE0 and 2 or c < 0xF0 and 3 or 4
            plain[#plain + 1] = raw:sub(i, i + len - 1)
            i = i + len
        elseif c == 0x01 then                      -- 01 BASE 02 03 READING 04
            flush()
            local b2 = raw:find("\2", i + 1, true)
            local r3 = b2 and raw:find("\3", b2, true)
            local r4 = r3 and raw:find("\4", r3, true)
            if r4 then
                out[#out + 1] = { text = raw:sub(i + 1, b2 - 1), ruby = raw:sub(r3 + 1, r4 - 1) }
                i = r4 + 1
            else
                i = i + 1
            end
        elseif c == 0x03 then                      -- a reading without its base: not drawn
            local r4 = raw:find("\4", i + 1, true)
            i = r4 and r4 + 1 or i + 1
        elseif c == 0x07 then                      -- 07 and one byte of its own
            i = i + 2
        elseif c == 0x0A then                      -- a row break
            flush()
            out[#out + 1] = { br = true }
            i = i + 1
        elseif c == 0x0D then                      -- 0D COUNT CHARACTER 06: the character COUNT times
            local count = raw:byte(i + 1) or 0
            local e = raw:find("\6", i + 2, true)
            local ch = e and raw:sub(i + 2, e - 1) or ""
            local cp = utf8.len(ch) == 1 and utf8.codepoint(ch) or nil
            local s = cp and REPEATED[cp]
            if s then plain[#plain + 1] = s:rep(count) end
            i = e and e + 1 or i + 2
        else                                       -- 02, 04, 0C, 10, 11...: marks without text
            i = i + 1
        end
    end
    flush()
    return out
end

-- The paragraph's text (rows joined without breaks: they are the game's wrapping), its ruby, and
-- for each code point its row and column on the grid, counting rows from the first.
local function decode(raw)
    local b = reader.builder()
    local cells = {}
    local row, col = 0, 0
    for _, p in ipairs(pieces_of(raw)) do
        if p.br then
            row, col = row + 1, 0
        else
            if p.ruby then b:add_ruby(p.text, p.ruby) else b:add(p.text) end
            for _ in utf8.codes(p.text) do
                cells[#cells + 1] = { row, col }
                col = col + 1
            end
        end
    end
    return b:text(), b:ruby(), cells, row, col
end

---------------------------------------------------------------------------------------------
-- Where the characters are

-- The grid of the mode the game is in, told by the size of its picture, and the factor from
-- the grid's units to the picture's.
local function grid()
    local w, h = reader.picture()
    if not w or w <= 0 then return HANDHELD, 1 end
    local g = (h or 0) > 900 and DOCKED or HANDHELD
    return g, w / g.width
end

-- The cells of code points `from` to `to`, the rows put where the paragraph's end says.
local function glyphs_of(cells, last_row, end_y, from, to)
    local g, k = grid()
    local first = math.floor((end_y - g.y) / g.row + 0.5) - last_row
    if first < 0 or first + last_row >= g.rows then return nil end
    local glyphs = {}
    for i = from, to or #cells do
        local r, c = cells[i][1], cells[i][2]
        glyphs[#glyphs + 1] = {
            (g.x + c * g.pitch) * k, (g.y + (first + r) * g.row + g.top) * k,
            g.pitch * k, g.h * k,
        }
    end
    return glyphs
end

---------------------------------------------------------------------------------------------
-- State

local function slot_object(index)
    local b, e = mem.u64(base + OBJECTS), mem.u64(base + OBJECTS + 8)
    if not b or not e or b + index * 8 >= e then return nil end
    local o = mem.u64(b + index * 8)
    return (o and o ~= 0) and o or nil
end

local function menu_open()
    local o = slot_object(MENU_SLOT)
    local f = o and mem.u32(o + MENU_FLAGS)
    return f ~= nil and (f & MENU_OPEN) ~= 0
end

-- When each slot's text or its place last changed: of two opaque slots (the paragraph before is dimmed a little
-- after the next one comes) the newer is the one on screen.
local changed_at = {}
local last_raw = {}

-- The slot whose paragraph is on screen, and its object; nil while none is.
local function current_slot(frame)
    local best, best_o
    for _, slot in ipairs(SLOTS) do
        local o = slot_object(slot)
        if o then
            -- The same words set again elsewhere on the page are a change too.
            local raw = (mem.cstr(o + RAW, RAW_MAX) or "") ..
                        string.format("|%.1f|%.1f", mem.f32(o + END_X) or 0, mem.f32(o + END_Y) or 0)
            if raw ~= last_raw[slot] then last_raw[slot] = raw; changed_at[slot] = frame end
            local a = mem.f32(o + ALPHA)
            if a and a >= 0.5 and (not best or changed_at[slot] > changed_at[best]) then
                best, best_o = slot, o
            end
        end
    end
    if menu_open() then return nil end
    return best, best_o
end

local BLANK = { [0x3000] = true, [0x20] = true, [0x0A] = true }

local function blank(s)
    return (s:gsub("　", ""):gsub("%s", "")) == ""
end

local function read_slot(o)
    local raw = mem.cstr(o + RAW, RAW_MAX) or ""
    local x, y = mem.f32(o + END_X), mem.f32(o + END_Y)
    return raw, x or 0, y or 0
end

local watch = {}      -- slot -> { key, since, raw, x, y }: what the slot holds and since when
local done = {}       -- slot -> { key, raw, text }: what was reported from the slot
local placed = nil    -- the glyphs of the paragraph being read, while they are placed
local away = 0
local seq = 0         -- counts what was reported, to tell which slot was read last

local function unplace()
    if placed then reader.layout("message", nil) end
    placed = nil
end

local function place(glyphs)
    if not glyphs then unplace(); return end
    reader.layout("message", { space = { reader.picture() }, glyphs = glyphs })
    placed = glyphs
end

-- Reports what a steady slot holds that was not reported yet.
local function report(slot, w)
    local text, ruby, cells, last_row = decode(w.raw)
    if blank(text) then return end
    local prev = done[slot]
    if prev and prev.seq ~= seq then prev = nil end   -- the other slot was read since
    local from = 1
    local out_text, out_ruby = text, ruby
    -- The game added to the paragraph it was showing (after a press in its middle): only the new
    -- part is new.
    if prev and #prev.text < #text and text:sub(1, #prev.text) == prev.text then
        local cut = utf8.len(prev.text)
        from = cut + 1
        out_text = text:sub(#prev.text + 1)
        out_ruby = {}
        for _, r in ipairs(ruby) do
            if r[1] >= cut then out_ruby[#out_ruby + 1] = { r[1] - cut, r[2], r[3] } end
        end
    end
    seq = seq + 1
    done[slot] = { key = w.key, raw = w.raw, text = text, seq = seq }
    if blank(out_text) then return end
    -- The blanks before and after (a line set in the middle of the page is moved there with
    -- full-width spaces) are not part of what is read.
    local cps = {}
    for _, c in utf8.codes(out_text) do cps[#cps + 1] = c end
    local lead, trail = 0, 0
    while BLANK[cps[lead + 1]] do lead = lead + 1 end
    while BLANK[cps[#cps - trail]] do trail = trail + 1 end
    if lead > 0 or trail > 0 then
        out_text = utf8.char(table.unpack(cps, lead + 1, #cps - trail))
        local kept = {}
        for _, r in ipairs(out_ruby) do
            if r[1] >= lead and r[1] + r[2] <= #cps - trail then kept[#kept + 1] = { r[1] - lead, r[2], r[3] } end
        end
        out_ruby = kept
    end
    from = from + lead
    local to = #cells - trail
    done[slot].from, done[slot].to = from, to
    reader.emit{ text = out_text, ruby = out_ruby, window = "message" }
    done[slot].glyphs = glyphs_of(cells, last_row, w.y, from, to)
    place(done[slot].glyphs)
end

reader.on_frame(function(frame)
    local slot, o = current_slot(frame)
    if not slot then
        away = away + 1
        for _, w in pairs(watch) do w.since = frame end   -- nothing counts while it is away
        if away >= HIDDEN_FOR then unplace() end
        return
    end
    away = 0
    local raw, x, y = read_slot(o)
    -- A paragraph being set has its end at y 0 or off the grid for a frame: not steady.
    local key = raw .. string.format("|%.1f|%.1f", x, y)
    local w = watch[slot]
    if not w or w.key ~= key then
        watch[slot] = { key = key, since = frame, raw = raw, x = x, y = y }
    elseif frame - w.since >= STEADY and raw ~= "" and y >= HANDHELD.y - 1
           and (not done[slot] or done[slot].key ~= key) then
        local d = done[slot]
        if d and d.raw == raw and d.seq == seq then
            -- The paragraph just read, set again (the page redrawn): not new; it may have moved.
            d.key = key
            local _, _, cells, last_row = decode(raw)
            d.glyphs = d.from and glyphs_of(cells, last_row, y, d.from, d.to)
            place(d.glyphs)
        else
            report(slot, w)
        end
    end
    -- Places only while the slot holds the paragraph last reported (not once the page is cleared
    -- or the next paragraph is being set).
    local d = done[slot]
    if d and d.seq == seq and d.raw == raw and d.glyphs then
        if placed ~= d.glyphs then place(d.glyphs) end
    else
        unplace()
    end
end)
