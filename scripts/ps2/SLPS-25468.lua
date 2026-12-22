-- reader: no hooks
-- reader: title 永遠のアセリア －この大地の果てで－ (Eien no Aselia: Kono Daichi no Hate de)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPS-25468, disc version 1.02
-- reader: touch press
-- reader: buttons start triangle square r2 l1 up down circle cross
-- Touch controls: △ opens the system menu (save, load, settings), □ hides the window, R2 opens
-- the message history, L1 turns auto mode on, Up/Down move in menus and choices, ○ advances and
-- confirms, × closes a menu.
--
-- The game keeps its running parts in a list of objects: the story object and the message
-- window are two of them. The window's object has the rows of the message (whole from the moment
-- the game begins to write it) and the answers of a choice as Shift-JIS, a character count
-- before each. Every character is full width, on a fixed grid. The disc's script has no
-- furigana and no codes inside a message.
--
-- The name plate is a picture. The story object has the number of the character whose plate is
-- up; SPEAKERS has what each plate says.
--
-- The text cannot be seen while the window is away (□, or under the save and load screens; it
-- slides out below the picture) and while the history covers it. A choice stays up without the
-- window, but the system menu and the save and load screens stand over its answers.
-- The settings screen frees all the objects; afterwards the game makes them again with the same
-- message, written out at once, and a choice opens again when the player goes on.
--
-- Not read: the title, save, load and settings screens, the history, and the labels of the
-- strategy map and the battles.

local BUILD = "14D7297B"
if reader.build_id ~= BUILD then
    error("this profile is for SLPS-25468 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local OBJECTS, OBJECT_SIZE = 0xecf800, 0x28 -- +0x20 its function, +0x24 its memory
local STORY_FUNCTION, WINDOW_FUNCTION = 0x134e60, 0x146248
local WINDOW_INDEX = 0xf137a2               -- which object the window is, -1 for none

-- In the story object
local WINDOW_SHOWN, PLATE_SHOWN = 0x274, 0x278
local MENU_SHOWN, SAVE_SHOWN = 0x27c, 0x280 -- the system menu; 1 the save screen, 2 the load screen
local SPEAKER_ENTRY, SPEAKER_ID, SPEAKER_SIZE = 0x1334, 0x354, 0x5c
local WINDOW_Y, WINDOW_Y_SHOWN = 0x140c, 360
local SCRIPT, SCRIPT_AT = 0x1450, 0x11444   -- the scene's script and where the game is in it

-- In the window's object
local ROWS, ROW_COUNT, ROW_MAX = 0x216, 0x34e, 3
local ANSWERS, ANSWER_COUNT, ANSWER_MAX = 0x18, 0x3a6, 4
local LINE_SIZE, LINE_CHARS = 0x68, 50      -- a row or an answer: its length, then its characters
local WRITING = 0x35c                       -- 0 once the message is written out
local CHOOSING, CHOICE_UP = 0x374, 2        -- 0 no choice, 1 while the answers slide in
local CURSOR = 0x396                        -- counts from 0, -1 for none
local ANSWER_LEFT, ANSWER_TOPS = 0x1cc, 0x38e -- pixels of the picture
local ANSWER_RISE = 16                      -- the characters stand this much above the tops
local TEXT_SPRITE = 0x0e                    -- turned off under the message history

local SPRITES, SPRITE_SIZE = 0xd5f290, 0x170
local SPRITE_FLAGS, SPRITE_ON = 0x154, 0x40000000

local SPACE = { 640, 448 }
local BOX = { 32, 344, 576, 84 }
local LEFT, TOP, STEP, ROW_STEP, SIZE = 38, 352, 20, 22, 20

local SETTLED = 2   -- frames that a message has to stay the same before it is reported

local SPEAKERS = {
    "高嶺悠人", "アセリア", "エスペリア", "オルファリル", "ウルカ", "レスティーナ", "ヨーティア",
    "レムリア", "クェド・ギン", "夏小鳥", "ソーマ", "高嶺佳織", "岬今日子", "秋月瞬", "倉橋時深",
    "碧光陰", "法皇テムオリン", "黒き刃のタキオス", "ラキオス国王", "衛兵", "市民", "スピリット",
    "ネリー", "シアー", "セリア", "ナナルゥ", "ヒミカ", "ハリオン", "ニムントール", "ヘリオン",
    "ファーレーン", "イオ", "ラスク", "？？？", "？？？", "？？？", "？？？", "聖賢者ユウト",
    "永遠のアセリア", "聖緑のエスペリア", "再生の炎オルファリル", "深遠の翼ウルカ",
    "統べし聖剣シュン", "担任", "求め", "聖賢", "永遠", "聖緑", "再生", "存在", "深遠", "誓い",
    "宮司", "悠久のユーフォリア", "時詠のトキミ", "空虚のキョウコ", "因果のコウイン", "リジェネ",
    "不浄の森のミトセマール", "水月の双剣メダリオ", "業火のントゥシトラ", "ライトニング",
    "インペリアルG", "ソーマフェアリー", "ダーツィ兵", "サルドバルト兵", "ミニオン",
    "サーギオス兵", "ガーディアン", "ゲートキーパー", "ヴァルキリー", "アベンジャー", "セラフ",
    "Dヴァルキリー", "ディバインSP", "ホーリーナイト", "フェンリル", "ラキオス兵", "マロリガン兵",
    "ソーンリーム兵", "エタニティソード", "イースペリア兵", "バーンライト兵", "白い翼の少女",
    "黒い翼の少女", "門番サードガラハム", "門番ガリオーン", "門番ネストセラス",
    "門番クロウズシオン", "門番セーイリイト", "門番ジドラセル", "門番レーズ",
    "門番ヴァルデルダル", "門番ヤールトゥーレ", "門番ジルドカーン", "守護者アシュギス",
    "守護者ローガス", "守護者アレタス", "守護者リバイル", "守護者セイレース", "守護者イシリアス",
    "皇帝妖精騎士", "看護婦", "佳織の母", "主人", "子供", "男性", "女性", "市民", "男の子",
    "女の子", "オルファに似た少年", "オルファに似た少女", "紫電のキョウコ", "囚人", "少女",
    "因果", "依存",
}

local CHAR = "[\1-\127\194-\244][\128-\191]*"
-- A row that ends in one of these ends a sentence: the break after it is a line break. After any
-- other character the sentence was only wrapped.
local ENDS = {}
for c in ("。！？」』】）”…―─♪～〇"):gmatch(CHAR) do ENDS[c] = true end
local OPENS = {}
for c in ("「『（【“　"):gmatch(CHAR) do OPENS[c] = true end

local function s16(at)
    local v = mem.u16(at) or 0
    return v >= 0x8000 and v - 0x10000 or v
end

local function object(index, func)
    if index < 0 or index > 255 then return nil end
    local entry = OBJECTS + index * OBJECT_SIZE
    if mem.u32(entry + 0x20) ~= func then return nil end
    local at = mem.u32(entry + 0x24)
    return at and at >= 0x100000 and at < 0x1ff0000 and at or nil
end

-- The rows or answers at `at`, as Shift-JIS; nil while they do not make sense.
local function lines(at, count, max)
    if count < 1 or count > max then return nil end
    local list = {}
    for i = 1, count do
        local line = at + (i - 1) * LINE_SIZE
        local n = mem.u16(line)
        if not n or n > LINE_CHARS then return nil end
        list[i] = n > 0 and mem.read(line + 2, n * 2) or ""
    end
    return list
end

local function characters(s)
    local list = {}
    for c in s:gmatch(CHAR) do list[#list + 1] = c end
    return list
end

local function message(rows)
    local b, cells = reader.builder(), {}
    local quoted, last = false, nil
    for i, raw in ipairs(rows) do
        local chars = characters(text.sjis(raw) or "")
        if i == 1 then
            quoted = OPENS[chars[1]]
        elseif last and #chars > 0 and ENDS[last] then
            b:add("\n")
            cells[#cells + 1] = false
        end
        for k, c in ipairs(chars) do
            -- The space that sets a quotation's later rows in is not part of the sentence.
            if not (i > 1 and k == 1 and quoted and c == "　") then
                b:add(c)
                cells[#cells + 1] = { LEFT + (k - 1) * STEP, TOP + (i - 1) * ROW_STEP, SIZE, SIZE }
            end
            last = c
        end
    end
    return b:text(), cells
end

local reported            -- the message reported last, as its Shift-JIS rows
local pending, since
local fresh = false       -- the game began to write a message that is not reported yet
local writing = false
local message_layout, message_out = nil, false
local answers_said, cursor_said, choice_out
local reopened = false    -- the choice reported last may open again after the settings screen

local function place(cells)
    local out = cells ~= nil
    if out or message_out then
        reader.layout("message", cells and { space = SPACE, box = BOX, glyphs = cells } or nil)
    end
    message_out = out
end

local function choice_away()
    if choice_out then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_out, cursor_said = false, nil
end

local function choice(window)
    local answers = lines(window + ANSWERS, s16(window + ANSWER_COUNT), ANSWER_MAX)
    if not answers then return choice_away() end
    local key = table.concat(answers, "\0")
    if key ~= answers_said or not choice_out then
        local texts, cells = {}, {}
        local left = mem.u32(window + ANSWER_LEFT)
        for i, raw in ipairs(answers) do
            texts[i] = text.sjis(raw) or ""
            if i > 1 then cells[#cells + 1] = false end
            local top = s16(window + ANSWER_TOPS + (i - 1) * 2) - ANSWER_RISE
            for k = 1, #characters(texts[i]) do
                cells[#cells + 1] = { left + (k - 1) * STEP, top, SIZE, SIZE }
            end
        end
        if key ~= answers_said then
            reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                         id = "choice:" .. text.hash(key) }
        end
        reader.layout("choice", { space = SPACE, glyphs = cells })
        answers_said, choice_out = key, true
    end
    local cursor = s16(window + CURSOR)
    if cursor ~= cursor_said and reader.cursor then reader.cursor(cursor) end
    cursor_said = cursor
end

local function speaker(story)
    if mem.u32(story + PLATE_SHOWN) ~= 1 then return "" end
    local entry = s16(story + SPEAKER_ENTRY)
    if entry < 0 or entry > 15 then return "" end
    return SPEAKERS[s16(story + SPEAKER_ID + entry * SPEAKER_SIZE)] or ""
end

reader.on_state_loaded(function()
    reported, pending, since = nil, nil, nil
    fresh, writing, reopened = false, false, false
    message_layout, answers_said = nil, nil
    message_out = true
    place(nil)
    choice_out = true
    choice_away()
end)

reader.on_frame(function(frame)
    local story = object(0, STORY_FUNCTION)
    local window = story and object(s16(WINDOW_INDEX), WINDOW_FUNCTION)
    if not window then
        reopened, writing, pending = true, false, nil
        place(nil)
        choice_away()
        return
    end

    local now = s16(window + WRITING) ~= 0
    if now and not writing then fresh = true end
    writing = now

    local shown = mem.u32(story + WINDOW_SHOWN) == 1 and s16(story + WINDOW_Y) == WINDOW_Y_SHOWN
    local sprite = s16(window + TEXT_SPRITE)
    local visible = shown and sprite >= 0
        and (mem.u32(SPRITES + sprite * SPRITE_SIZE + SPRITE_FLAGS) or 0) & SPRITE_ON ~= 0

    local rows = visible and lines(window + ROWS, s16(window + ROW_COUNT), ROW_MAX)
    local key = rows and table.concat(rows, "\0")
    if not rows or key:gsub("\0", "") == "" then
        pending = nil
        place(nil)
    elseif key == reported and not fresh then
        pending = nil
        if not message_out then place(message_layout) end
    elseif key ~= pending then
        pending, since = key, frame
        place(nil)
    elseif frame - since >= SETTLED then
        pending, reported, fresh = nil, key, false
        reopened = false
        local s, cells = message(rows)
        reader.emit{ text = s, speaker = speaker(story), window = "message",
                     -- With the place in the script: some messages come twice in a row.
                     id = text.hash(key) .. ":" .. string.format("%x",
                         (mem.u32(story + SCRIPT_AT) - story - SCRIPT) & 0xffffffff) }
        message_layout = cells
        place(cells)
    end

    local choosing = mem.u16(window + CHOOSING)
    if choosing == 0 then
        if not reopened then answers_said = nil end
        choice_away()
    elseif choosing ~= CHOICE_UP or mem.u32(story + MENU_SHOWN) ~= 0
        or mem.u32(story + SAVE_SHOWN) ~= 0 then
        choice_away()
    elseif not pending then -- the message that asks goes before its answers
        reopened = false
        choice(window)
    end
end)
