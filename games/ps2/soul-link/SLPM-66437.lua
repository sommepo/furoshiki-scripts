-- reader: no hooks
-- reader: title Soul Link EXTENSION (Soul Link Extension)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-66437, disc version 1.00
-- reader: touch press
-- reader: buttons square triangle cross start up down circle
-- Touch controls: □ opens the system menu (SAVE/LOAD/OPTION/EXIT GAME/BACK), △ opens
-- the backlog, × hides the message window or cancels, START toggles auto mode, Up/Down
-- move in menus and choices, ○ confirms and advances.
--
-- Soul Link EXTENSION (Interchannel / Navel, PS2, 2006), SLPM-66437.
-- Program C35083A5.
--
-- The script is loaded into RAM; the current line's script pointer sits at 0x01E14A30,
-- the message state at 0x01E14A00 (0 = closed/cutscene, 1 = typing out, 2 = waiting for
-- input), the 1-based speaker ID at 0x01E14A1C (0 = narration, otherwise an index into
-- the Shift-JIS speaker pointer table at 0x001F0B10), and the pre-wrapped Shift-JIS
-- display text at 0x01E14A3C with ASCII 'd' (0x64) marking each visual row break.
--
-- 0x01E3229C (u8) is 1 while the message window is visible and 0 when hidden (×).
-- 0x01E322B8 (u8) is non-zero while the system menu (□) is open, and 0x01E5035E (u8)
-- is 0 while the backlog (△) is open (1 otherwise).
--
-- Choices live in two structures: 0x01E506E4 is 1 while a choice is active (0 otherwise),
-- 0x01E506E8 holds the answer count, and 0x01E506F0..0x01E506FC hold the centered choice
-- box origin and size (x, y, w, h in 640x448 space). The 0-based cursor sits at 0x01E0C8B4
-- (0xFFFFFFFF before the player moves onto an answer), and the Shift-JIS answer strings
-- sit in 256-byte slots at 0x01E0C8B8 + i * 0x100.
--
-- Not read: title screen, system menus, backlog screen, save/load screens, CG/scene gallery.

local BUILD = "C35083A5"
if reader.build_id ~= BUILD then
    error("this profile is for Soul Link EXTENSION SLPM-66437 (program " ..
          BUILD .. "), the game is " .. tostring(reader.build_id))
end

local MSG_STATE     = 0x01e14a00 -- 0 = closed, 1 = typing, 2 = waiting for input
local MSG_SPEAKER   = 0x01e14a1c -- 1-based speaker ID (0 = narration)
local MSG_PTR       = 0x01e14a30 -- pointer to current script command
local MSG_BUF       = 0x01e14a3c -- pre-wrapped Shift-JIS display text ('d' = row break)
local MSG_BUF_MAX   = 512

local SPEAKER_TABLE = 0x001f0b10 -- u32[] of Shift-JIS speaker name pointers (index 0 = NULL)
local SPEAKER_MAX   = 128

local MSG_VISIBLE   = 0x01e3229c -- u8: 1 when message window is visible, 0 when hidden (×)
local MENU_OPEN     = 0x01e322b8 -- u8: non-zero while system menu (□) is open
local BACKLOG_IDLE  = 0x01e5035e -- u8: 1 during normal play, 0 while backlog (△) is open

local CHOICE_ACTIVE = 0x01e506e4 -- 1 while a choice is on screen, 0 otherwise
local CHOICE_COUNT  = 0x01e506e8 -- number of answers
local CHOICE_X      = 0x01e506f0 -- choice text area left X (640x448)
local CHOICE_Y      = 0x01e506f4 -- choice text area top Y (640x448)
local CHOICE_CURSOR = 0x01e0c8b4 -- 0-based cursor index (0xFFFFFFFF = unlit)
local CHOICE_BASE   = 0x01e0c8b8 -- Shift-JIS answer strings, 0x100 bytes each
local CHOICE_STRIDE = 0x100
local CHOICE_MAX    = 8

-- Message window geometry in 640x448 space (measured from screenshots).
local MSG_LEFT      = 29
local MSG_TOP       = 328
local MSG_PITCH     = 21
local MSG_NARROW    = 10.5
local MSG_ROW_PITCH = 24
local MSG_HEIGHT    = 22
local MSG_BOX       = { 16, 316, 608, 120 }

-- Choice list glyph geometry in 640x448 space (origin comes from CHOICE_X / CHOICE_Y).
local CHOICE_PAD_X  = 2
local CHOICE_PAD_Y  = 2
local CHOICE_PITCH  = 21.5
local CHOICE_NARROW = 10.75
local CHOICE_STEP_Y = 24
local CHOICE_HEIGHT = 22

local SHOWN_FRAMES  = 3

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

local function read_speaker(id)
    if id == 0 or id >= SPEAKER_MAX then return nil end
    local ptr = mem.u32(SPEAKER_TABLE + id * 4) or 0
    if ptr < 0x100000 or ptr >= 0x400000 then return nil end
    local raw = mem.cstr(ptr, 64) or ""
    if raw == "" then return nil end
    return text.sjis(raw)
end

-- Decode pre-wrapped Shift-JIS message text ('d' marks visual row breaks) into
-- continuous UTF-8 text plus per-character cells in 640x448 space.
local function parse_message(raw)
    local b, cells = reader.builder(), {}
    local row, col = 0, 0
    local emitted = 0
    local at = 1
    while at <= #raw do
        local byte = raw:byte(at)
        if byte == 0 then
            break
        elseif byte == 0x64 then -- 'd' visual row break
            row = row + 1
            col = 0
            at = at + 1
        elseif is_lead(byte) and at < #raw then
            local ch = text.sjis(raw:sub(at, at + 1))
            if ch == "　" and emitted == 0 then
                -- Narration indents by one fullwidth space; keep cell alignment without emitting it.
                col = col + 1
            elseif ch ~= "" then
                b:add(ch)
                cells[#cells + 1] = {
                    MSG_LEFT + col * MSG_PITCH,
                    MSG_TOP + row * MSG_ROW_PITCH,
                    MSG_PITCH,
                    MSG_HEIGHT,
                }
                emitted = emitted + 1
                col = col + 1
            end
            at = at + 2
        elseif byte >= 0x20 and byte < 0x7f then
            b:add(string.char(byte))
            cells[#cells + 1] = {
                MSG_LEFT + col * MSG_PITCH,
                MSG_TOP + row * MSG_ROW_PITCH,
                MSG_NARROW,
                MSG_HEIGHT,
            }
            emitted = emitted + 1
            col = col + 0.5
            at = at + 1
        else
            at = at + 1
        end
    end
    return b:text(), cells
end

local function append_choice_line(b, cells, raw, x0, y0)
    local col = 0
    local at = 1
    while at <= #raw do
        local byte = raw:byte(at)
        if byte == 0 then
            break
        elseif is_lead(byte) and at < #raw then
            local ch = text.sjis(raw:sub(at, at + 1))
            if ch ~= "" then
                b:add(ch)
                cells[#cells + 1] = { x0 + col * CHOICE_PITCH, y0, CHOICE_PITCH, CHOICE_HEIGHT }
                col = col + 1
            end
            at = at + 2
        elseif byte >= 0x20 and byte < 0x7f then
            b:add(string.char(byte))
            cells[#cells + 1] = { x0 + col * CHOICE_PITCH, y0, CHOICE_NARROW, CHOICE_HEIGHT }
            col = col + 0.5
            at = at + 1
        else
            at = at + 1
        end
    end
end

local msg_laid        = false
local reported_key    = nil
local pending_key     = nil
local pending_since   = 0
local choice_shown    = nil
local choice_laid     = false
local cursor_said     = nil

local function withdraw_message()
    if msg_laid then
        reader.layout("message", nil)
        msg_laid = false
    end
end

local function hide_choice()
    if choice_laid then
        reader.layout("choice", nil)
        choice_laid = false
    end
    if cursor_said ~= nil then
        cursor_said = nil
        if reader.cursor then reader.cursor(nil) end
    end
end

local function withdraw_choice()
    hide_choice()
    choice_shown = nil
end

-- True while the system menu or the backlog lies over the text.
local function covered()
    return (mem.u8(MENU_OPEN) or 0) ~= 0 or (mem.u8(BACKLOG_IDLE) or 0) == 0
end

local function update_choice()
    if (mem.u32(CHOICE_ACTIVE) or 0) ~= 1 then
        withdraw_choice()
        return false
    end
    -- The choice stays active under a menu: its places go, and come back without a new report.
    if covered() then
        hide_choice()
        return true
    end
    local count = mem.u32(CHOICE_COUNT) or 0
    if count < 1 or count > CHOICE_MAX then
        withdraw_choice()
        return false
    end

    local bx = mem.u32(CHOICE_X) or 0
    local by = mem.u32(CHOICE_Y) or 0
    if bx >= 640 or by >= 448 then
        withdraw_choice()
        return false
    end

    local answers = {}
    for i = 0, count - 1 do
        local raw = mem.cstr(CHOICE_BASE + i * CHOICE_STRIDE, CHOICE_STRIDE) or ""
        if raw == "" then
            withdraw_choice()
            return false
        end
        answers[#answers + 1] = raw
    end

    local cur = mem.u32(CHOICE_CURSOR) or 0xffffffff
    local cursor = (cur < count) and cur or -1
    if cursor ~= cursor_said then
        cursor_said = cursor
        if reader.cursor then reader.cursor(cursor) end
    end

    local key = string.format("%d:%d:%d:%s", count, bx, by, table.concat(answers, "\0"))
    if key == choice_shown and choice_laid then return true end

    local b, cells = reader.builder(), {}
    for idx, ans_raw in ipairs(answers) do
        if idx > 1 then
            b:add("\n")
            cells[#cells + 1] = false
        end
        append_choice_line(b, cells, ans_raw, bx + CHOICE_PAD_X, by + CHOICE_PAD_Y + (idx - 1) * CHOICE_STEP_Y)
    end

    withdraw_message()
    if key ~= choice_shown then
        reader.emit{
            text = b:text(),
            channel = "choice",
            window = "choice",
            id = "choice:" .. text.hash(key),
        }
        choice_shown = key
    end
    reader.layout("choice", { space = { 640, 448 }, glyphs = cells })
    choice_laid = true
    return true
end

reader.on_state_loaded(function()
    withdraw_message()
    withdraw_choice()
    reported_key, pending_key, pending_since = nil, nil, 0
end)

reader.on_frame(function(frame)
    if update_choice() then
        pending_key = nil
        return
    end

    if (mem.u8(MSG_VISIBLE) or 0) == 0 or covered() or (mem.u32(MSG_STATE) or 0) ~= 2 then
        withdraw_message()
        pending_key = nil
        return
    end

    local raw = mem.cstr(MSG_BUF, MSG_BUF_MAX) or ""
    if raw == "" then
        withdraw_message()
        pending_key = nil
        return
    end

    local spk_id = mem.u32(MSG_SPEAKER) or 0
    local ptr = mem.u32(MSG_PTR) or 0
    local key = string.format("%x:%d:%s", ptr, spk_id, raw)

    if key == reported_key then
        -- Restore layout when returning from system menu, backlog, or hidden window.
        if not msg_laid then
            local _, cells = parse_message(raw)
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

    local body, cells = parse_message(raw)
    if body:match("^%s*$") then return end

    local speaker = read_speaker(spk_id)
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
