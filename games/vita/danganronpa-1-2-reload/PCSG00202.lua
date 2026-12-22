-- reader: no hooks
-- reader: api 2
-- reader: title ダンガンロンパ１・２ Reload (Danganronpa 1-2 Reload)
-- reader: reads Dialogue, narration, investigation talk, class trial talk, speakers, and choices in both games
-- reader: version PCSG00202, 1.00
-- reader: touch press
-- ダンガンロンパ１・２ Reload (Spike Chunsoft, PS Vita, 2013), PCSG00202 v1.00,
-- eboot.bin module NID CD9F0072. The program holds both games, 希望の学園と絶望の高校生 and
-- スーパーダンガンロンパ2, each with its own code and its own copy of every structure below.
--
-- Everything is read once a frame from the data segment (0x81270000 in Vita3K, or
-- reader.module("data") on a real Vita); no hooks are installed. Addresses are Vita3K's.
--
-- A game's script object is a pointer that is zero while the other game or the first menu runs:
-- 0x8128edf4 in the first game, 0x812a833c in the second.
--
-- The message (UTF-16LE), at 0x8133044c in the first game and 0x8136d746 in the second:
--   +0x002  u8   speaker; the byte after it is something else
--   +0x004  the rows: 5 of 54 units in the first game, 4 of 28 in the second
--   waiting: +0x331 in the first, +0x790 in the second; 1 once the line is typed out and waits
-- A line stays there after its window has closed, so it is shown only while it waits.
--
-- The question of a choice waits in the first game; in the second it does not, and it is shown
-- while the choice is up.
--
-- The choice, in the script object:        first     second
--   u8  number of answers                  +0x776c   +0x7b30
--   u32 state                              +0x7774   +0x7b34   (4 and 5: waits; then moving)
--   u32 cursor, 0xffffffff on none         +0x7778   +0x7b38
--   the answers, a row of the message each +0x796c   +0x7d74
--
-- Text layers, 60 bytes each from 0x8137f2f8, used by both games:
--   +0x01 u8 opacity, +0x02 u8 drawn (0 under a page of the system menu), +0x08 f32 x, y
-- Answer k is drawn on a layer of its own, whose place moves with the cursor and differs between
-- the trials and the rest. The second game's rows are on layers 1 to 4, which scroll.
--
-- Not read: the statements that fly past in the class trials' debates and the other minigames,
-- the handbook, the log, the system menu, and films.

local BUILD = "CD9F0072"
if reader.build_id ~= BUILD then
    error("this profile is for ダンガンロンパ１・２ Reload, PCSG00202 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local data = reader.module("data")
local DATA = data and data.base or (reader.base + 0x270000)

local FONT = DATA + 0x11d828 -- 0x8138d828: "tFpS", then pointers to its glyphs and its map
local FONT_MAGIC, FONT_GLYPHS, FONT_MAP, GLYPH = "tFpS", 0x20, 0x24, 16
local PAD, PAD_CROSS = DATA + 0x116674, 0x4000 -- 0x81386674: buttons held; × runs lines past
local LAYERS = DATA + 0x10f2f8 -- 0x8137f2f8
local LAYER, LAYER_OPACITY, LAYER_DRAWN, LAYER_AT = 60, 1, 2, 8
local LAYER_CENTRE = 272 -- half the screen: a layer's y counts from its middle

local SPACE = { 960, 544 }
local HEIGHT = 31
local ROW_FROM, SPEAKER = 4, 2
local SHOWN_FRAMES = 4       -- a line or a choice is reported once it has stood this long
local ANSWER_SPACING = 0.9   -- answers are drawn closer than a message
local ANSWER_RISE = 277      -- from a layer's y to the top of its answer

-- Of a game's flags: L hides the window, and at the main menu (after a load, and when it is chosen
-- from the handbook) the last line is still in memory as if it waited. A choice has to be answered
-- before the handbook opens, so only a message looks at the second.
local WINDOW_HIDDEN, AT_MAIN_MENU = 0x10, 0x80 | 0x400

local GAMES = {
    {
        script = DATA + 0x01edf4,  -- 0x8128edf4
        message = DATA + 0x0c044c, -- 0x8133044c
        waiting = 0x331, rows = 5, row_size = 0x6c,
        flags = DATA + 0x0ab434,   -- 0x8131b434
        drawn = DATA + 0x017198,   -- 0x81287198: 0 while the handbook, log or system menu is up
        narrow = 1,
        count = 0x776c, state = 0x7774, cursor = 0x7778, answers = 0x796c, answer_layer = 6,
        up = { [4] = true, [7] = true, [8] = true },
        names = {
            [0] = "ナエギ　マコト", "イシマル　キヨタカ", "トガミ　ビャクヤ", "オオワダ　モンド",
            "クワタ　レオン", "ヤマダ　ヒフミ", "ハガクレ　ヤスヒロ", "マイゾノ　サヤカ",
            "キリギリ　キョウコ", "アサヒナ　アオイ", "フカワ　トウコ", "オオガミ　サクラ", "セレス",
            "エノシマ　ジュンコ", "フジサキ　チヒロ", "モノクマ", "エノシマ　ジュンコ", "アルターエゴ",
            "ジェノサイダー　ショウ", "ガクエンチョウ", "ナエギ・ハハ", "ナエギ・チチ", "ナエギ・イモウト",
            nil, "イシマル・オオワダ", "オオワダ　ダイア", "オオワダ　ダイア", "オオワダ　ダイア",
            "オオワダ　ダイア", "オオワダ　ダイア", "？？？",
        },
    },
    {
        script = DATA + 0x03833c,  -- 0x812a833c
        message = DATA + 0x0fd746, -- 0x8136d746
        waiting = 0x790, rows = 4, row_size = 0x38,
        flags = DATA + 0x0fd518,   -- 0x8136d518
        drawn = LAYERS + LAYER + LAYER_DRAWN,
        narrow = 0,
        window = DATA + 0x0fd6f8,  -- 0x8136d6f8: two words that choose where the text goes
        place = DATA + 0x109416,   -- 0x81379416: the room; two of them have their own window
        count = 0x7b30, state = 0x7b34, cursor = 0x7b38, answers = 0x7d74, answer_layer = 5,
        up = { [5] = true, [8] = true, [9] = true },
        names = {
            [0] = "ヒナタ　ハジメ", "コマエダ　ナギト", "トガミ　ビャクヤ", "タナカ　ガンダム",
            "ソウダ　カズイチ", "ハナムラ　テルテル", "ニダイ　ネコマル", "クズリュウ　フユヒコ",
            "オワリ　アカネ", "ナナミ　チアキ", "ソニア・ネヴァーマインド", "サイオンジ　ヒヨコ",
            "コイズミ　マヒル", "ツミキ　ミカン", "ミオダ　イブキ", "ペコヤマ　ペコ",
            [39] = "ウサミ", [41] = "？？？",
        },
    },
}

-- A row that ends in one of these ends a sentence: the next starts a line of its own. Any other
-- row goes on in the next, as a word split over the two does.
local SENTENCE_END = {}
for _, c in ipairs{ "。", "！", "？", "」", "』", "）", "…", "‥", "!", "?", "♪", "”" } do
    SENTENCE_END[c] = true
end

local font_glyphs, font_map
local widths = {}
local function width_of(game, unit)
    local w = widths[unit]
    if not w then
        if not font_glyphs then
            if mem.read(FONT, 4) ~= FONT_MAGIC then return 30 - game.narrow end
            font_glyphs, font_map = mem.u32(FONT + FONT_GLYPHS), mem.u32(FONT + FONT_MAP)
        end
        local glyph = mem.u16(font_map + unit * 2)
        w = glyph and glyph ~= 0xffff and mem.u16(font_glyphs + glyph * GLYPH + 6) or nil
        if not w or w < 2 or w > 60 then w = 30 end
        widths[unit] = w
    end
    return w - game.narrow
end

local function char_of(unit)
    if unit >= 0xd800 and unit < 0xe000 then return "\u{fffd}" end
    return utf8.char(unit)
end

local function units_at(raw, at, size)
    local units = {}
    for i = at + 1, at + size - 1, 2 do
        local unit = string.unpack("<I2", raw, i)
        if unit == 0 then break end
        units[#units + 1] = unit
    end
    return units
end

-- Where the rows start: their left edge and the top of each (false for one scrolled away), with
-- a key that changes when they move.
local function row_places(game)
    if not game.window then return 36, { 422, 473, 524, 575, 626 }, "" end
    local words = mem.read(game.window, 8)
    local layers = mem.read(LAYERS + LAYER, game.rows * LAYER)
    if not words or not layers then return nil end
    local first, second = string.unpack("<I4I4", words)
    local place = mem.u16(game.place)
    local left, top, pitch = 92, 446, 46                    -- the box
    if second & 0xc0000 == 0x40000 then
        left, top = 36, 447
    elseif place ~= 905 and place ~= 205 and (first & 0x80 ~= 0 or second & 0x80000 ~= 0) then
        left, top, pitch = 36, 430, 51                      -- on a full picture or on black
    end
    local tops, key = {}, { left, top }
    for r = 1, game.rows do
        local at = (r - 1) * LAYER
        local y = string.unpack("<f", layers, at + LAYER_AT + 4 + 1)
        tops[r] = layers:byte(at + LAYER_OPACITY + 1) ~= 0
            and top + (r - 1) * pitch + y - 276 or false
        key[#key + 1] = tostring(tops[r])
    end
    return left, tops, table.concat(key, " ")
end

local function compose(game, raw, left, tops)
    local b, cells = reader.builder(), {}
    local last
    for r = 1, game.rows do
        local x, top = left, tops[r]
        for n, unit in ipairs(units_at(raw, ROW_FROM + (r - 1) * game.row_size, game.row_size)) do
            local w, c = width_of(game, unit), char_of(unit)
            if n == 1 and SENTENCE_END[last] then
                b:add("\n")
                cells[#cells + 1] = false
            end
            if not (n == 1 and c == "　" and last) then
                b:add(c)
                cells[#cells + 1] = top and { x, top, w, HEIGHT }
                last = c
            end
            x = x + w
        end
    end
    return b:text(), cells
end

local function covered(game, bits)
    return mem.u8(game.drawn) ~= 1 or ((mem.u16(game.flags) or 0) & bits) ~= 0
end

-- The choice's state word while it is up and can be answered.
local function choice_up(game)
    local script = mem.u32(game.script)
    if not script or script == 0 then return nil end
    return game.up[mem.u32(script + game.state) or 0] and script or nil
end

local shown    -- the line on the screen, as the message holds it
local reported -- its rows, to know the next one by
local placed   -- the key of its places while they are given
local stood = 0

local function lift()
    if placed then reader.layout("message", nil) end
    placed = nil
end

local function withdraw()
    lift()
    shown, reported, stood = nil, nil, 0
end

local function place_message(game)
    local left, tops, key = row_places(game)
    if not left or key == placed then return end
    local _, cells = compose(game, shown, left, tops)
    placed = key
    reader.layout("message", { space = SPACE, glyphs = cells })
end

local function message_frame(game, choosing)
    if mem.u8(game.message + game.waiting) ~= 1 and not choosing then
        withdraw()
        return
    end
    if covered(game, WINDOW_HIDDEN | AT_MAIN_MENU) then
        lift()
        return
    end
    local raw = mem.read(game.message, ROW_FROM + game.rows * game.row_size)
    if not raw then return end
    local rows = raw:sub(ROW_FROM + 1)
    if rows == reported then
        if shown then place_message(game) end
        return
    end
    if reported then withdraw() end
    if ((mem.u32(PAD) or 0) & PAD_CROSS) ~= 0 then
        stood = 0
        return
    end
    stood = stood + 1
    if stood < SHOWN_FRAMES then return end
    stood, reported = 0, rows
    local line = compose(game, raw, 0, {})
    if line == "" then return end
    shown = raw
    reader.emit{ text = line, speaker = game.names[raw:byte(SPEAKER + 1)], window = "message" }
    place_message(game)
end

local choice, choice_text, choice_cursor, choice_at
local choice_stood = 0

local function hide_choice()
    if choice then
        if reader.cursor then reader.cursor(nil) end
        reader.layout("choice", nil)
    end
    choice, choice_cursor, choice_at, choice_stood = nil, nil, nil, 0
end

local function place_choice(game, cursor)
    local raw = mem.read(LAYERS + game.answer_layer * LAYER, #choice * LAYER)
    if not raw then return end
    local at = {}
    for k = 1, #choice do at[k] = raw:sub((k - 1) * LAYER + LAYER_AT + 1, (k - 1) * LAYER + LAYER_AT + 8) end
    local key = table.concat(at)
    if key ~= choice_at then
        local cells = {}
        for k, units in ipairs(choice) do
            if k > 1 then cells[#cells + 1] = false end
            local left, y = string.unpack("<ff", at[k])
            local x = 0
            for _, unit in ipairs(units) do
                local w = width_of(game, unit) * ANSWER_SPACING
                cells[#cells + 1] = { left + x, y - ANSWER_RISE, w, HEIGHT }
                x = x + w
            end
        end
        choice_at = key
        reader.layout("choice", { space = SPACE, glyphs = cells })
    end
    if cursor ~= choice_cursor then
        choice_cursor = cursor
        if reader.cursor then reader.cursor(cursor < #choice and cursor or -1) end
    end
end

local function choice_frame(game, script)
    if not script then
        hide_choice()
        choice_text = nil
        return
    end
    if covered(game, WINDOW_HIDDEN) then
        hide_choice()
        return
    end
    local cursor = mem.u32(script + game.cursor) or 0
    if choice then
        place_choice(game, cursor)
        return
    end
    choice_stood = choice_stood + 1
    if choice_stood < SHOWN_FRAMES then return end
    local count = mem.u8(script + game.count) or 0
    if count < 1 or count > 8 then return end
    local answers, b = {}, reader.builder()
    for k = 0, count - 1 do
        local raw = mem.read(script + game.answers + k * game.row_size, game.row_size)
        local units = raw and units_at(raw, 0, game.row_size) or {}
        if #units == 0 then return end
        answers[#answers + 1] = units
        if k > 0 then b:add("\n") end
        for _, unit in ipairs(units) do b:add(char_of(unit)) end
    end
    choice = answers
    -- Not again after a page of the system menu over the same choice.
    if b:text() ~= choice_text then
        choice_text = b:text()
        reader.emit{ text = choice_text, channel = "choice", window = "choice" }
    end
    place_choice(game, cursor)
end

local running

local function forget()
    withdraw()
    hide_choice()
    choice_text = nil
end

reader.on_frame(function()
    local game
    for _, g in ipairs(GAMES) do
        if (mem.u32(g.script) or 0) ~= 0 then
            game = g
            break
        end
    end
    if game ~= running then
        forget()
        running = game
    end
    if not game then return end
    local script = choice_up(game)
    message_frame(game, script)
    choice_frame(game, script)
end)

if reader.on_state_loaded then reader.on_state_loaded(forget) end
