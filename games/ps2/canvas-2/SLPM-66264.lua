-- reader: no hooks
-- reader: title Canvas2 ～虹色のスケッチ～ (Canvas 2 ~Niji-iro no Sketch~)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-66264 (DX Pack), disc version 1.03
-- reader: touch press
--
-- Canvas2 ～虹色のスケッチ～ (Kadokawa Shoten / F&C FC01, PS2, 2006), DX Pack, SLPM-66264.
-- Program 7341CBBF.
--
-- The scenario is in memory as 16-bit words: a character is its Shift-JIS code (so its two bytes
-- are swapped), a command a word from 0xFF00 up followed by its arguments, small numbers.
--   81F1 (‰)       a row break; it stands inside words too, so it only moves the next character
--   F007..F020     a small picture (a heart, a sweat drop) as wide as a character: left out
--   8197 x4 (＠)    the player's surname, 8196 x4 (＊) the first name, both from the name entry
--   FF01, FF6D     wait for a press: the end of a message
--
-- The game types a message character by character from the scenario (its place is at SCENARIO)
-- into MESSAGE, with the names filled in; the next free place there is at TYPED. The whole
-- message is what is typed and what the scenario still has before its next command, so a line is
-- reported whole while it is still being typed. A press puts TYPED back to the start.
-- The speaker's name is at NAME, ended by FFFF, all FFFF for narration.
--
-- Every character is 22 wide. The game goes on to the next row after 26 characters, with no
-- rule for stops, or at a row break. A row break right after a full row adds no second one.
--
-- A choice: COUNT answers, CURSOR the one lit from 0, the texts 64 bytes apart from ANSWERS.
-- The answers' bars are 34 apart and centred around a fixed height.
--
-- The game keeps its state in bits (flag()): the window is up (✕ hides it), the menu (START),
-- the backlog (L1), a choice is up, a story page is up.
--
-- Not read: the menus, the backlog, the name entry, the title screen, films.

local BUILD = "7341CBBF"
if reader.build_id ~= BUILD then
    error("this profile is for Canvas 2 SLPM-66264 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local MESSAGE = 0x003465e0
local MESSAGE_SIZE = 192
local TYPED = 0x0029fe34    -- pointer to the next free place in MESSAGE
local SCENARIO = 0x0029fe3c -- pointer to the next word of the scenario
local NAME = 0x003465c0
local NAME_SIZE = 24
local FIRST_NAME, SURNAME = 0x003468c0, 0x003468d0
local PLAYER_SIZE = 8

local CURSOR, COUNT = 0x0029fe2c, 0x0029fe30
local ANSWERS, ANSWER_SIZE, ANSWER_MAX = 0x003466a0, 64, 8

local FLAGS = 0x00343880
local WINDOW, MENU, STORY, CHOICE, BACKLOG = 53, 107, 1125, 1453, 1470

local SPACE = { 640, 448 }
local BOX = { 14, 340, 612, 96 }
local LEFT, TOP, SIZE = 24, 352, 22
local ROW_WIDTH = 572
local CHOICE_LEFT, CHOICE_MIDDLE, CHOICE_PITCH = 32, 158, 34

-- A message counts once it has been up this many frames (a skip runs through faster).
local SHOWN_FRAMES = 4

local function flag(n)
    return (mem.u8(FLAGS + (n >> 3)) >> (n & 7)) & 1 == 1
end

-- The words from the start of `raw` that are text; stops at a command or at the end mark.
local function words(raw, list)
    for i = 1, #raw - 1, 2 do
        local w = raw:byte(i) | raw:byte(i + 1) << 8
        if w < 0x8100 or w >= 0xff00 then break end
        list[#list + 1] = w
    end
    return list
end

local function plain(raw)
    local out = {}
    for _, w in ipairs(words(raw, {})) do
        if w < 0xf000 then out[#out + 1] = string.char(w >> 8, w & 0xff) end
    end
    return text.sjis(table.concat(out)) or ""
end

-- The text of `list` and its cells from (left, top), as the game breaks its rows.
local function lay_out(list, left, top)
    local out, cells = {}, {}
    local width, col, row = 0, 0, 0
    for _, w in ipairs(list) do
        if w == 0x81f1 then
            width, col, row = 0, 0, row + 1
        else
            width = width + SIZE
            if width > ROW_WIDTH then width, col, row = SIZE, 0, row + 1 end
            if w < 0xf000 then
                out[#out + 1] = text.sjis(string.char(w >> 8, w & 0xff)) or "？"
                cells[#cells + 1] = { left + col * SIZE, top + row * SIZE, SIZE, SIZE }
            end
            col = col + 1
        end
    end
    return table.concat(out), cells
end

-- The message as it will stand when it is typed out, and where the scenario ends it.
local function message()
    local typed = mem.u32(TYPED) - MESSAGE
    if typed <= 0 or typed > MESSAGE_SIZE then return nil end
    local list = words(mem.read(MESSAGE, MESSAGE_SIZE):sub(1, typed), {})
    if #list == 0 then return nil end
    local at = mem.u32(SCENARIO)
    if at < 0x100000 or at > 0x1fffe00 then return nil end
    local rest = words(mem.read(at, MESSAGE_SIZE), {})
    local i = 1
    while i <= #rest do
        local w = rest[i]
        if w == 0x8196 or w == 0x8197 then
            words(mem.read(w == 0x8196 and FIRST_NAME or SURNAME, PLAYER_SIZE), list)
            i = i + 4
        else
            list[#list + 1] = w
            i = i + 1
        end
    end
    return list, at + 2 * #rest
end

-- `choice_said` is the choice reported, `choice_placed` whether its places are out: they go
-- while a menu is over it and come back without a second report.
local choice_said, choice_placed, cursor_said

local function choice_hidden()
    if choice_placed then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_placed, cursor_said = false, nil
end

local function choice_gone()
    choice_hidden()
    choice_said = nil
end

local function choice()
    local count = mem.u16(COUNT)
    if count < 1 or count > ANSWER_MAX then return choice_gone() end
    local raw = mem.read(ANSWERS, count * ANSWER_SIZE)
    if raw ~= choice_said or not choice_placed then
        local texts, cells = {}, {}
        for i = 1, count do
            local list = words(raw:sub((i - 1) * ANSWER_SIZE + 1, i * ANSWER_SIZE), {})
            local s, places = lay_out(list, CHOICE_LEFT,
                                      CHOICE_MIDDLE + (i - 1) * CHOICE_PITCH - count * CHOICE_PITCH / 2)
            texts[i] = s
            if i > 1 then cells[#cells + 1] = false end
            for _, c in ipairs(places) do cells[#cells + 1] = c end
        end
        if raw ~= choice_said then
            choice_said = raw
            reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                         id = "choice:" .. text.hash(raw) }
        end
        reader.layout("choice", { space = SPACE, glyphs = cells })
        choice_placed = true
    end
    local cursor = mem.u16(CURSOR)
    if cursor >= count then cursor = -1 end
    if cursor ~= cursor_said then
        cursor_said = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

-- `reported` is the last message put out, by its end in the scenario; `placed` whether its
-- places are out too: they go while a menu is over it and come back without a second report.
-- `cells` are kept for a choice, under which the last message stays drawn.
local reported, pending, since, placed, cells

local function unplace()
    if placed then reader.layout("message", nil) end
    placed, pending = false, nil
end

local function place()
    reader.layout("message", { space = SPACE, box = BOX, glyphs = cells })
    placed = true
end

reader.on_state_loaded(function()
    reported, cells = nil, nil
    reader.layout("message", nil)
    unplace()
    choice_gone()
end)

reader.on_frame(function(frame)
    if flag(MENU) or flag(BACKLOG) then
        unplace()
        choice_hidden()
        return
    end
    if flag(CHOICE) then
        if cells and not placed then place() end
        choice()
        return
    end
    choice_gone()

    local story = flag(STORY)
    if not story and not flag(WINDOW) then return unplace() end
    local list, stop = message()
    if not list then return unplace() end
    if stop == reported and (placed or story) then return end
    if stop ~= pending then
        pending, since = stop, frame
        return
    end
    if stop ~= reported and frame - since < SHOWN_FRAMES then return end
    pending = nil
    local s, places = lay_out(list, LEFT, TOP)
    if stop ~= reported then
        reported = stop
        reader.emit{ text = s, speaker = plain(mem.read(NAME, NAME_SIZE)), window = "message",
                     id = text.hash(stop .. ":" .. s) }
    end
    if story then
        -- A story page is a picture with its text painted on it: no places are known.
        unplace()
        cells = nil
    else
        cells = places
        place()
    end
end)
