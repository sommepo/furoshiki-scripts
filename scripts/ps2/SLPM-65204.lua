-- reader: no hooks
-- reader: title Phantom -PHANTOM OF INFERNO- (Phantom of Inferno)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-65204
-- reader: touch press
-- reader: buttons triangle square start up down circle cross
-- Touch controls: △ opens the menu (saving, loading, options), □ turns auto mode on and off, Up
-- opens the backlog, × runs through the text while it is held.
--
-- Phantom -PHANTOM OF INFERNO- (Nitroplus / Princess Soft, PS2, 2003), SLPM-65204.
-- Program 38E9C24C.
--
-- The game runs a compiled script. Every command is FF FF E8, a number and its arguments. Command
-- 12 is a message: a line number, then Shift-JIS text that begins with the speaker in ［ ］ and has
-- '#' at each row break. Command 13 is a choice. The interpreter keeps:
--   0x0029a2e4 u32  where the script is in memory
--   0x0029ff74 u16  how far it has been read; while a message or a choice is up, just past it
--   0x0026fdac u32  the work buffer. +0 is the message as it is drawn: a colour code of three
--                   bytes, then text in full-width characters with '@' or '/' at a row break, no
--                   speaker, and no 。 at its end. The answers of a choice are at +0xC0000, one
--                   every 0x800 bytes, and as they are drawn at +0xC0400, where the colour code of
--                   the answer under the cursor is "#77" and that of the others "#66".
--   0x0029a2f0 u16  how many characters were put in the window's queue, and
--   0x0029a2f4 u16  how many of them have been drawn: equal once the text is typed out
--   0x01ca9110      the queue, a ring of 256 entries of ten bytes, with the character's code at +2
--   0x0029a7a2 u16  bit 1 while the text window is on screen (L1 and R1 hide it
--                   while they are held)
--   0x002b0822 u16  0 while the backlog, the menu or a choice is up, 1 otherwise
--   0x00289d32 u8   1 while the picture is dimmed, behind a choice and behind the backlog
--   0x00281bd2 u8   1 while the menu's first row is drawn unlit, and
--   0x00281cc2 u8   1 while its second is: one of the two is 1 while the menu is up
--
-- The speaker is not drawn by the game: it is the name its script gives for the voice.
--
-- Not read: the title screen, the menu, the backlog, and words that are part of a picture or film.

local BUILD = "38E9C24C"
if reader.build_id ~= BUILD then
    error("this profile is for Phantom of Inferno SLPM-65204 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local SCRIPT = 0x0029a2e4
local OFFSET = 0x0029ff74
local WORK = 0x0026fdac
local QUEUED = 0x0029a2f0
local DRAWN = 0x0029a2f4
local QUEUE = 0x01ca9110
local QUEUE_SIZE = 256
local QUEUE_STRIDE = 10
local WINDOW = 0x0029a7a2
local NO_OVERLAY = 0x002b0822
local DIMMED = 0x00289d32
local MENU_FIRST = 0x00281bd2
local MENU_SECOND = 0x00281cc2

local ANSWERS = 0xc0400
local ANSWER_STRIDE = 0x800
local MAX_ANSWERS = 4
local LOOK_BACK = 512

local SPACE = { 640, 448 }

-- A character's cell. Measured from pictures of the game: see the notes.
-- Every row is centred.
local TOP, PITCH, ROW, HEIGHT = 306, 26, 28, 26
local PER_ROW = 21
local CHOICE_MIDDLE = 251 -- the answers are centred on this height
local SETTLED = 3 -- frames a line has stood still before it is reported

-- The characters of a drawn text, and each one's x and row. '@' and '/' begin a row, and so does
-- a row that is full. The rows are parts of one sentence and are joined.
local function parse(raw)
    local chars, cells, codes = {}, {}, {}
    local row, column, i = 0, 0, 1
    local widths = {}
    while i <= #raw do
        local byte = raw:byte(i)
        if (byte >= 0x81 and byte <= 0x9f) or (byte >= 0xe0 and byte <= 0xef) then
            if i == #raw then break end -- one byte of an older line stays behind the text
            if column == PER_ROW then row, column = row + 1, 0 end
            codes[#codes + 1] = raw:sub(i, i + 1)
            chars[#chars + 1] = text.sjis(codes[#codes]) or "?"
            cells[#cells + 1] = { column, row }
            column = column + 1
            widths[row] = column
            i = i + 2
        elseif byte == 0x23 then -- '#' and two digits: a colour
            i = i + 3
        else
            if byte == 0x40 or byte == 0x2f then row, column = row + 1, 0 end
            i = i + 1
        end
    end
    for _, cell in ipairs(cells) do
        cell[1] = SPACE[1] / 2 + (cell[1] - widths[cell[2]] / 2) * PITCH
    end
    return chars, cells, codes
end

local function place(cells, top, into)
    for _, cell in ipairs(cells) do
        into[#into + 1] = { cell[1], top + cell[2] * ROW, PITCH, HEIGHT }
    end
    return into
end

-- The name in ［ ］ is a note for the voice: Ｎ is the narrator, Ｍ at the end marks a thought, and
-- （ ） says who is really speaking or over what.
local function speaker_of(name)
    if not name then return nil end
    name = name:gsub("（.-）", ""):gsub("Ｍ$", "")
    if name == "" or name == "Ｎ" or name == "テロップ" then return nil end
    return name
end

-- The command the interpreter is at, the speaker when it is a message, how far the script has been
-- read, and the number of answers when it is a choice.
local function command()
    local base, offset = mem.u32(SCRIPT) or 0, mem.u16(OFFSET) or 0
    local size = math.min(offset, LOOK_BACK)
    if base == 0 or size < 6 then return nil end
    local raw = mem.read(base + offset - size, size)
    if not raw then return nil end
    local at, from = nil, 1
    while true do
        local found = raw:find("\xff\xff\xe8", from, true)
        if not found or found + 3 >= #raw then break end
        at, from = found, found + 1
    end
    if not at then return nil end
    local number = raw:byte(at + 3)
    local name
    if number == 0x12 then
        local from_, to = raw:find("^\x81\x6d.-\x81\x6e", at + 6)
        if from_ then name = text.sjis(raw:sub(from_ + 2, to - 2)) end
    end
    local count = number == 0x13 and raw:byte(at + 4) or 0
    return number, speaker_of(name), base + offset, count
end

local message -- { key, since, layout, shown }
local choice  -- { key, layout, shown, cursor }

local function hide_message()
    if message and message.shown then
        reader.layout("message", nil)
        message.shown = false
    end
end

local function drop_choice()
    if not choice then return end
    if choice.shown then reader.layout("choice", nil) end
    if reader.cursor then reader.cursor(nil) end
    choice = nil
end

-- Whether the queue's last characters are these. The work buffer is filled over some frames, with
-- the end of the line before it still there, and the queue only gets the finished line.
local function queued(codes)
    local last = mem.u16(QUEUED) or 0
    if last ~= mem.u16(DRAWN) then return false end -- still typed out
    local ring = mem.read(QUEUE, QUEUE_SIZE * QUEUE_STRIDE)
    if not ring or #codes > QUEUE_SIZE then return false end
    for i = 1, #codes do
        local at = ((last - #codes + i - 1) % QUEUE_SIZE) * QUEUE_STRIDE + 3
        -- a character is kept with its second byte first
        if ring:byte(at + 1) ~= codes[i]:byte(1) or ring:byte(at) ~= codes[i]:byte(2) then
            return false
        end
    end
    return true
end

local function read_message(frame, work, speaker, place_in_script)
    if not message or message.key ~= place_in_script then
        hide_message()
        message = { key = place_in_script, since = nil }
    end
    if not message.layout then
        local raw = mem.cstr(work, 512) or ""
        local chars, cells, codes = parse(raw)
        if #chars == 0 or not queued(codes) then
            message.since = nil
            return
        end
        message.since = message.since or frame
        if frame - message.since < SETTLED then return end
        message.layout = { space = SPACE, glyphs = place(cells, TOP, {}) }
        reader.emit{ text = table.concat(chars), speaker = speaker, window = "message",
                     id = place_in_script .. ":" .. text.hash(raw) }
    end
    if not message.shown then
        reader.layout("message", message.layout)
        message.shown = true
    end
end

local function read_choice(work, count)
    local answers, cells, raws = {}, {}, {}
    local cursor = -1
    for i = 0, count - 1 do
        local raw = mem.cstr(work + ANSWERS + i * ANSWER_STRIDE, 128) or ""
        if not raw:find("^#%d%d[\x81-\xef]") then return end
        if raw:sub(1, 3) == "#77" then cursor = i end
        raws[#raws + 1] = raw:sub(4)
        local chars, places = parse(raw)
        answers[#answers + 1] = table.concat(chars)
        if i > 0 then cells[#cells + 1] = false end
        place(places, CHOICE_MIDDLE + (i - count / 2) * ROW, cells)
    end
    local key = table.concat(raws, "\0")
    if not choice or choice.key ~= key then
        drop_choice()
        choice = { key = key, layout = { space = SPACE, glyphs = cells } }
        reader.emit{ text = table.concat(answers, "\n"), channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(key) }
    end
    if not choice.shown then
        reader.layout("choice", choice.layout)
        choice.shown = true
    end
    if choice.cursor ~= cursor then
        choice.cursor = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

reader.on_state_loaded(function()
    hide_message()
    message = nil
    drop_choice()
end)

reader.on_frame(function(frame)
    local window = ((mem.u16(WINDOW) or 0) & 2) ~= 0
    local overlay = (mem.u16(NO_OVERLAY) or 0) == 0
    local dimmed = (mem.u8(DIMMED) or 0) ~= 0
    local menu = (mem.u8(MENU_FIRST) or 0) ~= 0 or (mem.u8(MENU_SECOND) or 0) ~= 0
    local work = mem.u32(WORK) or 0
    local number, speaker, place_in_script, count
    if window and work ~= 0 then number, speaker, place_in_script, count = command() end

    if number == 0x13 and overlay and dimmed and not menu and count > 0 and count <= MAX_ANSWERS then
        hide_message()
        read_choice(work, count)
        return
    end
    if choice then
        if dimmed and (number == 0x13 or not number) then -- under the menu, or hidden with L1
            if choice.shown then reader.layout("choice", nil); choice.shown = false end
        else
            drop_choice()
        end
    end
    if number == 0x12 and not overlay then
        read_message(frame, work, speaker, place_in_script)
    else
        hide_message()
    end
end)
