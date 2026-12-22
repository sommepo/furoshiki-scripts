-- reader: no hooks
-- reader: title ef - a fairy tale of the two.
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-55241, disc version 1.03
-- reader: touch press
--
-- ef - a fairy tale of the two. (COMFORT / minori, PS2), SLPM-55241. Program E25788A9.
--
-- The message is at MESSAGE in Shift-JIS, whole from the moment its first character is typed,
-- and its number in the scenario at NUMBER. Its codes:
--   %n         a row break; it stands inside words too, so it is left out
--   %x02 %x01  the characters between them are drawn at double width: a long dash, which
--              the scenario writes as one ―. It is reported as ――
--   %w %h      the size of the characters after it, with two digits
-- The speaker is at NAME in 【】, padded with wide spaces; its first byte is 0 for narration.
--
-- Everything drawn is a list of sprites, one for each character, so the places are read and not
-- worked out. A sprite: +0 its flags (bit 1 of the first one's: the whole list is hidden), +4 x,
-- y, width and height (16 bits each), +12 the colour, its alpha last, +20 a pointer to the
-- character's entry in the font's cache, which begins with its Shift-JIS code, +24 the next
-- sprite. In the first sprite +20 points to a record of the list, with that pointer at +32.
--
-- WINDOW points to the message's first sprite. In the scenes drawn like a film (black bars, the
-- text in the lower one) the game leaves the voiced lines out of the picture: their sprites
-- have an alpha of 0. These lines are reported without places.
--
-- ANSWERS has a pointer to the first sprite of each answer, 0 after the last and once an answer
-- is picked. COUNT and CURSOR are on the stack of the scenario's interpreter, where the choice
-- keeps them: the cursor is -1 until the d-pad puts it on an answer. A menu over the choice
-- hides it and writes other things there.
--
-- Not read: the menus, the backlog, the game's questions (yes or no), the title screen, films.

local BUILD = "E25788A9"
if reader.build_id ~= BUILD then
    error("this profile is for ef SLPM-55241 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local NUMBER = 0x00a10584
local MESSAGE, MESSAGE_SIZE = 0x00a10588, 256
local NAME, NAME_SIZE = 0x00a10770, 32
local WINDOW = 0x00a104c0
local ANSWERS, ANSWER_MAX = 0x00a6ab40, 8
local COUNT, CURSOR = 0x01ce3eac, 0x01ce3ebc

local SPACE = { 640, 448 }
local SPRITE_MAX = 128
-- A text counts once it has been up this many frames: the game's skip shows most lines for 2 and
-- some for up to 11.
local SHOWN_FRAMES = 12

local function inside(at) return at >= 0x100000 and at < 0x1fffff0 end

local function hidden(first) return mem.u32(first) & 2 ~= 0 end

-- The characters of a message, each with whether it is drawn at double width.
local function characters(raw)
    local list, wide, i = {}, false, 1
    while i <= #raw do
        local b = raw:byte(i)
        if b == 0x25 then
            local code = raw:sub(i + 1, i + 1)
            if code == "x" then wide = raw:sub(i + 2, i + 3) == "02" end
            i = i + (code == "n" and 2 or 4)
        else
            local size = (b >= 0x81 and b <= 0x9f or b >= 0xe0) and 2 or 1
            list[#list + 1] = { text = text.sjis(raw:sub(i, i + size - 1)) or "？", wide = wide }
            i = i + size
        end
    end
    return list
end

-- The sprites from `at` on: the cell of each, its colour's alpha and its font entry.
local function sprites(at)
    local list = {}
    while inside(at) and #list < SPRITE_MAX do
        local x, y, w, h, colour, _, font, following = string.unpack("<i2i2i2i2I4I4I4I4", mem.read(at + 4, 24))
        list[#list + 1] = { cell = { x, y, w, h }, alpha = colour >> 24, font = font }
        at = following
    end
    return list
end

-- An answer is nowhere as a string: its characters are those of its sprites.
local function answer(first)
    local out, cells = {}, {}
    for i, s in ipairs(sprites(first)) do
        local font = i == 1 and inside(s.font) and mem.u32(s.font + 32) or s.font
        local code = inside(font) and mem.u16(font) or 0
        out[i] = text.sjis(string.char(code >> 8, code & 0xff)) or "？"
        cells[i] = s.cell
    end
    return table.concat(out), cells
end

-- `choice_said` is the choice reported, `choice_placed` whether its places are out: they go
-- while a menu is over it and come back without a second report.
local choice_said, choice_placed, choice_seen, choice_since, cursor_said

local function choice_hidden()
    if choice_placed then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_placed, choice_seen, cursor_said = false, nil, nil
end

local function choice(frame)
    local firsts = {}
    for i = 0, ANSWER_MAX - 1 do
        local first = mem.u32(ANSWERS + 4 * i)
        if not inside(first) then break end
        firsts[#firsts + 1] = first
    end
    if #firsts == 0 then
        choice_hidden()
        choice_said = nil
        return
    end
    if hidden(firsts[1]) then return choice_hidden() end
    if #firsts ~= choice_seen then choice_seen, choice_since = #firsts, frame end
    if not choice_placed then
        if frame - choice_since < SHOWN_FRAMES then return end
        local texts, cells = {}, {}
        for i, first in ipairs(firsts) do
            local s, places = answer(first)
            texts[i] = s
            if i > 1 then cells[#cells + 1] = false end
            for _, c in ipairs(places) do cells[#cells + 1] = c end
        end
        local body = table.concat(texts, "\n")
        if body ~= choice_said then
            choice_said = body
            reader.emit{ text = body, channel = "choice", window = "choice",
                         id = "choice:" .. text.hash(body) }
        end
        reader.layout("choice", { space = SPACE, glyphs = cells })
        choice_placed = true
    end
    local cursor = mem.u32(COUNT) == #firsts and mem.u32(CURSOR) or #firsts
    if cursor >= #firsts then cursor = -1 end
    if cursor ~= cursor_said then
        cursor_said = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

-- `reported` is the last message put out; `up` whether it has been dealt with since it last came
-- into view. It goes while a menu or the backlog is over it and comes back without a second report.
local reported, pending, since, up

local function message_hidden()
    if up then reader.layout("message", nil) end
    up, pending = false, nil
end

-- True once the message on the screen is reported.
local function message(frame)
    local first = mem.u32(WINDOW)
    if not inside(first) or hidden(first) then
        message_hidden()
        return false
    end
    local raw = mem.read(MESSAGE, MESSAGE_SIZE):match("^[^%z]*")
    local key = mem.u32(NUMBER) .. ":" .. raw
    if up and key == reported then return true end
    if key ~= pending then
        message_hidden()
        pending, since = key, frame
        return false
    end
    if frame - since < SHOWN_FRAMES then return false end

    local list, drawn = characters(raw), sprites(first)
    if #list == 0 or #list ~= #drawn then return false end
    local out, cells = {}, {}
    for i, c in ipairs(list) do
        out[i] = c.text
        local x, y, w, h = table.unpack(drawn[i].cell)
        if c.wide then
            out[i] = c.text .. c.text
            w = w // 2
            cells[#cells + 1] = { x, y, w, h }
            x = x + w
        end
        cells[#cells + 1] = { x, y, w, h }
    end
    if key ~= reported then
        reported = key
        local name = text.sjis(mem.read(NAME, NAME_SIZE):match("^[^%z]*")) or ""
        reader.emit{ text = table.concat(out), window = "message", id = text.hash(key),
                     speaker = name:gsub("【", ""):gsub("】", ""):gsub("　", "") }
    end
    if drawn[1].alpha > 0 then reader.layout("message", { space = SPACE, glyphs = cells }) end
    up = true
    return true
end

reader.on_state_loaded(function()
    reader.layout("message", nil)
    reader.layout("choice", nil)
    if reader.cursor then reader.cursor(nil) end
    reported, pending, up = nil, nil, false
    choice_said, choice_placed, choice_seen, cursor_said = nil, false, nil, nil
end)

reader.on_frame(function(frame)
    -- An answer list stays under a menu that hides the message too, so it is looked at each frame,
    -- but a choice is reported only after the message above it.
    if message(frame) or choice_placed then choice(frame) end
end)
