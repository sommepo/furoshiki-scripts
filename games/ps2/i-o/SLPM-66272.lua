-- reader: no hooks
-- reader: title I/O
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-66272, disc version 1.02
-- reader: touch press
--
-- I/O (Regista, PS2, 2006), SLPM-66272, disc version 1.02. Program 88ADAF64.
--
-- The scenario is plain Shift-JIS with commands that begin with `%`. When a message begins the
-- game copies it, without its closing %K%P, into a buffer at a fixed place (MESSAGE), ended by a
-- zero. The buffer is empty while no message window is up (films, scene changes) and also while a
-- choice is up, though the message under the choice is still drawn. The whole message is in the
-- buffer from the moment it starts to type out. In it:
--   %N              a line break of the scenario's own
--   %TSnnn ... %TE  a term of the game's glossary (nnn its number): the text between is read
--   %Cxxxx, %ASnn, %AE, %WSnnn, %WE, %LC, %LR  colour, animation, alignment: left out
--   %FS ... %FE     text drawn over the whole screen (the opening's epigraphs)
-- A speaker's name stands in front of the opening 「 (the game draws it in a tab of its own
-- above the window): ？？「――――！」, 浩介「……」.
--
-- The game lays a message out into a table of the characters it draws (LAYOUT): the box's
-- corner, the number of characters and an entry of 52 bytes for each, with its x from the corner
-- and its glyph's bearing and width. The font is proportional and the game breaks rows itself
-- (about 23 characters, never before a stop), so the cells are taken from that table. A row has
-- no number there: a new row begins where x goes back. Rows are 26 apart (measured). A speaker's
-- name is drawn first, in its tab, and is skipped.
--
-- A choice is an object at CHOICE: +0 a byte that is 1 while it is up, +2 the answer lit from 0
-- (0xFF until the d-pad first lights one; ○ picks nothing before), +3 the number of answers. The
-- answers are Shift-JIS, 64 bytes apart from ANSWERS; each has an object of its own
-- (ANSWER_OBJECT) with the x of each of its characters. Where the answers' boxes stand was
-- measured in pictures with two and four answers.
--
-- COVERED tells that the text cannot be seen: +0 is 1 while the window is hidden (×, also under
-- the system menu), +1 is 1 while the system menu (□) or the backlog (△) is open. The message and
-- the choice stay as they are in memory meanwhile.
--
-- Not read: the menus, the backlog, the glossary. The epigraphs are reported without places.

local BUILD = "88ADAF64"
if reader.build_id ~= BUILD then
    error("this profile is for I/O SLPM-66272 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local MESSAGE = 0x00ed0608
local MESSAGE_SIZE = 512
local COVERED = 0x00ed0590
local CHOICE = 0x00f42550
local ANSWERS = 0x00f427e4
local ANSWER_SIZE = 64
local ANSWER_MAX = 8
local ANSWER_OBJECT = 0x00f42b64 -- each answer's object: +0x1c its length, +0x24 x offsets (s32)
local ANSWER_OBJECT_SIZE = 0x240

-- Where a choice's answers stand (measured with two and four answers): the boxes step right by
-- CHOICE_STEP / count from the first, their rows CHOICE_PITCH apart around CHOICE_MIDDLE; the
-- lit answer moves CHOICE_LIT to the left.
local CHOICE_LEFT, CHOICE_STEP, CHOICE_LIT = 89.2, 98, 34
local CHOICE_MIDDLE, CHOICE_PITCH = 146.1, 64.2

local LAYOUT = 0x00f06390   -- the table of the message's characters as drawn
local ENTRY = 0x34
local CHARS_MAX = 256

local SPACE = { 640, 448 }
local BOX = { 20, 336, 600, 104 }
-- The grid used when the table does not match the text (never met): 23 characters to a row.
local LEFT, TOP = 34, 344
local PITCH, ROW_PITCH, HEIGHT = 24, 26, 24
local ROW_CELLS = 23

-- A message counts once it has stayed this many frames (a skip runs through faster).
local SHOWN_FRAMES = 4

local CHAR = "^[\1-\127\194-\244][\128-\191]*"

-- The table of characters drawn: at LAYOUT the box's corner (x, y), at LAYOUT + 0x30 how many
-- characters the message has, from LAYOUT + 0x68 an entry of 52 bytes for each: +0x10 1 while
-- in use, +0x18 its x from the box's corner (s32), +0x20 the glyph's left bearing and +0x21 its
-- width (bytes). A row has no number: a new one begins where x goes back.
local function drawn()
    local count = mem.u32(LAYOUT + 0x30)
    if not count or count < 1 or count > CHARS_MAX then return nil end
    local x0, y0 = mem.u32(LAYOUT), mem.u32(LAYOUT + 4)
    if not x0 or x0 > 640 or not y0 or y0 > 448 then return nil end
    local list = {}
    for i = 1, count do
        local e = LAYOUT + 0x68 + (i - 1) * ENTRY
        if mem.u32(e + 0x10) ~= 1 then return nil end
        local x = mem.u32(e + 0x18)
        if x >= 0x80000000 then x = x - 0x100000000 end
        list[i] = { x = x0 + x, bearing = mem.u8(e + 0x20), width = mem.u8(e + 0x21) }
    end
    return list, y0
end

-- The commands met in the scenario; anything else after a % is text.
local TWO = { TE = true, AE = true, WE = true, LC = true, LR = true, FS = true, FE = true }
local ONE = { N = true, K = true, P = true, O = true }

local function command(s, at)
    local c = s:match("^%%TS%d%d%d", at) or s:match("^%%C%x%x%x%x", at)
        or s:match("^%%AS%d%d", at) or s:match("^%%WS%d%d%d", at)
    if c then return c end
    local two = s:sub(at + 1, at + 2)
    if TWO[two] then return "%" .. two end
    local one = s:sub(at + 1, at + 1)
    if ONE[one] then return "%" .. one end
    return nil
end

-- The message's text and its cells; `full` when it is drawn over the whole screen. The cells
-- are the game's own when its table has as many characters as the text (after the `skip`
-- characters of the speaker's name, which the game draws first, in its tab), else a grid.
local function parse(s, skip)
    local b = reader.builder()
    local chars, breaks = {}, {}
    local full = false
    local newlines = 0
    local at = 1
    while at <= #s do
        if s:sub(at, at) == "%" then
            local cmd = command(s, at)
            if cmd then
                if cmd == "%N" then
                    newlines = newlines + 1
                elseif cmd == "%FS" then
                    full = true
                end
                at = at + #cmd
            else
                chars[#chars + 1] = "%"; breaks[#breaks + 1] = newlines; newlines = 0
                at = at + 1
            end
        else
            local ch = s:match(CHAR, at)
            chars[#chars + 1] = ch; breaks[#breaks + 1] = newlines; newlines = 0
            at = at + #ch
        end
    end

    local cells = {}
    local list, top = drawn()
    if list and skip > 0 and #list == #chars + skip then
        for _ = 1, skip do table.remove(list, 1) end
    end
    if list and #list == #chars then
        local row = 0
        for i, c in ipairs(list) do
            if breaks[i] > 0 and i > 1 then
                row = row + breaks[i]
            elseif i > 1 and c.x < list[i - 1].x then
                row = row + 1
            end
            -- A cell reaches to the next character on its row, the last one its glyph's width.
            local nx = list[i + 1] and list[i + 1].x
            local w = (nx and nx > c.x and (breaks[i + 1] or 0) == 0) and nx - c.x
                or c.width + 2 * c.bearing
            cells[i] = { c.x, top + row * ROW_PITCH, math.max(w, 8), HEIGHT }
        end
    else
        local col, row = 0, 0
        for i = 1, #chars do
            if breaks[i] > 0 and i > 1 then col, row = 0, row + breaks[i] end
            if col >= ROW_CELLS then col, row = 0, row + 1 end
            cells[i] = { LEFT + col * PITCH, TOP + row * ROW_PITCH, PITCH, HEIGHT }
            col = col + 1
        end
    end
    -- A %N is a line break of the text (the game's own breaks are not): a cell of its own, false.
    local glyphs = {}
    for i, ch in ipairs(chars) do
        if i > 1 then
            for _ = 1, breaks[i] do b:add("\n"); glyphs[#glyphs + 1] = false end
        end
        b:add(ch)
        glyphs[#glyphs + 1] = cells[i]
    end
    return b, glyphs, full
end

-- A short name with no stop in it before 「, 『 or （, when the message ends with the closing
-- bracket, is the speaker.
local CLOSE = { ["「"] = "」", ["『"] = "』", ["（"] = "）" }

local function speaker_of(s)
    local first, open
    for o in pairs(CLOSE) do
        local i = s:find(o, 1, true)
        if i and (not first or i < first) then first, open = i, o end
    end
    if not first or first == 1 then return nil, s end
    local name, body = s:sub(1, first - 1), s:sub(first)
    if name:find("%", 1, true) or name:find("。", 1, true) or name:find("、", 1, true)
        or text.len(name) > 10 or body:sub(-#CLOSE[open]) ~= CLOSE[open] then
        return nil, s
    end
    return name, body
end

local choice_said, cursor_said

local function choice_gone()
    if choice_said then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_said, cursor_said = nil, nil
end

local function choice()
    if mem.u8(CHOICE) ~= 1 then return choice_gone() end
    local count = mem.u8(CHOICE + 3)
    if count < 1 or count > ANSWER_MAX then return choice_gone() end
    local cursor = mem.u8(CHOICE + 2)
    if cursor >= count then cursor = -1 end
    local answers = {}
    for i = 1, count do
        answers[i] = mem.cstr(ANSWERS + (i - 1) * ANSWER_SIZE, ANSWER_SIZE) or ""
    end
    local key = table.concat(answers, "\0")
    if key ~= choice_said or cursor ~= cursor_said then
        local texts, cells = {}, {}
        for i, raw in ipairs(answers) do
            local s = text.sjis(raw) or ""
            local chars = {}
            for ch in s:gmatch("[\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
            -- The answer's own x offsets, when its object holds as many as the answer has.
            local o = ANSWER_OBJECT + (i - 1) * ANSWER_OBJECT_SIZE
            local xs
            if mem.u32(o + 0x1c) == #chars and #chars <= 64 then
                xs = {}
                for k = 1, #chars do
                    local x = mem.u32(o + 0x24 + (k - 1) * 4)
                    if x >= 0x80000000 then x = x - 0x100000000 end
                    xs[k] = x
                end
            end
            local left = CHOICE_LEFT + (i - 1) * CHOICE_STEP / count - (cursor == i - 1 and CHOICE_LIT or 0)
            local top = CHOICE_MIDDLE + (i - 1 - (count - 1) / 2) * CHOICE_PITCH
            if i > 1 then cells[#cells + 1] = false end
            for k = 1, #chars do
                local x = xs and left + xs[k] or left + (k - 1) * 24
                local w = xs and xs[k + 1] and xs[k + 1] > xs[k] and xs[k + 1] - xs[k] or 24
                cells[#cells + 1] = { x, top, w, HEIGHT }
            end
            texts[#texts + 1] = s
        end
        if key ~= choice_said then
            reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                         id = "choice:" .. text.hash(key) }
        end
        choice_said = key
        reader.layout("choice", { space = SPACE, glyphs = cells })
    end
    if cursor ~= cursor_said then
        cursor_said = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

-- The buffer is emptied a few frames before a choice comes up; the message under the choice
-- stays drawn, so an empty buffer withdraws the message only after this many frames.
local EMPTY_FRAMES = 30

local reported, pending, since, empty_since
local message_layout -- the layout of the message shown, to give it again after a menu
local hidden = false

local function withdraw()
    if reported then reader.layout("message", nil) end
    reported, pending, message_layout = nil, nil, nil
end

reader.on_state_loaded(function()
    reported, pending, since, empty_since = nil, nil, nil, nil
    message_layout, hidden = nil, false
    reader.layout("message", nil)
    choice_gone()
end)

-- Takes the places of the text away while it cannot be seen, and gives them back afterwards
-- without a new report. The choice's come back from choice(), as its cursor is said anew.
local function covered()
    if (mem.u16(COVERED) or 0) ~= 0 then
        if not hidden then
            hidden = true
            if message_layout then reader.layout("message", nil) end
            if choice_said then reader.layout("choice", nil) end
            if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
            cursor_said = nil
        end
        pending, empty_since = nil, nil
        return true
    end
    if hidden then
        hidden = false
        if message_layout then reader.layout("message", message_layout) end
    end
    return false
end

reader.on_frame(function(frame)
    if covered() then return end
    local raw = mem.cstr(MESSAGE, MESSAGE_SIZE) or ""
    if raw == "" then
        pending = nil
        if mem.u8(CHOICE) == 1 then
            empty_since = nil
        elseif not empty_since then
            empty_since = frame
        elseif frame - empty_since >= EMPTY_FRAMES then
            withdraw()
        end
        choice()
        return
    end
    empty_since = nil
    if raw == reported then
        pending = nil
    elseif raw ~= pending then
        pending, since = raw, frame
    elseif frame - since >= SHOWN_FRAMES then
        pending = nil
        reported = raw
        local s = text.sjis(raw) or ""
        local name, body = speaker_of(s)
        local b, cells, full = parse(body, name and text.len(name) or 0)
        reader.emit{ text = b:text(), speaker = name or "", window = "message", id = text.hash(raw) }
        message_layout = not full and { space = SPACE, box = BOX, glyphs = cells } or nil
        reader.layout("message", message_layout)
    end
    choice()
end)
