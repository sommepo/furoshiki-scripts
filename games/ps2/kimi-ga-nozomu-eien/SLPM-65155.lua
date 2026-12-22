-- reader: no hooks
-- reader: title 君が望む永遠 ～Rumbling hearts～ (Rumbling Hearts)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-65155, disc version 1.05
-- reader: touch press
-- reader: buttons start select up down circle cross
--
-- The game keeps a list of the messages it has shown, each a Shift-JIS string. A message too
-- long for the window goes on to another page, and the list then gets a new entry with what is
-- left of it. Every character on the screen, of a message or an answer, is a sprite with its
-- own place, in the order they were drawn. The menus, the message history and text that is
-- part of a picture are not read.

local BUILD = "C9F682E3"
if reader.build_id ~= BUILD then
    error("this profile is for SLPM-65155 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local ENTRY_COUNT = 0x2e2800   -- how many entries the list has; at 500 the oldest makes room
local ENTRY_MAX = 500
local ENTRIES, ENTRY_SIZE = 0x3efa00, 1032 -- the string is an entry's first 1024 bytes
local GLYPH_COUNT = 0x2e2838   -- the characters drawn since the window was last cleared
local GLYPHS, GLYPH_SIZE, GLYPH_MAX = 0x2ab950, 232, 81 -- x and y are two u16 at +12
local GLYPH_STATE = GLYPHS + 34 -- the first one's: 1 shown, 3 while the window is hidden
local MARKS, MARK_SIZE, MARK_MAX = 0x3ee0d8, 12, 12 -- in use: u8 at +1, which mark: u16 at +2
local WAITING = 1              -- the arrow at the end of a page; other marks are of the menus

-- The game's lists to pick from. The menus stack theirs on the story's, which is number 0.
local LIST_NUMBER = 0x4c7778
local ANSWERS, ANSWER_SIZE, ANSWER_MAX = 0x46d9b8, 1224, 50 -- always offered: u8 at +1, text at +3
local ANSWER_COUNT = 0x47c948  -- 0 while there is no choice
local ANSWER_CURSOR = 0x47c94a
local OFFERED = 0x3e69e8       -- a bit for each answer, 16 to a word
local PRESSED = 0x63e87c       -- the buttons pressed in this frame
local UP_DOWN = 0x5000         -- no answer is lit, and ○ picks none, until one of these

local CELL = 26
local SHOWN_FRAMES = 3         -- a page or a choice gone sooner than this is not read

-- The arrow is up, and whether any other mark is (a menu, the message history, a notice).
local function marks()
    local raw = mem.read(MARKS, MARK_SIZE * MARK_MAX) or ""
    local arrow, other = false, false
    for at = 1, #raw - MARK_SIZE + 1, MARK_SIZE do
        local _, used, which = string.unpack("<BBH", raw, at)
        if used ~= 0 then
            if which == WAITING then arrow = true else other = true end
        end
    end
    return arrow, other
end

-- The place of the character drawn as number `index` (from 0).
local function cell(index)
    if index >= GLYPH_MAX then return false end
    local x, y = string.unpack("<HH", mem.read(GLYPHS + index * GLYPH_SIZE + 12, 4))
    return { x, y, CELL, CELL }
end

-- A message's characters without its codes: \w is a pause, \p the end, \n a new row.
local function characters(raw)
    local out = {}
    local plain = text.sjis(raw):gsub("\\n", "\n"):gsub("\\%a", "")
    for _, code in utf8.codes(plain) do out[#out + 1] = utf8.char(code) end
    return out
end

local entry            -- the entry last reported: id, raw, speaker, drawn, cut, gone
local visible, since = false, nil
local turn = 0         -- tells apart equal messages in a row once the list is full

local function message(frame, arrow, drawn)
    if entry and drawn < entry.drawn then entry.gone = true end
    if not arrow then
        if visible then reader.layout("message", nil) end
        visible, since = false, nil
        return
    end
    since = since or frame
    if visible or frame - since < SHOWN_FRAMES then return end

    local count = mem.u32(ENTRY_COUNT) or 0
    if count < 1 or count > ENTRY_MAX or drawn < 1 or drawn > GLYPH_MAX then return end
    local raw = (mem.read(ENTRIES + (count - 1) * ENTRY_SIZE, 1024) or ""):match("^[^%z]*")
    if raw == "" then return end

    -- The speaker stands before the words in 【】. A page that goes on with the message before
    -- it has no name of its own.
    local chars = characters(raw)
    local name = raw:match("^\x81\x79(.-)\x81\x7a")
    local speaker = name and text.sjis(name)
    local before = speaker and utf8.len(speaker) + 2 or 0
    if not speaker and entry and entry.cut and #raw < #entry.raw and entry.raw:sub(-#raw) == raw then
        speaker = entry.speaker
    end

    local out, cells, at = {}, {}, 0
    for _, c in ipairs(chars) do
        if c == "\n" then
            out[#out + 1], cells[#cells + 1] = c, false
        elseif at == drawn then
            break
        else
            if at >= before then out[#out + 1], cells[#cells + 1] = c, cell(at) end
            at = at + 1
        end
    end
    local cut = before + #out < #chars
    while out[#out] == "\n" do out[#out], cells[#cells] = nil, nil end
    if #out == 0 then return end

    local again = entry and entry.raw == raw and entry.count == count
    if not again or (entry.gone and count == ENTRY_MAX) then
        if again then turn = turn + 1 end
        entry = { id = count .. ":" .. turn .. ":" .. text.hash(raw), count = count, raw = raw,
                  speaker = speaker, cut = cut }
        reader.emit{ text = table.concat(out), speaker = speaker, window = "message", id = entry.id }
    end
    entry.drawn, entry.gone = drawn, false
    reader.layout("message", { space = { 640, 448 }, glyphs = cells })
    visible = true
end

local choice           -- the choice on the screen: its answers' numbers, and their cells
local choice_visible = false
local choice_since, choice_drawn
local lit = false      -- a direction has been pressed since the choice came up
local cursor

local function report_cursor(at)
    if at == cursor then return end
    cursor = at
    if reader.cursor then reader.cursor(at) end
end

local function choices(frame, covered, drawn)
    local count = mem.u16(ANSWER_COUNT) or 0
    if count < 1 then
        lit = false
    elseif not covered and (mem.u32(PRESSED) or 0) & UP_DOWN ~= 0 then
        lit = true
    end
    if count < 1 then choice = nil end
    if covered or count < 1 or count > ANSWER_MAX or mem.u8(LIST_NUMBER) ~= 0 then
        if choice_visible then reader.layout("choice", nil) end
        choice_visible, choice_since, choice_drawn = false, nil, nil
        return report_cursor(nil)
    end
    if not choice then
        -- The answers are drawn one after another.
        if drawn ~= choice_drawn then choice_since, choice_drawn = frame, drawn end
        if drawn < 1 or frame - choice_since < SHOWN_FRAMES then return end
        local rows, cells, numbers, at = {}, {}, {}, 0
        -- A number and a full stop stand before each answer.
        for number = 0, count - 1 do
            local raw = mem.read(ANSWERS + number * ANSWER_SIZE, 256) or ""
            local offered = (mem.u16(OFFERED + number // 16 * 4) or 0) >> (number % 16) & 1 == 1
            local chars = characters(raw:match("^...([^%z]*)") or "")
            if #chars > 0 and (offered or raw:byte(2) ~= 0) then
                if #rows > 0 then cells[#cells + 1] = false end
                at = at + 2
                for _ = 1, #chars do
                    cells[#cells + 1] = at < drawn and cell(at)
                    at = at + 1
                end
                rows[#rows + 1], numbers[#numbers + 1] = table.concat(chars), number
            end
        end
        if #rows == 0 then return end
        choice = { numbers = numbers, cells = cells }
        local body = table.concat(rows, "\n")
        reader.emit{ text = body, channel = "choice", window = "choice", id = "choice:" .. text.hash(body) }
    end
    if not choice_visible then
        reader.layout("choice", { space = { 640, 448 }, glyphs = choice.cells })
        choice_visible = true
    end
    local number, on = mem.u16(ANSWER_CURSOR), -1
    for row, each in ipairs(choice.numbers) do
        if lit and each == number then on = row - 1 end
    end
    report_cursor(on)
end

local loaded = false
reader.on_state_loaded(function() loaded = true end)

-- What was on the screen before a state was loaded is taken back.
local function start_again()
    loaded = false
    reader.layout("message", nil)
    reader.layout("choice", nil)
    entry, since, visible = nil, nil, false
    choice, choice_visible, choice_since, choice_drawn = nil, false, nil, nil
    -- The first answer may be lit in a loaded state; the next direction pressed tells.
    lit = (mem.u16(ANSWER_CURSOR) or 0) ~= 0
    cursor = false
    report_cursor(nil)
end

reader.on_frame(function(frame)
    if loaded then start_again() end
    local arrow, other = marks()
    local drawn = mem.u32(GLYPH_COUNT) or 0
    message(frame, arrow, drawn)
    choices(frame, arrow or other or mem.u8(GLYPH_STATE) ~= 1, drawn)
end)
