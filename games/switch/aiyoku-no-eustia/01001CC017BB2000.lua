-- reader: title 穢翼のユースティア (Aiyoku no Eustia)
-- reader: reads Dialogue, narration, speakers, furigana, and choices
-- reader: version Base game (version 0)
-- reader: touch game
-- 穢翼のユースティア (Aiyoku no Eustia, August), Switch, 2022. Written for main build
-- D04A06CF236A6A3BBD657495C8BF1792 (the base game, v0).
--
-- The game's script interpreter hands every page of the message window, and the speaker's
-- name before it, to two calls of one routine, as the script's own text with its tags in it
-- (@v voice, @r ruby, @k wait, @n new line...). The places of those calls are the ones a
-- community Agent script (Koukdw's, for texthookers) hooks; this profile hooks the same two
-- places and the routine that takes the answers of a choice, decodes the tags itself, and
-- reports a page once it has stayed for a few frames, so that what a skip runs through is
-- not read. Whether the window is up, and whether the text is the window's, is read from the
-- game's text objects each frame. Where each character is drawn is worked out from the
-- window's grid (the game sets its text on a grid of fixed cells), not read from the game.
-- Notes: docs/reader/games/eustia.md.

local BUILD = "D04A06CF236A6A3BBD657495C8BF1792"
if reader.build_id:sub(1, #BUILD) ~= BUILD then
    error("this profile is for the base game (main build " .. BUILD .. "), the game is build " ..
          tostring(reader.build_id))
end
local base = reader.base

-- Code (offsets into main).
local AT_NAME = 0x4BAFD0    -- x0: the speaker's name of the next page, "" for narration
local AT_PAGE = 0x4BAFE8    -- x0: the page's text, with its tags
local AT_CHOICE = 0x4CC43C  -- x0: the text of one answer of a choice, called once per answer

-- Timings, in frames.
local STEADY = 8            -- a page counts once it has been up this long (a skip shows one a frame)
local CHOICE_GATHER = 4     -- the answers of a choice come one call each, close together
local HIDDEN_FOR = 3        -- the window counts as hidden after this long (it blinks between pages)

-- The message window's grid, in pixels of a 1280x720 picture (scaled for 1920x1080).
local GRID = {
    x = 321,        -- left edge of the first cell
    y = 568,        -- top of the first row of text (the speaker's name is the row above)
    w = 29,         -- a cell's width: every character takes one
    h = 34,         -- a cell's height
    pitch = 40,     -- from one row to the next
    columns = 26,   -- cells in a row
    box = { 300, 520, 820, 175 },  -- the window's text area, taps there never reach the game
}

-- Characters that may not begin a row: the game lets them hang past the last cell.
local NO_START = {}
for _, c in utf8.codes("、。，．」』）】〉》！？…‥ー") do NO_START[c] = true end
-- Characters a dialogue line opens with: its next rows are indented by a cell.
local OPENERS = { [0x300C] = true, [0x300E] = true, [0xFF08] = true }  -- 「 『 （

---------------------------------------------------------------------------------------------
-- The script's tags

-- Decodes a page's text: the text as shown (rows separated by \n), its ruby, and the voice.
local function decode(raw)
    local b = reader.builder()
    local voice
    local i, n = 1, #raw
    local plain_from = 1
    local function flush(to)
        if to >= plain_from then b:add(raw:sub(plain_from, to)) end
    end
    while i <= n do
        if raw:byte(i) == 0x40 and i < n then  -- '@'
            flush(i - 1)
            local tag = raw:sub(i + 1, i + 1)
            local j = i + 2
            if tag == "v" or tag == "h" then           -- @vID voice, @hID: an ID of letters, digits, _
                local s, e = raw:find("^[%w_%-]+", j)
                if tag == "v" and s then voice = raw:sub(s, e) end
                j = e and e + 1 or j
            elseif tag == "s" or tag == "t" then       -- four digits
                j = j + 4
            elseif tag == "m" then                     -- two digits
                j = j + 2
            elseif tag == "n" then                     -- a new row
                b:add("\n")
            elseif tag == "r" then                     -- @rBASE@READING@
                local s1 = raw:find("@", j, true)
                local s2 = s1 and raw:find("@", s1 + 1, true)
                if s2 then
                    b:add_ruby(raw:sub(j, s1 - 1), raw:sub(s1 + 1, s2 - 1))
                    j = s2 + 1
                end
            elseif tag == "I" then                     -- @I<digits>TEXT ... @I@: drawn alike
                if raw:sub(j, j) == "@" then
                    j = j + 1
                else
                    local _, e = raw:find("^%d+", j)
                    j = e and e + 1 or j
                end
            elseif tag == "@" then                     -- a lone '@' written twice
                b:add("@")
            end
            -- @k @p @a @b @d and anything else: a mark without text
            i = j
            plain_from = j
        else
            i = i + 1
        end
    end
    flush(n)
    return b:text(), b:ruby(), voice
end

---------------------------------------------------------------------------------------------
-- Where the characters are

local function scale()
    local w = reader.picture()
    return (w and w > 0) and w / 1280 or 1
end

-- One cell per code point of `text` (false for a row break), on the window's grid, or for text
-- drawn elsewhere on the game's own glyph places `at` (1280x720 units) where there is one for
-- each code point, else on the window's grid begun where that text begins.
-- A word with a reading (`ruby`: the builder's spans, { first, length, reading }, counted in code
-- points from 0) takes the cells its reading needs, half a cell a kana, when that is more than
-- its own: the game centres the word in them, and the text after it starts after them
-- (峻厳 with しゅんげん takes three cells).
local function cells_of(text, at, ruby)
    local k = scale()
    if at and at.glyphs then
        local glyphs, n = {}, 0
        for _, c in utf8.codes(text) do
            if c ~= 10 then n = n + 1 end
        end
        if n == #at.glyphs then
            local i = 0
            for _, c in utf8.codes(text) do
                if c == 10 then
                    glyphs[#glyphs + 1] = false
                else
                    i = i + 1
                    local g = at.glyphs[i]
                    glyphs[#glyphs + 1] = { g[1] * k, g[2] * k, g[3] * k, g[4] * k }
                end
            end
            return glyphs
        end
    end
    local x0, y0 = GRID.x, GRID.y
    if at then x0, y0 = at[1], at[2] end
    -- The words whose reading is wider than they are, by the code point they start at.
    local wide = {}
    for _, span in ipairs(ruby or {}) do
        local first, length, reading = span[1], span[2], span[3]
        local cells = math.ceil((utf8.len(reading) or 0) / 2)
        if length > 0 and cells > length then wide[first] = { length = length, cells = cells } end
    end
    local glyphs = {}
    local row, col = 0, 0
    local indent = 0
    local first = true
    local word = nil    -- the wide word being placed: { left, cells } and how many characters remain
    local index = 0     -- the code point's place in `text`, from 0
    for _, c in utf8.codes(text) do
        if c == 10 then
            glyphs[#glyphs + 1] = false
            row, col = row + 1, indent
            word = nil
        else
            if first and OPENERS[c] then indent = 1 end
            first = false
            local starts = wide[index]
            if starts then
                -- The whole word goes to the next row when its cells do not fit on this one.
                if col > indent and col + starts.cells > GRID.columns then
                    row, col = row + 1, indent
                end
                word = { left = col + (starts.cells - starts.length) / 2, remaining = starts.length,
                         after = col + starts.cells, at = 0 }
            elseif not word and col >= GRID.columns and not NO_START[c] then
                row, col = row + 1, indent
            end
            local x = col
            if word then
                x = word.left + word.at
                word.at = word.at + 1
            end
            glyphs[#glyphs + 1] = {
                (x0 + x * GRID.w) * k, (y0 + row * GRID.pitch) * k,
                GRID.w * k, GRID.h * k,
            }
            if word then
                word.remaining = word.remaining - 1
                if word.remaining == 0 then
                    col = word.after
                    word = nil
                end
            else
                col = col + 1
            end
        end
        index = index + 1
    end
    return glyphs
end

local function box()
    local k = scale()
    return { GRID.box[1] * k, GRID.box[2] * k, GRID.box[3] * k, GRID.box[4] * k }
end

---------------------------------------------------------------------------------------------
-- Whether the message window is shown

-- The message window draws its text with text objects (one class, its vtable at TEXT_VTABLE), which
-- main keeps in a table of slots (SLOTS, SLOT_COUNT of them); which slot holds the window's object
-- changes from scene to scene. Each object's byte at TEXT_SHOWN is 1 while it is up and 0 while
-- the window is hidden (B), under the system menu (Y), the backlog (X, up) and the save, load and
-- config screens.
local SLOTS = 0x74FC80
local SLOT_COUNT = 26
local TEXT_VTABLE = 0x5B8FF8
local TEXT_SHOWN = 0x16D
-- Where the object's text begins, in the game's own 1920x1080 units: the message window's text is
-- at WINDOW_AT; other text (the opening's lines in the middle of a black screen) begins elsewhere,
-- and is placed on its own glyphs' places.
local TEXT_X, TEXT_Y = 0x48, 0x4C
local WINDOW_AT = { 0x1E3, 0x348 }
-- The object's glyphs: a vector of pointers (begin, end) at GLYPHS; in each glyph its left and
-- top at TEXT_X and TEXT_Y and its size (a square) at GLYPH_SIZE, 1920x1080 units. The opening
-- draws its brush font larger than these places: about OPENING_WIDEN as wide about the line's
-- middle and OPENING_DOWN lower (measured in pictures of the game).
local GLYPHS = 0xE0
local GLYPH_SIZE = 0x60
local OPENING_WIDEN = 1.2
local OPENING_DOWN = 19

-- The glyph places of a text object, in 1280x720 units; nil where they cannot be read.
local function glyph_places(o)
    local first, last = mem.u64(o + GLYPHS), mem.u64(o + GLYPHS + 8)
    if not first or not last or last <= first or last - first > 8 * 400 then return nil end
    local raw = {}
    local left, right = math.huge, -math.huge
    for g = first, last - 8, 8 do
        local glyph = mem.u64(g)
        if not glyph or glyph == 0 then return nil end
        local x, y, size = mem.u32(glyph + TEXT_X), mem.u32(glyph + TEXT_Y), mem.u32(glyph + GLYPH_SIZE)
        if not x or not y or not size or x >= 1920 or y >= 1080 or size == 0 or size > 200 then
            return nil
        end
        raw[#raw + 1] = { x, y, size }
        left, right = math.min(left, x), math.max(right, x + size)
    end
    local middle = (left + right) / 2
    local places = {}
    for _, r in ipairs(raw) do
        local size = r[3] * OPENING_WIDEN
        local x = middle + (r[1] - middle) * OPENING_WIDEN
        places[#places + 1] = { x / 1.5, (r[2] + OPENING_DOWN) / 1.5, size / 1.5, size / 1.5 }
    end
    return places
end

-- Whether a text object is up, whether that is the message window's, and where the text of one
-- that is not begins (1280x720 units).
local function window_shown()
    local shown, at = false, nil
    for i = 0, SLOT_COUNT - 1 do
        local o = mem.u64(base + SLOTS + i * 8)
        if o and o ~= 0 and mem.u64(o) == base + TEXT_VTABLE and mem.u8(o + TEXT_SHOWN) == 1 then
            local x, y = mem.u32(o + TEXT_X), mem.u32(o + TEXT_Y)
            if x == WINDOW_AT[1] and y == WINDOW_AT[2] then
                return true, true, nil
            end
            shown = true
            if x and y and x < 1920 and y < 1080 then
                at = { x / 1.5, y / 1.5, glyphs = glyph_places(o) }
            end
        end
    end
    return shown, false, at
end

---------------------------------------------------------------------------------------------
-- Pages

local speaker = nil   -- the name handed over for the next page
local pending = nil   -- the page last handed over, until it has stayed long enough
local page = nil      -- the page on screen: { text, glyphs }
local answers = nil   -- the choice: { list, last, emitted, glyphs }
local placed = {}     -- window -> its layout is up
local hidden_for = 0  -- frames the window has been away

local function place(window, glyphs)
    local in_box = window == "message" and not (page and page.at)
    reader.layout(window, { space = { reader.picture() }, box = in_box and box() or nil,
                            glyphs = glyphs })
    placed[window] = true
end

local function unplace(window)
    if placed[window] then reader.layout(window, nil) end
    placed[window] = false
end

reader.hook(base + AT_NAME, function(cpu)
    local name = mem.cstr(cpu.x0, 200) or ""
    speaker = name ~= "" and name or nil
end)

reader.hook(base + AT_PAGE, function(cpu)
    local raw = mem.cstr(cpu.x0, 4000)
    if not raw then return end
    pending = { raw = raw, speaker = speaker, since = reader.frame() }
    speaker = nil
end)

local function emit_page(p, in_window, at)
    unplace("message")
    page = nil
    local text, ruby, voice = decode(p.raw)
    if text:gsub("%s", "") == "" then return end
    reader.emit{
        text = text, speaker = p.speaker, ruby = ruby, window = "message",
        meta = voice and { voice = voice } or nil,
    }
    if in_window or at then
        page = { glyphs = cells_of(text, not in_window and at or nil, ruby), at = not in_window and at or nil }
        place("message", page.glyphs)
    end
end

---------------------------------------------------------------------------------------------
-- Choices

-- The answers stand in the middle of the picture, one under another, on cells as wide as the
-- message window's.
local CHOICE = { cx = 641, cy = 394, pitch = 67, h = 34 }

local function choice_cells(list)
    local k = scale()
    local glyphs = {}
    local n = #list
    for i, text in ipairs(list) do
        local len = utf8.len(text) or 0
        local x = CHOICE.cx - len * GRID.w / 2
        local y = CHOICE.cy + (i - 1 - (n - 1) / 2) * CHOICE.pitch - CHOICE.h / 2
        if i > 1 then glyphs[#glyphs + 1] = false end  -- the \n between answers
        for c = 0, len - 1 do
            glyphs[#glyphs + 1] = { (x + c * GRID.w) * k, y * k, GRID.w * k, CHOICE.h * k }
        end
    end
    return glyphs
end

reader.hook(base + AT_CHOICE, function(cpu)
    local raw = mem.cstr(cpu.x0, 1000)
    if not raw then return end
    local text = decode(raw)
    local now = reader.frame()
    if not answers or answers.emitted then
        answers = { list = {}, last = now }
    end
    answers.list[#answers.list + 1] = text
    answers.last = now
end)

---------------------------------------------------------------------------------------------

reader.on_frame(function(frame)
    local shown, in_window, at = window_shown()
    hidden_for = shown and 0 or hidden_for + 1
    if not shown and hidden_for < HIDDEN_FOR then
        return
    end
    if not shown then
        -- Nothing counts while the window is not up; what is placed is taken away.
        if pending then pending.since = frame end
        unplace("message")
        unplace("choice")
        return
    end
    local choosing = answers and not answers.emitted and frame - answers.last >= CHOICE_GATHER
    -- The game stops at a choice: the page under it is read then, however short its stay.
    if pending and (frame - pending.since >= STEADY or choosing) then
        local p = pending
        pending = nil
        if answers and answers.emitted then unplace("choice"); answers = nil end
        emit_page(p, in_window, at)
    end
    if choosing then
        reader.emit{ text = table.concat(answers.list, "\n"), channel = "choice", window = "choice" }
        answers.emitted = true
        answers.glyphs = choice_cells(answers.list)
    end
    -- Put back what a hidden window took away.
    if page and (in_window or page.at) and not placed.message then place("message", page.glyphs) end
    if answers and answers.emitted and not placed.choice then place("choice", answers.glyphs) end
end)
