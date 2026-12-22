-- reader: no hooks
-- reader: title 乙女はお姉さまに恋してる (Otome wa Boku ni Koishiteru)
-- reader: reads Dialogue, narration, speakers, furigana, and choices
-- reader: version SLPM-66165, disc version 1.00
-- reader: touch press
-- reader: buttons square triangle cross start up down circle
-- Touch controls: □ opens the system menu (save/load/config/quit), △ opens the backlog,
-- × hides the message window (and cancels in menus), START toggles auto mode, Up/Down move
-- in menus and choices, ○ confirms and advances.
--
-- 乙女はお姉さまに恋してる (Alchemist / Caramel Box, PS2, 2005), SLPM-66165.
-- Program D1B6EB1D.
--
-- The script is loaded into EE RAM. Text commands have opcode 0x0025 at [0x002B314C]:
--   +0: u16 opcode (0x0025), +2: u32 line id, +6: u16 word count, +8: Shift-JIS
--   `n<speaker>m<body>` (or continuation body without `n...m` after a `k` pause).
-- The engine formats the current line with its exact visual row wraps into 0x01EA6860:
--   each row starts with `m` (normal row) or `M` (row containing furigana, shifted +11 px
--   down to leave room for the ruby) and ends with `d`; furigana is `<base_ruby>`.
--
-- 0x002B3124 is the UI mode: 0 in normal play, 1 in the system menu (□), 2 in the backlog
-- (△), 3 while the message window is hidden (×). 0x002B3238 is 1 while the message window
-- is waiting for input (0 while typing out or during choices).
--
-- Choices live at 0x002B3330..0x002B3340:
--   0x002B3334: 1 while a choice is active, 0 otherwise
--   0x002B3340: number of answers
--   0x002B333C: 0-based cursor index (0xFFFFFFFF before the d-pad highlights an answer)
--   0x002B3330: pointer into the script's 0x0023 SELECT payload (u16[count] branch IDs,
--               followed by `count` entries of [u16 word_len][Shift-JIS text]).
--
-- Not read: title screen, system menus, backlog screen, and chapter title banners.

local BUILD = "D1B6EB1D"
if reader.build_id ~= BUILD then
    error("this profile is for Otome wa Boku ni Koishiteru SLPM-66165 (program " ..
          BUILD .. "), the game is " .. tostring(reader.build_id))
end

local UI_MODE       = 0x002b3124 -- 0=normal, 1=system menu, 2=backlog, 3=window hidden
local SCRIPT_PTR    = 0x002b314c -- pointer to current 0x0025 text command in loaded script
local MSG_WAITING   = 0x002b3238 -- 1 while message window is shown and waiting for input
local DISPLAY_BUF   = 0x01ea6860 -- engine's pre-wrapped display buffer (`m`/`M` rows, `d` end)
local DISPLAY_MAX   = 512
local SCRIPT_STR_MAX = 256
local RAM_LO, RAM_HI = 0x00100000, 0x01f00000

local CHOICE_PTR    = 0x002b3330 -- pointer to SELECT payload (branch IDs + length-prefixed answers)
local CHOICE_ACTIVE = 0x002b3334 -- 1 while a choice is up
local CHOICE_CURSOR = 0x002b333c -- 0-based cursor index, 0xFFFFFFFF until d-pad moves
local CHOICE_COUNT  = 0x002b3340 -- number of answers
local CHOICE_MAX    = 8

-- Message window geometry in 640x448 space (measured from screenshots).
local MSG_LEFT      = 41
local MSG_TOP       = 334
local MSG_PITCH     = 21
local MSG_NARROW    = 10.5
local MSG_ROW_PITCH = 23
local MSG_RUBY_PAD  = 11
local MSG_HEIGHT    = 22
local MSG_BOX       = { 24, 326, 592, 114 }

-- Choice geometry in 640x448 space (measured from screenshots).
local CHOICE_CENTER_X = 246
local CHOICE_TOP_Y    = 110
local CHOICE_STEP_Y   = 45
local CHOICE_PITCH    = 24
local CHOICE_NARROW   = 12
local CHOICE_HEIGHT   = 22

local SHOWN_FRAMES = 4

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- Decode plain Shift-JIS into a list of { text = utf8_char, wide = bool }.
local function decode_sjis(raw)
    local out, at = {}, 1
    while at <= #raw do
        local b = raw:byte(at)
        if b == 0 then
            break
        elseif is_lead(b) and at < #raw then
            out[#out + 1] = { text = text.sjis(raw:sub(at, at + 1)), wide = true }
            at = at + 2
        elseif b >= 0x20 and b <= 0x7e then
            out[#out + 1] = { text = string.char(b), wide = false }
            at = at + 1
        else
            at = at + 1
        end
    end
    return out
end

-- Split the engine's display buffer into rows: { ruby = bool, raw = string }.
-- Each row starts with 'm' (normal) or 'M' (contains furigana) and ends with 'd'.
local function split_display_rows(buf)
    local rows = {}
    local at = 1
    while at <= #buf do
        local b = buf:byte(at)
        if b == 0x6d or b == 0x4d then -- 'm' or 'M'
            local has_ruby = (b == 0x4d)
            at = at + 1
            local start = at
            while at <= #buf do
                local c = buf:byte(at)
                if is_lead(c) and at < #buf then
                    at = at + 2
                elseif c == 0x64 then -- 'd' end-of-row marker
                    break
                else
                    at = at + 1
                end
            end
            rows[#rows + 1] = { ruby = has_ruby, raw = buf:sub(start, at - 1) }
            if at <= #buf and buf:byte(at) == 0x64 then
                at = at + 1
            end
        else
            at = at + 1
        end
    end
    return rows
end

-- Build text, ruby spans, and character cells from the display rows.
-- Visual wraps omit newlines so words split across rows stay intact for lookup.
local function layout_display(buf)
    local rows = split_display_rows(buf)
    local b, cells = reader.builder(), {}
    local y = MSG_TOP
    for _, row in ipairs(rows) do
        if row.ruby then
            y = y + MSG_RUBY_PAD
        end
        local col = 0
        local raw = row.raw
        local at = 1
        while at <= #raw do
            local ch = raw:byte(at)
            if ch == 0x3c then -- '<base_ruby>'
                local close = raw:find(">", at + 1, true)
                local sep = close and raw:find("_", at + 1, true)
                if close and sep and sep < close then
                    local base_raw = raw:sub(at + 1, sep - 1)
                    local ruby_raw = raw:sub(sep + 1, close - 1)
                    local base_chars = decode_sjis(base_raw)
                    local ruby_chars = decode_sjis(ruby_raw)
                    local base_parts, ruby_parts = {}, {}
                    for _, c in ipairs(base_chars) do
                        base_parts[#base_parts + 1] = c.text
                        local w = c.wide and MSG_PITCH or MSG_NARROW
                        cells[#cells + 1] = { MSG_LEFT + col * MSG_PITCH, y, w, MSG_HEIGHT }
                        col = col + (c.wide and 1 or 0.5)
                    end
                    for _, c in ipairs(ruby_chars) do
                        ruby_parts[#ruby_parts + 1] = c.text
                    end
                    local base_str = table.concat(base_parts)
                    local ruby_str = table.concat(ruby_parts)
                    if ruby_str ~= "" and base_str ~= "" then
                        b:add_ruby(base_str, ruby_str)
                    elseif base_str ~= "" then
                        b:add(base_str)
                    end
                    at = close + 1
                else
                    b:add("<")
                    cells[#cells + 1] = { MSG_LEFT + col * MSG_PITCH, y, MSG_NARROW, MSG_HEIGHT }
                    col = col + 0.5
                    at = at + 1
                end
            elseif is_lead(ch) and at < #raw then
                b:add(text.sjis(raw:sub(at, at + 1)))
                cells[#cells + 1] = { MSG_LEFT + col * MSG_PITCH, y, MSG_PITCH, MSG_HEIGHT }
                col = col + 1
                at = at + 2
            elseif ch >= 0x20 and ch <= 0x7e then
                b:add(string.char(ch))
                cells[#cells + 1] = { MSG_LEFT + col * MSG_PITCH, y, MSG_NARROW, MSG_HEIGHT }
                col = col + 0.5
                at = at + 1
            else
                at = at + 1
            end
        end
        y = y + MSG_ROW_PITCH
    end
    return b:text(), b:ruby(), cells
end

-- Extract the speaker from the current 0x0025 script instruction (`n<speaker>m<body>`).
-- Returns (has_header, speaker_or_nil). On inline continuations after `k`, has_header is false.
local function read_speaker(ptr)
    if ptr < RAM_LO or ptr >= RAM_HI then return false, nil end
    if (mem.u16(ptr) or 0) ~= 0x0025 then return false, nil end
    local raw = mem.cstr(ptr + 8, SCRIPT_STR_MAX) or ""
    if raw:byte(1) ~= 0x6e then return false, nil end -- 'n'
    local at = 2
    while at <= #raw do
        local b = raw:byte(at)
        if is_lead(b) and at < #raw then
            at = at + 2
        elseif b == 0x6d then -- 'm'
            if at == 2 then return true, nil end
            local sp_chars = decode_sjis(raw:sub(2, at - 1))
            local parts = {}
            for _, c in ipairs(sp_chars) do parts[#parts + 1] = c.text end
            local sp = table.concat(parts)
            return true, (sp ~= "" and sp or nil)
        else
            at = at + 1
        end
    end
    return false, nil
end

local reported_key = nil
local pending_key, pending_since = nil, 0
local last_speaker = nil
local msg_laid = false
local choice_shown = nil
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

local function update_choice(ui_mode)
    if ui_mode ~= 0 or (mem.u32(CHOICE_ACTIVE) or 0) ~= 1 then
        withdraw_choice()
        report_cursor(0)
        return false
    end
    local count = mem.u32(CHOICE_COUNT) or 0
    local ptr = mem.u32(CHOICE_PTR) or 0
    if count < 1 or count > CHOICE_MAX or ptr < RAM_LO or ptr >= RAM_HI then
        withdraw_choice()
        report_cursor(0)
        return false
    end

    local answers = {}
    local at = ptr + count * 2 -- skip u16[count] branch IDs
    for i = 1, count do
        local wlen = mem.u16(at) or 0
        if wlen < 1 or wlen > 128 then break end
        local raw = mem.cstr(at + 2, wlen * 2) or ""
        answers[i] = raw
        at = at + wlen * 2
    end
    if #answers == 0 then
        withdraw_choice()
        report_cursor(0)
        return false
    end

    report_cursor(#answers)
    local key = string.format("%x:%s", ptr, table.concat(answers, "\n"))
    if key == choice_shown then return true end
    choice_shown = key

    local b, cells = reader.builder(), {}
    for idx, ans_raw in ipairs(answers) do
        if idx > 1 then
            b:add("\n")
            cells[#cells + 1] = false
        end
        local chars = decode_sjis(ans_raw)
        local cols = 0
        for _, c in ipairs(chars) do cols = cols + (c.wide and 1 or 0.5) end
        local x0 = CHOICE_CENTER_X - (cols * CHOICE_PITCH) / 2
        local y0 = CHOICE_TOP_Y + (idx - 1) * CHOICE_STEP_Y
        local col = 0
        for _, c in ipairs(chars) do
            local w = c.wide and CHOICE_PITCH or CHOICE_NARROW
            b:add(c.text)
            cells[#cells + 1] = { x0 + col * CHOICE_PITCH, y0, w, CHOICE_HEIGHT }
            col = col + (c.wide and 1 or 0.5)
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
    last_speaker = nil
    cursor_said = nil
end)

reader.on_frame(function(frame)
    local ui_mode = mem.u32(UI_MODE) or 0
    if update_choice(ui_mode) then
        pending_key = nil
        return
    end
    if ui_mode ~= 0 or (mem.u32(MSG_WAITING) or 0) ~= 1 then
        withdraw_message()
        pending_key = nil
        return
    end

    local buf = mem.cstr(DISPLAY_BUF, DISPLAY_MAX) or ""
    if buf == "" then
        withdraw_message()
        pending_key = nil
        return
    end

    local ptr = mem.u32(SCRIPT_PTR) or 0
    local key = string.format("%x:%s", ptr, buf)

    if key == reported_key then
        if not msg_laid then
            local _, _, cells = layout_display(buf)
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

    local body, ruby, cells = layout_display(buf)
    if body:match("^%s*$") then return end

    local has_hdr, sp = read_speaker(ptr)
    if has_hdr then
        last_speaker = sp
    end

    reported_key = key
    reader.emit{
        text = body,
        ruby = ruby,
        speaker = last_speaker,
        window = "message",
        id = text.hash(key),
    }
    reader.layout("message", { space = { 640, 448 }, box = MSG_BOX, glyphs = cells })
    msg_laid = true
end)
