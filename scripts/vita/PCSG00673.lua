-- reader: no hooks
-- reader: title STEINS;GATE 0
-- reader: reads Dialogue, narration, speakers, furigana, full pages, RINE messages and the replies they offer, TIPS
-- reader: version PCSG00673, 1.00
-- reader: touch press
-- STEINS;GATE 0 (5pb. / MAGES., PS Vita, 2015), PCSG00673 v1.00,
-- eboot.bin module NID C35E78E1.
--
-- Everything is read once a frame from the program's data segment, reader.module("data") on a
-- real Vita and 0x810C7000 in Vita3K. No hooks. The addresses below are Vita3K's.
--
-- Text is a list of 16-bit values. Below 0x8000 a value is the number of a cell in the game's
-- font sheet, whose order is the game's own: PCSG00673.charset, beside this script, has the
-- character of each cell, one line for each. From 0x8000 on it is a command (T_... below).
--
-- The message on screen is laid out from 0x816AA110 on: the number of values, the values, the
-- size and the place of each one, in a picture of 1280x720. The game types a line out over a
-- list that is complete from the start.
--
-- The flags of the game's scripts are bits (pointer at 0x82A687BC), their variables are 32-bit
-- numbers (pointer at 0x82A687C0). Flags say whether a message is up, whether the player has
-- hidden the window, and whether the system menu or one of its screens is open.
--
-- The TIPS screen lays its text out in the same list, and the list still has that text after
-- the screen is closed, while the window shows the message again. The places of a TIPS text
-- begin at 0, 0, where no message begins. Such a text is read for the TIPS screen alone, and the
-- message and its places are kept.
--
-- Some scenes write over the whole screen, one text under the other until the page is full. The
-- list has only the newest text. Between two texts of a page the flag that a message is up drops
-- for a frame or two, and at the page's end for about 16. The last text of a page ends with a
-- command of its own. So a text that comes after a short drop, below the one before it and with the
-- same left edge, joins those on screen, each in a window of its own.
--
-- The phone: variables say whether it is out, which of its screens it shows and how far the chat is
-- scrolled. The chat is a list of records, one for each message with its rows, its width and its
-- height, so the places follow from their sum. The texts are strings of the phone's script, which
-- are wrapped again here as the phone does it. The replies that the phone offers go out as one
-- choice, with the one that is lit as its cursor. The phone shows the lit one alone, so only that
-- one has places.
--
-- Not read: stamps (pictures) and the replies that are stamps, the phone's lists and settings,
-- the message history, the menus, and the notice of a new TIPS entry.

local BUILD = "C35E78E1"
if reader.build_id ~= BUILD then
    error("this script is for STEINS;GATE 0, PCSG00673 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local segment = reader.module("data")
local DATA = segment and segment.base or (reader.base + 0xC7000)

-- The message.
local MSG_COUNT = DATA + 0x5E3110    -- 0x816AA110, number of values
local MSG_VALUES = DATA + 0x5E3114   -- 0x816AA114, u16 each
local MSG_SIZES = DATA + 0x5E5FF4    -- 0x816ACFF4, 4 x i32 each: in the font, then as drawn
local MSG_PLACES = DATA + 0x5EDCF4   -- 0x816B4CF4, 2 x i32 each
local MSG_MAX = 1024
local SPACE = { 1280, 720 }
local HOLD = 8                       -- frames a text stands before it is read; skipping is faster

local T_LINE_BREAK, T_NAME, T_TEXT, T_END = 0x8000, 0x8001, 0x8002, 0x8003
local T_PAGE_END = 0x8008
local PAGE_GAP = 8                  -- frames without a message after which a page is gone
local T_RUBY_BASE, T_RUBY_TEXT, T_RUBY_END = 0x8009, 0x800A, 0x800B
local T_EMPHASIS = 0x801E            -- stands before the dots of an emphasis, though not always
local DOT = "\u{25CF}"               -- a reading of these alone is emphasis

-- The flags of the scripts.
local FLAGS = DATA + 0x19A17BC       -- 0x82A687BC, pointer
local F_MESSAGE = 1213               -- a message is up
local F_HIDDEN = 1244                -- its window is hidden by the player
local F_COVERS = { 1208, 1223, 1237, 1810 } -- system menu (two), a screen of it, message history
local FLAG_FIRST_BYTE, FLAG_BYTES = 150, 140

-- The phone. Its scripts' variables:
local WORK = DATA + 0x19A17C0        -- 0x82A687C0, pointer
local W_PHONE, PHONE_OPEN = 6601, 29 -- how far the phone is slid in, PHONE_OPEN when it is there
local W_SCREEN = 6602                 -- the phone's screen, S_... below
local S_CHAT, S_REPLY = 7, 8         -- the chat, as the story shows it and as the player can answer it
local W_SCROLL, W_SCROLL_END = 6652, 6653 -- how far the chat is scrolled, and its end
local W_REPLY = 6656                 -- 1 and 2 while it offers replies, 3 when one is sent
local W_COUNT = W_REPLY - W_PHONE + 1

-- The chat's list, one record for each message or gap. The numbers of its fields begin at 1.
local SCRIPTS = DATA + 0x19A1738     -- 0x82A68738, pointers to the scripts in memory
local PHONE_SCRIPT = DATA + 0x881364 -- 0x81948364, which of them is the phone's
local STRING_MAX = 1024
local CHAT = DATA + 0x8823D0         -- 0x819493D0
local CHAT_COUNT = DATA + 0x890660   -- 0x81957660
local CHAT_MAX, CHAT_SIZE = 500, 116
local CHAT_WIDTH, CHAT_HEIGHT = 17, 21 -- the sender's number follows them
local CHAT_TEXT, CHAT_OWN = 0, 16    -- the kind of a message with text; the bit of the owner's own
local FIRST_STRING = DATA + 0x882318 -- 0x81949318, string of the message number 0
local PEOPLE, PEOPLE_COUNT = DATA + 0x881E60, 16 -- 0x81948E60, 2 x u32: a person, their name's string
local INPUT_MODE, INPUT_STAMP = DATA + 0x89066C, 2 -- 0x8195766C, what the input line has
local INPUT_ROWS = DATA + 0x890680   -- 0x81957680
-- The replies offered: string, next label, rows, width.
local REPLIES, REPLY_SIZE, REPLY_MAX = DATA + 0x882334, 16, 3 -- 0x81949334
local REPLY_COUNT, REPLY_LIT = DATA + 0x88236C, DATA + 0x882364 -- 0x8194936C, 0x81949364
local REPLY_KIND, KIND_TEXT = DATA + 0x882330, 0 -- 0x81949330, 1 for stamps
-- The phone draws in units of 1920x1080, a character 30 of them wide unless the font has it narrow.
local ROW_WIDTH, ROW_HEIGHT, PHONE_CELL = 330, 30, 20
local NARROW_CELLS, NARROW_WIDTHS = 351, DATA + 0x407C1C -- 0x814CEC1C, u8 each
local CHAT_TOP = 76                  -- top of the list in 1280x720; its end follows the input line
local INPUT_LEFT, INPUT_BOTTOM = 976, 492

-- The TIPS screen. Its text is laid out in the message's list, with places that begin at 0, 0.
local F_TIPS = 2303                  -- the screen is chosen
local W_FADE, FADE_DONE = 2147, 32   -- how far a screen of the system menu has come up
local TIPS_SHOWN = DATA + 0x405648   -- 0x814CC648, number of the entry
local TIPS_SCRIPT = DATA + 0x5E2468  -- 0x816A9468, which of the scripts has the entries
local TIPS_SCROLL = DATA + 0x5E2478  -- 0x816A9478
local TIPS, TIPS_SIZE = DATA + 0x5DBF5C, 24 -- 0x816A2F5C, one record for each entry
local TIPS_STRING = 4                -- its first string: category, title, reading, text
local TIPS_TITLE = { x = 536, y = 88, size = 36, width = 664 }
local TIPS_TEXT = { x = 540, y = 236, first = 210, last = 650 }

local charset = {}
do
    local data = reader.data("charset")
    if not data then
        error("STEINS;GATE 0 needs its character table, PCSG00673.charset, " ..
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
            local under, from = characters()
            local reading = ""
            if values[i] == T_RUBY_TEXT then
                i = i + 1
                if values[i] == T_EMPHASIS then i = i + 1 end
                reading = characters()
                if reading:gsub(DOT, "") == "" then reading = "" end
            end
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
    local places = mem.read(MSG_PLACES, count * 8)
    local sizes = mem.read(MSG_SIZES, count * 16)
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
        line.now = nil
        return
    end
    line.gap = 0
    local count = mem.u32(MSG_COUNT) or 0
    if count == 0 or count > MSG_MAX then return end
    local raw = mem.read(MSG_VALUES, count * 2)
    if not raw or #raw < count * 2 then return end
    if line.raw and (raw == line.raw or raw == line.other) then
        place_page()
        return
    end
    if raw ~= line.now then line.now, line.frames = raw, 0 end
    line.frames = line.frames + 1
    if line.frames < HOLD then return end
    local speaker, b, sources = parse(raw, count)
    local layout, left, top, bottom = message_cells(sources, count)
    if left == 0 and top == 0 then
        line.other = raw
        place_page()
        return
    end
    line.raw, line.other = raw, nil
    line.page_end = string.unpack("<I2", raw, #raw - 1) == T_PAGE_END
    if b:length() == 0 then return end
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

-- A character's width where the font's cells are drawn at the given size.
local function width_of(v, size)
    if v >= NARROW_CELLS then return size end
    return (mem.u8(NARROW_WIDTHS + v) or 32) * size >> 5
end

-- A string of a script, laid out as the phone does it: rows of row_width units, a new row where
-- the next character has no room. Returns its text, a list of { x, row, width } with one
-- entry for each character of the text (false for a line break), and the number of rows.
local function script_string(number, index, row_width, size)
    local script = mem.u32(SCRIPTS + number * 4) or 0
    local strings = script ~= 0 and mem.u32(script + 4)
    local at = strings and mem.u32(script + strings + index * 4)
    local raw = at and mem.read(script + at, STRING_MAX)
    if not raw then return nil end
    local out, cells = {}, {}
    local x, row, i = 0, 0, 1
    while i < #raw do
        local lead = raw:byte(i)
        if lead == 0xFF then
            break
        elseif lead >= 0x80 then
            local v = (lead & 0x7F) << 8 | raw:byte(i + 1)
            local width = width_of(v, size)
            if x + width > row_width then x, row = 0, row + 1 end
            local c = char_of(v)
            out[#out + 1] = c
            for _ = 1, text.len(c) do cells[#cells + 1] = { x, row, width } end
            x = x + width
            i = i + 2
        else
            if lead == 0 then
                out[#out + 1] = "\n"
                cells[#cells + 1] = false
                x, row = 0, row + 1
            end
            i = i + 1
        end
    end
    return table.concat(out), cells, row + 1
end

local function phone_string(index)
    return script_string(mem.u32(PHONE_SCRIPT) or 0, index, ROW_WIDTH, ROW_HEIGHT)
end

-- The places of such a text whose first row begins at left, top of the 1280x720 picture. Rows
-- outside of first to last are off the phone's screen.
local function phone_cells(cells, left, top, first, last)
    local g, seen = {}, false
    for k, c in ipairs(cells) do
        g[k] = false
        if c then
            local y = top + c[2] * PHONE_CELL
            if y + PHONE_CELL / 2 > first and y + PHONE_CELL / 2 < last then
                g[k] = { left + c[1] * 2 / 3, y, c[3] * 2 / 3, PHONE_CELL }
                seen = true
            end
        end
    end
    return { space = SPACE, glyphs = g }, seen
end

-- texts: the messages met so far, by number. placed: the windows on screen with their top. reply:
-- the offer on screen.
local chat = { texts = {}, placed = {} }

local function withdraw_choice()
    if not chat.offer then return end
    reader.layout("choice", nil)
    reader.cursor(nil)
    chat.offer, chat.lit = nil, nil
end

-- Takes the messages off the screen that are not in the list of those still there.
local function withdraw_messages(still)
    local gone = {}
    for window in pairs(chat.placed) do
        if not still[window] then gone[#gone + 1] = window end
    end
    table.sort(gone)
    for _, window in ipairs(gone) do reader.layout(window, nil) end
    chat.placed = still
end

local function withdraw_chat()
    withdraw_messages({})
    chat.frames = 0
    withdraw_choice()
end

-- The replies that the phone offers. The input line shows the lit one alone.
local function choice_frame()
    local count, lit = mem.u32(REPLY_COUNT) or 0, mem.u32(REPLY_LIT) or 0
    local raw = count > 0 and count <= REPLY_MAX and mem.read(REPLIES, count * REPLY_SIZE)
    if not raw or mem.u32(REPLY_KIND) ~= KIND_TEXT or lit >= count then
        withdraw_choice()
        return
    end
    if chat.offer ~= raw then
        withdraw_choice()
        local texts = {}
        chat.replies, chat.before = {}, {}
        local length = 0
        for n = 0, count - 1 do
            local index = string.unpack("<I4", raw, n * REPLY_SIZE + 1)
            local reply, cells, rows = phone_string((mem.u32(FIRST_STRING) or 0) + index)
            if not reply then return end
            reply = reply:gsub("\n", "")
            texts[n + 1] = reply
            chat.replies[n + 1] = { cells = {}, rows = rows, length = text.len(reply) }
            for _, c in ipairs(cells) do
                if c then table.insert(chat.replies[n + 1].cells, c) end
            end
        end
        chat.offer = raw
        reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice" }
    end
    if lit == chat.lit then return end
    chat.lit = lit
    local g = {}
    for n, reply in ipairs(chat.replies) do
        if n > 1 then g[#g + 1] = false end
        if n == lit + 1 then
            local top = INPUT_BOTTOM - PHONE_CELL * reply.rows
            for _, c in ipairs(phone_cells(reply.cells, INPUT_LEFT, top, 0, SPACE[2]).glyphs) do g[#g + 1] = c end
        else
            for _ = 1, reply.length do g[#g + 1] = false end
        end
    end
    reader.layout("choice", { space = SPACE, glyphs = g })
    reader.cursor(lit, "horizontal")
end

local function chat_frame(covered)
    local work = mem.u32(WORK) or 0
    local vars = work ~= 0 and mem.read(work + W_PHONE * 4, W_COUNT * 4)
    if vars and #vars < W_COUNT * 4 then vars = nil end
    local function var(n) return (string.unpack("<i4", vars, (n - W_PHONE) * 4 + 1)) end
    local count = mem.u32(CHAT_COUNT) or 0
    local shown = vars and not covered and var(W_PHONE) == PHONE_OPEN and
        (var(W_SCREEN) == S_CHAT or var(W_SCREEN) == S_REPLY)
    if not shown or count > CHAT_MAX then
        withdraw_chat()
        return
    end
    chat.frames = (chat.frames or 0) + 1
    if chat.frames < HOLD then return end
    local offered = var(W_REPLY) == 1 or var(W_REPLY) == 2
    if offered then choice_frame() else withdraw_choice() end
    local records = count > 0 and mem.read(CHAT, count * CHAT_SIZE)
    if not records then return end

    -- Where the list begins, and where the input line covers it.
    local mode = mem.u32(INPUT_MODE)
    local limit = mode == INPUT_STAMP and 522 or 612 - 30 * math.max(1, math.min(3, mem.u32(INPUT_ROWS) or 1))
    local y = 24 - var(W_SCROLL)
    if var(W_SCROLL) == var(W_SCROLL_END) then
        local total = -var(W_SCROLL)
        for n = 0, count - 1 do total = total + string.unpack("<i4", records, n * CHAT_SIZE + CHAT_HEIGHT) end
        y = y - math.max(0, total + 24 - limit)
    end
    local last = (114 + limit) * 2 / 3
    local people = mem.read(PEOPLE, PEOPLE_COUNT * 8)
    local first_string = mem.u32(FIRST_STRING) or 0
    local now = {}
    for n = 0, count - 1 do
        local at = n * CHAT_SIZE
        local kind, number = string.unpack("<I4I4", records, at + 1)
        local width, height, sender = string.unpack("<i4i4I4", records, at + CHAT_WIDTH)
        if kind & 15 == CHAT_TEXT then
            local top = (y + 162) * 2 / 3
            local bottom = top + (height - 108) * 2 / 3
            if bottom > CHAT_TOP and top < last then
                local own = kind & CHAT_OWN ~= 0
                local message = chat.texts[number]
                if not message then
                    local words, cells = phone_string(first_string + number)
                    if words then
                        local who = people and sender < PEOPLE_COUNT and string.unpack("<I4", people, sender * 8 + 5)
                        message = { text = words, cells = cells, window = "chat-" .. number }
                        message.who = who and phone_string(who)
                        chat.texts[number] = message
                    end
                end
                if message then
                    local left = own and (1089 - width) * 2 / 3 + 434 or 988
                    local layout, seen = phone_cells(message.cells, left, top, CHAT_TOP, last)
                    if seen then
                        if not message.read then
                            message.read = true
                            reader.emit{
                                text = message.text, speaker = message.who, channel = "mail",
                                id = "rine-" .. number, window = message.window,
                                meta = { message = number, kind = own and "sent" or "received" },
                            }
                        end
                        local place = top .. ":" .. last
                        if chat.placed[message.window] ~= place then reader.layout(message.window, layout) end
                        now[message.window] = place
                    end
                end
            end
        end
        y = y + height
    end
    withdraw_messages(now)
end

-- shown: the entry on screen, with its text and cells. placed: the scroll its cells are at.
local tips = {}

local function withdraw_tips()
    if tips.placed then reader.layout("tips", nil) end
    tips.placed, tips.shown, tips.now = nil, nil, nil
end

local function load_tips(shown, raw, count)
    local first = mem.u32(TIPS + shown * TIPS_SIZE + TIPS_STRING)
    local script = mem.u32(TIPS_SCRIPT)
    if not first or not script then return nil end
    local title, title_cells = script_string(script, first + 1, 0xFFFF, TIPS_TITLE.size)
    local reading = script_string(script, first + 2, 0xFFFF, TIPS_TITLE.size)
    local _, body, sources = parse(raw, count)
    local layout, left, top = message_cells(sources, count)
    if not title or title == "" or left ~= 0 or top ~= 0 then return nil end
    local b = reader.builder()
    if reading and reading ~= "" and reading ~= title then b:add_ruby(title, reading) else b:add(title) end
    b:add("\n" .. body:text())
    -- A title that is too wide is drawn narrower.
    local wide = title_cells[#title_cells]
    local scale = wide and math.min(1, TIPS_TITLE.width / (wide[1] + wide[3])) or 1
    local head = {}
    for k, c in ipairs(title_cells) do
        head[k] = c and { TIPS_TITLE.x + c[1] * scale, TIPS_TITLE.y, c[3] * scale, TIPS_TITLE.size } or false
    end
    head[#head + 1] = false
    return { text = b:text(), ruby = b:ruby(), head = head, body = layout.glyphs }
end

local function tips_frame(flag)
    local work = mem.u32(WORK) or 0
    local count = mem.u32(MSG_COUNT) or 0
    local shows = flag(F_TIPS) and work ~= 0 and mem.u32(work + W_FADE * 4) == FADE_DONE
    if not shows or count == 0 or count > MSG_MAX then
        withdraw_tips()
        return
    end
    local shown, raw = mem.u32(TIPS_SHOWN), mem.read(MSG_VALUES, count * 2)
    if shown ~= tips.shown or raw ~= tips.raw then
        withdraw_tips()
        tips.shown, tips.raw, tips.frames = shown, raw, 0
    end
    tips.frames = tips.frames + 1
    if tips.frames < HOLD or not raw then return end
    if tips.frames == HOLD then
        tips.now = load_tips(shown, raw, count)
        if tips.now then
            reader.emit{
                text = tips.now.text, ruby = tips.now.ruby, channel = "tips",
                id = "tips-" .. shown, window = "tips",
            }
        end
    end
    local scroll = mem.s32(TIPS_SCROLL) or 0
    if not tips.now or scroll == tips.placed then return end
    tips.placed = scroll
    local g = { table.unpack(tips.now.head) }
    for _, c in ipairs(tips.now.body) do
        local y = c and TIPS_TEXT.y + c[2] - scroll
        local middle = c and y + c[4] / 2
        local seen = c and middle > TIPS_TEXT.first and middle < TIPS_TEXT.last
        g[#g + 1] = seen and { TIPS_TEXT.x + c[1], y, c[3], c[4] } or false
    end
    reader.layout("tips", { space = SPACE, glyphs = g })
end

reader.on_frame(function()
    local flag = flags()
    local covered = is_covered(flag)
    message_frame(flag, covered)
    chat_frame(covered)
    tips_frame(flag)
end)
