-- reader: no hooks
-- reader: title リトルバスターズ！ Converted Edition (Little Busters! Converted Edition)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-55203, disc version 1.00
-- reader: touch press
-- reader: buttons start square l1 up down circle cross
-- Touch controls: START opens the system menu (config, status, save/load, return to title),
-- □ opens the backlog, L1 steps back one line, Up/Down move in menus and choices, ○ confirms
-- and advances, × cancels.
--
-- リトルバスターズ！ Converted Edition (Prototype / Key, PS2, 2009), SLPM-55203.
-- Program 72ACBFBB. Prototype's LucaSystem.
--
-- The script (SCRIPT.PAK) is loaded into RAM; the current line's script pointer sits at
-- 0x00410EE8 and the expanded line (with speaker IDs and string variables resolved) is copied
-- into the static buffer at 0x0049DCB0. The text uses Prototype's compressed Shift-JIS where
-- single bytes 0xA1..0xDF map to hiragana and Japanese punctuation, and double-byte Shift-JIS
-- encodes kanji, dakuten/handakuten kana, katakana, and full-width symbols. A speaker sits at
-- the start as `$t<name>$d`; `$S<nnn>` sets text speed/size.
--
-- 0x00410FB4 is 1 while the message window is visible and waiting for input (0 while typing
-- out, during battles, under the backlog, during choices, and on the title screen).
-- 0x004136F0 is non-zero while the system menu (START) is open.
--
-- Choices live in the choice struct at 0x00412800: 0x00412800 holds the answer count (0 when
-- no choice is up), 0x0041281C holds the 0-based cursor index, 0x004129C4 holds the top Y
-- coordinate (float, 640x448 space), and 0x004129E4 holds the answers in plain Shift-JIS
-- separated by `$d`.
--
-- Not read: battle minigame status/log text, title/system menus, backlog screen, date badge.

local BUILD = "72ACBFBB"
if reader.build_id ~= BUILD then
    error("this profile is for Little Busters! Converted Edition SLPM-55203 (program " ..
          BUILD .. "), the game is " .. tostring(reader.build_id))
end

local MESSAGE_BUF   = 0x0049dcb0 -- expanded current line (compressed Shift-JIS)
local MESSAGE_MAX   = 512
local SCRIPT_PTR    = 0x00410ee8 -- pointer to current line in loaded SCRIPT.PAK
local MSG_WAITING   = 0x00410fb4 -- 1 while message window is shown and waiting for input
local MENU_OPEN     = 0x004136f0 -- non-zero while system menu (START) is open

local CHOICE_COUNT  = 0x00412800 -- number of answers while a choice is up, 0 otherwise
local CHOICE_MAX    = 8
local CHOICE_CURSOR = 0x0041281c -- 0-based cursor index
local CHOICE_TOP_Y  = 0x004129c4 -- float top Y of the first choice bar (640x448 space)
local CHOICE_TEXT   = 0x004129e4 -- plain Shift-JIS answers separated by "$d"
local CHOICE_BUF_MAX = 512

-- Message window geometry in 640x448 space (measured from screenshots).
local MSG_LEFT      = 18
local MSG_TOP       = 351
local MSG_PITCH     = 24
local MSG_NARROW    = 12
local MSG_ROW_PITCH = 28
local MSG_HEIGHT    = 24
local MSG_PER_ROW   = 25
local MSG_BOX       = { 8, 340, 624, 104 }

-- Choice list geometry in 640x448 space (measured from screenshots).
-- Each choice bar is staggered 16 px to the right and 44 px down from the previous one.
local CHOICE_LEFT      = 92
local CHOICE_STAGGER_X = 16
local CHOICE_STEP_Y    = 44
local CHOICE_TEXT_DY   = 10
local CHOICE_PITCH     = 24
local CHOICE_NARROW    = 12
local CHOICE_HEIGHT    = 24

local SHOWN_FRAMES = 4

-- Compressed Shift-JIS: 0xA1..0xDF map to hiragana and Japanese punctuation.
local COMP_HIRA = {
    [0xa1] = "。", [0xa2] = "「", [0xa3] = "」", [0xa4] = "、", [0xa5] = "・",
    [0xa6] = "を", [0xa7] = "ぁ", [0xa8] = "ぃ", [0xa9] = "ぅ", [0xaa] = "ぇ",
    [0xab] = "ぉ", [0xac] = "ゃ", [0xad] = "ゅ", [0xae] = "ょ", [0xaf] = "っ",
    [0xb0] = "ー", [0xb1] = "あ", [0xb2] = "い", [0xb3] = "う", [0xb4] = "え",
    [0xb5] = "お", [0xb6] = "か", [0xb7] = "き", [0xb8] = "く", [0xb9] = "け",
    [0xba] = "こ", [0xbb] = "さ", [0xbc] = "し", [0xbd] = "す", [0xbe] = "せ",
    [0xbf] = "そ", [0xc0] = "た", [0xc1] = "ち", [0xc2] = "つ", [0xc3] = "て",
    [0xc4] = "と", [0xc5] = "な", [0xc6] = "に", [0xc7] = "ぬ", [0xc8] = "ね",
    [0xc9] = "の", [0xca] = "は", [0xcb] = "ひ", [0xcc] = "ふ", [0xcd] = "へ",
    [0xce] = "ほ", [0xcf] = "ま", [0xd0] = "み", [0xd1] = "む", [0xd2] = "め",
    [0xd3] = "も", [0xd4] = "や", [0xd5] = "ゆ", [0xd6] = "よ", [0xd7] = "ら",
    [0xd8] = "り", [0xd9] = "る", [0xda] = "れ", [0xdb] = "ろ", [0xdc] = "わ",
    [0xdd] = "ん", [0xde] = "゛", [0xdf] = "゜",
}

local HANG = {}
for _, c in ipairs{ "、", "。", "」", "』", "）", "！", "？", "…", "ー", "っ", "ゃ", "ゅ", "ょ" } do
    HANG[c] = true
end

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- Decode compressed Shift-JIS (when compressed=true) or plain Shift-JIS (when compressed=false)
-- into a list of { text = utf8_char, wide = bool }. Skips $S<nnn> and $d/$t control codes.
local function decode_chars(raw, compressed)
    local out, at = {}, 1
    while at <= #raw do
        local b = raw:byte(at)
        if b == 0 then
            break
        elseif b == 0x24 and at < #raw then -- '$' control code
            local nxt = raw:sub(at + 1, at + 1)
            if nxt == "S" and at + 4 <= #raw then
                at = at + 5
            elseif nxt == "n" or nxt == "d" then
                out[#out + 1] = { text = "\n", wide = false }
                at = at + 2
            else
                at = at + 2
            end
        elseif is_lead(b) and at < #raw then
            out[#out + 1] = { text = text.sjis(raw:sub(at, at + 1)), wide = true }
            at = at + 2
        elseif compressed and COMP_HIRA[b] then
            out[#out + 1] = { text = COMP_HIRA[b], wide = true }
            at = at + 1
        elseif b >= 0x20 and b <= 0x7e then
            out[#out + 1] = { text = string.char(b), wide = false }
            at = at + 1
        else
            at = at + 1
        end
    end
    return out
end

-- Parse a message buffer: optional "$t<speaker>$d" prefix followed by the body.
local function parse_message(raw)
    local speaker_raw, body_raw = raw:match("^%$t(.-)%$d(.*)$")
    local speaker
    if speaker_raw then
        local sp_chars = decode_chars(speaker_raw, true)
        local parts = {}
        for _, c in ipairs(sp_chars) do
            if c.text ~= "\n" then parts[#parts + 1] = c.text end
        end
        speaker = table.concat(parts)
        if speaker == "" then speaker = nil end
    else
        body_raw = raw
    end
    return speaker, decode_chars(body_raw, true)
end

-- Place message characters in the message window. Visual wraps omit newlines so words split
-- across rows stay intact for lookup. Wrapped rows start at column 0 (no hanging indent).
local function place_message(chars)
    local b, cells = reader.builder(), {}
    local col, row = 0, 0
    for _, c in ipairs(chars) do
        if c.text == "\n" then
            b:add("\n")
            cells[#cells + 1] = false
            row, col = row + 1, 0
        else
            local step = c.wide and 1 or 0.5
            local w = c.wide and MSG_PITCH or MSG_NARROW
            if col + step > MSG_PER_ROW and not HANG[c.text] then
                row, col = row + 1, 0
            end
            b:add(c.text)
            cells[#cells + 1] = {
                MSG_LEFT + col * MSG_PITCH,
                MSG_TOP + row * MSG_ROW_PITCH,
                w,
                MSG_HEIGHT,
            }
            col = col + step
        end
    end
    return b:text(), cells
end

local reported_key = nil
local pending_key, pending_since = nil, 0
local msg_laid = false
local choice_shown = nil
local choice_count_up = 0
local cursor_said = nil

local function withdraw_message()
    if msg_laid then
        reader.layout("message", nil)
        msg_laid = false
    end
end

local function withdraw_choice()
    if choice_shown then
        reader.layout("choice", nil)
        choice_shown = nil
    end
    choice_count_up = 0
end

local function report_cursor(active_count)
    local at
    if active_count > 0 then
        at = mem.u32(CHOICE_CURSOR) or 0xffffffff
        if at >= active_count then at = -1 end
    end
    if at == cursor_said then return end
    cursor_said = at
    if reader.cursor then reader.cursor(at) end
end

local function update_choice(menu_open)
    if menu_open then
        withdraw_choice()
        report_cursor(0)
        return false
    end
    local count = mem.u32(CHOICE_COUNT) or 0
    if count < 1 or count > CHOICE_MAX then
        withdraw_choice()
        report_cursor(0)
        return false
    end
    local raw = mem.cstr(CHOICE_TEXT, CHOICE_BUF_MAX) or ""
    if raw == "" then
        withdraw_choice()
        report_cursor(0)
        return false
    end

    local answers = {}
    local start = 1
    while true do
        local sep = raw:find("$d", start, true)
        if sep then
            answers[#answers + 1] = raw:sub(start, sep - 1)
            start = sep + 2
        else
            answers[#answers + 1] = raw:sub(start)
            break
        end
    end
    if #answers > count then
        for i = count + 1, #answers do answers[i] = nil end
    end
    choice_count_up = #answers
    report_cursor(choice_count_up)

    local top_y = mem.f32(CHOICE_TOP_Y) or 170
    if top_y < 10 or top_y > 380 then top_y = 170 end

    local key = string.format("%d:%s", choice_count_up, raw)
    if key == choice_shown then return true end
    choice_shown = key

    local b, cells = reader.builder(), {}
    for idx, ans_raw in ipairs(answers) do
        if idx > 1 then
            b:add("\n")
            cells[#cells + 1] = false
        end
        local chars = decode_chars(ans_raw, false)
        local x0 = CHOICE_LEFT + (idx - 1) * CHOICE_STAGGER_X
        local y0 = top_y + CHOICE_TEXT_DY + (idx - 1) * CHOICE_STEP_Y
        local col = 0
        for _, c in ipairs(chars) do
            if c.text ~= "\n" then
                local w = c.wide and CHOICE_PITCH or CHOICE_NARROW
                b:add(c.text)
                cells[#cells + 1] = { x0 + col * CHOICE_PITCH, y0, w, CHOICE_HEIGHT }
                col = col + (c.wide and 1 or 0.5)
            end
        end
    end

    withdraw_message()
    reader.emit{
        text = b:text(),
        channel = "choice",
        window = "choice",
        id = "choice:" .. text.hash(key),
    }
    reader.layout("choice", { space = { 640, 448 }, glyphs = cells })
    return true
end

reader.on_state_loaded(function()
    withdraw_message()
    withdraw_choice()
    reported_key, pending_key, pending_since = nil, nil, 0
    cursor_said = nil
end)

reader.on_frame(function(frame)
    local menu_open = (mem.u32(MENU_OPEN) or 0) ~= 0
    if update_choice(menu_open) then
        pending_key = nil
        return
    end
    if menu_open or (mem.u32(MSG_WAITING) or 0) ~= 1 then
        withdraw_message()
        pending_key = nil
        return
    end

    local raw = mem.cstr(MESSAGE_BUF, MESSAGE_MAX) or ""
    if raw == "" then
        withdraw_message()
        pending_key = nil
        return
    end

    local ptr = mem.u32(SCRIPT_PTR) or 0
    local key = string.format("%x:%s", ptr, raw)

    if key == reported_key then
        -- Restore layout if the window was temporarily hidden by a menu or backlog.
        if not msg_laid then
            local _, chars = parse_message(raw)
            local _, cells = place_message(chars)
            if #cells > 0 then
                reader.layout("message", { space = { 640, 448 }, box = MSG_BOX, glyphs = cells })
                msg_laid = true
            end
        end
        pending_key = nil
        return
    end

    if key ~= pending_key then
        pending_key, pending_since = key, frame
        return
    end
    if frame - pending_since < SHOWN_FRAMES then return end
    pending_key = nil

    local speaker, chars = parse_message(raw)
    local body, cells = place_message(chars)
    if body:match("^%s*$") then return end

    reported_key = key
    reader.emit{
        text = body,
        speaker = speaker,
        window = "message",
        id = text.hash(key),
    }
    reader.layout("message", { space = { 640, 448 }, box = MSG_BOX, glyphs = cells })
    msg_laid = true
end)
