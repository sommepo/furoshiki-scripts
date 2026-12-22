-- reader: no hooks
-- reader: title あやかしびと －幻妖異聞録－ (Ayakashibito: Gen'you Ibunroku)
-- reader: reads Dialogue, narration, speakers, furigana and choices
-- reader: version SLPM-66491, disc version 1.02
-- reader: touch press
-- reader: buttons start square up down circle cross
--
-- HuneX's engine, a relative of CLANNAD's (SLPM-66302). The script's text goes into a buffer as
-- it is written: Shift-JIS, `【name】^` before what somebody says, `^` a new paragraph,
-- `<word,reading>` furigana (`・` for a dot over a character), `@` a command. The buffer grows
-- when a message goes on after a wait: one for the button begins a new part, a pause that only
-- keeps pace with the voice does not.
-- Every text on the screen is an object with an entry for each step of its string, so the
-- places are the game's own.

local BUILD = "09AAEAD1"
if reader.build_id ~= BUILD then
    error("this profile is for SLPM-66491 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local TEXT, TEXT_SIZE = 0x23f138, 400  -- the message
local MESSAGE_UP = 0x23f790            -- 1 while there is one
local PLANE = 0x23f78c                 -- 0 or 1, the other one with each message
local STATE = 0x23f608                 -- bits, below
local TYPING, CHOOSING, WAITING = 0x1, 0x10, 0x40 -- WAITING: for the button

local OBJECTS, OBJECT_SIZE = 0x4c0e78, 300 -- entries' count (u16), ..., rows' heights, entries
local ROW_GAP, ROW_HEIGHTS, ENTRIES = 0x10, 0xa4, 0x124
local ENTRY_SIZE = 36                  -- in use, row (+4), its picture's left (+8) and right (+12), x (+20)
local MESSAGE_OBJECT, ANSWER_OBJECT = 4, 20

local ANSWERS, ANSWER_SIZE, ANSWER_MAX = 0x23f2d0, 100, 8
local ANSWER_COUNT = 0x23f600
local CURSOR = 0x4e8754                -- the answer that is lit from 0, 0xffff for none

local WINDOW_FADE, HIDDEN_FADE = 0x1d15e4, 0x1d15e8 -- floats, 0 while the window is away

local LEFT, TOP = 34, 307              -- the first character (measured)
local ANSWER_LEFT, ANSWER_TOP, ANSWER_PITCH = 127, 76, 48
local SHOWN_FRAMES = 3

local INDENT, DOT = "　", "・"

local function lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- Where a command that begins at `at` ends: `@s` has one number and `@c` three, each ended by a
-- comma or a bracket, any other its text in brackets.
local NUMBERS = { [0x73] = 1, [0x63] = 3 }

local function command(raw, at)
    local numbers = NUMBERS[raw:byte(at + 1)]
    local after = at + 2
    for _ = 1, numbers or 0 do
        after = (raw:find("[,)]", after) or #raw) + 1
    end
    if not numbers and raw:byte(after) == 0x28 then
        after = (raw:find(")", after, true) or #raw) + 1
    end
    return after
end

-- The characters of a string, each with the number of its entry and whether it begins a
-- paragraph, and its furigana. The game takes a step of the string for each character,
-- paragraph, bracket, comma and command.
local function parse(raw)
    local chars, ruby = {}, {}
    local at, step = 1, 0
    local paragraph = false
    local word, reading -- the word's first character; its reading so far
    while at <= #raw do
        local b = raw:byte(at)
        local after = at + 1
        if b == 0x40 then -- @
            after = command(raw, at)
        elseif b == 0x5e then -- ^
            paragraph = true
        elseif b == 0x3c then -- <
            word, reading = #chars + 1, nil
        elseif b == 0x2c then -- ,
            if word and not reading then reading = {} end
        elseif b == 0x3e then -- >
            if word and reading and #chars >= word then
                local whole = table.concat(reading)
                if whole:gsub(DOT, "") ~= "" then ruby[#ruby + 1] = { word, #chars, whole } end
            end
            word, reading = nil, nil
        else
            if lead(b) then after = at + 2 end
            local c = text.sjis(raw:sub(at, after - 1))
            if reading then
                reading[#reading + 1] = c
            else
                chars[#chars + 1] = { c = c, step = step, paragraph = paragraph }
                paragraph = false
            end
        end
        at, step = after, step + 1
    end
    return chars, ruby
end

-- How many characters the speaker's name takes at the front, with its brackets, and the name.
local function speaker(chars)
    if #chars == 0 or chars[1].c ~= "【" then return 0 end
    local name = {}
    for k = 2, #chars do
        if chars[k].c == "】" then return k, table.concat(name) end
        name[#name + 1] = chars[k].c
    end
    return 0
end

-- The characters' places in the picture, from the object that draws them.
local function cells(object, chars, left, top)
    local at = OBJECTS + object * OBJECT_SIZE
    local count = mem.u16(at)
    local list = mem.u32(at + ENTRIES)
    if #chars == 0 or chars[#chars].step >= count or list < 0x100000 or list >= 0x2000000 then
        return nil
    end
    local raw = mem.read(list, count * ENTRY_SIZE)
    local gap = mem.u16(at + ROW_GAP)
    local tops, y = {}, top
    local out = {}
    for k, each in ipairs(chars) do
        local from = each.step * ENTRY_SIZE + 1
        local used, _, row = string.unpack("<HHH", raw, from)
        if used == 0 or row > 31 then return nil end
        while #tops <= row do
            tops[#tops + 1] = y
            y = y + string.unpack("<f", mem.read(at + ROW_HEIGHTS + (#tops - 1) * 4, 4)) + gap
        end
        local from_x, _, to_x = string.unpack("<HHH", raw, from + 8)
        local x = string.unpack("<f", raw, from + 20)
        out[k] = { left + x, tops[row + 1], to_x - from_x, 22 }
    end
    return out
end

local message                  -- the message reported: its key, text and layouts
local pending, since

local function hide_message()
    if message and message.visible then
        for _, each in ipairs(message.layouts) do reader.layout(each.window, nil) end
        message.visible = false
    end
end

local function show_message()
    if message and not message.visible then
        for _, each in ipairs(message.layouts) do
            reader.layout(each.window, { space = { 640, 448 }, glyphs = each.glyphs })
        end
        message.visible = true
    end
end

local function report(raw, plane)
    local grown = message and message.plane == plane and #raw > #message.raw and
                  raw:sub(1, #message.raw) == message.raw
    local chars, ruby = parse(raw)
    local name_length, name = speaker(chars)
    local skip = grown and message.count or name_length
    if not grown then
        hide_message()
        message = { layouts = {}, plane = plane, visible = true }
    end
    message.raw, message.count = raw, #chars
    local places = cells(MESSAGE_OBJECT + plane, chars, LEFT, TOP)
    local out, glyphs, readings, starts = {}, {}, {}, {}
    local begins = true -- a paragraph, whose first space only sets it in
    for k = skip + 1, #chars do
        local each = chars[k]
        begins = begins or each.paragraph
        if not (begins and each.c == INDENT) then
            if begins and #out > 0 then
                out[#out + 1], glyphs[#glyphs + 1] = "\n", false
            end
            starts[k] = #out
            out[#out + 1] = each.c
            glyphs[#glyphs + 1] = places and places[k] or false
            begins = false
        end
    end
    if #out == 0 then return end
    for _, each in ipairs(ruby) do
        if each[1] > skip then
            readings[#readings + 1] = { starts[each[1]], each[2] - each[1] + 1, each[3] }
        end
    end
    local window = "message" .. (grown and "+" .. skip or "")
    reader.emit{ text = table.concat(out), ruby = readings, speaker = name, window = window,
                 id = text.hash(raw) .. ":" .. skip }
    if places then
        message.layouts[#message.layouts + 1] = { window = window, glyphs = glyphs }
        reader.layout(window, { space = { 640, 448 }, glyphs = glyphs })
    end
end

local choice, cursor

local function end_choice()
    if choice then reader.layout("choice", nil) end
    if cursor and reader.cursor then reader.cursor(nil) end
    choice, cursor = nil, nil
end

local function report_choice()
    local count = mem.u16(ANSWER_COUNT)
    if count < 1 or count > ANSWER_MAX then return end
    if not choice then
        local rows, glyphs = {}, {}
        for i = 0, count - 1 do
            local chars = parse(mem.cstr(ANSWERS + i * ANSWER_SIZE, ANSWER_SIZE))
            local places = cells(ANSWER_OBJECT + i, chars, ANSWER_LEFT, ANSWER_TOP + i * ANSWER_PITCH)
            if not places then return end
            if i > 0 then glyphs[#glyphs + 1] = false end
            local row = {}
            for k, each in ipairs(chars) do
                row[k] = each.c
                glyphs[#glyphs + 1] = places[k]
            end
            rows[#rows + 1] = table.concat(row)
        end
        local body = table.concat(rows, "\n")
        reader.emit{ text = body, channel = "choice", window = "choice", id = "choice:" .. text.hash(body) }
        reader.layout("choice", { space = { 640, 448 }, glyphs = glyphs })
        choice = true
    end
    local at = mem.u16(CURSOR)
    if at >= count then at = -1 end
    if at ~= cursor then
        cursor = at
        if reader.cursor then reader.cursor(at) end
    end
end

reader.on_state_loaded(function()
    hide_message()
    end_choice()
    message, pending = nil, nil
end)

reader.on_frame(function(frame)
    local state = mem.u32(STATE)
    local window = mem.u32(WINDOW_FADE) ~= 0 and mem.u32(HIDDEN_FADE) ~= 0
    if state & CHOOSING == 0 or not window then end_choice() end
    if not window or mem.u32(MESSAGE_UP) ~= 1 then
        hide_message()
        pending = nil
        if window and state & CHOOSING ~= 0 then report_choice() end -- answers without a message
        return
    end
    local plane = mem.u32(PLANE) & 1
    local raw = mem.cstr(TEXT, TEXT_SIZE)
    if message and message.plane == plane and message.raw == raw then
        show_message()
    else
        if message and message.plane ~= plane then hide_message() end
        local key = plane .. raw
        local whole = state & (WAITING | CHOOSING) ~= 0 or raw:sub(-1) == "^"
        if raw == "" or state & TYPING ~= 0 or not whole or key ~= pending then
            pending, since = key, frame
            return
        end
        if frame - since < SHOWN_FRAMES then return end
        report(raw, plane)
    end
    if state & CHOOSING ~= 0 then report_choice() end
end)
