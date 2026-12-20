-- reader: no hooks
-- reader: title HUNDRED LINE -最終防衛学園- (The Hundred Line -Last Defense Academy-)
-- reader: reads Dialogue, narration, speakers, and subtitles
-- reader: version Version 1.0.0 (the base game)
-- reader: touch press
-- HUNDRED LINE -最終防衛学園- (The Hundred Line -Last Defense Academy-), Switch.
-- Written for main build 2680EC19C1C5A76D1A206268D3E1AEF5E19EC8E9 (the base game, no update).
--
-- Media.Vision's own engine; the program keeps no names. Its UI is a list of screens kept by
-- the UI manager (a std::deque of pointers reached from main's data), each with a type number.
-- A screen holds layouts (each a record with its name, "ui_e_talk_window"), a layout keeps its
-- text nodes by name ("textMsg", "textName"), and a text node has a flag that says whether it
-- is drawn, its text (UTF-8, the game's tags in it, every row) and what draws it: a list with
-- the place of every character. The profile reads all of this once a frame; nothing is hooked.
--
-- Read: the two talk windows (dialogue and narration, the speaker when the window shows one), the
-- subtitles of films and scenes. Not read: choices, menus, the backlog, tutorials, the names of places, the battles' texts,
-- system messages.

local BUILD = "2680EC19C1C5A76D1A206268D3E1AEF5E19EC8E9"
if reader.build_id ~= BUILD then
    error("this profile is for build " .. BUILD .. ", the game is " .. tostring(reader.build_id))
end
local base = reader.base

-- Offsets into main.
local UI_MANAGER = 0xc9e718     -- pointer to the UI manager

-- The UI manager's screens: a std::deque of pointers (map +0x58, first +0x70, count +0x78).
local DQ_MAP, DQ_START, DQ_SIZE, DQ_BLOCK = 0x58, 0x70, 0x78, 512
local SCREEN_TYPE = 0x8

-- The screens read, and where each keeps the record of its layout. The game has two talk
-- windows with the same text nodes: the field's and events' (0x47), and the one that some scenes
-- show across the bottom of the picture (0x51). Both stay in the list; the one drawn is read.
local TALK_WINDOWS = {
    {type = 0x47, record = 0x98, name = "ui_e_talk_window"},
    {type = 0x51, record = 0x78, name = "ui_e_talk_window2"},
}

-- The films' player, reached from the game's main object, keeps the captions it shows itself:
-- an object of its own class with its clock in milliseconds, the caption it has reached (an
-- iterator over pointers to pointers to captions, and the list's end) and its layout's record.
local GAME, GAME_MOVIE, MOVIE_CAPTIONS = 0xc99bd0, 0xe8, 0x1030
local FILM = {class = 0xbd0540, clock = 0x90, last = 0xb0, at = 0xc0, record = 0xf0}

-- The screens that show captions as well. Both keep their layout's
-- record, the state they are in, a clock in milliseconds and the caption it has reached.
local CAPTION_SCREENS = {{type = 0x4e, record = 0xd8}, {type = 0x8d, record = 0x110, held = 0x10d}}
local C_STATE, C_ENTRY, C_CLOCK = 0x98, 0xb0, 0xd0
local E_START, E_END = 0x4, 0x8 -- a caption: its message, start and end, the voice it is for
local RESUMING, PLAYING, PAUSED = 4, 5, 3

-- A layout record: itself at +0, its name (a std::string) at +0x80, the layout at +0x98. A
-- layout's named text nodes: a vector at +0xe0 of 0x48-byte entries (the name, 64 bytes; the
-- node at +0x40). A node: drawn when the byte at +0x48 is 1; its text as given (a std::string)
-- at +0xa0; a pointer at +0x30 to a pointer to its drawer.
local R_NAME, R_LAYOUT = 0x80, 0x98
local L_NAMED, NAMED_SIZE, NAMED_NODE = 0xe0, 0x48, 0x40
local N_SHOWN, N_STRING, N_DRAWER = 0x48, 0xa0, 0x30

-- A text's drawer: its place (x and y floats, 0 in the middle of the picture, y up) at +0x130,
-- and at +0x18 the list of what it draws. That list: its scale at +0xa8 and at +0x18 a
-- std::vector of 48-byte entries, one a character and layer, in no order. An entry: the glyph,
-- the pen's x and the glyph's top at +0x18 (y down), the layer at +0x1c (0 is the face, 0xffff
-- the outline) and the row at +0x1e. A glyph: its character, and in 1/64 the advance at +0xe
-- and the height of its top over the baseline at +0x12.
local D_PLACE, D_LIST = 0x130, 0x18
local S_ENTRIES, S_SCALE, ENTRY = 0x18, 0xa8, 48
local MAX_ENTRIES = 1000

-- A unit of those places is 664/720 of the picture's height (measured on 1280x720 pictures).
local UNIT = 664 / 720
local FULL = 36  -- the advance of a full-width character

local SETTLE = 6        -- frames a talk line is left before it counts

local function valid(p)
    return p and p > 0x10000 and p < 0x8000000000 and p % 4 == 0
end

local function screens()
    local out = {}
    local m = mem.u64(base + UI_MANAGER)
    if not valid(m) then return out end
    local map, start, size = mem.u64(m + DQ_MAP), mem.u64(m + DQ_START), mem.u64(m + DQ_SIZE)
    if not valid(map) or not start or not size or size > 400 then return out end
    for i = start, start + size - 1 do
        local block = mem.u64(map + (i // DQ_BLOCK) * 8)
        local s = valid(block) and mem.u64(block + (i % DQ_BLOCK) * 8)
        if valid(s) then out[#out + 1] = s end
    end
    return out
end

local function find_screen(list, kind)
    for _, s in ipairs(list) do
        if mem.u32(s + SCREEN_TYPE) == kind then return s end
    end
end

-- A libc++ std::string.
local function cxx_string(a)
    local first = mem.u8(a)
    if not first then return nil end
    if first % 2 == 0 then return mem.read(a + 1, first // 2) end
    local size, data = mem.u64(a + 8), mem.u64(a + 16)
    if not size or size > 256 or not valid(data) then return nil end
    return mem.read(data, size)
end

-- The game's tags: {fc(rrggbb)…} a colour, {ftN…} a font, {fsNN} a size, {isNN}{image(…)} an
-- icon. The text inside a colour or a font is kept.
local function untagged(s)
    s = s:gsub("{image%([^)]*%)}", ""):gsub("{is%d+}", ""):gsub("{fs%d+}", "")
    s = s:gsub("{fc%(%x+%)", ""):gsub("{ft%d", ""):gsub("}", "")
    return s
end

local function codes_of(s)
    local codes = {}
    if not utf8.len(s) then return nil end
    for _, c in utf8.codes(s) do codes[#codes + 1] = c end
    return codes
end

local function text_of(codes)
    local t = {}
    for i, c in ipairs(codes) do t[i] = utf8.char(c) end
    return table.concat(t)
end

local function trimmed(codes)
    local first, last = 1, #codes
    local function blank(c) return c == 0x20 or c == 0x3000 or c == 0x0a end
    while first <= last and blank(codes[first]) do first = first + 1 end
    while last >= first and blank(codes[last]) do last = last - 1 end
    local t = {}
    for i = first, last do t[#t + 1] = utf8.char(codes[i]) end
    return table.concat(t)
end

-- The named text nodes of a screen's layout, when the layout is the one expected.
local function named_nodes(screen, where)
    local record = mem.u64(screen + where.record)
    if not valid(record) or mem.u64(record) ~= record then return nil end
    if cxx_string(record + R_NAME) ~= where.name then return nil end
    local layout = mem.u64(record + R_LAYOUT)
    if not valid(layout) then return nil end
    local b, e = mem.u64(layout + L_NAMED), mem.u64(layout + L_NAMED + 8)
    if not valid(b) or not e or e < b or (e - b) % NAMED_SIZE ~= 0 or e - b > NAMED_SIZE * 200 then
        return nil
    end
    local nodes = {}
    for p = b, e - NAMED_SIZE, NAMED_SIZE do
        local name = mem.cstr(p, 64)
        local node = mem.u64(p + NAMED_NODE)
        if name and valid(node) then nodes[name] = node end
    end
    return nodes
end

local function shown(node)
    return node ~= nil and mem.u8(node + N_SHOWN) == 1
end

-- The node a caption's text is put in. The layout can name more than one node "textMsg"; the
-- game writes to the first of them.
local function caption_node(screen, where)
    local record = mem.u64(screen + where.record)
    local layout = valid(record) and mem.u64(record + R_LAYOUT)
    if not valid(layout) then return nil end
    local b, e = mem.u64(layout + L_NAMED), mem.u64(layout + L_NAMED + 8)
    if not valid(b) or not e or e < b or (e - b) % NAMED_SIZE ~= 0 or e - b > NAMED_SIZE * 200 then
        return nil
    end
    for p = b, e - NAMED_SIZE, NAMED_SIZE do
        if mem.cstr(p, 64) == "textMsg" then
            local node = mem.u64(p + NAMED_NODE)
            return valid(node) and node or nil
        end
    end
end

-- The caption of the film that plays.
local function film_caption()
    local game = mem.u64(base + GAME)
    local movie = valid(game) and mem.u64(game + GAME_MOVIE)
    local film = valid(movie) and mem.u64(movie + MOVIE_CAPTIONS)
    if not valid(film) or mem.u64(film) ~= base + FILM.class then return nil end
    local at, last = mem.u64(film + FILM.at), mem.u64(film + FILM.last)
    if not valid(at) or at == last then return nil end
    local item = mem.u64(at)
    local entry = valid(item) and mem.u64(item)
    if not valid(entry) then return nil end
    local clock, from, to = mem.u32(film + FILM.clock), mem.u32(entry + E_START), mem.u32(entry + E_END)
    if not clock or not from or not to or clock < from or clock >= to then return nil end
    local node = caption_node(film, FILM)
    local raw = shown(node) and cxx_string(node + N_STRING)
    if raw then return raw, entry, node end
end

-- The caption on the picture: the screen's clock is between its start and its end. A caption
-- with a voice can stay after its end until the voice is over.
local function current_caption(list)
    local raw, entry, node = film_caption()
    if raw then return raw, entry, node end
    for _, where in ipairs(CAPTION_SCREENS) do
        local s = find_screen(list, where.type)
        local state = s and mem.u32(s + C_STATE)
        if state == PLAYING or state == PAUSED or state == RESUMING then
            local entry, clock = mem.u64(s + C_ENTRY), mem.u32(s + C_CLOCK)
            local from = valid(entry) and mem.u32(entry + E_START)
            local to = from and mem.u32(entry + E_END)
            if to and clock and clock >= from
                and (clock < to or (where.held and mem.u8(s + where.held) == 1)) then
                local node = caption_node(s, where)
                local raw = shown(node) and cxx_string(node + N_STRING)
                if raw then return raw, entry, node end
            end
        end
    end
end

-- The emitted text: the characters without the blanks and line breaks at the end.
local function shown_codes(codes)
    local last = #codes
    while last > 0 and (codes[last] == 0x0a or codes[last] == 0x20 or codes[last] == 0x3000) do
        last = last - 1
    end
    local out = {}
    for i = 1, last do out[i] = codes[i] end
    return out
end

-- The characters a node draws, in reading order: each with its code and its cell in the units
-- of the drawer's list; and where that list lies.
local function drawn(node)
    local at = mem.u64(node + N_DRAWER)
    local drawer = valid(at) and mem.u64(at)
    local list = valid(drawer) and mem.u64(drawer + D_LIST)
    if not valid(list) then return nil end
    local place, scale = mem.read(drawer + D_PLACE, 8), mem.f32(list + S_SCALE)
    local b, e = mem.u64(list + S_ENTRIES), mem.u64(list + S_ENTRIES + 8)
    if not place or not scale or not valid(b) or not e or e <= b or (e - b) % ENTRY ~= 0
        or e - b > ENTRY * MAX_ENTRIES then
        return nil
    end
    local raw = mem.read(b, e - b)
    if not raw or #raw ~= e - b then return nil end
    local out = {}
    for i = 1, #raw, ENTRY do
        local glyph, _, _, _, top, layer, row, pen = string.unpack("<I8I8I4ffI2I2f", raw, i)
        if layer == 0 then
            local g = valid(glyph) and mem.read(glyph, 0x14)
            if not g or #g ~= 0x14 then return nil end
            local code, _, _, _, _, advance, _, above = string.unpack("<I4I4I2I2I2I2i2i2", g)
            out[#out + 1] = {code = code, row = row, x = pen, w = advance / 64,
                             base = top + above / 64}
        end
    end
    table.sort(out, function(a, b)
        if a.row ~= b.row then return a.row < b.row end
        return a.x < b.x
    end)
    return out, place, scale
end

-- A cell for every character of `codes` from what the node draws; nil while that is not this
-- text. A blank may be drawn or not.
local function cells(codes, node)
    local w, h = reader.picture()
    if not w then return nil end
    local list, place, scale = drawn(node)
    if not list then return nil end
    local px, py = string.unpack("<ff", place)
    local k = UNIT * h
    local ox, oy = w / 2 + px * k, h / 2 - py * k
    k = k * scale
    local glyphs, q = {}, 1
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for i, c in ipairs(codes) do
        local d = list[q]
        if d and d.code == c then
            q = q + 1
            local after = list[q]
            local width = after and after.row == d.row and after.x > d.x and after.x - d.x or d.w
            -- A full-width character reaches from its advance over the baseline to a little below.
            local left, top = ox + d.x * k, oy + (d.base - FULL) * k
            glyphs[i] = {left, top, width * k, FULL * 1.1 * k}
            x0, y0 = math.min(x0, left), math.min(y0, top)
            x1, y1 = math.max(x1, left + width * k), math.max(y1, top + FULL * 1.1 * k)
        elseif c == 0x0a or c == 0x20 or c == 0x3000 then
            glyphs[i] = false
        else
            return nil
        end
    end
    while list[q] and (list[q].code == 0x20 or list[q].code == 0x3000) do q = q + 1 end
    if list[q] or x0 == math.huge then return nil end
    return {space = {w, h}, box = {x0 - 10, y0 - 8, x1 - x0 + 20, y1 - y0 + 16}, glyphs = glyphs},
        place
end

-- Gives the line's places once its drawer has it, and again when the drawer is moved.
local function place_line(state, window, node)
    if state.placed then
        local at = mem.u64(node + N_DRAWER)
        local drawer = valid(at) and mem.u64(at)
        if not valid(drawer) or mem.read(drawer + D_PLACE, 8) == state.place then return end
    end
    local layout, place = cells(state.text, node)
    if not layout then return end
    reader.layout(window, layout)
    state.placed, state.place = true, place
end

-- State of each window: the codes seen, since when, whether reported, whether laid out.
local talk = {key = nil, since = 0, done = false, placed = false}

local function withdraw(state, window)
    if state.placed then reader.layout(window, nil) end
    state.placed = false
end

local function key_of(codes) return table.concat(codes, ",") end

-- The text nodes of the talk window that is drawn, if one is.
local function shown_talk(list)
    for _, window in ipairs(TALK_WINDOWS) do
        local s = find_screen(list, window.type)
        local nodes = s and named_nodes(s, window)
        if nodes and shown(nodes.textMsg) then return nodes end
    end
end

local function read_talk(frame, list)
    local nodes = shown_talk(list)
    local msg = nodes and nodes.textMsg
    if not shown(msg) then
        withdraw(talk, "talk")
        talk = {since = frame}
        return false
    end
    local raw = cxx_string(msg + N_STRING)
    local codes = raw and codes_of(untagged(raw))
    if not codes or #codes == 0 then return true end
    local key = key_of(codes)
    if key ~= talk.key then
        withdraw(talk, "talk")
        talk = {key = key, since = frame}
        return true
    end
    if frame - talk.since < SETTLE then return true end
    if not talk.done then
        talk.done = true
        local speaker
        local name = nodes.textName
        if shown(name) then
            local n = cxx_string(name + N_STRING)
            n = n and codes_of(untagged(n))
            speaker = n and trimmed(n) or nil
            if speaker == "" then speaker = nil end
        end
        talk.text = shown_codes(codes)
        if #talk.text == 0 then return true end
        reader.emit{text = text_of(talk.text), speaker = speaker, window = "talk"}
    end
    if #talk.text > 0 then place_line(talk, "talk", msg) end
    return true
end

local caption = {}

local function read_caption(list)
    local raw, entry, node = current_caption(list)
    if not raw then
        withdraw(caption, "caption")
        caption = {}
        return
    end
    if entry ~= caption.entry or raw ~= caption.raw then
        withdraw(caption, "caption")
        caption = {entry = entry, raw = raw}
        local codes = codes_of(untagged(raw))
        caption.text = codes and shown_codes(codes) or {}
        if #caption.text == 0 then return end
        reader.emit{text = text_of(caption.text), window = "caption"}
    end
    if #caption.text > 0 then place_line(caption, "caption", node) end
end

reader.on_frame(function(frame)
    local list = screens()
    if #list == 0 then return end
    read_talk(frame, list)
    read_caption(list)
end)
