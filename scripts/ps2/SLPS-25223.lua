-- reader: no hooks
-- reader: title Canvas ～セピア色のモチーフ～ (Canvas ~Sepia-iro no Motif~)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPS-25223, disc version 1.02
-- reader: touch press
--
-- Canvas ～セピア色のモチーフ～ (Cocktail Soft / NEC Interchannel, PS2, 2003), SLPS-25223.
-- Program 476050AA.
--
-- The scenario is Shift-JIS. When a line begins, the game copies it to MESSAGE with the
-- player's name filled in and "$n" put where a row is full (22 characters, no rule for stops,
-- so it stands inside words too: rows are joined). REQUEST is not 0 until the line has been
-- given to the window. STORY points to the state of the scenario, which has the number of the
-- scene and the address of the line shown: two lines alike are told apart by them, and a line
-- has the same id when the player pages back to it. A spoken line begins with 【the speaker】.
--
-- Every character is 24 wide, a row 28 high.
--
-- The font has no kanji of Shift-JIS's second level at their own places. The few the story
-- needs are drawn at the codes from 989F to 98E6, in an order of the game's own: the file
-- SLPS-25223.charset beside this one says which code is which character (reader.data("charset"),
-- a line each: the code, a space, the character). Without the file they are read as 〓.
-- 98DD to 98E5 are small pictures (hearts, drops of sweat): left out, their room kept.
--
-- A choice: CHOICE is 1 while it is up, COUNT answers of 50 bytes each from ANSWERS, CURSOR
-- the lit one from 0. At most eight are in the window, from the one numbered FIRST.
--
-- The window is drawn while WINDOW is 1 (0 in the backlog and between scenes) and HIDDEN is 0.
--
-- Not read: the menus, the backlog, the help, the name entry, the title screen, films.

local BUILD = "476050AA"
if reader.build_id ~= BUILD then
    error("this profile is for Canvas SLPS-25223 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local REQUEST, MESSAGE, MESSAGE_SIZE = 0x001c8f08, 0x001c8f0c, 256
local STORY, SCENE_AT, LINE_AT = 0x001c8ff4, 0x6e5cc, 0x6e5dc
local WINDOW, HIDDEN = 0x001c92c8, 0x001b9480
-- The help (triangle), the notice about printing (SELECT), the system menu (START), its pages.
local OVERLAYS = { 0x001b953c, 0x001bae3c, 0x001ac858, 0x0024dbe0 }

local CHOICE, CURSOR, FIRST = 0x001c7c00, 0x001c7c14, 0x001c7c24
local COUNT, ANSWERS, ANSWER_SIZE = 0x001c7cc0, 0x001c7cc4, 50
local COUNT_MAX, ROWS_MAX = 16, 8

local SPACE = { 640, 448 }
local BOX = { 30, 340, 580, 96 }
local LEFT, TOP, SIZE, PITCH = 44, 348, 24, 28
local CHOICE_BOTTOM = 312

-- A message counts once it has been up this many frames (a skip runs through faster).
local SHOWN_FRAMES = 4

local FONT_FIRST, FONT_LAST = 0x989f, 0x9ffc
local PICTURE_FIRST, PICTURE_LAST = 0x98dd, 0x98e5
local FONT = {}
for code, character in (reader.data("charset") or ""):gmatch("(%x%x%x%x) ([^\r\n]+)") do
    FONT[tonumber(code, 16)] = character
end

-- The character of a two-byte code, nil for a small picture.
local function character(code)
    if code >= PICTURE_FIRST and code <= PICTURE_LAST then return nil end
    if code >= FONT_FIRST and code <= FONT_LAST or code >= 0xe000 then return FONT[code] or "〓" end
    return text.sjis(string.char(code >> 8, code & 0xff)) or "？"
end

local function cstr(raw)
    return raw:match("^[^\0]*")
end

-- The text of `raw` and its cells from (left, top), its rows joined.
local function lay_out(raw, left, top)
    local out, cells = {}, {}
    local x, y, i = left, top, 1
    while i <= #raw do
        local b = raw:byte(i)
        if b == 0x24 then
            if raw:byte(i + 1) == 0x6e then x, y = left, y + PITCH end
            i = i + 2
        else
            local two = (b >= 0x81 and b <= 0x9f) or b >= 0xe0
            local width = two and SIZE or SIZE // 2
            local c
            if two then c = character(b << 8 | (raw:byte(i + 1) or 0)) else c = string.char(b) end
            if c then
                out[#out + 1] = c
                cells[#cells + 1] = { x, y, width, SIZE }
            end
            x = x + width
            i = i + (two and 2 or 1)
        end
    end
    return out, cells
end

-- A line's speaker (nil for narration), its text and the text's cells.
local function message(raw)
    local out, cells = lay_out(raw, LEFT, TOP)
    if out[1] == "【" then
        for i = 2, #out - 1 do
            if out[i] == "】" then
                return table.concat(out, "", 2, i - 1), table.concat(out, "", i + 1),
                       table.move(cells, i + 1, #cells, 1, {})
            end
        end
    end
    return nil, table.concat(out), cells
end

-- `reported` is the last message put out; `placed` whether its places are out too: they go
-- while a menu is over it and come back without a second report.
local reported, pending, since, placed, cells
-- The same for a choice. Its id has the line under it: the same answers come up on many days.
local choice_said, choice_placed, cursor_said

local function unplace()
    if placed then reader.layout("message", nil) end
    placed, pending = false, nil
end

local function choice_hidden()
    if choice_placed then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_placed, cursor_said = nil, nil
end

local function choice_gone()
    choice_hidden()
    choice_said = nil
end

local function choice()
    local count = mem.u32(COUNT)
    if count < 1 or count > COUNT_MAX then return choice_gone() end
    local raw = mem.read(ANSWERS, count * ANSWER_SIZE)
    local first = mem.u32(FIRST)
    if raw ~= choice_said or first ~= choice_placed then
        local rows = math.min(count, ROWS_MAX)
        local texts, places = {}, {}
        for i = 1, count do
            local row = i - 1 - first
            local out, answer = lay_out(cstr(raw:sub((i - 1) * ANSWER_SIZE + 1, i * ANSWER_SIZE)),
                                        LEFT, CHOICE_BOTTOM + (row - rows) * PITCH)
            texts[i] = table.concat(out)
            if i > 1 then places[#places + 1] = false end
            for _, cell in ipairs(answer) do
                places[#places + 1] = row >= 0 and row < rows and cell
            end
        end
        if raw ~= choice_said then
            choice_said = raw
            reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                         id = "choice:" .. text.hash(reported .. raw) }
        end
        reader.layout("choice", { space = SPACE, glyphs = places })
        choice_placed = first
    end
    local cursor = mem.u32(CURSOR)
    if cursor >= count then cursor = -1 end
    if cursor ~= cursor_said then
        cursor_said = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

local function covered()
    if mem.u32(WINDOW) ~= 1 or mem.u32(HIDDEN) ~= 0 then return true end
    for _, at in ipairs(OVERLAYS) do
        if mem.u32(at) ~= 0 then return true end
    end
    return false
end

reader.on_state_loaded(function()
    reported, cells = nil, nil
    reader.layout("message", nil)
    unplace()
    choice_gone()
end)

reader.on_frame(function(frame)
    if covered() then
        unplace()
        choice_hidden()
        return
    end
    if mem.u32(REQUEST) ~= 0 then return unplace() end
    local raw = cstr(mem.read(MESSAGE, MESSAGE_SIZE))
    if raw == "" then return unplace() end

    local story = mem.u32(STORY)
    if story < 0x100000 or story > 0x1f80000 then return unplace() end
    local key = mem.u32(story + SCENE_AT) .. ":" .. mem.u32(story + LINE_AT) .. ":" .. raw
    if key ~= reported then
        if key ~= pending then
            unplace()
            pending, since = key, frame
            return
        end
        if frame - since < SHOWN_FRAMES then return end
        local speaker, said
        speaker, said, cells = message(raw)
        reported, pending = key, nil
        reader.emit{ text = said, speaker = speaker, window = "message", id = text.hash(key) }
    end
    if not placed then
        reader.layout("message", { space = SPACE, box = BOX, glyphs = cells })
        placed = true
    end
    -- After the message under it: a later message would take the choice down.
    if mem.u32(CHOICE) ~= 0 then choice() else choice_gone() end
end)
