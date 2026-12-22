-- reader: no hooks
-- reader: title School Days L×H (School Days LxH)
-- reader: reads Subtitles with their speakers, and choices
-- reader: version SLPM-67015, disc version 1.01
-- reader: touch press
-- reader: buttons start square triangle up down left right circle cross

-- School Days L×H, a film played from the disc whose subtitles the game draws itself.
--
-- Each subtitle is one or two Shift-JIS strings with a start and an end on the scene's clock.
-- The game keeps the one on screen in a slot of its own, with the speaker, who is only shown
-- by the text's colour. A subtitle is given when it appears and is no longer placed when it
-- goes. The answers of a choice are drawn on the row of the subtitles for five to seven seconds.
--
-- The pause bar leaves the subtitle on screen, so it stays placed. The text log, the save and
-- load screens and the questions hide it, and it comes back without being given again.
--
-- Not covered: lines that the game only writes in its text log, the menus, and text that is
-- part of the film's picture.

local BUILD = "5EEDFFC5"
if reader.build_id ~= BUILD then
    error("this profile is for SLPM-67015 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local SUBTITLE = 0x1d06aa0     -- shown (u32), speaker, first row, second row (pointers), start, end
local MODE = 0x24eccc          -- what is on screen (u32), below
local SUBTITLES_ON = 0x24ed64  -- the game's own switch for the subtitles (select)
local ANSWERS = 0x1d06b00      -- pointers to the answers, each after a number of two bytes
local ANSWER_COUNT = 0x24ec18
local CURSOR = 0x24eb1c        -- the answer that is lit, from 0; -1 for none

-- The modes with the film on screen: 0 it plays, 1 the pause bar, 6 a choice, 7 and 8 the answers
-- come in and go. 4 and 5 belong to a choice between pictures and need proper testing. In every
-- other mode a menu or a full screen is in front.
local WATCHING = { [0] = true, [1] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true }
local CHOOSING = 6

local WIDTH, HEIGHT = 640, 448
local HALF, CELL = 12, 24      -- a character's width: one byte, two bytes
local ROW, UPPER_ROW = 374, 350
local STEADY = 3               -- frames a new subtitle stays the same before it is given

local function string_at(address)
    if address < 0x100000 or address >= 0x2000000 then return "" end
    return text.sjis(mem.cstr(address, 128))
end

local function place(body, middle, y, out)
    local widths, total = {}, 0
    for _, code in utf8.codes(body) do
        local wide = code >= 0x80 and not (code >= 0xff61 and code <= 0xff9f)
        widths[#widths + 1] = wide and CELL or HALF
        total = total + widths[#widths]
    end
    local x = middle - total // 2
    for _, width in ipairs(widths) do
        out[#out + 1] = { x, y, width, CELL }
        x = x + width
    end
end

local line, waited = nil, 0    -- the subtitle that was reported last; frames of a new one
local choice = nil

local function hide(window) reader.layout(window, nil) end

local function hide_line()
    if line and line.visible then
        hide("subtitle")
        line.visible = false
    end
    waited = 0
end

local function follow_line(mode)
    if not WATCHING[mode] then return hide_line() end
    local shown, speaker, first, second, start = string.unpack("<I4I4I4I4I4", mem.read(SUBTITLE, 20))
    if shown ~= 1 then
        -- Gone, so that the same one is given again when the player goes back in the scene.
        hide_line()
        line = nil
        return
    end
    if mem.u32(SUBTITLES_ON) ~= 1 then return hide_line() end
    local key = first .. ":" .. start
    if line and line.key == key then
        if not line.visible then
            reader.layout("subtitle", { space = { WIDTH, HEIGHT }, glyphs = line.glyphs })
            line.visible = true
        end
        return
    end
    if line and line.visible then hide_line() end
    waited = waited + 1
    if waited < STEADY then return end
    waited = 0
    local body, lower = string_at(first), second ~= 0 and string_at(second) or ""
    local glyphs = {}
    place(body, WIDTH // 2, second ~= 0 and UPPER_ROW or ROW, glyphs)
    if lower ~= "" then
        -- Two strings of the game's, always parted between phrases and never inside a word.
        body = body .. "\n" .. lower
        glyphs[#glyphs + 1] = false
        place(lower, WIDTH // 2, ROW, glyphs)
    end
    local name = string_at(speaker)
    reader.emit{ text = body, speaker = name ~= "" and name or nil, window = "subtitle",
                 id = start .. ":" .. text.hash(body) }
    reader.layout("subtitle", { space = { WIDTH, HEIGHT }, glyphs = glyphs })
    line = { key = key, glyphs = glyphs, visible = true }
end

local function hide_choice()
    if choice and choice.visible then
        hide("choice")
        if reader.cursor then reader.cursor(nil) end
        choice.visible, choice.cursor = false, nil
    end
end

local function follow_choice(mode)
    if mode ~= CHOOSING then
        hide_choice()
        if WATCHING[mode] then choice = nil end
        return
    end
    if not choice then
        local count = mem.u32(ANSWER_COUNT)
        if count < 1 or count > 8 then return end
        local answers, glyphs = {}, {}
        for i = 0, count - 1 do
            answers[#answers + 1] = string_at(mem.u32(ANSWERS + i * 4) + 2)
            if i > 0 then glyphs[#glyphs + 1] = false end
            place(answers[#answers], WIDTH // count * i + WIDTH // 2 // count, ROW, glyphs)
        end
        choice = { glyphs = glyphs }
        local body = table.concat(answers, "\n")
        reader.emit{ text = body, channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(body) }
    end
    if not choice.visible then
        reader.layout("choice", { space = { WIDTH, HEIGHT }, glyphs = choice.glyphs })
        choice.visible = true
    end
    local cursor = string.unpack("<i4", mem.read(CURSOR, 4))
    if cursor ~= choice.cursor then
        choice.cursor = cursor
        if reader.cursor then reader.cursor(cursor, "horizontal") end
    end
end

local loaded = false
reader.on_state_loaded(function() loaded = true end)

reader.on_frame(function()
    if loaded then
        loaded = false
        hide_line()
        hide_choice()
        line, choice, waited = nil, nil, 0
    end
    local mode = mem.u32(MODE)
    follow_line(mode)
    follow_choice(mode)
end)
