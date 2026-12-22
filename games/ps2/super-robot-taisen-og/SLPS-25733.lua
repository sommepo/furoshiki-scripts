-- reader: no hooks
-- reader: title スーパーロボット大戦OG ORIGINAL GENERATIONS (Super Robot Taisen: Original Generations)
-- reader: reads Dialogue, narration, speakers, battle lines, mission objectives and the glossary
-- reader: version SLPS-25733, disc version 1.04
--
-- Super Robot Taisen: Original Generations (Banpresto, PS2, 2007), SLPS-25733. Program 81BF0DFE.
--
-- All text is Shift-JIS. The game keeps its open windows in a list (WINDOWS); the first word of a
-- window says what kind it is, and FRONT is 0 while another screen covers it. Two kinds are read:
-- the talk window of the story and the mission objectives.
--
-- Talk: the rows of the message are there whole from the start. The speaker's name stands on the
-- first row in front of the opening bracket, and later rows are set in by one space. <...> marks a
-- glossary term; the two signs are not drawn. In a scene the window is as wide as the picture, on
-- the map it stands beside a portrait.
--
-- Battle: the lines of the pilots belong to the battle's own box, which is not in the list. A line
-- has "/" where a new row begins and a "v" at its end. The lines go on by themselves.
--
-- Glossary: an entry opened from a message lies over it, in the upper or the lower half of the
-- picture, and an entry can open another one. Five rows are visible; the entry is reported whole,
-- and only the visible rows have cells. The entries are in four tables of the game's data.
--
-- Narration that scrolls up the picture: a list of rows, each with its height, its brightness and
-- its text, centred. A row of one space parts two paragraphs. A paragraph is reported when its last
-- row is lit, and its cells follow the rows.
--
-- Not read: menus, the help pages, the message history, the libraries, the unit and pilot pages,
-- and numbers and labels on the map.

local BUILD = "81BF0DFE"
if reader.build_id ~= BUILD then
    error("this profile is for SLPS-25733 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local SPACE = { 640, 448 }
local SETTLED = 3 -- frames that a text has to stay the same before it is reported

-- The list of open windows
local WINDOWS, WINDOW_STEP, WINDOW_SLOTS = 0x72f6c4, 16, 32 -- a slot not in use has 0
local FRONT = 0x3c
local TALK, OBJECTIVES = 0x57a9a0, 0x57c2f0 -- the kinds of window

-- In the talk window
local WIDE = 0x44                           -- 1 in a scene, 0 on the map
local ROWS, ROW_SIZE, ROW_MAX = 0x2620, 0x80, 3
local OVER, GLOSSARY = 0x1550, 0x57e830     -- what lies over the message, 0 for nothing; its kind
local MESSAGE_NUMBER = 0x735c28             -- counts the messages of a scene
local SCENE_PLACE = { left = 57.5, top = 324, step = 20, row = 28, size = 20 }
local MAP_PLACE = { left = 185, top = 318, step = 20, row = 30.8, size = 20 }

-- In the objectives window
local SECTIONS = {
    { rows = 0x460, heading = "勝利条件", top = 57 },
    { rows = 0x5e0, heading = "敗北条件", top = 165 },
    { rows = 0x760, heading = "熟練度獲得条件", top = 273 },
}
local SECTION_ROWS, SCENARIO = 3, 0x96a
local HEADING_LEFT, CONDITION_LEFT, CONDITION_DOWN, CONDITION_ROW = 65, 83, 27, 24
local SCENARIO_LEFT, SCENARIO_TOP = 146, 381
local SMALL_KANJI, SMALL_OTHER, SMALL_HEIGHT = 19.9, 14.3, 20

-- The battle's box
local BATTLE_UP, BATTLE_UP_TOO = 0x604750, 0x6070e4 -- both 1 while a battle is shown
local BATTLE_NAME, BATTLE_LINE = 0x6864dc, 0x6864e4 -- addresses of the texts, 0 while it is empty
local BATTLE_PLACE = { left = 152, top = 371, step = 20, row = 30.5, size = 20 }

-- The glossary
local TERMS, TERM_DEPTH, TERM_MAX = 0x88d404, 0x582ba0, 32 -- the entries opened, one over another
local TERM_HALF = 0x88b16c                  -- 0 the upper half of the picture, 1 the lower one
local TERM_SCROLL, SCROLL_STEP, TERM_VISIBLE = 0x88b160, 0xb8, 5 -- the first visible row, for each half
local ENTRIES, ENTRY_SIZE = 0xbf207c, 10    -- u16: the name three times, the text, the number
local NAMES, TEXTS, STRINGS = 0xbf20dc, 0xbf20f4, 0xbf210c
local TABLE_HEAD = 12                       -- a table's mark, size and count; then offsets
local ENTRY_PLACE = { left = 41, top = 54, step = 20, row = 28, size = 20 }
local HALF = 196

-- The scrolling narration
local SCROLL, SCROLL_SIZE, SCROLL_MAX = 0x7321e8, 0x18, 80
local HEIGHT, WORDS, PHASE, LIGHT = 8, 12, 16, 24 -- f32, the text's address, 4 while shown, f32
local STAGE, SCROLLING = 0x7321e8, 6        -- what the narration is doing; the list outlives it
local SHOWN, LIT = 4, 64                    -- the brightness goes up to 128
local SCROLL_PLACE = { left = 0, top = 0, step = 20, row = 30, size = 20 }
local SCROLL_DOWN, SCROLL_EVERY, SCROLL_PARTS = 31, 4, 4

local CHAR = "[\1-\127\194-\244][\128-\191]*"
local function set(s)
    local out = {}
    for c in s:gmatch(CHAR) do out[c] = true end
    return out
end
-- A row that ends in one of these ends a sentence, and the break after it is kept. After any other
-- character the sentence was only wrapped.
local ENDS = set("。！？…」』）♪～")
local CLOSES = { ["「"] = "」", ["（"] = "）", ["『"] = "』" }
local CLOSING = set("」』）")
local NAME_MAX, NOT_IN_NAMES = 16, set("\n。、！")
local INDENT = "　"

local function characters(raw)
    local out = {}
    for c in (text.sjis(raw) or ""):gmatch(CHAR) do out[#out + 1] = c end
    while #out > 0 and (out[#out] == INDENT or out[#out] == " ") do out[#out], out.spaced = nil, true end
    return out
end

local function is_hiragana(c)
    local code = utf8.codepoint(c)
    return code >= 0x3041 and code <= 0x3096
end

-- Whether a sentence ends between two rows. After a closing bracket hiragana goes on with it.
local function parted(last, next_one)
    return ENDS[last] and not (CLOSING[last] and is_hiragana(next_one))
end

-- The rows as one text with a cell for each character. Rows of one sentence are joined. `visible`
-- says whether a row, from 1, is on the screen, and `paragraphs` that a set-in row begins anew.
local function compose(rows, place, down, visible, paragraphs)
    local out, last, spaced = {}, nil, false
    for number, row in ipairs(rows) do
        local column, started = 0, false
        for _, c in ipairs(row) do
            if c ~= "<" and c ~= ">" then
                if started or c ~= INDENT then
                    if not started and last and (parted(last, c) or (paragraphs and column > 0)) then
                        out[#out + 1] = { "\n", false }
                    elseif not started and last and spaced then
                        out[#out + 1] = { INDENT, false } -- between two words in Latin letters
                    end
                    started = true
                    out[#out + 1] = { c, (not visible or visible(number)) and
                        { (row.left or place.left) + column * place.step, down + (number - 1) * place.row,
                          place.size, place.size } or false }
                    last = c
                end
                column = column + 1
            end
        end
        spaced = row.spaced
    end
    return out
end

-- Takes "name「" or "name（" off the front when the bracket is closed at the text's end.
local function split_speaker(chars)
    for i = 1, math.min(#chars, NAME_MAX + 1) do
        local close = CLOSES[chars[i][1]]
        if close then
            if i == 1 or chars[#chars][1] ~= close then return "", chars end
            local name, rest = {}, {}
            for k = 1, i - 1 do name[k] = chars[k][1] end
            for k = i, #chars do rest[#rest + 1] = chars[k] end
            return table.concat(name), rest
        end
        if NOT_IN_NAMES[chars[i][1]] then break end
    end
    return "", chars
end

local function unzip(chars)
    local words, cells = {}, {}
    for i, c in ipairs(chars) do words[i], cells[i] = c[1], c[2] end
    return table.concat(words), cells
end

-- What each kind of text has on the screen: `key` the text looked at, `since` when it was first
-- seen, `said` the text reported last, `cells` and `out` its places.
local KINDS = { "talk", "battle", "objectives", "glossary" }
local state = {}
for _, kind in ipairs(KINDS) do state[kind] = {} end

local function away(kind)
    local s = state[kind]
    if s.out then reader.layout(kind, nil) end
    s.key, s.out, s.placed = nil, false, nil
end

-- Reports the text of `kind` once `key` has stood for a moment. `build` makes the characters, the
-- speaker and the id; `moved` tells apart places of the same text.
local function show(kind, key, frame, build, moved)
    local s = state[kind]
    if s.key ~= key then
        away(kind)
        s.key, s.since = key, frame
    end
    if frame - s.since < SETTLED or (s.out and s.placed == moved) then return end
    local chars, speaker, id = build()
    if #chars == 0 then return end
    local body, cells = unzip(chars)
    if s.said ~= key then
        s.said = key
        reader.emit{ text = body, speaker = speaker, window = kind, id = kind .. ":" .. text.hash(id) }
    end
    reader.layout(kind, { space = SPACE, glyphs = cells })
    s.out, s.placed = true, moved
end

local function read_rows(at, max)
    local rows, any = {}, false
    for i = 1, max do
        local raw = mem.cstr(at + (i - 1) * ROW_SIZE, ROW_SIZE) or ""
        rows[i] = raw
        any = any or raw ~= ""
    end
    return rows, any
end

local function all_characters(rows)
    local out = {}
    for i, raw in ipairs(rows) do out[i] = characters(raw) end
    return out
end

local function talk(window, frame)
    local rows, any = read_rows(window + ROWS, ROW_MAX)
    if not any then return away("talk") end
    local wide = mem.u32(window + WIDE)
    local key = mem.u32(MESSAGE_NUMBER) .. ":" .. table.concat(rows, "\n")
    show("talk", key, frame, function()
        local place = wide == 1 and SCENE_PLACE or MAP_PLACE
        local speaker, chars = split_speaker(compose(all_characters(rows), place, place.top))
        return chars, speaker, key
    end, wide)
end

local function objectives(window, frame)
    local parts, key = {}, {}
    for i, section in ipairs(SECTIONS) do
        parts[i] = read_rows(window + section.rows, SECTION_ROWS)
        key[i] = table.concat(parts[i], "\n")
    end
    local scenario = mem.cstr(window + SCENARIO, 64) or ""
    key[#key + 1] = scenario
    key = table.concat(key, "\n")
    show("objectives", key, frame, function()
        local out = {}
        local function line(chars, left, top)
            if #chars == 0 then return end
            if #out > 0 then out[#out + 1] = { "\n", false } end
            for _, c in ipairs(chars) do
                local code = #c == 3 and utf8.codepoint(c) or 0
                local width = code >= 0x4e00 and code <= 0x9fff and SMALL_KANJI or SMALL_OTHER
                out[#out + 1] = { c, { left, top, width, SMALL_HEIGHT } }
                left = left + width
            end
        end
        line(characters(scenario), SCENARIO_LEFT, SCENARIO_TOP)
        for i, section in ipairs(SECTIONS) do
            if table.concat(parts[i]) ~= "" then
                local heading = {}
                for c in section.heading:gmatch(CHAR) do heading[#heading + 1] = c end
                line(heading, HEADING_LEFT, section.top)
                for k, raw in ipairs(parts[i]) do
                    line(characters(raw), CONDITION_LEFT,
                         section.top + CONDITION_DOWN + (k - 1) * CONDITION_ROW)
                end
            end
        end
        return out, "", key
    end)
end

local function in_memory(at) return at and at >= 0x100000 and at < 0x2000000 end

local function battle(frame)
    if mem.u32(BATTLE_UP) ~= 1 or mem.u32(BATTLE_UP_TOO) ~= 1 then
        away("battle")
        state.battle.said = nil
        return
    end
    local name_at, line_at = mem.u32(BATTLE_NAME), mem.u32(BATTLE_LINE)
    local raw = in_memory(line_at) and mem.cstr(line_at, 256) or ""
    if raw == "" then return away("battle") end
    local name = in_memory(name_at) and mem.cstr(name_at, 64) or ""
    show("battle", line_at .. ":" .. name .. ":" .. raw, frame, function()
        local rows = { {} }
        for _, c in ipairs(characters(raw)) do
            if c == "/" then rows[#rows + 1] = {} elseif c ~= "v" then
                rows[#rows][#rows[#rows] + 1] = c
            end
        end
        return compose(rows, BATTLE_PLACE, BATTLE_PLACE.top), table.concat(characters(name)),
            frame .. raw
    end)
end

-- Element `index` of a table of the game's data: its address.
local function element(handle, mark, index)
    local at = mem.u32(handle)
    if not in_memory(at) or mem.read(at, 4) ~= mark or index >= mem.u32(at + 8) then return nil end
    return at + mem.u32(at + TABLE_HEAD + index * 4)
end

local function glossary(window, frame)
    local over = window and mem.u32(window + OVER)
    if not in_memory(over) or mem.u32(over) ~= GLOSSARY then return false end
    local depth = mem.u32(TERM_DEPTH)
    if depth == 0 or depth > TERM_MAX then return false end
    local term, entries = mem.u32(TERMS + (depth - 1) * 4), mem.u32(ENTRIES)
    if not in_memory(entries) or mem.read(entries, 4) ~= "KeyW" or term >= mem.u32(entries + 8) then
        return false
    end
    local entry = entries + TABLE_HEAD + term * ENTRY_SIZE
    local name = element(NAMES, "Strg", mem.u16(entry))
    local list = element(TEXTS, "Expl", mem.u16(entry + 6))
    if not name or not list then return false end
    local half = mem.u32(TERM_HALF) & 1
    local scroll = mem.u32(TERM_SCROLL + half * SCROLL_STEP)
    show("glossary", tostring(term), frame, function()
        local rows = {}
        for i = 1, math.min(mem.u16(list), 64) do
            local at = element(STRINGS, "Sent", mem.u16(list + i * 2))
            rows[i] = characters(at and mem.cstr(at, 128) or "")
        end
        local chars = compose(rows, ENTRY_PLACE, ENTRY_PLACE.top + (half * HALF)
            - scroll * ENTRY_PLACE.row,
            function(row) return row > scroll and row <= scroll + TERM_VISIBLE end, true)
        return chars, "", "term" .. term
    end, scroll * 2 + half)
    return true
end

-- The paragraphs of the narration that have a row on the screen: number, first row, last row.
local function paragraphs()
    local list, first, number = {}, nil, 0
    for k = 0, SCROLL_MAX do
        local at = SCROLL + k * SCROLL_SIZE
        local words = k < SCROLL_MAX and mem.u32(at + WORDS) or 0
        local blank = not in_memory(words) or mem.u16(words) == 0x4081 and mem.u8(words + 2) == 0
        if blank and first then
            for row = first, k - 1 do
                if mem.u32(SCROLL + row * SCROLL_SIZE + PHASE) == SHOWN then
                    list[#list + 1] = { number, first, k - 1 }
                    break
                end
            end
            first, number = nil, number + 1
        elseif not blank then
            first = first or k
        end
        if not in_memory(words) then break end
    end
    return list
end

local parts, told = {}, {} -- the paragraphs with cells, by window; those reported, by number

local function narration(frame)
    local running = mem.u32(STAGE) == SCROLLING
    if not running then
        if next(parts) == nil and next(told) == nil then return end
        told = {}
    elseif frame % SCROLL_EVERY ~= 0 then
        return
    end
    local seen = {}
    for _, p in ipairs(running and paragraphs() or {}) do
        local number, rows, raws, shown = p[1], {}, {}, {}
        for row = p[2], p[3] do
            local at = SCROLL + row * SCROLL_SIZE
            local i = row - p[2] + 1
            raws[i] = mem.cstr(mem.u32(at + WORDS), ROW_SIZE) or ""
            rows[i] = characters(raws[i])
            rows[i].left = (SPACE[1] - #rows[i] * SCROLL_PLACE.step) / 2
            shown[i] = mem.u32(at + PHASE) == SHOWN and mem.f32(at + LIGHT) >= LIT
        end
        local raw = table.concat(raws, "\n")
        if told[number] == raw or shown[#rows] then
            local down = mem.f32(SCROLL + p[3] * SCROLL_SIZE + HEIGHT) + SCROLL_DOWN
                - (#rows - 1) * SCROLL_PLACE.row
            local body, cells = unzip(compose(rows, SCROLL_PLACE, down,
                function(i) return shown[i] end))
            local window = "narration" .. number % SCROLL_PARTS
            if told[number] ~= raw then
                told[number] = raw
                reader.emit{ text = body, window = window, id = window .. ":" .. text.hash(raw) }
            end
            reader.layout(window, { space = SPACE, glyphs = cells })
            seen[window] = true
        end
    end
    for i = 0, SCROLL_PARTS - 1 do
        local window = "narration" .. i
        if parts[window] and not seen[window] then reader.layout(window, nil) end
    end
    parts = seen
end

reader.on_state_loaded(function()
    for i = 0, SCROLL_PARTS - 1 do
        local window = "narration" .. i
        if parts[window] then reader.layout(window, nil) end
    end
    parts, told = {}, {}
    for _, kind in ipairs(KINDS) do
        state[kind].out = true
        away(kind)
        state[kind].said = nil
    end
end)

reader.on_frame(function(frame)
    local shown, story = {}, nil
    for i = 0, WINDOW_SLOTS - 1 do
        local window = mem.u32(WINDOWS + i * WINDOW_STEP)
        if in_memory(window) then
            local kind = mem.u32(window)
            if kind == TALK then story = window end
            if mem.u32(window + FRONT) == 1 then shown[kind] = window end
        end
    end
    if shown[TALK] then talk(shown[TALK], frame) else away("talk") end
    if shown[OBJECTIVES] then objectives(shown[OBJECTIVES], frame) else away("objectives") end
    battle(frame)
    if not glossary(story, frame) then away("glossary") end
    narration(frame)
end)
