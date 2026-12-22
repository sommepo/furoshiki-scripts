-- reader: no hooks
-- reader: title 薄桜鬼 〜新選組奇譚〜 (Hakuouki: Shinsengumi Kitan)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-55064
-- reader: touch press
-- reader: buttons start select up down left right circle cross triangle square
--
-- 薄桜鬼 〜新選組奇譚〜 (Otomate / Idea Factory, PS2, 2008), SLPM-55064. Program 04130B2F.
--
-- The game runs on Idea Factory / Otomate's STCM2 scripting engine. Text is stored as
-- Shift-JIS with `#` command tags:
--   - `#n`: line break
--   - `#[A-Za-z]+[...]`: text attributes (speed, effect, scale, color, position)
--
-- Story messages live in the window array S_Window at 0x010e3720 (stride 0x40c = 1036 bytes).
-- Window 0 (`main_win`) carries the dialogue box. Its visibility state at +0x370 is 1 while
-- the box is shown and 2 while hidden (Cross) or covered by the backlog (L1).
-- Speaker names are kept in S_Speaker at 0x001e2590 when SPEAKER_STATE (+0x1e, 0x001e25ae)
-- is non-negative (-1 / 0xff for narration without a speaker).
--
-- Choices are managed by st_SelectProc at 0x01bb8be0 and st_SelectData at 0x01bb8c80
-- (8 entries of 64 bytes each, active flag at +0x04, Shift-JIS text at +0x05). Count is
-- u16 at SELECT_PROC + 0x08 (1..8) and the cursor index is s16 at SELECT_PROC + 0x0a
-- (-1 before the player moves the cursor, then 0..count-1).

local BUILD = "04130B2F"
if reader.build_id ~= BUILD then
    error("this profile is for Hakuouki: Shinsengumi Kitan SLPM-55064 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local S_WINDOW = 0x010e3720       -- window array (stride 0x40c = 1036 bytes)
local WINDOW_SIZE = 0x40c
local WINDOW_MAX = 4

local S_SPEAKER = 0x001e2590      -- speaker name buffer (Shift-JIS, up to 30 bytes)
local SPEAKER_STATE = 0x001e25ae  -- signed byte: -1 (0xff) when speaker plate is closed

local SELECT_PROC = 0x01bb8be0    -- st_SelectProc
local SELECT_COUNT = 0x08         -- u16: active choice count (1..8)
local SELECT_CUR = 0x0a           -- s16: cursor index (-1 initially, 0..count-1)
local SELECT_ACTIVE = 0x93        -- u8 (0x01bb8c73): 1 while choice is open, 0 when closed
local SELECT_DATA = 0x01bb8c80    -- st_SelectData array (stride 0x40 = 64 bytes)
local SELECT_DATA_SIZE = 0x40

-- Layout coordinates in 640x480 screen space.
local SPACE = { 640, 480 }
local BOX = { 8, 344, 624, 118 }
local LEFT, TOP = 48, 360
local GLYPH_W, GLYPH_H = 24, 22
local LINE_PITCH = 30
local ROW_FULL = 23

local CHOICE_LEFT = 221
local CHOICE_PITCH = 49
local CHOICE_HEIGHT = 22

local SHOWN_FRAMES = 3

local reported_raw
local pending_raw
local since
local answers_shown
local cursor_said

local function s8(val)
    if not val then return nil end
    return val >= 0x80 and val - 0x100 or val
end

local function s16(val)
    if not val then return nil end
    return val >= 0x8000 and val - 0x10000 or val
end

local function trim_utf8(s)
    -- Strip leading/trailing ASCII whitespace and full-width spaces (U+3000 = \xe3\x80\x80).
    while true do
        local n = s:gsub("^[\t \r\n]+", ""):gsub("^\xe3\x80\x80+", "")
        if n == s then break end
        s = n
    end
    while true do
        local n = s:gsub("[\t \r\n]+$", ""):gsub("\xe3\x80\x80+$", "")
        if n == s then break end
        s = n
    end
    return s
end

-- Clean engine formatting: convert #n to newline and strip attribute tags.
local function clean_text(raw)
    if not raw or raw == "" then return "" end
    local s = raw:gsub("#n", "\n")
    s = s:gsub("#%a+%b[]", "")
    s = s:gsub("[\x01-\x09\x0b-\x1f]", "")
    s = s:match("^%s*(.-)%s*$") or ""
    if s == "" then return "" end
    return text.sjis(s)
end

local function clean_choice(raw)
    local s = clean_text(raw):gsub("\n", "")
    return trim_utf8(s)
end

local function get_speaker()
    local state = s8(mem.u8(SPEAKER_STATE))
    if state and state >= 0 then
        local raw = mem.cstr(S_SPEAKER, 30)
        if raw and raw ~= "" then
            local spk = trim_utf8(text.sjis(raw))
            if spk ~= "" then
                return spk
            end
        end
    end
    return nil
end

local function withdraw()
    if reader.layout then
        reader.layout("dialogue", nil)
        reader.layout("choice", nil)
    end
end

local function compute_dialogue_cells(text_str)
    local cells = {}
    local x, y = LEFT, TOP
    local col = 0
    for ch in text_str:gmatch("[\1-\127\194-\244][\128-\191]*") do
        if ch == "\n" then
            cells[#cells + 1] = false
            x = LEFT
            y = y + LINE_PITCH
            col = 0
        else
            local is_half = #ch == 1
            local w = is_half and (GLYPH_W / 2) or GLYPH_W
            if col >= ROW_FULL then
                x = LEFT
                y = y + LINE_PITCH
                col = 0
            end
            cells[#cells + 1] = { x, y, w, GLYPH_H }
            x = x + w
            col = col + (is_half and 0.5 or 1)
        end
    end
    return cells
end

local function compute_choice_cells(rows)
    local cells = {}
    local num = #rows
    local start_y = 231 - (num * CHOICE_PITCH) / 2
    for r, row in ipairs(rows) do
        if r > 1 then
            cells[#cells + 1] = false
        end
        local x = CHOICE_LEFT
        local y = start_y + (r - 1) * CHOICE_PITCH
        for ch in row:gmatch("[\1-\127\194-\244][\128-\191]*") do
            local is_half = #ch == 1
            local w = is_half and (GLYPH_W / 2) or GLYPH_W
            cells[#cells + 1] = { x, y, w, CHOICE_HEIGHT }
            x = x + w
        end
    end
    return cells
end

local function choice_open()
    if mem.u8(SELECT_PROC + SELECT_ACTIVE) ~= 1 then return 0 end
    local num = mem.u16(SELECT_PROC + SELECT_COUNT) or 0
    if num < 1 or num > 8 then return 0 end
    return num
end

local function choice()
    local num = choice_open()
    if num == 0 then
        if answers_shown then
            if reader.layout then reader.layout("choice", nil) end
            answers_shown = nil
        end
        return
    end

    local rows = {}
    for i = 0, num - 1 do
        local entry = SELECT_DATA + i * SELECT_DATA_SIZE
        local active = mem.u8(entry + 4)
        local raw = mem.cstr(entry + 5, 59)
        if active ~= 1 or not raw or raw == "" then
            return
        end
        rows[#rows + 1] = clean_choice(raw)
    end

    local key = table.concat(rows, "\n")
    if key == "" or key == answers_shown then return end
    answers_shown = key
    reported_raw = nil
    pending_raw = nil

    withdraw()
    reader.emit{
        text = key,
        channel = "choice",
        window = "choice",
        id = "choice:" .. text.hash(key)
    }
    if reader.layout then
        reader.layout("choice", {
            space = SPACE,
            glyphs = compute_choice_cells(rows)
        })
    end
end

local function report_cursor()
    local num = choice_open()
    local at
    if answers_shown and num > 0 then
        local cur = s16(mem.u16(SELECT_PROC + SELECT_CUR)) or -1
        if cur >= 0 and cur < num then
            at = cur
        else
            at = -1
        end
    end
    if at == cursor_said then return end
    cursor_said = at
    if reader.cursor then
        reader.cursor(at)
    end
end

local function dialogue(frame)
    if answers_shown then return end

    local active_found = false
    for i = 0, WINDOW_MAX - 1 do
        local win = S_WINDOW + i * WINDOW_SIZE
        local actnum = s8(mem.u8(win))
        local name = mem.cstr(win + 0x01, 20)

        if actnum and actnum >= 0 and name and name == "main_win" then
            local vis = mem.u8(win + 0x370) or 0
            local open = mem.u8(win + 0x343) or 0
            if vis == 1 and open ~= 0 then
                local raw = mem.cstr(win + 0x15, 512)
                if raw and raw ~= "" then
                    active_found = true
                    if raw ~= reported_raw then
                        if raw ~= pending_raw then
                            pending_raw, since = raw, frame
                        elseif frame - since >= SHOWN_FRAMES then
                            local body = clean_text(raw)
                            if body ~= "" then
                                local spk = get_speaker()
                                reported_raw = raw
                                pending_raw = nil
                                reader.emit{
                                    text = body,
                                    speaker = spk,
                                    channel = "dialogue",
                                    window = "dialogue",
                                    id = "dialogue:" .. text.hash(raw)
                                }
                                if reader.layout then
                                    reader.layout("dialogue", {
                                        space = SPACE,
                                        box = BOX,
                                        glyphs = compute_dialogue_cells(body)
                                    })
                                end
                            end
                        end
                    end
                    return
                end
            end
        end
    end

    pending_raw = nil
    if not active_found and reported_raw then
        withdraw()
        reported_raw = nil
    end
end

reader.on_state_loaded(function()
    reported_raw, pending_raw, since = nil, nil, nil
    answers_shown, cursor_said = nil, nil
    withdraw()
end)

reader.on_frame(function(frame)
    choice()
    report_cursor()
    dialogue(frame)
end)
