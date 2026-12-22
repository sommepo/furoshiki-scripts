-- reader: no hooks
-- reader: title H2O+ -FOOTPRINTS IN THE SAND- (H2O+: Footprints in the Sand)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-66921, disc version 1.00
-- reader: touch press
-- reader: buttons square triangle cross start up down circle
-- Touch controls: □ opens the system menu (Title/PowerOff/Save/Load/QuickSave/QuickLoad/
-- TextLog/Option/Help), △ opens the backlog, × hides the message window or cancels, START
-- toggles auto mode, Up/Down move in menus and choices, ○ confirms and advances.
--
-- H2O+ -FOOTPRINTS IN THE SAND- (Kadokawa Shoten / Regista / Makura, PS2, 2008), SLPM-66921.
-- Program 24103057. Regista engine (same layout and choice format as SLPM-66272).
--
-- The scenario is plain Shift-JIS with `%` control codes. When a message starts, the game
-- copies it (without its closing %K%P) into a static NUL-terminated buffer at MESSAGE
-- (0x00D88890). The buffer is empty while no message window is up (movies, scene transitions)
-- and while a choice is active (though the message under the choice stays drawn).
--   %N              explicit line break
--   %TSnnn ... %TE  glossary term (text between is kept)
--   %Cxxxx, %ASnn, %AE, %WSnnn, %WE, %LC, %LR  colour, animation, alignment (skipped)
--   %FS ... %FE     full-screen text (opening visual-effect notice)
-- A speaker's name stands directly before 「, 『, or （ (the game draws it in a tab above the
-- message window): 母「琢磨……」、？？「やった。約束の人。もうどこにもいかないよね！」.
--
-- The drawn glyph table sits at LAYOUT (0x00DBD910): origin (x0, y0) at +0/+4, character
-- count at +0x30, and 52-byte (0x34) entries from +0x68 (+0x10 = 1 while in use, +0x18 = s32
-- x offset from x0, +0x20 = u8 left bearing, +0x21 = u8 glyph width). The font is
-- proportional and the game wraps rows itself; a new row starts where x moves back. Speaker
-- name glyphs come first in the table and are skipped.
--
-- Choices live at CHOICE (0x00DC3B60): +0 u8 active (1 while open), +2 u8 cursor (0-based,
-- 0xFF until d-pad lights an answer), +3 u8 count. Answer strings sit 64 bytes apart at
-- ANSWERS (0x00DC3DF4); per-answer glyph x-offset objects sit 0x240 bytes apart at
-- ANSWER_OBJECT (0x00DC4174, +0x1C length, +0x24 s32[] x offsets). The lit answer slides
-- 32 px left.
--
-- COVERED (0x00D88814) tells that the text cannot be seen: +0 is 1 while the window is hidden
-- (×, also under the system menu), +1 is 1 while the system menu or the backlog is open. The
-- message and the choice stay as they are in memory meanwhile.
--
-- Not read: title screen, system menus, backlog screen (△), save/load screens, CG/scene gallery.
-- Full-screen %FS...%FE pages are reported without glyph cells.

local BUILD = "24103057"
if reader.build_id ~= BUILD then
    error("this profile is for H2O+ -FOOTPRINTS IN THE SAND- SLPM-66921 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local MESSAGE = 0x00d88890
local MESSAGE_SIZE = 512
local COVERED = 0x00d88814

local LAYOUT = 0x00dbd910
local ENTRY = 0x34
local CHARS_MAX = 256

local CHOICE = 0x00dc3b60
local ANSWERS = 0x00dc3df4
local ANSWER_SIZE = 64
local ANSWER_MAX = 8
local ANSWER_OBJECT = 0x00dc4174
local ANSWER_OBJECT_SIZE = 0x240

-- Choice geometry in 640x448 space (measured from screenshots).
local CHOICE_LEFT, CHOICE_STEP, CHOICE_LIT = 118, 98, 32
local CHOICE_MIDDLE, CHOICE_PITCH = 156, 64

local SPACE = { 640, 448 }
local BOX = { 16, 332, 608, 108 }
local LEFT, TOP = 34, 344
local PITCH, ROW_PITCH, HEIGHT = 24, 26, 24
local ROW_CELLS = 23

local SHOWN_FRAMES = 4
local EMPTY_FRAMES = 30

local CHAR = "^[\1-\127\194-\244][\128-\191]*"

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
