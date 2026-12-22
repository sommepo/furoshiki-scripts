-- reader: no hooks
-- reader: title 恋姫†夢想 ～ドキッ★乙女だらけの三国志演義～ (Koihime Musou)
-- reader: reads Dialogue, narration, speakers, the visits and the choice
-- reader: version SLPM-55068
-- reader: touch press
-- reader: buttons start square triangle up down left right circle cross
--
-- 恋姫†夢想 ～ドキッ★乙女だらけの三国志演義～ (BaseSon / Yeti, PS2, 2008), SLPM-55068.
-- Program 3074A78D.
--
-- The scenario is Shift-JIS. When a message begins, the whole of it is copied to MESSAGE and
-- its speaker to SPEAKER (empty for narration), and COUNT goes up. PLACE is where the running
-- statement stands in the scenario file: read as a message begins, it tells two alike apart.
-- A window that opens for a new scene has the last scene's message in its buffers until the
-- first of its own, and COUNT is still the same then.
--
-- TYPED is the part on the screen so far with the game's own rows: "\r" ends a row, and a row
-- inside 「」 begins with a full-width space that
-- MESSAGE does not have. A message is given once TYPED has reached its end, without the space
-- that narration begins with.
--
-- Every character is full width: 16.64 of the picture's 512 columns (15.8 in the choice), a row
-- 46 of 896.
--
-- The game runs its screens as a stack of routines. SCREEN is the routine at the bottom: the
-- story, the visits, the choice or a battle, and SCREEN_STEP is 0 until it has loaded. DEPTH is 1 while nothing is on top of it, more
-- under the settings and the save and load screens, whose pictures cover everything. The system
-- menu, which leaves the window in view, does not count. The window's text is drawn while
-- TEXT_DRAWN is 10: it is not when the window is put away or the history is up. The endings go on
-- by themselves in a plain window at the same place, whose text is drawn while ENDING_DRAWN is 13.
--
-- The visits between the chapters (拠点フェイズ): fifteen places on a map and the end of the
-- phase. A place can be chosen when its STATE is 1, it has visits left and the player has a
-- ball of its kind left (one large ball for each of the first three, small balls for the
-- others). The names are part of the pictures, so they are written here. No places on the
-- screen and no cursor are given for them: they are a grid of portraits, not rows of text.
--
-- The story's one written choice comes near the end of chapter six, only when the game has been
-- finished once: two answers, the lit one in the screen's own record.
--
-- Not read: the battles, the menus, the history, the title screen, the films.

local BUILD = "3074A78D"
if reader.build_id ~= BUILD then
    error("this profile is for Koihime Musou SLPM-55068 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local MESSAGE, MESSAGE_SIZE = 0x0066c5c0, 256
local SPEAKER, SPEAKER_SIZE = 0x0066c6c0, 32
local TYPED, TYPED_SIZE = 0x002c6fd0, 512
local STEP, PLACE = 0x0066dd70, 0x0066c5a0
local COUNT = 0x0066b2f8

local SCREEN, SCREEN_STEP, DEPTH = 0x00268544, 0x00268548, 0x002687a4
local TEXT_DRAWN = 0x002c55f8
local STORY, VISITS, ANSWERS = 0x001bd130, 0x001e58f0, 0x001ec100
local UNCOVERED, DRAWN = 1, 10
local ENDING_DRAWN, ENDING = 0x002c5698, 13

local STATE, STATE_OPEN = 0x002329c0, 1
local MADE, MOST = 0x0066d540, 0x00232b00
local LARGE, SMALL, LARGE_PLACES = 0x0066d530, 0x0066d538, 3
local PLACES = {
    "関羽", "張飛", "諸葛亮", "馬超", "趙雲", "黄忠", "董卓・賈駆", "呂布",
    "張遼", "曹操", "孫権", "孫尚香", "陸遜", "大喬・小喬", "袁紹",
}
local END_OF_VISITS = "拠点フェイズを終了する"

local ANSWER, ANSWER_COUNT, ANSWER_SIZE = 0x002333f8, 2, 64
local ANSWER_RECORD, CURSOR_AT = 0x0066de68, 0x14

local SPACE = { 512, 896 }
local BOX = { 24, 672, 464, 208 }
local LEFT, TOP, WIDTH, HEIGHT, PITCH = 36, 698, 16.64, 40, 46
local ANSWER_LEFT, ANSWER_TOP, ANSWER_WIDTH, ANSWER_PITCH = 144, 356, 15.8, 56

-- A message or a list counts once it has been up this many frames (a skip runs through faster).
local SHOWN_FRAMES = 4

local INDENT = "\x81\x40"

local function cstr(at, size)
    return mem.read(at, size):match("^[^\0]*")
end

local function sjis(raw)
    return text.sjis(raw) or ""
end

-- Where a message's words begin, after the space of a paragraph.
local function begins(raw)
    return raw:sub(1, 2) == INDENT and 3 or 1
end

-- The cells of MESSAGE as TYPED lays it out in rows, nil until all of it is on the screen.
local function lay_out(raw, typed)
    local cells, first = {}, begins(raw)
    local i, k, column, row = 1, 1, 0, 0
    while i <= #raw do
        local b = typed:byte(k)
        if not b then return nil end
        if b == 0x0d or b == 0x0a then
            if b == 0x0d then column, row = 0, row + 1 end
            k = k + 1
        else
            local two = (b >= 0x81 and b <= 0x9f) or b >= 0xe0
            local size = two and 2 or 1
            local c = typed:sub(k, k + size - 1)
            if c == raw:sub(i, i + size - 1) then
                if i >= first then
                    cells[#cells + 1] = { LEFT + column * WIDTH, TOP + row * PITCH, WIDTH, HEIGHT }
                end
                i = i + size
            elseif not (column == 0 and row > 0 and c == INDENT) then
                return nil
            end
            column = column + size / 2
            k = k + size
        end
    end
    return cells
end

-- `reported` is the last message put out, `placed` whether its places are out too: they go
-- while something is over it and come back without a second report.
local reported, pending, since, placed
-- The last message that began: its text, COUNT and its place in the scenario.
local begun, begun_count, begun_at
-- What the buffers had before this scene.
local left_over, left_count
-- The same for the visits and for the choice, which share a window.
local choice_said, choice_pending, choice_since, choice_placed, cursor_said
local visits_step

local function unplace()
    if placed then reader.layout("message", nil) end
    placed, pending = false, nil
end

local function choice_hidden()
    if choice_placed then reader.layout("choice", nil) end
    if cursor_said ~= nil then reader.cursor(nil) end
    choice_placed, cursor_said, choice_pending = false, nil, nil
end

local function choice_gone()
    choice_hidden()
    choice_said = nil
end

local function message(frame)
    local raw = cstr(MESSAGE, MESSAGE_SIZE)
    if raw == "" then return unplace() end
    local count = mem.u32(COUNT)
    if raw ~= begun or count ~= begun_count then
        begun, begun_count, begun_at = raw, count, mem.u32(PLACE)
    end
    if raw == left_over and count == left_count then return unplace() end
    left_over = nil
    local cells = lay_out(raw, cstr(TYPED, TYPED_SIZE))
    if not cells then return unplace() end
    local speaker = cstr(SPEAKER, SPEAKER_SIZE)
    local key = mem.u32(STEP) .. ":" .. begun_at .. ":" .. speaker .. ":" .. raw
    if key ~= reported then
        if key ~= pending then
            unplace()
            pending, since = key, frame
            return
        end
        if frame - since < SHOWN_FRAMES then return end
        reported, pending = key, nil
        reader.emit{ text = sjis(raw:sub(begins(raw))), speaker = speaker ~= "" and sjis(speaker) or nil,
                     window = "message", id = text.hash(key) }
    end
    if not placed then
        reader.layout("message", { space = SPACE, box = BOX, glyphs = cells })
        placed = true
    end
end

-- Gives a list once it has stood still; true when it is the one given.
local function choice(list, key, frame)
    if key == choice_said then return true end
    if key ~= choice_pending then
        choice_hidden()
        choice_pending, choice_since = key, frame
        return false
    end
    if frame - choice_since < SHOWN_FRAMES then return false end
    choice_said, choice_pending = key, nil
    reader.emit{ text = table.concat(list, "\n"), channel = "choice", window = "choice",
                 id = "choice:" .. text.hash(key) }
    return true
end

-- The list is given once each time the screen comes up: the place picked leaves it before the
-- picture has gone.
local function visits(frame)
    local step = mem.u32(STEP)
    if choice_said and step == visits_step then return end
    local large, small = mem.u32(LARGE), mem.u32(SMALL)
    local list = {}
    for i, name in ipairs(PLACES) do
        local at = 4 * (i - 1)
        local balls = i <= LARGE_PLACES and large or small
        if balls > 0 and mem.u32(STATE + at) == STATE_OPEN
           and mem.u32(MADE + at) < mem.u32(MOST + at) then
            list[#list + 1] = name
        end
    end
    list[#list + 1] = END_OF_VISITS
    visits_step = step
    choice(list, step .. ":" .. large .. ":" .. small .. ":" .. table.concat(list, "\n"),
           frame)
end

local function answers(frame)
    local list, places = {}, {}
    for i = 1, ANSWER_COUNT do
        local at = mem.u32(ANSWER + 4 * (i - 1))
        if at < 0x100000 or at >= 0x2000000 then return choice_gone() end
        local raw = cstr(at, ANSWER_SIZE)
        if raw == "" then return choice_gone() end
        list[i] = sjis(raw)
        if i > 1 then places[#places + 1] = false end
        for column = 0, #raw // 2 - 1 do
            places[#places + 1] = { ANSWER_LEFT + column * ANSWER_WIDTH,
                                    ANSWER_TOP + (i - 1) * ANSWER_PITCH, ANSWER_WIDTH, HEIGHT }
        end
    end
    if not choice(list, mem.u32(STEP) .. ":" .. table.concat(list, "\n"), frame) then return end
    if not choice_placed then
        reader.layout("choice", { space = SPACE, glyphs = places })
        choice_placed = true
    end
    local record = mem.u32(ANSWER_RECORD)
    if record < 0x100000 or record >= 0x1ffff00 then return end
    local cursor = mem.u32(record + CURSOR_AT)
    if cursor < ANSWER_COUNT and cursor ~= cursor_said then
        cursor_said = cursor
        reader.cursor(cursor)
    end
end

reader.on_state_loaded(function()
    reported, begun, left_over = nil, nil, nil
    reader.layout("message", nil)
    unplace()
    choice_gone()
end)

reader.on_frame(function(frame)
    if mem.u32(DEPTH) ~= UNCOVERED then
        unplace()
        choice_hidden()
        return
    end
    local screen = mem.u32(SCREEN)
    if screen == STORY then
        choice_gone()
        if mem.u32(TEXT_DRAWN) ~= DRAWN and mem.u32(ENDING_DRAWN) ~= ENDING then
            return unplace()
        end
        return message(frame)
    end
    unplace()
    left_over, left_count = cstr(MESSAGE, MESSAGE_SIZE), mem.u32(COUNT)
    if mem.u32(SCREEN_STEP) == 0 then return choice_gone() end
    if screen == VISITS then return visits(frame) end
    if screen == ANSWERS then return answers(frame) end
    choice_gone()
end)
