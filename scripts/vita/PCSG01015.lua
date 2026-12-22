-- reader: no hooks
-- reader: api 1
-- reader: title 時計仕掛けのレイライン -陽炎に彷徨う魔女- (Tokeijikake no Ley Line: Kagerou ni Samayou Majo)
-- reader: reads Dialogue, narration, speakers, furigana, and choices
-- reader: version PCSG01015, 1.00
-- reader: touch press
-- 時計仕掛けのレイライン -陽炎に彷徨う魔女- (Unison Shift / Dramatic Create, engine by HuneX, PS Vita), PCSG01015 v1.00,
-- eboot.bin module NID 6692B314. One program holds all four stories.
--
-- Everything is read once a frame from the program's data; no hooks are installed.
--
-- The game lays a line of text out into one of 0x78 text layers. A layer has a used flag
-- (LAYER_USED) and a record of 0x174 bytes (LAYERS):
--   +0x000  s16 count of tokens          +0x00c  s16 rows          +0x010  s16 gap between rows
--   +0x06c  f32[32] width of each row    +0x0ec  f32[32] height of each row
--   +0x16c  pointer to one record of 0x24 bytes for each token:
--     +0x00  u16 flags (bit 0: drawn, bit 1: furigana)
--     +0x04  u16 row    +0x14  f32 x in the row    +0x18  f32 y in the row
-- A token is a two-byte character, one ASCII byte, or one "@" code with its value. The codes and
-- the bytes "<", ">", "|" and "^" have a record too, with bit 0 clear.
--
-- Text is Shift-JIS with these codes:
--   <reading>base|   furigana (a reading of dots is an emphasis mark)
--   ^                line break
--   @wN @hN          character size
--   @n               waits for a key; it always ends the line
--
-- Text wraps after 24 characters even inside a word, so a row's end is not reported.
--
-- Answers of a choice are layers 0x14 and up, in the order of CHOICE_TEXT. All the choices of the
-- scripts (the investigations' deductions too) are of the kind CHOICE_LIST.
--
-- 27 lines of the story are pictures over the full screen, faded in and out with no window. The
-- game writes the text of each into the message history as it shows it, so the text comes from
-- there and the places from PICTURES.
--
-- Not read: films, titles drawn as pictures, handwriting inside illustrations, the system menu, the message history, save, load and
-- options screens, and the extra menus.

local BUILD = "6692B314"
if reader.build_id ~= BUILD then
    error("this profile is for 時計仕掛けのレイライン, PCSG01015 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local BASE = reader.base

local FADE         = BASE + 0x2416CC -- f32, above 0 while a full screen covers the story
local MENU_UP      = BASE + 0x24181C -- two u8, non-zero under the system menu and its screens
local WINDOW_ALPHA = BASE + 0x140204 -- f32, 0 with the window hidden or the history open
local SCREEN_ALPHA = BASE + 0x0E44DC -- f32, 0 on the save and load screens

local MESSAGE      = BASE + 0x454F1C -- the line as it was laid out
local MESSAGE_SIZE = 500
local MSG_BUFFER   = BASE + 0x455870 -- u32, 0 or 1: the message is layer 4 or 5
local MSG_UP       = BASE + 0x455874 -- u32, non-zero while a line is laid out
local PAGE_MODE    = BASE + 0x44F582 -- u16, non-zero for text over the full screen
local SPEAKER      = BASE + 0x453724
local SPEAKER_UP   = BASE + 0x455888 -- u32

local STATE        = BASE + 0x4554FC -- u32, bit 4 while a choice is up
local CHOICE_TEXT  = BASE + 0x5190B8 -- up to 8 answers of 100 bytes
local CHOICE_COUNT = BASE + 0x5193E8 -- s16
local CHOICE_CUR   = BASE + 0x5193F6 -- s16, -1 before one is chosen
local CHOICE_ALPHA = BASE + 0x5193FC -- f32
local CHOICE_KIND  = BASE + 0x519400 -- u32
local CHOICE_LIST  = 1
local CHOICE_LAYER = 0x14

local LAYER_USED   = BASE + 0x127B4C
local LAYERS       = BASE + 0x5B1180
local LAYER_SIZE   = 0x174
local TOKEN_SIZE   = 0x24
local MAX_TOKENS   = 300

-- The pictures of the scene: 32 records, and the table their numbers count in.
local SCENE        = BASE + 0x12FDB4
local SCENE_SIZE   = 0x204
local SCENE_SHOWN  = 0x000 -- u32
local SCENE_NUMBER = 0x008 -- s32
local SCENE_ALPHA  = 0x028 -- f32, the opacity that a fade ends at
local SCENE_FADE   = 0x118 -- f32, added to it while the fade runs
local TEXT_LAYERS  = { 10, 11, 12, 13, 14, 21 } -- the only ones that the scripts put text in

local HISTORY       = BASE + 0x241824 -- pointer to a ring of 800 records
local HISTORY_LAST  = BASE + 0x24182C -- u16, the newest record
local HISTORY_COUNT = 800
local HISTORY_SIZE  = 0x1C04
local HISTORY_KIND  = 0x001C -- u16
local HISTORY_WHO   = 0x19C2
local HISTORY_TEXT  = 0x1A0E
local KIND_PICTURE  = 10     -- written by the script itself, for a line with no window

-- A line that is a picture. Each has three pictures in a row, for the three fonts of the options,
-- with the text in the same place. `back` counts such lines in the history from the newest, as
-- some scenes write several at once. The row starts at `x` with its middle at `y`, in the
-- picture's pixels, `from` characters of the line are on an earlier picture, and `total` is the
-- length of the line. `at` has the place of each character where they are not evenly spaced.
local PICTURES = {}
for _, p in ipairs{
    -- number, characters, x, y, pitch, back, from, total
    { 2932, 18, 139.5, 357, 56.0, 1 },
    { 2942, 22, 179.5, 346, 42.5, 1 },
    { 3128,  8, 478.0, 346, 42.5, 5 },
    { 3131,  6, 519.5, 346, 42.5, 4 },
    { 3134, 14, 348.0, 346, 42.5, 3 },
    { 3137,  8, 478.0, 346, 42.5, 2 },
    { 3140, 12, 392.0, 346, 42.5, 1 },
    { 3143, 15, 329.0, 346, 42.5, 3 },
    { 3146, 24, 137.0, 346, 42.5, 2 },
    { 3149,  4, 562.0, 346, 42.5, 1 },
    { 3152, 15, 328.5, 346, 42.5, 2 },
    { 3155,  9, 456.0, 346, 42.5, 1 },
    { 3158,  9, 696.0, 186, 42.5, 1 },
    { 3161, 13, 131.5, 425, 42.5, 1 },
    { 3164, 11, 634.5, 186, 42.5, 1 },
    { 3167, 18, 305.0, 177, 42.5, 1, 0, 27 },
    { 3170,  9, 737.0, 225, 42.5, 1, 18, 27 },
    { 3173, 16, 107.5, 413, 42.5, 1 },
    { 3176, 16, 427.5, 238, 42.5, 1 },
    { 3179, 24,  57.5, 365, 42.5, 1 },
    { 3182, 15, 328.5, 346, 42.5, 1 },
    { 3185, 20, 223.0, 346, 42.5, 1 },
    { 3188, 23, 158.5, 346, 42.5, 1 },
    { 3191, 26,  95.0, 346, 42.5, 1 },
    { 3194, 13, 371.0, 346, 42.5, 1 },
    { 3197, 20, 222.0, 346, 42.5, 1 },
} do
    for font = 0, 2 do
        PICTURES[p[1] + font] = { count = p[2], x = p[3], y = p[4], pitch = p[5], back = p[6],
                                  from = p[7] or 0, total = p[8] or p[2] }
    end
end
-- One more, in a single font. The history has only the start of this line, so it is given here as
-- { text, reading }.
PICTURES[2912] = { count = 9, y = 346, pitch = 55, from = 0, total = 9, speaker = "三厳",
                   line = { { "「……" }, { "久我", "こが" }, { "、" }, { "三厳", "みつよし" }, { "」" } },
                   at = { 412, 467, 521, 575, 630, 685, 720, 775, 830 } }
local PICTURE_SX, PICTURE_X = 0.7444, 2.25
local PICTURE_SY, PICTURE_Y = 0.7144, 11.6

local SHOWN_FRAMES = 3

-- The game draws in a space of 640x448, which fills the Vita's 960x544.
local SX, SY = 960 / 640, 544 / 448
-- The message window is drawn 1.3 times as tall as that and lower down.
local WINDOW_SY, WINDOW_Y = SY * 1.3, 327.7

local function is_lead(c)
    return (c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC)
end

-- Splits a line into the tokens that the game gives a record each. Returns their count and a
-- list of { kind, token index, bytes }, or nil when the line is cut off inside a code.
local function tokens_of(raw)
    local list, n, i = {}, 0, 1
    while i <= #raw do
        local c = raw:byte(i)
        if is_lead(c) then
            if i == #raw then return nil end
            list[#list + 1] = { "char", n, raw:sub(i, i + 1) }
            i = i + 2
        elseif c == 0x40 then -- "@": a letter, then its value
            local code = raw:sub(i + 1, i + 1)
            if code == "" then return nil end
            i = i + 2
            if code == "w" or code == "h" or code == "f" then
                i = i + 1
            elseif code == "x" or code == "y" or code == "m" then
                local digits = raw:match("^%d%d?%d?", i) or ""
                i = i + #digits
            elseif raw:sub(i, i) == "(" then
                i = (raw:find(")", i, true) or #raw) + 1
            end
            if code == "n" then list[#list + 1] = { "end", n } end
        else
            list[#list + 1] = { "char", n, string.char(c) }
            i = i + 1
        end
        n = n + 1
    end
    return n, list
end

-- Reads a layer's records. Returns a function that gives the cell of a token as
-- { x, y, width, height } in the layer's own space, and the first row's width; nil while the
-- layer does not hold `count` tokens.
local function layer_cells(layer, count)
    if (mem.u32(LAYER_USED + 4 * layer) or 0) == 0 or count == 0 or count > MAX_TOKENS then
        return nil
    end
    local at = LAYERS + LAYER_SIZE * layer
    if mem.u16(at) ~= count then return nil end
    local rows = mem.u16(at + 0x0C) or 0
    local gap = mem.u16(at + 0x10) or 0
    local records = mem.u32(at + 0x16C) or 0
    if rows < 1 or rows > 32 or records < 0x80000000 then return nil end

    local widths, heights, tops, y = {}, {}, {}, 0
    for r = 0, rows - 1 do
        widths[r] = mem.f32(at + 0x6C + 4 * r) or 0
        heights[r] = mem.f32(at + 0xEC + 4 * r) or 0
        tops[r] = y
        y = y + heights[r] + gap
    end

    local raw = mem.read(records, TOKEN_SIZE * count)
    if not raw or #raw < TOKEN_SIZE * count then return nil end
    local drawn = {}
    for t = 0, count - 1 do
        local flags, _, row = string.unpack("<I2I2I2", raw, t * TOKEN_SIZE + 1)
        local x, dy = string.unpack("<ff", raw, t * TOKEN_SIZE + 0x14 + 1)
        if flags & 3 == 1 and row < rows then
            drawn[t] = { row = row, x = x, y = tops[row] + dy, h = heights[row] }
        end
    end
    -- A character ends where the next one of its row begins.
    local next_x, next_row = nil, nil
    for t = count - 1, 0, -1 do
        local d = drawn[t]
        if d then
            d.w = ((next_row == d.row) and next_x or widths[d.row]) - d.x
            next_x, next_row = d.x, d.row
        end
    end
    return function(t)
        local d = drawn[t]
        if d and d.w > 0 then return d.x, d.y, d.w, d.h end
    end, widths[0]
end

-- Adds a line to the builder and its cells to `cells`; `place` turns a layer's cell into one of
-- the screen's.
local function add_line(b, cells, list, cell_of, place)
    local function put(token)
        local s = text.sjis(token[3])
        if not s or s == "" then return end
        b:add(s)
        local x, y, w, h = cell_of(token[2])
        cells[#cells + 1] = x and place(x, y, w, h) or false
    end
    local i = 1
    while i <= #list do
        local token = list[i]
        local ch = token[3]
        if token[1] == "end" then
            break
        elseif ch == "<" then
            local reading, base = {}, {}
            i = i + 1
            while list[i] and list[i][3] ~= ">" do
                reading[#reading + 1] = list[i][3] or ""
                i = i + 1
            end
            i = i + 1
            while list[i] and list[i][3] ~= "|" do
                if list[i][1] == "char" then base[#base + 1] = list[i] end
                i = i + 1
            end
            local r = text.sjis(table.concat(reading)) or ""
            if r:gsub("・", "") == "" then
                for _, t in ipairs(base) do put(t) end
            else
                local s = {}
                for _, t in ipairs(base) do
                    s[#s + 1] = text.sjis(t[3]) or ""
                    local x, y, w, h = cell_of(t[2])
                    cells[#cells + 1] = x and place(x, y, w, h) or false
                end
                b:add_ruby(table.concat(s), r)
            end
        elseif ch == "^" then
            b:add("\n")
            cells[#cells + 1] = false
        elseif ch ~= "|" and ch ~= ">" then
            put(token)
        end
        i = i + 1
    end
end

local function window_place(x, y, w, h)
    return { (138 + x) * SX + 2, WINDOW_Y + (70 + y) * WINDOW_SY, w * SX, h * WINDOW_SY }
end

local function page_place(x, y, w, h)
    return { (110 + x) * SX + 2, (44 + y) * WINDOW_SY, w * SX, h * WINDOW_SY }
end

local message = { shown = nil, emitted = nil, steady = nil, stood = 0 }
local choice = { shown = nil, emitted = nil, steady = nil, stood = 0 }
-- Text over the full screen: each line is a window of its own, "page1" and up, as the lines before
-- it stay on the screen. `lines` are the windows with a layout, `reported` the lines of the page
-- that were reported, and `emitted` is that page.
local page = { shown = nil, emitted = nil, steady = nil, stood = 0, lines = 0, reported = 0 }
local last_cursor = nil

local function withdraw(window, name)
    if window.shown ~= nil then
        reader.layout(name, nil)
        window.shown = nil
    end
    window.steady = nil
    window.stood = 0
end

local function withdraw_page()
    for k = 1, page.lines do reader.layout("page" .. k, nil) end
    page.lines = 0
    page.shown, page.steady, page.stood = nil, nil, 0
end

local function withdraw_choice()
    withdraw(choice, "choice")
    if last_cursor ~= nil then
        if reader.cursor then reader.cursor(nil) end
        last_cursor = nil
    end
end

-- True once `key` has stayed the same for SHOWN_FRAMES frames and is not shown yet.
local function is_new(window, key)
    if key == window.shown then return false end
    if key ~= window.steady then
        window.steady = key
        window.stood = 0
    end
    window.stood = window.stood + 1
    return window.stood >= SHOWN_FRAMES
end

-- A page: the game adds each line to the text with "^" before it and lays it all out again.
local function do_page(raw, buffer)
    local key = buffer .. "\0" .. raw
    if not is_new(page, key) then return page.shown == key end
    local count, list = tokens_of(raw)
    local cell_of = count and layer_cells(4 + buffer, count)
    if not cell_of then return false end

    local lines = { {} }
    for _, token in ipairs(list) do
        if token[3] == "^" then
            lines[#lines + 1] = {}
        else
            table.insert(lines[#lines], token)
        end
    end
    if not page.emitted or key:sub(1, #page.emitted) ~= page.emitted then page.reported = 0 end
    for k = #lines + 1, page.lines do reader.layout("page" .. k, nil) end
    for k, line in ipairs(lines) do
        local b, cells = reader.builder(), {}
        add_line(b, cells, line, cell_of, page_place)
        local s, window = b:text(), "page" .. k
        if s ~= "" then
            if k > page.reported then reader.emit{ text = s, ruby = b:ruby(), window = window } end
            reader.layout(window, { space = { 960, 544 }, glyphs = cells })
        end
    end
    page.lines, page.reported = #lines, #lines
    page.shown, page.emitted = key, key
    return true
end

local function do_message()
    local raw = ""
    if (mem.u32(MSG_UP) or 0) ~= 0 then raw = mem.cstr(MESSAGE, MESSAGE_SIZE) or "" end
    if raw == "" then
        withdraw(message, "message")
        withdraw_page()
        return true
    end
    local buffer = mem.u32(MSG_BUFFER) or 0
    if buffer > 1 then return false end
    if (mem.u16(PAGE_MODE) or 0) ~= 0 then
        withdraw(message, "message")
        return do_page(raw, buffer)
    end
    withdraw_page()

    local speaker = nil
    if (mem.u32(SPEAKER_UP) or 0) ~= 0 then
        speaker = text.sjis(mem.cstr(SPEAKER, 64) or "")
        if speaker == "" then speaker = nil end
    end
    local key = buffer .. "\0" .. (speaker or "") .. "\0" .. raw
    if not is_new(message, key) then return message.shown == key end
    local count, list = tokens_of(raw)
    local cell_of = count and layer_cells(4 + buffer, count)
    if not cell_of then return false end

    local b, cells = reader.builder(), {}
    add_line(b, cells, list, cell_of, window_place)
    message.shown = key
    local line = b:text()
    if line == "" then return true end
    if key ~= message.emitted then
        message.emitted = key
        reader.emit{ text = line, ruby = b:ruby(), speaker = speaker, window = "message" }
    end
    reader.layout("message", { space = { 960, 544 }, glyphs = cells })
    return true
end

local function do_choice()
    local up = (mem.u32(STATE) or 0) & 0x10 ~= 0 and mem.u32(CHOICE_KIND) == CHOICE_LIST
    local count = up and mem.u16(CHOICE_COUNT) or 0
    if count < 1 or count > 8 then
        withdraw_choice()
        choice.emitted = nil
        return
    end
    if (mem.f32(CHOICE_ALPHA) or 0) < 1 then
        withdraw_choice()
        return
    end
    local raws = {}
    for k = 0, count - 1 do raws[k + 1] = mem.cstr(CHOICE_TEXT + 100 * k, 100) or "" end
    local key = table.concat(raws, "\n")
    if is_new(choice, key) then
        local b, cells = reader.builder(), {}
        for k = 0, count - 1 do
            local tokens, list = tokens_of(raws[k + 1])
            local cell_of, width = nil, nil
            if tokens then cell_of, width = layer_cells(CHOICE_LAYER + k, tokens) end
            if not cell_of then return end
            -- The bars stand in a slanted column around the middle; text is centred in its bar.
            local left = 10 - 3.75 * count + 7.5 * k + 68 + (520 - width) / 2
            local top = 160 - 22.5 * count + 45 * k + 29
            if k > 0 then
                b:add("\n")
                cells[#cells + 1] = false
            end
            add_line(b, cells, list, cell_of, function(x, y, w, h)
                return { (left + x) * SX, (top + y) * SY, w * SX, h * SY }
            end)
        end
        choice.shown = key
        if key ~= choice.emitted then
            choice.emitted = key
            reader.emit{ text = b:text(), ruby = b:ruby(), channel = "choice", window = "choice" }
        end
        reader.layout("choice", { space = { 960, 544 }, glyphs = cells })
    end
    if choice.shown == key and reader.cursor then
        local cursor = mem.u16(CHOICE_CUR) or 0xFFFF
        if cursor >= count then cursor = -1 end
        if cursor ~= last_cursor then
            reader.cursor(cursor)
            last_cursor = cursor
        end
    end
end

-- The `back`th newest line that the script wrote into the history for a picture.
local function history_line(back)
    local ring = mem.u32(HISTORY) or 0
    local at = mem.u16(HISTORY_LAST) or 0
    if ring < 0x80000000 or at >= HISTORY_COUNT then return nil end
    for _ = 1, 40 do
        local record = ring + at * HISTORY_SIZE
        -- Such a line with a speaker is only spoken.
        if mem.u16(record + HISTORY_KIND) == KIND_PICTURE and mem.u8(record + HISTORY_WHO) == 0
            and mem.u8(record + HISTORY_TEXT) ~= 0 then
            back = back - 1
            if back == 0 then return mem.cstr(record + HISTORY_TEXT, MESSAGE_SIZE) end
        end
        at = (at - 1) % HISTORY_COUNT
    end
    return nil
end

-- By scene layer: the picture that was reported, and whether its places are given. Under a menu
-- the places go and the picture is kept, so that its line is not reported again after it.
local pictures, placed = {}, {}

local function withdraw_picture(layer)
    if placed[layer] then
        reader.layout("picture" .. layer, nil)
        placed[layer] = false
    end
end

local function do_picture(layer)
    local at = SCENE + SCENE_SIZE * layer
    local number = mem.u32(at + SCENE_NUMBER) or 0
    local place = PICTURES[number]
    if not place or mem.u32(at + SCENE_SHOWN) ~= 1
        or (mem.f32(at + SCENE_ALPHA) or 0) + (mem.f32(at + SCENE_FADE) or 0) < 0.3 then
        withdraw_picture(layer)
        pictures[layer] = nil
        return
    end
    if pictures[layer] == number and placed[layer] then return end

    local b, cells = reader.builder(), {}
    local w = place.pitch * PICTURE_SX
    local function add_cell(k)
        local x = place.at and place.at[k] or place.x + (k - 1) * place.pitch
        cells[#cells + 1] = { x * PICTURE_SX + PICTURE_X, place.y * PICTURE_SY + PICTURE_Y - w / 2, w, w }
    end
    if place.line then
        for _, part in ipairs(place.line) do
            if part[2] then b:add_ruby(part[1], part[2]) else b:add(part[1]) end
        end
        for k = 1, place.count do add_cell(k) end
    else
        -- These lines have no codes, so each token is a character of the picture.
        local count, list = tokens_of(history_line(place.back) or "")
        if count ~= place.total then return end
        for k = 1, place.count do
            b:add(text.sjis(list[place.from + k][3]))
            add_cell(k)
        end
    end
    if pictures[layer] ~= number then
        reader.emit{ text = b:text(), ruby = b:ruby(), speaker = place.speaker, window = "picture" .. layer }
    end
    pictures[layer], placed[layer] = number, true
    reader.layout("picture" .. layer, { space = { 960, 544 }, glyphs = cells })
end

reader.on_frame(function()
    local covered = (mem.u16(MENU_UP) or 0) ~= 0 or (mem.f32(FADE) or 0) > 0
        or (mem.f32(SCREEN_ALPHA) or 0) < 1
    for _, layer in ipairs(TEXT_LAYERS) do
        if covered then withdraw_picture(layer) else do_picture(layer) end
    end
    if covered or (mem.f32(WINDOW_ALPHA) or 0) < 1 then
        withdraw(message, "message")
        withdraw_page()
        withdraw_choice()
        return
    end
    -- The app drops a choice when a later message arrives, so the message goes first.
    if do_message() then do_choice() end
end)
