-- reader: no hooks
-- reader: title アオイシロ (Aoi Shiro)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-66959
-- reader: touch press
--
-- アオイシロ (Success, PS2, 2008), SLPM-66959, the regular edition. Program 4B96D0DD.
--
-- The game draws its text through text objects, one for the message and one for the name tab,
-- each found through a pointer the program keeps at a fixed address. An object holds:
--   +0x36  u8   1 while the object is drawn (the message window is up; the name tab shows)
--   +0xB0       the text, Shift-JIS, ended by a zero (at most 256 bytes)
-- The whole message is in the buffer from the moment it starts to type out. Inside it,
-- `#crN` is a row break that the game placed itself (often in the middle of a word, so it is
-- joined, not reported as a line break) and `#cNN` sets the colour of what follows (`#c31`
-- for the light blue of names and terms, `#c00` back to white): both are left out of the text.
-- The name tab is blank on narration; in the prologue it holds 語り手 but is not drawn, so
-- the speaker is taken only while the tab is drawn.
--
-- A choice is a third text object of the same kind. Its text is the answers one after another,
-- each a 16-bit length in bytes and then its Shift-JIS, until a length of 0. The answer lit is
-- the 16-bit number at +0x1C0, from 0; 0xFFFF until the d-pad first lights one (○ picks nothing
-- before). The answers stand centred on x 320, a row each, 55 apart; two answers stand at y 147
-- and 202 (measured), more are taken to stand around the same middle (not measured).
--
-- Where the text stands in the picture (640 by 448), measured in pictures: a row's first cell
-- at x 30 (a leading full-width space takes a cell), 23.75 apart, rows 28.2 apart from y 348.
--
-- Not read: the menus, the backlog, the glossary (用語辞典), the flowchart (分岐図).

local BUILD = "4B96D0DD"
if reader.build_id ~= BUILD then
    error("this profile is for アオイシロ SLPM-66959 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local MESSAGE_OBJECT = 0x0062863c -- pointer to the message's text object
local NAME_OBJECT = 0x00628640    -- pointer to the name tab's text object
local CHOICE_OBJECT = 0x00628644  -- pointer to the choice's text object
local BACKLOG = 0x00628814        -- 1 while the backlog (L1) is open
-- Pointers to what the story draws, all zero while a full screen opened from the menu is up.
local STORY = { 0x00628600, 0x00628604, 0x00628608, 0x006287b8 }
local CURSOR = 0x1c0
local ANSWER_MAX = 8
local SHOWN = 0x36
local TEXT = 0xb0
local TEXT_SIZE = 256

local SPACE = { 640, 448 }
local BOX = { 6, 336, 628, 104 }
local LEFT, TOP = 30, 348
local PITCH, ROW_PITCH, HEIGHT = 23.75, 28.2, 24

-- A message counts once it has stayed this many frames (a skip runs through faster).
local SHOWN_FRAMES = 4

local function object(at)
    local p = mem.u32(at)
    if not p or p < 0x100000 or p >= 0x2000000 then return nil end
    return p
end

local function parse(raw)
    local b = reader.builder()
    local cells = {}
    local col, row = 0, 0
    local s = text.sjis(raw) or ""
    local at = 1
    while at <= #s do
        local tag = s:match("^#cr%d+", at) or s:match("^#c%d%d", at)
        if tag then
            if tag:sub(1, 3) == "#cr" then
                col, row = 0, row + 1
            end
            at = at + #tag
        else
            local ch = s:match("^[\1-\127\194-\244][\128-\191]*", at)
            b:add(ch)
            local w = #ch == 1 and PITCH / 2 or PITCH
            cells[#cells + 1] = { LEFT + col, TOP + row * ROW_PITCH, w, HEIGHT }
            col = col + w
            at = at + #ch
        end
    end
    return b, cells
end

local CHOICE_MIDDLE, CHOICE_PITCH = 184.3, 54.8

local choice_said, cursor_said
local choice_layout, message_layout -- as given, to give them again after a menu

local function choice_gone()
    if choice_said then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_said, cursor_said, choice_layout = nil, nil, nil
end

local function answers_of(c)
    local raw = mem.read(c + TEXT, TEXT_SIZE) or ""
    local answers = {}
    local at = 1
    while #answers < ANSWER_MAX and at + 1 <= #raw do
        local len = raw:byte(at) + raw:byte(at + 1) * 256
        if len == 0 or at + 1 + len > #raw then break end
        answers[#answers + 1] = raw:sub(at + 2, at + 1 + len)
        at = at + 2 + len
    end
    return answers
end

local function choice()
    local c = object(CHOICE_OBJECT)
    if not c or mem.u8(c + SHOWN) ~= 1 then return choice_gone() end
    local answers = answers_of(c)
    if #answers == 0 then return choice_gone() end
    local key = table.concat(answers, "\0")
    if key ~= choice_said then
        choice_said = key
        local texts, cells = {}, {}
        for i, raw in ipairs(answers) do
            local s = text.sjis(raw) or ""
            local chars = {}
            for ch in s:gmatch("[\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
            local width = 0
            for _, ch in ipairs(chars) do width = width + (#ch == 1 and PITCH / 2 or PITCH) end
            local x = 320 - width / 2
            local y = CHOICE_MIDDLE + (i - 1 - (#answers - 1) / 2) * CHOICE_PITCH - HEIGHT / 2
            if i > 1 then cells[#cells + 1] = false end
            for _, ch in ipairs(chars) do
                local w = #ch == 1 and PITCH / 2 or PITCH
                cells[#cells + 1] = { x, y, w, HEIGHT }
                x = x + w
            end
            texts[#texts + 1] = s
        end
        reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(key) }
        choice_layout = { space = SPACE, glyphs = cells }
        reader.layout("choice", choice_layout)
    end
    local at = mem.u16(c + CURSOR)
    if at == 0xffff or at >= #answers then at = -1 end
    if at ~= cursor_said then
        cursor_said = at
        if reader.cursor then reader.cursor(at) end
    end
end

local reported, pending, since

local function withdraw()
    if reported then reader.layout("message", nil) end
    reported, pending, message_layout = nil, nil, nil
end

-- Takes the places of the text away while the backlog or a full screen (save, options,
-- flowchart, glossary) lies over it, and gives them back afterwards without a new report. The
-- menu itself leaves the text in view.
local function full_screen()
    for _, at in ipairs(STORY) do
        if mem.u32(at) ~= 0 then return false end
    end
    return true
end

local hidden = false
local function covered()
    if mem.u32(BACKLOG) == 1 or full_screen() then
        if not hidden then
            hidden = true
            if message_layout then reader.layout("message", nil) end
            if choice_layout then reader.layout("choice", nil) end
            if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
            cursor_said = nil
        end
        pending = nil
        return true
    end
    if hidden then
        hidden = false
        if message_layout then reader.layout("message", message_layout) end
        if choice_layout then reader.layout("choice", choice_layout) end
    end
    return false
end

reader.on_state_loaded(function()
    reported, pending, since = nil, nil, nil
    message_layout, hidden = nil, false
    reader.layout("message", nil)
    choice_gone()
end)

reader.on_frame(function(frame)
    if covered() then return end
    choice()
    local m = object(MESSAGE_OBJECT)
    if not m or mem.u8(m + SHOWN) ~= 1 then return withdraw() end
    local raw = mem.cstr(m + TEXT, TEXT_SIZE)
    if not raw or raw == "" then return withdraw() end

    local speaker = ""
    local n = object(NAME_OBJECT)
    if n and mem.u8(n + SHOWN) == 1 then
        speaker = text.sjis(mem.cstr(n + TEXT, 64) or "") or ""
    end

    local key = raw .. "\0" .. speaker
    if key == reported then pending = nil; return end
    if key ~= pending then pending, since = key, frame; return end
    if frame - since < SHOWN_FRAMES then return end
    pending = nil
    reported = key

    local b, cells = parse(raw)
    reader.emit{ text = b:text(), speaker = speaker, window = "message", id = text.hash(raw) }
    message_layout = { space = SPACE, box = BOX, glyphs = cells }
    reader.layout("message", message_layout)
end)
