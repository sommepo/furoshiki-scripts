-- reader: no hooks
-- reader: title アルトネリコ 世界の終わりで詩い続ける少女 (Ar tonelico: Melody of Elemia)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPS-25604
--
-- Ar tonelico (Gust, PS2, 2006), SLPS-25604. Program C77C957B.
--
-- All talk is in the game's five windows (WINDOWS): the story's scenes, with and without the large
-- portraits, the people in towns, shopkeepers, the inner worlds, and the notices of things found. A
-- record has the text (Shift-JIS with commands), the first character's place, the character's
-- width, the number of columns and the heights of the rows, so the cells come from the game itself.
-- The text is complete from the moment it starts to type out; TYPED counts the characters shown.
--
-- A speaker's name is a picture with a number. NAMES has the words of those pictures.
--
-- The game keeps a closed window's record as it was. In a scene its state says that it closes;
-- outside of one only CONFIRMED tells that the button was pressed.
--
-- Commands in the text: COMMANDS below. A letter size is SC and a hexadecimal number in 32nds of the
-- usual one, or 1X, 2X, 4X, HX. A button's picture (IM) takes a character's place.
--
-- A choice belongs to the running event's data, which is on the program's stack. The answers' places
-- were measured in pictures with two and four answers and with both starts of a row.
--
-- Not read: menus, item texts, battles, the words over the opening films (pictures), and speech in
-- the script of the game's own language.

local BUILD = "C77C957B"
if reader.build_id ~= BUILD then
    error("this profile is for Ar tonelico SLPS-25604 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

-- The game's five windows, one record of 480 bytes each. The places are in 1/16 of a pixel.
local WINDOWS, WINDOW_SIZE, WINDOW_COUNT = 0x00c3fb98, 480, 5
local KIND = 0        -- u16: what the window is, 0xffff while the record is free
local STATE = 19      -- u8: 0 open, 1 opening, 2 closing
local NAME = 42       -- u16: the picture of the speaker's name, from 1; 0 for none
local LEFT, TOP = 72, 76       -- u32: the first character's place
local WIDTH, ROW_GAP = 86, 92  -- u16: a character's width, and the space between two rows
local COLUMNS = 94    -- u8: characters in a row at most
local TYPED = 95      -- u8: characters typed out; it goes on counting past the last one
local ROW_HEIGHTS = 194 -- u16 for each row
local TEXT = 244      -- the text, Shift-JIS with commands, ends with a zero
local TEXT_MAX = WINDOW_SIZE - TEXT - 2
local LEFT_EDGE, TOP_EDGE = 1728, 1824 -- the picture's corner in the console's own drawing space
local SPACE = { 640, 448 }
local CONFIRMED = 0x00c40507 -- u8: 1 once the button is pressed on a message that is all typed out
local EVENTS = 0x00a7a7c8    -- u16: how many story events are running, one inside the other

-- A story event's own data, 0x8120 bytes on the program's stack, which grows down. Where on it depends on what started
-- the event; the word at +4 is the address of the data 23344 further on, and nothing else is so.
local STACK, STACK_END, EVENT_SELF = 0x01f80000, 0x01ff8000, 23344
local CHOICE_OPEN = 1110               -- u8: 1 while answers are up
local CHOICE_LEFT, CHOICE_TOP = 21492, 21496 -- u32, pixels of the picture
local ANSWER_COUNT, CURSOR = 21500, 22546    -- u32; s16: the lit answer, from 0
local ANSWERS, ANSWER_SIZE = 22568, 32 -- for each answer: its text's address at +4
local ANSWER_MAX, ANSWER_TEXT_MAX = 10, 80
local ANSWER_LEFT, ANSWER_DOWN, ANSWER_WIDTH, ANSWER_HEIGHT, ANSWER_PITCH = 11, 2, 18, 20, 26

local SHOWN_FRAMES = 3 -- a text gone sooner than this is not read

-- The speakers' names as the game's pictures of them show them, in the game's order.
local NAMES = {
    "ライナー", "オリカ", "ミシャ", "ジャック", "クルシェ", "ラードルフ", "アヤタネ", "クレア",
    "シュレリア", "レアード", "リルラ", "スピカ", "メイメイ", "ダイブ屋ホーライ", "ダイブ屋クーライ", "ボルド",
    "亜耶乃", "フラウト", "タスティエーラ", "ファルス司祭", "ELMA-DS", "冒険者", "女の子", "おじいさん",
    "おじいさん", "観客", "警備兵", "警備兵A", "警備兵B", "警備兵C", "教会騎士A", "教会騎士B",
    "教会騎士C", "メイド", "魔物", "おねえさん", "おねえさん", "おねえさん", "おねえさん", "ナール",
    "おばさん", "おばさん", "おじさん", "おじさん", "男", "エレミアの騎士A", "エレミアの騎士B", "ポチョマー先生",
    "レーヴァテイル", false, "天覇指揮官", "テルの戦士", "どんすけ", "ハマ", "???", "飛空挺技師A",
    "シャドウ・ミュール", "レイザード", "ガルツベルン", "ELMA", "町の人", "おじいさん", "おばあさん", "おばさん",
    "おじさん", "お兄さん", "お姉さん", "騎士", "エレミアの騎士", "カイエル", "テルの巫女", "受付嬢",
    "光の御子", "ミュール", "カナデ", "プラティナ武器屋", "プラティナ雑貨屋", "プラティナ結晶屋", "プラティナ宿屋", "ダイブ屋クーライ",
    "ネモ雑貨屋", "ネモ武器屋", "ダイブ屋テンライ", "ネモ宿屋", "ほたる雑貨屋", "ほたる宿屋", "ほたるダイブ屋", "カードマスター",
    "飛空挺技師B", "ちびミシャ", "カルル雑貨屋", "カルル宿屋", "イムフェーナ宿屋", "イムフェーナ魔法屋", "プラティナ土産物屋", "滞空雑貨屋",
    "テル村雑貨屋", "火の玉", "フレイメア", "時計ウサギ", "ファイアーガード", "ウインドガード", "ライフウォーム", "ライフリフレッシュ",
    "???", "そうじ機猫", "ウンディーネ", "ライフシャワー", "クリニクル", "シルフ", "ドラゴン", "真の世界の王",
    "ちびオリカ", "武器屋の親父", "クライス", "イングリド", "ティリア", "天使オリカ", "悪魔オリカ", "レイちゃん",
    "A.B.R.", "ウェイトレス", "織香", "司祭", "先生", "店長", "ビオラ", "彌紗",
    "しのびミシャ", "チャイナミシャ", "夜店のおじさん", "頼奈", "澪羅", "お姉ちゃん", "お母さん", "タヌキ",
    "華", "極楽金丹", "金丹", "桃源金丹", "甲冑ミシャ", "時計メカうさ", "修羅天", "親父",
    "氷の精", "氷護", "不可思議", "風護", "薬庵", "雷護", "利支天", "韋駄天",
    "死神", "アイゼル", "ダグラス", "ルーウェン", "ユーリカ", "ねこ", "青年", "異国の民",
    "男の子", "うし", "にわとり", "村長", "ウイルス",
}

local CLOSING_MARKS = { ["、"] = true, ["。"] = true, ["’"] = true, ["”"] = true, ["）"] = true,
    ["〕"] = true, ["］"] = true, ["｝"] = true, ["〉"] = true, ["》"] = true, ["」"] = true,
    ["』"] = true, ["】"] = true, ["？"] = true, ["！"] = true }

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- A row that ends in one of these ends a sentence, and the break after it is kept. The game also
-- breaks a row in the middle of a sentence; those two rows are reported as one.
local SENTENCE_ENDS = { ["。"] = true, ["！"] = true, ["？"] = true, ["…"] = true, ["」"] = true,
    ["』"] = true, ["）"] = true, ["♪"] = true, ["～"] = true, ["："] = true, ["】"] = true }

-- The game's commands and the bytes each takes with its number: colours, a new row, a picture, sizes,
-- shaking. Any other two bytes of Latin letters are drawn as one character, which is a mistake in the
-- text (one line has it).
local COMMANDS = { { "TGXY", 10 }, { "CR", 2 }, { "CL", 4 }, { "RG", 8 }, { "AL", 4 }, { "SP", 4 }, { "IM", 4 },
                   { "SC", 4 }, { "4X", 2 }, { "2X", 2 }, { "1X", 2 }, { "HX", 2 }, { "VB", 4 }, { "WF", 4 },
                   { "TS", 2 }, { "TG", 2 }, { "#", 2 }, { "F", 4 } }
local SIZES = { ["4X"] = 4, ["2X"] = 2, ["1X"] = 1, HX = 0.5 }
local FULL_SIZE = 32 -- of SC, whose number is hexadecimal
-- Letters after "#" and a digit are in another font, up to "##" or the next Japanese character, and
-- are about half as wide. Font 0 is the script of the game's own language, which is not reported.
local LATIN_WIDTH = 0.5

local function command_at(raw, at)
    for _, command in ipairs(COMMANDS) do
        if raw:sub(at, at + #command[1] - 1) == command[1] then return command[1], command[2] end
    end
end

-- The characters of a text, each with its row, its place in the row and its size, both in widths of
-- a usual character. The game sets a new row at CR, and after `columns` characters unless a mark that
-- may not begin a row follows.
local function characters(raw, columns)
    local out, at, row, column, x, size = {}, 1, 0, 0, 0, 1
    local function advance(ch)
        if column >= columns and not CLOSING_MARKS[ch] then row, column, x = row + 1, 0, 0 end
        if ch then out[#out + 1] = { ch, row, x, size } end
        column, x = column + 1, x + size
    end
    while at <= #raw do
        local b = raw:byte(at)
        if is_lead(b) then
            if at < #raw then advance(text.sjis(raw:sub(at, at + 1))) end
            at = at + 2
        elseif b == 0x20 then
            advance()
            at = at + 1
        else
            local command, length = command_at(raw, at)
            if command == "CR" then
                local last = out[#out]
                if last and (last[1] == "\n" or SENTENCE_ENDS[last[1]]) then out[#out + 1] = { "\n" } end
                row, column, x = row + 1, 0, 0
            elseif command == "SC" then
                size = (tonumber(raw:sub(at + 2, at + 3), 16) or FULL_SIZE) / FULL_SIZE
            elseif SIZES[command] then
                size = SIZES[command]
            elseif command == "#" and raw:find("^%d", at + 1) then
                local letters = raw:match("^[^#\128-\255]*", at + 2)
                for letter in letters:gmatch(".") do
                    if raw:sub(at + 1, at + 1) ~= "0" then
                        out[#out + 1] = { letter, row, x, LATIN_WIDTH * size }
                    end
                    x = x + LATIN_WIDTH * size
                end
                column = column + math.ceil(#letters * LATIN_WIDTH)
                length = 2 + #letters
            elseif command == "IM" or not command then
                advance()
            end
            at = at + (length or 2)
        end
    end
    while #out > 0 and out[#out][1] == "\n" do out[#out] = nil end
    return out
end

local windows = {} -- for each window: raw, since, shown, chars, left, top
for index = 0, WINDOW_COUNT - 1 do windows[index] = {} end

local function withdraw(index)
    if windows[index].placed then reader.layout("message" .. index, nil) end
    windows[index] = {}
end

local function place(index, at, window)
    local left, top = mem.u32(at + LEFT), mem.u32(at + TOP)
    if window.left == left and window.top == top then return end
    window.left, window.top = left, top
    local width, gap = mem.u16(at + WIDTH), mem.u16(at + ROW_GAP)
    local tops, heights, y = {}, {}, top
    for row = 0, window.rows do
        heights[row] = mem.u16(at + ROW_HEIGHTS + row * 2)
        tops[row] = y
        y = y + heights[row]
    end
    local cells = {}
    for number, c in ipairs(window.chars) do
        cells[number] = c[2] and { (left + c[3] * width) / 16 - LEFT_EDGE, tops[c[2]] / 16 - TOP_EDGE,
                                   c[4] * width / 16, (heights[c[2]] - gap) / 16 } or false
    end
    reader.layout("message" .. index, { space = SPACE, glyphs = cells })
    window.placed = true
end

-- Whether the window is on the screen. An event closes its windows. A message outside of an event,
-- such as the one for an item found on the way, is only drawn no more after the button, and its
-- record stays as it was until the next one.
local function is_open(at)
    return mem.u16(at + KIND) ~= 0xffff and mem.u8(at + STATE) == 0
        and (mem.u16(EVENTS) > 0 or mem.u8(CONFIRMED) == 0)
end

local function message(index, frame)
    local at, window = WINDOWS + index * WINDOW_SIZE, windows[index]
    if not is_open(at) then
        return withdraw(index)
    end
    local raw = mem.cstr(at + TEXT, TEXT_MAX) or ""
    if raw ~= window.raw then
        withdraw(index)
        window = windows[index]
        window.raw = raw
        window.chars = characters(raw, mem.u8(at + COLUMNS))
        window.rows, window.count = 0, 0
        for _, c in ipairs(window.chars) do
            if c[2] then window.rows, window.count = c[2], window.count + 1 end
        end
    end
    if window.count == 0 then return end
    if not window.shown then
        if mem.u8(at + TYPED) < window.count then
            window.since = nil
            return
        end
        window.since = window.since or frame
        if frame - window.since < SHOWN_FRAMES then return end
        window.shown = true
        local out = {}
        for number, c in ipairs(window.chars) do out[number] = c[1] end
        local body, name = table.concat(out), NAMES[mem.u16(at + NAME)] or nil
        reader.emit{ text = body, speaker = name, window = "message" .. index,
                     id = text.hash(index .. ":" .. (name or "") .. ":" .. raw) }
    end
    place(index, at, window)
end

-- The events found on the stack, and where the search for them goes on: from the stack's top down, a
-- part in each frame, once through for each event that begins or ends.
local SEARCH_SIZE = 4096
local events, running, search = {}, 0, STACK

local function forget_events()
    events, running, search = {}, 0, STACK
end

local function open_choice()
    local count = mem.u16(EVENTS)
    if count == 0 then
        forget_events()
        return nil
    end
    if count ~= running then events, running, search = {}, count, STACK_END end
    if search > STACK then
        search = search - SEARCH_SIZE
        local part = mem.read(search, SEARCH_SIZE)
        for offset = 0, #part - 16, 16 do
            local at = search + offset
            if string.unpack("<I4", part, offset + 5) == at + EVENT_SELF then events[#events + 1] = at end
        end
    end
    for _, at in ipairs(events) do
        if mem.u8(at + CHOICE_OPEN) == 1 and mem.u32(at + 4) == at + EVENT_SELF then return at end
    end
end

local choice -- the event whose answers are reported, and the answer the cursor was last on

local function drop_choice()
    if not choice then return end
    reader.layout("choice", nil)
    if reader.cursor then reader.cursor(nil) end
    choice = nil
end

-- A choice opens at the same time as the message above it, or while that is still typed out. It is
-- reported after the message.
local function follow_choice()
    local at = open_choice()
    if choice and choice.at ~= at then drop_choice() end
    if not at then return end
    if not choice then
        for index = 0, WINDOW_COUNT - 1 do
            if is_open(WINDOWS + index * WINDOW_SIZE) and windows[index].raw and not windows[index].shown
                and windows[index].count > 0 then return end
        end
        local count = mem.u32(at + ANSWER_COUNT)
        if count < 1 or count > ANSWER_MAX then return end
        local left, top = mem.u32(at + CHOICE_LEFT) + ANSWER_LEFT, mem.u32(at + CHOICE_TOP) + ANSWER_DOWN
        local answers, cells = {}, {}
        for row = 0, count - 1 do
            local answer = text.sjis(mem.cstr(mem.u32(at + ANSWERS + row * ANSWER_SIZE + 4), ANSWER_TEXT_MAX) or "")
            if answer == "" then return end
            answers[row + 1] = answer
            if row > 0 then cells[#cells + 1] = false end
            local column = 0
            for _ in answer:gmatch("[^\128-\191][\128-\191]*") do
                cells[#cells + 1] = { left + column * ANSWER_WIDTH, top + row * ANSWER_PITCH,
                                      ANSWER_WIDTH, ANSWER_HEIGHT }
                column = column + 1
            end
        end
        choice = { at = at }
        reader.emit{ text = table.concat(answers, "\n"), channel = "choice", window = "choice" }
        reader.layout("choice", { space = SPACE, glyphs = cells })
    end
    local cursor = mem.u16(at + CURSOR)
    if cursor ~= choice.cursor then
        choice.cursor = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

reader.on_state_loaded(function()
    for index = 0, WINDOW_COUNT - 1 do withdraw(index) end
    drop_choice()
    forget_events()
end)

reader.on_frame(function(frame)
    for index = 0, WINDOW_COUNT - 1 do message(index, frame) end
    follow_choice()
end)
