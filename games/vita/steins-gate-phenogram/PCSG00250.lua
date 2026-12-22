-- reader: no hooks
-- reader: title STEINS;GATE 線形拘束のフェノグラム (Steins;Gate: Linear Bounded Phenogram)
-- reader: reads Dialogue, narration, speakers, furigana, phone calls, mails and the replies they offer
-- reader: version PCSG00250, 1.00
-- reader: touch press
-- STEINS;GATE 線形拘束のフェノグラム (5pb. / MAGES., PS Vita, 2013), PCSG00250 v1.00,
-- eboot.bin module NID EAA927FE.
--
-- Everything is read once a frame from the program's data segment, reader.module("data") on a
-- real Vita and 0x810E9000 in Vita3K. No hooks. The addresses below are Vita3K's.
--
-- Text is a list of 16-bit values. Below 0x8000 a value is the number of a cell in the game's
-- font sheet, whose order is the game's own: PCSG00250.charset, beside this script, has the
-- character of each cell, one line for each. From 0x8000 on it is a command (T_... below).
--
-- The message on screen is laid out at 0x81468B90: the number of values, then pointers to the
-- values, to the size and to the place of each one, in a picture of 1280x720. The game types a
-- line out over a list that is complete from the start.
--
-- The flags of the game's scripts are bits (pointer at 0x814BFC84), their variables are 32-bit
-- numbers (pointer at 0x8126C8E8). Flags say whether a message is up, whether the player has
-- hidden the window, and whether the system menu or one of its screens is open.
--
-- The TIPS screen lays its text out in the same list, and the list still has that text after
-- the screen is closed, while the window shows the message again. So the message and its places
-- are kept until the flag drops or the list gets a third text.
--
-- Some scenes write over the whole screen, one text under the other until the page is full. The
-- list has only the newest text. Between two texts of a page the flag that a message is up drops
-- for a frame or two, and at the page's end for about 16. The last text of a page ends with a
-- command of its own. So a text that comes after a short drop, below the one before it and with the
-- same left edge, joins those on screen, each in a window of its own.
--
-- The phone: variables say whether it is up, which of its screens it shows, which mail, and
-- which row is the first on screen. The mails are strings of the phone's script. The game wraps
-- them on a grid of 24-pixel cells, which is done again here for their places. The words that a
-- mail offers for a reply go out as a choice, with the word that is lit as its cursor.
--
-- Not read: the TIPS, the message history, the menus, and the phone's lists and settings.

local BUILD = "EAA927FE"
if reader.build_id ~= BUILD then
    error("this script is for STEINS;GATE 線形拘束のフェノグラム, PCSG00250 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local segment = reader.module("data")
local DATA = segment and segment.base or (reader.base + 0xE9000)

-- The message.
local MSG = DATA + 0x37FB90          -- 0x81468B90
local MSG_COUNT = 0x04               -- number of values
local MSG_VALUES = 0x18              -- pointer, u16 each
local MSG_SIZES = 0x20               -- pointer, 4 x i32 each: in the font, then as drawn
local MSG_PLACES = 0x24              -- pointer, 2 x i32 each
local MSG_MAX = 1024
local SPACE = { 1280, 720 }
local HOLD = 8                       -- frames a text stands before it is read; skipping is faster

local T_LINE_BREAK, T_NAME, T_TEXT, T_END = 0x8000, 0x8001, 0x8002, 0x8003
local T_PAGE_END = 0x8008
local PAGE_GAP = 8                  -- frames without a message after which a page is gone
local T_RUBY_BASE, T_RUBY_TEXT, T_RUBY_END = 0x8009, 0x800A, 0x800B
local T_EMPHASIS = 0x801E            -- the first value under dots
local DOT = "\u{2022}"               -- furigana of these alone is emphasis, not a reading

-- The flags of the scripts.
local FLAGS = DATA + 0x3D6C84        -- 0x814BFC84, pointer
local F_MESSAGE = 1213               -- a message is up
local F_HIDDEN = 1244                -- its window is hidden by the player
local F_COVERS = { 1208, 1223, 1237, 1810 } -- system menu (two), a screen of it, message history
local FLAG_FIRST_BYTE, FLAG_BYTES = 150, 80

-- The variables of the scripts.
local WORK = DATA + 0x1838E8         -- 0x8126C8E8, pointer
local W_PHONE = 6404                 -- how far the phone is slid in, PHONE_OPEN when it is there
local W_SCREEN = 6405                -- the phone's screen, S_... below
local W_MAIL, W_MAIL_ROW = 6410, 6416   -- the mail it shows, the first row on screen
local W_REPLY, W_REPLY_ROW = 6420, 6421 -- the same for a reply that is not sent yet
local W_COUNT = 18
local PHONE_OPEN = 20
local S_SENT, S_RECEIVED, S_REPLY, S_OFFERS = 4, 5, 22, 27 -- 27: a mail whose words can be answered

-- The mails.
local SCRIPTS = DATA + 0x435A38      -- 0x8151EA38, pointers to the loaded scripts
local PHONE_SCRIPT = DATA + 0x203A30 -- 0x812ECA30, which of them is the phone's
local SC3 = 0x00334353               -- "SC3\0"
local MAILS = DATA + 0x1FA110        -- 0x812E3110, one record for each mail
local MAIL_SIZE, MAIL_KIND, MAIL_STRING = 56, 0, 16
local KIND_REPLY = 3
local MAIL_COUNT = DATA + 0x384C40   -- 0x8146DC40
local LIT_WORD = DATA + 0x384D28     -- 0x8146DD28
local NO_WORD = 0xFF
local ANSWERED, ANSWERED_SIZE = DATA + 0x386C9C, 5 -- 0x8146FC9C, 1 once a mail is answered
local CELL, ROWS, LEFT, TOP, WIDTH = 24, 12, 907, 176, 276
local INDENT = 24                    -- the subject stands beside an icon
local HALF_WIDTH = 128               -- cells 1 to 127 take half the width

local charset = {}
do
    local data = reader.data("charset")
    if not data then
        error("STEINS;GATE 線形拘束のフェノグラム needs its character table, PCSG00250.charset, " ..
              "beside this script: the game's text is numbers of its own font")
    end
    local i = 0
    for entry in data:gmatch("([^\n]*)\n") do charset[i] = entry; i = i + 1 end
end

local function char_of(v)
    local c = charset[v]
    return (c and c ~= "") and c or "\u{3013}"
end

-- The scripts' flags as a function of their number.
local function flags()
    local at = mem.u32(FLAGS) or 0
    local bytes = at ~= 0 and mem.read(at + FLAG_FIRST_BYTE, FLAG_BYTES)
    if not bytes or #bytes < FLAG_BYTES then return function() return false end end
    return function(n)
        return bytes:byte((n >> 3) - FLAG_FIRST_BYTE + 1) >> (n & 7) & 1 == 1
    end
end

local function is_covered(flag)
    for _, n in ipairs(F_COVERS) do
        if flag(n) then return true end
    end
    return false
end

-- A message's values as its speaker, its text with furigana, and for each character of the text
-- the value it came from (0 for a line break).
local function parse(raw, count)
    local values = { string.unpack("<" .. string.rep("H", count), raw) }
    local i = 1
    local function characters()
        local out, from = {}, {}
        while i <= count and values[i] < 0x8000 do
            local c = char_of(values[i])
            out[#out + 1] = c
            for _ = 1, text.len(c) do from[#from + 1] = i end
            i = i + 1
        end
        return table.concat(out), from
    end
    local speaker
    if values[1] == T_NAME then
        i = 2
        speaker = characters()
        while i <= count and values[i] ~= T_TEXT do i = i + 1 end
        i = i + 1
        if speaker == "" then speaker = nil end
    end
    local b, sources = reader.builder(), {}
    while i <= count do
        local v = values[i]
        if v == T_END then
            break
        elseif v == T_RUBY_BASE then
            i = i + 1
            if values[i] == T_EMPHASIS then i = i + 1 end
            local under, from = characters()
            local reading = ""
            if values[i] == T_RUBY_TEXT then
                i = i + 1
                reading = characters()
            end
            if reading:gsub(DOT, "") == "" then reading = "" end
            if reading ~= "" and under ~= "" then b:add_ruby(under, reading) else b:add(under) end
            for _, s in ipairs(from) do sources[#sources + 1] = s end
        elseif v < 0x8000 then
            local run, from = characters()
            b:add(run)
            for _, s in ipairs(from) do sources[#sources + 1] = s end
        else
            if v == T_LINE_BREAK then
                b:add("\n")
                sources[#sources + 1] = 0
            end
            i = i + 1
        end
    end
    return speaker, b, sources
end

-- raw: the message that was read. other: what the TIPS screen left in the list. now: a text that
-- has not stood long enough yet. page: the texts on screen, { window, layout, left, bottom } each.
local line = { page = {} }

-- The cells of a text, its left edge, and the top of its first row and of its last.
local function message_cells(sources, count)
    local places = mem.read(mem.u32(MSG + MSG_PLACES), count * 8)
    local sizes = mem.read(mem.u32(MSG + MSG_SIZES), count * 16)
    local g, left, top, bottom = {}, nil, nil, nil
    for k, s in ipairs(sources) do
        g[k] = false
        if s > 0 then
            local x, y = string.unpack("<i4i4", places, s * 8 - 7)
            local w, h = string.unpack("<i4i4", sizes, s * 16 - 7)
            if w > 0 then
                g[k] = { x, y, w, h }
                left = math.min(left or x, x)
                top, bottom = math.min(top or y, y), math.max(bottom or y, y)
            end
        end
    end
    return { space = SPACE, glyphs = g }, left or 0, top or 0, bottom or 0
end

local function withdraw_page()
    if not line.placed then return end
    for _, p in ipairs(line.page) do reader.layout(p.window, nil) end
    line.placed = nil
end

local function place_page()
    if line.placed then return end
    for _, p in ipairs(line.page) do reader.layout(p.window, p.layout) end
    line.placed = true
end

local function message_frame(flag, covered)
    if not flag(F_MESSAGE) or covered or flag(F_HIDDEN) then
        withdraw_page()
        if not flag(F_MESSAGE) then
            line.raw, line.other = nil, nil
            line.gap = (line.gap or 0) + 1
            if line.gap > PAGE_GAP or line.page_end then line.page, line.page_end = {}, nil end
        end
        if covered then line.covered = true end
        line.now = nil
        return
    end
    line.gap = 0
    local count = mem.u32(MSG + MSG_COUNT) or 0
    if count == 0 or count > MSG_MAX then return end
    local raw = mem.read(mem.u32(MSG + MSG_VALUES), count * 2)
    if not raw or #raw < count * 2 then return end
    if line.covered then
        line.covered = nil
        line.other = line.raw and raw
    end
    if line.raw and (raw == line.raw or raw == line.other) then
        place_page()
        return
    end
    if raw ~= line.now then line.now, line.frames = raw, 0 end
    line.frames = line.frames + 1
    if line.frames < HOLD then return end
    line.raw, line.other = raw, nil
    line.page_end = string.unpack("<I2", raw, #raw - 1) == T_PAGE_END
    local speaker, b, sources = parse(raw, count)
    if b:length() == 0 then return end
    local layout, left, top, bottom = message_cells(sources, count)
    local page = line.page
    if #page > 0 and (left ~= page[1].left or top <= page[#page].bottom) then
        withdraw_page()
        page = {}
        line.page = page
    end
    place_page()
    local window = #page == 0 and "message" or "message" .. #page + 1
    reader.emit{ text = b:text(), speaker = speaker, ruby = b:ruby(), window = window }
    reader.layout(window, layout)
    page[#page + 1] = { window = window, layout = layout, left = left, bottom = bottom }
end

-- A string of a loaded script as values. There a character is two bytes, the high one first and
-- with its top bit set, a command one byte below 0x80, and 0xFF ends the string.
local function script_string(script, index)
    local table_at = mem.u32(script + 4)
    local at = table_at and mem.u32(script + table_at + index * 4)
    local raw = at and mem.read(script + at, 2048)
    if not raw then return nil end
    local tokens, i = {}, 1
    while i < #raw do
        local b = raw:byte(i)
        if b == 0xff then break end
        if b >= 0x80 then
            tokens[#tokens + 1] = (b & 0x7f) << 8 | raw:byte(i + 1)
            i = i + 2
        else
            tokens[#tokens + 1] = 0x8000 + b
            i = i + 1
        end
    end
    return tokens
end

-- A string's characters as the phone wraps them: { character, x, row, width, number of the marked
-- word it belongs to }. No rule keeps punctuation from the start of a row. Also the next free row.
local function wrap(tokens, x0, width, row)
    local out, x, word, words = {}, 0, nil, 0
    for _, v in ipairs(tokens) do
        if v == T_LINE_BREAK then
            out[#out + 1] = { "\n" }
            x, row = 0, row + 1
        elseif v == T_RUBY_BASE then word = words
        elseif v == T_RUBY_END then word, words = nil, words + 1
        elseif v < 0x8000 then
            local w = (v ~= 0 and v < HALF_WIDTH) and CELL // 2 or CELL
            if x + w > width then x, row = 0, row + 1 end
            out[#out + 1] = { char_of(v), x0 + x, row, w, word }
            x = x + w
        end
    end
    return out, row + 1
end

-- shown: the mail on screen. at: its text and cells. placed, asked: what is reported.
local mail = {}

local function load_mail(shown, is_reply)
    local slot = mem.u32(PHONE_SCRIPT)
    local script = slot and mem.u32(SCRIPTS + slot * 4) or 0
    if script == 0 or mem.u32(script) ~= SC3 then return nil end
    local first = mem.u32(MAILS + shown * MAIL_SIZE + MAIL_STRING)
    local subject = script_string(script, first)
    local name = script_string(script, first + 1)
    local body = script_string(script, first + 2)
    if not (subject and name and body) then return nil end
    -- A received mail begins with its date and sender, a reply with its addressee.
    local cells, row = wrap(subject, LEFT + INDENT, WIDTH - INDENT, is_reply and 1 or 2)
    if #cells > 0 then cells[#cells + 1] = { "\n" } end
    for _, c in ipairs((wrap(body, LEFT, WIDTH, row))) do cells[#cells + 1] = c end
    local who, out, words = {}, {}, {}
    for _, v in ipairs(name) do if v < 0x8000 then who[#who + 1] = char_of(v) end end
    for _, c in ipairs(cells) do
        out[#out + 1] = c[1]
        if c[5] then
            words[c[5] + 1] = words[c[5] + 1] or {}
            table.insert(words[c[5] + 1], c)
        end
    end
    local choice, answers = {}, {}
    for k, word in ipairs(words) do
        if k > 1 then choice[#choice + 1] = { "\n" } end
        for _, c in ipairs(word) do choice[#choice + 1] = c end
    end
    for _, c in ipairs(choice) do answers[#answers + 1] = c[1] end
    return { cells = cells, text = table.concat(out), who = #who > 0 and table.concat(who) or nil,
        choice = #choice > 0 and choice or nil, answers = table.concat(answers) }
end

local function mail_cells(cells, first)
    local g = {}
    for _, c in ipairs(cells) do
        local row = c[3] and c[3] - first
        local cell = row and row >= 0 and row < ROWS and { c[2], TOP + row * CELL, c[4], CELL } or false
        for _ = 1, text.len(c[1]) do g[#g + 1] = cell end
    end
    return { space = SPACE, glyphs = g }
end

local function withdraw_choice()
    if not mail.asked then return end
    reader.layout("choice", nil)
    reader.cursor(nil)
    mail.asked, mail.cursor = nil, nil
end

local function withdraw_mail()
    if mail.placed then reader.layout("mail", nil); mail.placed = nil end
    withdraw_choice()
end

local function mail_frame(covered)
    local work = mem.u32(WORK) or 0
    local vars = work ~= 0 and mem.read(work + W_PHONE * 4, W_COUNT * 4)
    if vars and #vars < W_COUNT * 4 then vars = nil end
    local function var(n) return (string.unpack("<I4", vars, (n - W_PHONE) * 4 + 1)) end
    local screen = vars and not covered and var(W_PHONE) == PHONE_OPEN and var(W_SCREEN)
    local is_reply = screen == S_REPLY
    local shown = (is_reply or screen == S_RECEIVED or screen == S_SENT or screen == S_OFFERS)
        and var(is_reply and W_REPLY or W_MAIL)
    if not shown or shown >= (mem.u32(MAIL_COUNT) or 0) then
        withdraw_mail()
        mail.shown = nil
        return
    end
    if shown ~= mail.shown then
        withdraw_mail()
        mail.shown, mail.frames, mail.at = shown, 0, nil
    end
    mail.frames = mail.frames + 1
    if mail.frames < HOLD then return end
    if not mail.at then
        mail.at = load_mail(shown, is_reply)
        if not mail.at then return end
        local sent = is_reply or mem.u32(MAILS + shown * MAIL_SIZE + MAIL_KIND) == KIND_REPLY
        reader.emit{
            text = mail.at.text,
            speaker = not sent and mail.at.who or nil,
            channel = "mail",
            id = "mail-" .. shown,
            window = "mail",
            meta = { mail = shown, kind = sent and "reply" or "received", to = sent and mail.at.who or nil },
        }
    end
    local first = var(is_reply and W_REPLY_ROW or W_MAIL_ROW)
    local moved = first ~= mail.first
    mail.first = first
    if moved or not mail.placed then
        reader.layout("mail", mail_cells(mail.at.cells, first))
        mail.placed = true
    end
    local ask = screen == S_OFFERS and mail.at.choice and mem.u8(ANSWERED + shown * ANSWERED_SIZE) == 0
    if ask then
        if not mail.asked then
            reader.emit{ text = mail.at.answers, channel = "choice", id = "choice:mail-" .. shown, window = "choice" }
        end
        if moved or not mail.asked then reader.layout("choice", mail_cells(mail.at.choice, first)) end
        mail.asked = true
        local cursor = mem.u32(LIT_WORD) or NO_WORD
        if cursor ~= mail.cursor then
            mail.cursor = cursor
            reader.cursor(cursor ~= NO_WORD and cursor or -1)
        end
    else
        withdraw_choice()
    end
end

reader.on_frame(function()
    local flag = flags()
    local covered = is_covered(flag)
    message_frame(flag, covered)
    mail_frame(covered)
end)
