-- reader: no hooks
-- reader: title CHAOS;CHILD
-- reader: reads Dialogue, narration, speakers, furigana, full pages and TIPS, and the notes on the map when the character table has their words
-- reader: version PCSG00555, 1.00
-- reader: touch press
-- CHAOS;CHILD (5pb. / MAGES., PS Vita, 2015), PCSG00555 v1.00, eboot.bin module NID 5681A30D.
--
-- Everything is read once a frame from the program's data segment, reader.module("data") on a
-- real Vita and 0x81087000 in Vita3K. No hooks. The addresses below are Vita3K's.
--
-- Text is a list of 16-bit values. Below 0x8000 a value is the number of a cell in the game's
-- font sheet: PCSG00555.charset, beside this script, has the character of each cell, one line for
-- each, and after them the words of the notes on the map. From 0x8000 on it is a command (T_... below).
--
-- The message on screen is laid out in arrays of 600 entries at fixed places: its values, the size
-- and the place of each one in a picture of 1280x720. The game types a line out over a list that
-- is complete from the start.
--
-- The flags of the game's scripts are bits (pointer at 0x83014F34). They say whether a message is
-- up, whether the player has hidden the window, and whether a menu is open.
--
-- Some scenes write without a window, one text under the other. The list has only the newest text.
-- A text that ends with command 8 is the last of its page. After any other a text that begins below
-- the one before it joins those on screen, each in a window of its own.

local BUILD = "5681A30D"
if reader.build_id ~= BUILD then
    error("this script is for CHAOS;CHILD, PCSG00555 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local segment = reader.module("data")
local DATA = segment and segment.base or (reader.base + 0x87000)

-- The message.
local MSG_COUNT = DATA + 0x5D9970    -- 0x81660970, number of values
local MSG_VALUES = DATA + 0x5D9974   -- 0x81660974, u16 each
local MSG_SIZES = DATA + 0x5DA784    -- 0x81661784, 4 x i32 each: in the font, then as drawn
local MSG_PLACES = DATA + 0x5DCD04   -- 0x81663D04, 2 x i32 each
local MSG_MAX = 600
local SPACE = { 1280, 720 }
local WINDOW_LEFT, WINDOW_TOP = 220, 548
local LOG_HEIGHT, LOG_SCALE = 21, 4 / 3 -- a character in the message history, and up to the window's size
local HOLD = 8                       -- frames a text stands before it is read; skipping is faster

local T_LINE_BREAK, T_NAME, T_TEXT, T_END = 0x8000, 0x8001, 0x8002, 0x8003
local T_PAGE_END = 0x8008
local PAGE_GAP = 8                   -- frames without a message after which a page is gone
local T_RUBY_BASE, T_RUBY_TEXT, T_RUBY_END = 0x8009, 0x800A, 0x800B
local T_EMPHASIS = 0x801E            -- the first value under dots
local DOT = "\u{2022}"               -- furigana of these alone is emphasis, not a reading

-- The flags of the scripts.
local FLAGS = DATA + 0x1F8DF34       -- 0x83014F34, pointer
local F_MESSAGE = 1213               -- a message is up
local F_HIDDEN = 1244                -- its window is hidden by the player
local F_COVERS = { 1208, 1223, 1237, 1810 } -- system menu (two), a screen of it, message history
local F_TIPS = 1894                  -- the TIPS screen
-- Where a scene puts voices heard from here and there: 1 while it does, and the place of the page,
-- 0 for its own.
local W_MOVED, W_PAGE_LEFT, W_PAGE_TOP = 4363, 4360, 4361
local PAGE_LEFT, PAGE_TOP = 123, 70  -- the place the list is laid out for

-- One scene shows a video of an investigation, with its texts painted into the pictures. The list has
-- them at one place on the screen that shows nothing. For each: whether it begins a new picture, and
-- for each of its rows the character it begins with and the row's left and top.
local W_LINE, VIDEO_FIRST = 3750, 21745 -- the number of the line, that of the video's first
local VIDEO = {
    { true, 1, 599, 174 }, { false, 1, 124, 415 }, { false, 1, 124, 469 }, { false, 1, 124, 523 },
    { false, 1, 124, 577 }, { false, 1, 538, 631 }, { true, 1, 337, 249, 21, 414, 303 }, { false, 1, 541, 393 },
    { true, 1, 127, 174 }, { false, 1, 124, 228 }, { false, 1, 124, 319 }, { false, 1, 124, 372 },
    { false, 1, 631, 577 }, { true, 1, 329, 551 }, { false, 1, 411, 605 }, { true, 1, 127, 403 },
    { false, 1, 514, 102 }, { false, 1, 961, 383 }, { false, 1, 246, 509, 26, 243, 563 },
    { true, 1, 365, 551, 22, 363, 605 }, { true, 1, 365, 551, 21, 363, 605 },
    { true, 1, 365, 551, 22, 363, 605 }, { true, 1, 162, 85 }, { false, 1, 253, 138 }, { false, 1, 417, 267 },
    { false, 1, 127, 396, 33, 123, 450 }, { false, 1, 124, 503, 34, 124, 557 },
    { false, 1, 123, 610, 28, 123, 664 }, { true, 1, 398, 364 }, { true, 1, 424, 249 }, { false, 1, 363, 303 },
    { false, 1, 315, 356 }, { false, 1, 363, 561 }, { true, 1, 579, 363 }, { true, 1, 450, 287 },
    { false, 1, 455, 340 }, { false, 1, 447, 394 }, { false, 1, 127, 523, 35, 126, 577, 68, 124, 631 },
    { false, 1, 125, 128, 33, 124, 182, 62, 124, 237 },
}
local FLAG_FIRST_BYTE, FLAG_BYTES = 150, 90

-- The variables of the scripts are 32-bit numbers. One says which entry of the TIPS is open.
local WORK = DATA + 0x1F8DF38        -- 0x83014F38, pointer
local W_TIP = 2316
local W_WINDOW, WINDOW_SHOWN = 2105, 256 -- how far the message window is faded in
local TIPS_SCRIPT = DATA + 0x1F8DEDC -- 0x83014EDC, pointer to the script that has their strings
local SC3 = 0x00334353               -- "SC3\0"
local TIP_FIRST, TIP_STRINGS, TIP_COUNT = 11, 5, 134 -- category, title, reading, sort key, text
local TIP_LEFT, TIP_TOP = 555, 272
local TIP_SCROLL = DATA + 0x5D8C6C   -- 0x8165FC6C, how far down the text is scrolled
local TIP_BOX_TOP, TIP_BOX_BOTTOM = 262, 644 -- the part of the screen that shows the text

-- The map with the notes of the case. To answer a question the player picks one of the notes pinned
-- on it. The words of a note are a picture. What they say is at the end of the character table, one
-- line for a picture: its number, its rows of words, and the box of each row, with tabs between.
local PINS = DATA + 0x5D2590         -- 0x81659590, 20 of { note, version }, 255 for none
local PIN_STATES = DATA + 0x5D21D0   -- 0x816591D0, 48 bytes each: 1 to be picked .. angle at +16
local PIN_COUNT, NO_PIN = 20, 255
local PIN_HOLD = 45                  -- frames without a new note: they are pinned one after another
local PIN_LIT = DATA + 0x5D2630      -- 0x81659630, the pin the player is on
local NOTE_PICTURES = DATA + 0x40B7DC -- 0x814927DC, 4 x i32 for a note: the picture of each version
local PIN_PLACES = DATA + 0x40C09C   -- 0x8149309C, 2 x float for a pin, on the map
local MAP_VIEW = DATA + 0x5CBBD8     -- 0x81652BD8, 4 floats: the part of the map on screen
-- A note's picture is 166 wide here. It hangs from its pin, turned about it.
local NOTE_SCALE, NOTE_LEFT, NOTE_TOP, PIN_X = 196.8 / 166, -98.4, -12, -16

local charset = {}
local notes = {}                     -- by picture: rows of { characters, left, top, right, bottom }

local function read_note(entry)
    local number, words, boxes = entry:match("^(%d+)\t([^\t]*)\t(.*)$")
    if not number then return end
    local rows, box = {}, boxes:gmatch("(%d+),(%d+),(%d+),(%d+)")
    for row in words:gmatch("[^/]+") do
        local l, t, r, b = box()
        rows[#rows + 1] = { row, tonumber(l), tonumber(t), tonumber(r), tonumber(b) }
    end
    notes[tonumber(number)] = rows
end

do
    local data = reader.data("charset")
    if not data then
        error("CHAOS;CHILD needs its character table, PCSG00555.charset, beside this script: " ..
              "the game's text is numbers of its own font")
    end
    local i = 0
    for entry in data:gmatch("([^\n]*)\n") do
        if entry:find("\t", 1, true) then read_note(entry) else charset[i] = entry; i = i + 1 end
    end
end

local function char_of(v)
    local c = charset[v]
    return (c and c ~= "") and c or "\u{3013}"
end

-- The scripts' flags as a function of their number.
local function flags()
    local at = mem.u32(FLAGS) or 0
    local bytes = at ~= 0 and mem.read(at + FLAG_FIRST_BYTE, FLAG_BYTES)
    if not bytes or #bytes < FLAG_BYTES then return function() return false end end
    return function(n)
        return bytes:byte((n >> 3) - FLAG_FIRST_BYTE + 1) >> (n & 7) & 1 == 1
    end
end

local function variable(n)
    local at = mem.u32(WORK) or 0
    return at ~= 0 and mem.u32(at + n * 4) or nil
end

local function is_covered(flag)
    for _, n in ipairs(F_COVERS) do
        if flag(n) then return true end
    end
    return false
end

-- A message's values as its speaker, its text with furigana, and for each character of the text
-- the value it came from (0 for a line break).
local function parse(raw, count)
    local values = { string.unpack("<" .. string.rep("H", count), raw) }
    local i = 1
    local function characters()
        local out, from = {}, {}
        while i <= count and values[i] < 0x8000 do
            local c = char_of(values[i])
            out[#out + 1] = c
            for _ = 1, text.len(c) do from[#from + 1] = i end
            i = i + 1
        end
        return table.concat(out), from
    end
    local speaker
    if values[1] == T_NAME then
        i = 2
        speaker = characters()
        while i <= count and values[i] ~= T_TEXT do i = i + 1 end
        i = i + 1
        if speaker == "" then speaker = nil end
    end
    local b, sources = reader.builder(), {}
    while i <= count do
        local v = values[i]
        if v == T_END then
            break
        elseif v == T_RUBY_BASE then
            i = i + 1
            if values[i] == T_EMPHASIS then i = i + 1 end
            local under, from = characters()
            local reading = ""
            if values[i] == T_RUBY_TEXT then
                i = i + 1
                reading = characters()
            end
            if reading:gsub(DOT, "") == "" then reading = "" end
            if reading ~= "" and under ~= "" then b:add_ruby(under, reading) else b:add(under) end
            for _, s in ipairs(from) do sources[#sources + 1] = s end
        elseif v < 0x8000 then
            local run, from = characters()
            b:add(run)
            for _, s in ipairs(from) do sources[#sources + 1] = s end
        else
            if v == T_LINE_BREAK then
                b:add("\n")
                sources[#sources + 1] = 0
            end
            i = i + 1
        end
    end
    return speaker, b, sources
end

-- raw: the message that was read. other: what a screen of the menu left in the list. now: a text
-- that has not stood long enough yet. page: the texts on screen, { window, layout, bottom } each.
-- before: the last message that went away. video: the page of the
-- video's picture. answered: the question whose window has gone, which is still in the list until
-- the next text comes (true when it was never read). asked: the part of the map on screen while the
-- question waits. left: the map has moved since the answer.
local line = { page = {} }

-- The cells of a text, and the top of its first row and of its last.
-- question: the list may be laid out as in the message history, smaller and from 0, 0.
local function message_cells(sources, count, question)
    local places = mem.read(MSG_PLACES, count * 8)
    local sizes = mem.read(MSG_SIZES, count * 16)
    local g, top, bottom = {}, nil, nil
    for k, s in ipairs(sources) do
        g[k] = false
        if s > 0 then
            local x, y = string.unpack("<i4i4", places, s * 8 - 7)
            local w, h = string.unpack("<i4i4", sizes, s * 16 - 7)
            if question and h == LOG_HEIGHT then
                x, y = x * LOG_SCALE + WINDOW_LEFT, y * LOG_SCALE + WINDOW_TOP
                w, h = w * LOG_SCALE, h * LOG_SCALE
            end
            if w > 0 then
                g[k] = { x, y, w, h }
                top, bottom = math.min(top or y, y), math.max(bottom or y, y)
            end
        end
    end
    return { space = SPACE, glyphs = g }, top or 0, bottom or 0
end

local function withdraw_page()
    if not line.placed then return end
    for _, p in ipairs(line.page) do reader.layout(p.window, nil) end
    line.placed = nil
end

local function place_page()
    if line.placed then return end
    for _, p in ipairs(line.page) do reader.layout(p.window, p.layout) end
    line.placed = true
end

-- The notes the player can pick, as { pin, key, rows, x, y, angle }, a key that changes with them, and
-- whether there is anything to pick at all: photographs have no words.
local function notes_to_pick()
    local pins = { string.unpack("<" .. string.rep("i4", PIN_COUNT * 2), mem.read(PINS, PIN_COUNT * 8)) }
    local out, key, any = {}, {}, false
    for i = 0, PIN_COUNT - 1 do
        local note, version = pins[i * 2 + 1], pins[i * 2 + 2]
        local state = PIN_STATES + i * 48
        if note >= 0 and note < NO_PIN and version >= 0 and version < 4 and mem.u32(state) == 1 then
            any = true
            local picture = mem.u32(NOTE_PICTURES + note * 16 + version * 4) % 1000
            if notes[picture] then
                local x, y = string.unpack("<ff", mem.read(PIN_PLACES + i * 8, 8))
                local angle = string.unpack("<i4", mem.read(state + 16, 4)) * math.pi / 32768
                key[#key + 1] = i .. ":" .. picture
                out[#out + 1] = { pin = i, key = key[#key], rows = notes[picture], x = x, y = y, angle = angle }
            end
        end
    end
    return out, table.concat(key, " "), any
end

-- Moves the cells of a text of the video to where the picture has it. The characters keep the widths
-- they have in the list.
local function place_in_video(shown, g)
    local x, y, row = 0, 0, 2
    for k, cell in ipairs(g) do
        if shown[row] == k then x, y, row = shown[row + 1], shown[row + 2], row + 3 end
        if cell then g[k] = { x, y, cell[3], cell[4] }; x = x + cell[3] end
    end
end

-- pinned: there are notes to pick. While the game waits for the answer the message flag is off, and
-- the list has the question once more, laid out for the message history.
local function message_frame(flag, pinned, covered)
    local question = pinned and not flag(F_MESSAGE) and variable(W_WINDOW) == WINDOW_SHOWN
    local up = question or flag(F_MESSAGE)
    if line.answered and line.asked and mem.read(MAP_VIEW, 16) ~= line.asked then line.left = true end
    if not up or covered or flag(F_HIDDEN) then
        withdraw_page()
        if not up then
            if pinned and not covered and variable(W_WINDOW) ~= WINDOW_SHOWN then
                line.answered = line.raw or line.before and line.before.raw or line.answered or true
                line.before = nil
            end
            if line.raw then line.before = { raw = line.raw, page = line.page } end
            line.raw, line.other = nil, nil
            line.gap = (line.gap or 0) + 1
            if line.gap > PAGE_GAP or line.page_end then line.page, line.page_end = {}, nil end
        end
        if covered then line.covered = true end
        line.now = nil
        return
    end
    line.gap = 0
    if flag(F_MESSAGE) then line.answered = nil elseif line.answered == true then return end
    local count = mem.u32(MSG_COUNT) or 0
    if count == 0 or count > MSG_MAX then return end
    local raw = mem.read(MSG_VALUES, count * 2)
    if not raw or #raw < count * 2 then return end
    -- The skip can bring the next question without the message flag ever being seen. After a wrong
    -- answer that is the same one: the map has been elsewhere and is back.
    local view = question and mem.read(MAP_VIEW, 16)
    if question and raw == line.answered and not (line.left and view == line.asked) then return end
    if line.covered then
        line.covered = nil
        line.other = line.raw and raw
    end
    if question and not line.raw and line.before and line.before.raw == raw then
        line.raw, line.page = raw, line.before.page
    end
    if line.raw and (raw == line.raw or raw == line.other) then
        if question then line.answered, line.left, line.asked = nil, nil, view end
        place_page()
        return
    end
    if raw ~= line.now then line.now, line.frames = raw, 0 end
    line.frames = line.frames + 1
    if line.frames < HOLD then return end
    line.raw, line.other = raw, nil
    local ended = line.page_end
    line.page_end = string.unpack("<I2", raw, #raw - 1) == T_PAGE_END
    local speaker, b, sources = parse(raw, count)
    if b:length() == 0 then return end
    local layout, top, bottom = message_cells(sources, count, question)
    local page = line.page
    local left, moved_top = variable(W_PAGE_LEFT) or 0, variable(W_PAGE_TOP) or 0
    if not question and variable(W_MOVED) == 1 and left > 0 then
        local dx, dy = left - PAGE_LEFT, moved_top - PAGE_TOP
        for _, cell in ipairs(layout.glyphs) do
            if cell then cell[1], cell[2] = cell[1] + dx, cell[2] + dy end
        end
        top, bottom = top + dy, bottom + dy
    end
    local shown = VIDEO[(variable(W_LINE) or 0) - VIDEO_FIRST + 1]
    if shown then
        place_in_video(shown, layout.glyphs)
        withdraw_page()
        page = not shown[1] and line.video or {}
        line.page, line.video = page, page
    elseif #page > 0 and (ended or top <= page[#page].bottom) then
        withdraw_page()
        page = {}
        line.page = page
    end
    place_page()
    local window = #page == 0 and "message" or "message" .. #page + 1
    reader.emit{ text = b:text(), speaker = speaker, ruby = b:ruby(), window = window }
    reader.layout(window, layout)
    page[#page + 1] = { window = window, layout = layout, bottom = bottom }
end

-- A string of a loaded script. There a character is two bytes, the high one first and with its top
-- bit set, and 0xFF ends the string.
local function script_string(script, index)
    local at = mem.u32(script + mem.u32(script + 4) + index * 4)
    local raw = at and mem.read(script + at, 256)
    if not raw then return "" end
    local out, i = {}, 1
    while i < #raw and raw:byte(i) ~= 0xff do
        local b = raw:byte(i)
        if b >= 0x80 then out[#out + 1] = char_of((b & 0x7f) << 8 | raw:byte(i + 1)); i = i + 1 end
        i = i + 1
    end
    return table.concat(out)
end

-- shown: the entry that was read. raw: its text as it stands in the message's list. cells: where its
-- characters are when it is not scrolled.
local tip = {}

local function place_tip()
    local at = mem.read(TIP_SCROLL, 4)
    if at == tip.scroll then return end
    tip.scroll = at
    local down, g = TIP_TOP - string.unpack("<i4", at), {}
    for k, cell in ipairs(tip.cells) do
        local y = cell and cell[2] + down
        g[k] = cell and y >= TIP_BOX_TOP and y + cell[4] <= TIP_BOX_BOTTOM
            and { cell[1] + TIP_LEFT, y, cell[3], cell[4] }
    end
    reader.layout("tips", { space = SPACE, glyphs = g })
end

local function tips_frame(flag)
    if not flag(F_TIPS) or not flag(F_COVERS[3]) then
        if tip.shown then reader.layout("tips", nil) end
        tip = {}
        return
    end
    local number, count = variable(W_TIP), mem.u32(MSG_COUNT) or 0
    if not number or number >= TIP_COUNT or count == 0 or count > MSG_MAX then return end
    local raw = mem.read(MSG_VALUES, count * 2)
    if number == tip.shown and raw == tip.raw then
        place_tip()
        return
    end
    if raw ~= tip.now or number ~= tip.next then tip.now, tip.next, tip.frames = raw, number, 0 end
    tip.frames = tip.frames + 1
    if tip.frames < HOLD then return end
    local _, b, sources = parse(raw, count)
    local script = mem.u32(TIPS_SCRIPT) or 0
    if b:length() == 0 or script == 0 or mem.u32(script) ~= SC3 then return end
    tip.shown, tip.raw, tip.scroll = number, raw, nil
    reader.emit{ text = b:text(), ruby = b:ruby(), channel = "tips", id = "tip-" .. number, window = "tips",
        meta = { title = script_string(script, TIP_FIRST + number * TIP_STRINGS + 1) } }
    tip.cells = message_cells(sources, count).glyphs
    place_tip()
end

-- The cells of a note's characters, in the order of its words, false for one off the screen. Says
-- whether there is any.
local function add_note_cells(g, note, view)
    local c, s = math.cos(note.angle), math.sin(note.angle)
    local sx, sy = SPACE[1] / view[3], SPACE[2] / view[4]
    local any = false
    for _, row in ipairs(note.rows) do
        local n = text.len(row[1])
        local w, h = (row[4] - row[2]) / n, row[5] - row[3]
        for i = 1, n do
            local x = (row[2] + (i - 0.5) * w) * NOTE_SCALE + NOTE_LEFT
            local y = (row[3] + h / 2) * NOTE_SCALE + NOTE_TOP
            local mx, my = note.x + PIN_X + x * c - y * s, note.y + x * s + y * c
            local cw, ch = w * NOTE_SCALE * sx, h * NOTE_SCALE * sy
            mx, my = (mx - view[1]) * sx, (my - view[2]) * sy
            local shown = mx > 0 and mx < SPACE[1] and my > 0 and my < SPACE[2]
            g[#g + 1] = shown and { mx - cw / 2, my - ch / 2, cw, ch }
            any = any or shown
        end
    end
    return any
end

-- read: the notes that were read, by key, each with its place among them. now: notes that have not
-- stood long enough yet. view: the part of the map on screen when the cells were given.
local pick = {}

local function withdraw_notes()
    if pick.view then
        reader.layout("choice", nil)
        reader.cursor(nil)
    end
    pick.view, pick.lit, pick.now = nil, nil, nil
end

local function read_notes(list)
    local words, read = {}, { list = {} }
    for k, note in ipairs(list) do
        local rows = {}
        for r, row in ipairs(note.rows) do rows[r] = row[1] end
        words[k] = table.concat(rows)
        read[note.key], read.list[k] = k, note
    end
    pick.read, pick.view = read, nil
    reader.emit{ text = table.concat(words, "\n"), channel = "choice", id = "choice:" .. pick.now, window = "choice" }
end

-- A note that is taken off the map leaves the others with their words, and has no cells.
local function place_notes(list, raw)
    local any, g, view, there = false, {}, { string.unpack("<ffff", raw) }, {}
    for _, note in ipairs(list) do there[note.key] = note end
    for k, note in ipairs(pick.read.list) do
        if k > 1 then g[#g + 1] = false end
        if there[note.key] then
            any = add_note_cells(g, there[note.key], view) or any
        else
            for _, row in ipairs(note.rows) do
                for _ = 1, text.len(row[1]) do g[#g + 1] = false end
            end
        end
    end
    reader.layout("choice", any and { space = SPACE, glyphs = g } or nil)
end

local function pick_frame(flag, list, key, pinned, covered)
    if not pinned then pick.read = nil end
    if key == "" or covered or flag(F_HIDDEN) then
        withdraw_notes()
        return
    end
    local raw = mem.read(MAP_VIEW, 16)
    if key ~= pick.now or raw ~= pick.moving then pick.now, pick.moving, pick.frames = key, raw, 0 end
    pick.frames = pick.frames + 1
    if pick.frames < HOLD then return end
    local known = pick.read ~= nil
    for _, note in ipairs(list) do known = known and pick.read[note.key] ~= nil end
    if not known then
        if pick.frames < PIN_HOLD then return end
        read_notes(list)
    end
    if pick.view ~= key .. raw then
        pick.view = key .. raw
        place_notes(list, raw)
    end
    local at, lit = mem.u32(PIN_LIT), -1
    for _, note in ipairs(list) do
        if note.pin == at then lit = pick.read[note.key] - 1 end
    end
    if lit ~= pick.lit then
        pick.lit = lit
        reader.cursor(lit)
    end
end

reader.on_frame(function()
    local flag = flags()
    local covered = is_covered(flag)
    local list, key, any = notes_to_pick()
    message_frame(flag, any, covered)
    pick_frame(flag, list, key, any, covered)
    tips_frame(flag)
end)
