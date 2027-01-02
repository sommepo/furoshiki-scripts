-- reader: no hooks
-- reader: title FLOWERS (FLOWERS -Le volume sur printemps-)
-- reader: reads Dialogue, narration, speakers, furigana, choices, and the words drawn in pictures (balloons, centred lines)
-- reader: version PCSG00459, 1.01
-- reader: touch press
-- reader: buttons triangle square
--
-- FLOWERS, the spring volume (Innocent Grey / Prototype, PS Vita, 2014), PCSG00459.
-- Prototype's engine (SCRIPT.PAK, FONT.PAK).
--
-- Everything is read once a frame from the program's own memory; nothing is hooked.
-- The program keeps its screens as tasks, objects that stay at one place, each with a pointer to
-- its name ("task::MessageWin") at +0x24 and the number of the last frame it ran in at +8: a
-- screen is up when that is the Script task's, which runs in every frame.
-- The message window has the place of its line in the scenario, which is in memory as a whole, and
-- the rows it has drawn, 0x3C bytes each: how many characters, width, height, x, y, the row's
-- distance from y, and a pointer to the characters, 0x14 bytes each: colour, UTF-16 code, x in the
-- row, and whether it is furigana. The characters and their places come from there. The
-- scenario's text gives what the rows do not say: `name@ in front of a line is its speaker,
-- $[word$/reading$] furigana, $d a break. It is Shift-JIS with hiragana as single bytes.
-- The choice window has the same rows, one for each answer.
-- Thought balloons and the lines in the middle of the screen are pictures. The scenario has their
-- words in a command of its own, for the message history: they are reported when it gets there,
-- with no places, as the picture's lettering is not in memory.
--
-- Not read: menus, the message history, films, and words in pictures that the scenario has no text
-- for.

local BUILD = "5FFF66CB"
if reader.build_id ~= BUILD then
    error("this script is for FLOWERS, PCSG00459 (" .. BUILD .. "), the game is " ..
          tostring(reader.build_id), 0)
end

local BASE = reader.base
local SCRIPT = BASE + 0x5FAAA8
local MESSAGE = {
    task = BASE + 0x5F4980,
    place = BASE + 0x5F49B8,  -- the line in the scenario
    first = BASE + 0x5F4ACC,  -- the first row
    rows = BASE + 0x5F4C04,   -- how many rows the line has, 0 when the window is empty
    typing = BASE + 0x5F4BF0, -- both are 0 once the line is typed out
    ticks = BASE + 0x5F4BFC,
}
local CHOICE = {
    task = BASE + 0x602540,
    first = BASE + 0x60264C,
    count = BASE + 0x602BA8,  -- how many answers
    cursor = BASE + 0x602BC0, -- the one the cursor is on, from 0
}
local HIDDEN = BASE + 0x612118 -- 1 while the player has hidden the window (left stick up or down)
local NEXT = BASE + 0x5FAB38   -- the command of the scenario after the one it is at

-- The screens that cover the text.
local SCREENS = {
    BASE + 0x581E28, -- BootLogo
    BASE + 0x5F1658, -- TitleMenu
    BASE + 0x5F9DD0, -- Movie
    BASE + 0x586CD0, -- EndRoll
    BASE + 0x5F14A8, -- SystemMenu
    BASE + 0x55D978, -- BackLog
    BASE + 0x5C5A10, -- SaveLoad
    BASE + 0x585FC8, -- Dialog
    BASE + 0x586620, -- Dialog2
    BASE + 0x58DAF0, -- ConfigWin
    BASE + 0x5B2960, -- ConfigButtonWin
    BASE + 0x5B8BC8, -- ConfigTouchWin
    BASE + 0x593D58, -- ConfigTextWin
    BASE + 0x599FC0, -- ConfigAutoModeWin
    BASE + 0x5A0228, -- ConfigVolumeWin
    BASE + 0x5A6490, -- ConfigVoice1Win
    BASE + 0x5AC6F8, -- ConfigVoice2Win
    BASE + 0x5BEE30, -- ConfigTintWin
    BASE + 0x586DA0, -- CGMode
    BASE + 0x5F2018, -- VoiceCollection
    BASE + 0x5C57E8, -- MusicMode
    BASE + 0x5F42B8, -- Yonkoma
    BASE + 0x5C5630, -- EndingList
    BASE + 0x6033A0, -- Trophy
}

-- Where a row and a character have what.
local ROW = { size = 0x3C, total = 0x04, x = 0x0A, x_as = "<I2", y = 0x0C, glyphs = 0x34 }
local GLYPH = { size = 0x14, ruby = 0x10 }

-- A command of the scenario: a byte for what it is, one for its length in units of two bytes, the
-- line's number; a picture's words follow four bytes later.
local COMMAND = {
    picture = 0x17, text = 8, waits = { [0x13] = true, [0x14] = true, [0x15] = true },
    read = function(head) return head:byte(1), head:byte(2) * 2 end,
}

local BOX = { 18, 386, 924, 152 } -- the message window
-- Brackets around a picture's words that are only in the message history, not in the picture.
local BRACKETS = { ["（"] = "）" }
local MAX_ROWS = 8
local SETTLE = 3             -- frames a line that came as a whole stands before it is read
local TYPED = 4              -- frames of typing after which a line is read as soon as it is whole
local GIVE_UP = 60           -- frames after which a line that cannot be read is let go
local PICTURE_SETTLE = 10    -- frames a picture's words stand before they are read

-- The single bytes 0xA1 to 0xDF of the scenario's text (half-width katakana in plain Shift-JIS)
-- stand for these.
local KANA = {
    "。", "「", "」", "、", "・", "を", "ぁ", "ぃ", "ぅ", "ぇ", "ぉ", "ゃ", "ゅ", "ょ", "っ",
    "ー", "あ", "い", "う", "え", "お", "か", "き", "く", "け", "こ", "さ", "し", "す", "せ",
    "そ", "た", "ち", "つ", "て", "と", "な", "に", "ぬ", "ね", "の", "は", "ひ", "ふ", "へ",
    "ほ", "ま", "み", "む", "め", "も", "や", "ゆ", "よ", "ら", "り", "る", "れ", "ろ", "わ",
    "ん", "゛", "゜",
}

-- Whether a task ran in this frame: the Script task runs in every one.
local function runs(task)
    local last, now = mem.u32(task + 8), mem.u32(SCRIPT + 8)
    return last ~= nil and now ~= nil and now - last >= -1 and now - last <= 1
end

local function usable(p)
    return p ~= nil and p >= 0x80000000 and p < 0xA0000000
end

-- The scenario's text: its characters, how many of them are the speaker's name, the furigana
-- ({ characters before it, characters under it, reading }) and after which characters the
-- writer broke the line.
local function parse(raw)
    local chars, ruby, breaks, name = {}, {}, {}, 0
    local base, reading
    local function put(c)
        local to = reading or chars
        to[#to + 1] = c
    end
    local i = 1
    while i <= #raw do
        local c = raw:byte(i)
        if c == 0x24 and i < #raw then
            local code = raw:sub(i + 1, i + 1)
            if code == "[" then
                base = #chars
            elseif code == "/" then
                reading = {}
            elseif code == "]" then
                if base and reading and #chars > base and #reading > 0 then
                    ruby[#ruby + 1] = { base, #chars - base, table.concat(reading) }
                end
                base, reading = nil, nil
            elseif code == "d" then
                breaks[#chars] = true
            end
            i = i + 2
            -- $A and a digit is how a row is aligned, $S and three the size of the letters.
            if code == "A" then i = i + #raw:match("^%d?", i) end
            if code == "S" then i = i + #raw:match("^%d?%d?%d?", i) end
        elseif c == 0x60 and i == 1 then
            i = i + 1
        elseif c == 0x40 and name == 0 and raw:byte(1) == 0x60 then
            name = #chars
            i = i + 1
        elseif c >= 0xA1 and c <= 0xDF then
            put(KANA[c - 0xA0])
            i = i + 1
        elseif (c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC) then
            put(text.sjis(raw:sub(i, i + 1)))
            i = i + 2
        else
            if c >= 0x20 then
                put(string.char(c))
            elseif c == 0x0A then
                breaks[#chars] = true
            end
            i = i + 1
        end
    end
    return { chars = chars, name = name, ruby = ruby, breaks = breaks }
end

-- The rows a text window has drawn, from the first of them on: each with its characters and
-- their cells, the furigana left out.
local function drawn(first, count)
    if not usable(first) or not count or count < 1 or count > MAX_ROWS then return nil end
    local rows = {}
    for n = 0, count - 1 do
        local row = mem.read(first + n * ROW.size, ROW.size)
        if not row or #row < ROW.size then return nil end
        local total, width, height = string.unpack("<I2I2I2", row, ROW.total + 1)
        local x = string.unpack(ROW.x_as, row, ROW.x + 1)
        local y, down = string.unpack("<fi4", row, ROW.y + 1)
        local at = string.unpack("<I4", row, ROW.glyphs + 1)
        local chars, cells = {}, {}
        if total > 0 then
            local glyphs = usable(at) and total <= 200 and mem.read(at, total * GLYPH.size)
            if not glyphs or #glyphs < total * GLYPH.size then return nil end
            local lefts = {}
            for g = 0, total - 1 do
                local from = g * GLYPH.size
                if glyphs:byte(from + GLYPH.ruby + 1) == 0 then
                    local code, left = string.unpack("<I2I2", glyphs, from + 5)
                    chars[#chars + 1] = utf8.char(code)
                    lefts[#lefts + 1] = left
                end
            end
            for g, left in ipairs(lefts) do
                -- The row's width is from before a full row is stretched to the window's edge:
                -- its last character may begin where the width ends.
                local wide = (lefts[g + 1] or width) - left
                if wide * 5 < height * 2 then wide = height end
                cells[g] = { x + left, y + down, wide, height }
            end
        end
        rows[#rows + 1] = { chars = chars, cells = cells }
    end
    return rows
end

local function is_space(c)
    return c == " " or c == "\u{3000}"
end

-- The line to report: the characters drawn, with what only the scenario's text says of them: the
-- speaker's name in front of the line, furigana, and where the writer broke it. In narration that
-- break is a new row, in what someone says it is a gap. The game adds gaps of its own after some
-- marks, and leaves out a space at the end of a row. Nil when the two are not the same line, false
-- for a line of nothing but spaces.
local function compose(source, rows)
    local chars, cells, first = {}, {}, {}
    for _, row in ipairs(rows) do
        first[#chars + 1] = true
        table.move(row.chars, 1, #row.chars, #chars + 1, chars)
        table.move(row.cells, 1, #row.cells, #cells + 1, cells)
    end
    local out, places, at, speaker = {}, {}, {}, {}
    local function add(c, cell)
        out[#out + 1], places[#places + 1] = c, cell
    end
    local g, other, seen = 1, 0, false
    for n, c in ipairs(source.chars) do
        local space, gap = is_space(c), nil
        while not space and chars[g] and is_space(chars[g]) do
            local cell = cells[g]
            gap = gap and { gap[1], gap[2], cell[1] + cell[3] - gap[1], gap[4] } or cell
            g = g + 1
        end
        if n > source.name + 1 then
            if source.breaks[n - 1] and first[g] then
                add("\n", false)
            elseif gap then
                add("\u{3000}", gap)
            end
        end
        local cell = false
        if not space or (chars[g] and is_space(chars[g])) then
            if not space and chars[g] ~= c then other = other + 1 end
            cell = cells[g] or false
            g = g + 1
        end
        if n <= source.name then
            speaker[n] = c
        else
            at[n] = #out
            add(c, cell)
            seen = seen or not space
        end
    end
    while chars[g] and is_space(chars[g]) do g = g + 1 end
    if g ~= #chars + 1 or other * 4 > #chars then return nil end
    if not seen then return false end
    local ruby = {}
    for _, r in ipairs(source.ruby) do
        if at[r[1] + 1] then ruby[#ruby + 1] = { at[r[1] + 1], r[2], r[3] } end
    end
    return { text = table.concat(out), cells = places, ruby = ruby,
             speaker = #speaker > 0 and table.concat(speaker) or nil }
end

-- ---- The message window ----

local place, stood = nil, 0     -- the line in the window, and for how many frames it has stood
local typed = 0                 -- for how many frames it was typed out before
local layout, shown = nil, false -- where its characters are, and whether that is reported now

local function hide_message()
    if shown then reader.layout("message", nil) end
    shown = false
end

local function message(covered)
    local at, rows = mem.u32(MESSAGE.place), mem.u32(MESSAGE.rows)
    local up = runs(MESSAGE.task) and usable(at) and rows ~= nil and rows > 0
    local typing = mem.u32(MESSAGE.typing) ~= 0 or mem.u32(MESSAGE.ticks) ~= 0
    if not up or typing then
        -- Closed, cleared, or a line being typed out: what comes next is a new line.
        hide_message()
        place, stood, layout = nil, 0, nil
        typed = up and typed + 1 or 0
        return
    end
    if at ~= place then
        hide_message()
        place, stood, layout = at, 0, nil
    end
    if covered or mem.u8(HIDDEN) ~= 0 then return hide_message() end
    if not layout then
        stood = stood + 1
        -- A line that was typed out has been seen: a press may take it away at once. One that is
        -- there as a whole may be run through by a skip, and has to stand first.
        if stood < (typed >= TYPED and 1 or SETTLE) or stood > GIVE_UP then return end
        local lines = drawn(mem.u32(MESSAGE.first), rows)
        local raw = mem.cstr(at, 2048) or ""
        local line = lines and compose(parse(raw), lines)
        if not line then
            -- Between two scenes a cleared window can keep its rows, with nothing in them.
            if stood == GIVE_UP and line == nil and lines and #lines[1].chars > 0 then
                reader.warn("the line drawn is not the scenario's")
            end
            return
        end
        reader.emit{ text = line.text, speaker = line.speaker, ruby = line.ruby,
                     id = text.hash(raw), window = "message" }
        typed = 0
        layout = { space = { 960, 544 }, box = BOX, glyphs = line.cells }
    end
    if not shown then
        reader.layout("message", layout)
        shown = true
    end
end

-- ---- Words that are part of a picture ----

-- The command at `at`: what it is and how long, in bytes.
local function command(at)
    local head = mem.read(at, 4)
    if not head or #head < 4 then return nil end
    return COMMAND.read(head)
end

local function picture_text(at)
    local raw = mem.cstr(at + COMMAND.text, 1024) or ""
    local source = parse(raw)
    local first, last = source.chars[1], source.chars[#source.chars]
    if not first then return end
    local from, to = 1, #source.chars
    if BRACKETS[first] == last and to > 2 then from, to = 2, to - 1 end
    local out, at_char = {}, {}
    for n = from, to do
        out[#out + 1] = source.chars[n]
        at_char[n] = #out - 1
        if source.breaks[n] and n < to then out[#out + 1] = "\n" end
    end
    local ruby = {}
    for _, r in ipairs(source.ruby) do
        if at_char[r[1] + 1] then ruby[#ruby + 1] = { at_char[r[1] + 1], r[2], r[3] } end
    end
    reader.emit{ text = table.concat(out), ruby = ruby, id = text.hash(raw), window = "picture" }
end

local next_command             -- where the scenario stood in the last frame
local waiting, waited = nil, 0 -- a picture's words, and for how many frames it has been there

-- What the scenario has done since the last frame: its commands lie one after another, unless it
-- jumped (then they do not end where it stands, or a line or a choice lies between).
local function scenario()
    local now = mem.u32(NEXT)
    local at = next_command
    next_command = now
    if now ~= at then
        local found, line = nil, false
        if usable(now) and usable(at) and now > at and now - at <= 0x1000 then
            for _ = 1, 64 do
                local what, size = command(at)
                if not what or size < 4 then break end
                if what == COMMAND.picture then found = at end
                at = at + size
                line = COMMAND.waits[what]
                if at >= now or line then break end
            end
        end
        if at ~= now then found, line = nil, true end
        -- What a skip runs through is not read: the next words or line are there at once.
        if line then
            waiting = nil
        elseif found then
            waiting, waited = found, 0
        end
    end
    if waiting then
        waited = waited + 1
        if waited >= PICTURE_SETTLE then
            picture_text(waiting)
            waiting = nil
        end
    end
end

-- ---- Choices ----

local offered, offered_for = nil, 0     -- the answers reported, and for how long they have stood
local answers_shown = false

local function hide_choice()
    if answers_shown then
        reader.layout("choice", nil)
        if reader.cursor then reader.cursor(nil) end
    end
    answers_shown = false
end

local function choice(covered)
    local count = runs(CHOICE.task) and mem.u32(CHOICE.count) or 0
    if count < 1 or count > MAX_ROWS then
        hide_choice()
        offered, offered_for = nil, 0
        return
    end
    if covered or mem.u8(HIDDEN) ~= 0 then return hide_choice() end
    if not offered then
        offered_for = offered_for + 1
        if offered_for < SETTLE then return end
        local rows = drawn(mem.u32(CHOICE.first), count)
        if not rows then return end
        local out, cells = {}, {}
        for n, row in ipairs(rows) do
            if #row.chars == 0 then return end
            if n > 1 then
                out[#out + 1], cells[#cells + 1] = "\n", false
            end
            table.move(row.chars, 1, #row.chars, #out + 1, out)
            table.move(row.cells, 1, #row.cells, #cells + 1, cells)
        end
        offered = { space = { 960, 544 }, glyphs = cells }
        reader.emit{ text = table.concat(out), channel = "choice", window = "choice" }
    end
    if not answers_shown then
        reader.layout("choice", offered)
        answers_shown = true
    end
    if reader.cursor then
        local at = mem.u32(CHOICE.cursor)
        reader.cursor(at and at < count and at or -1)
    end
end

reader.on_frame(function()
    local covered = false
    for _, screen in ipairs(SCREENS) do
        if runs(screen) then covered = true break end
    end
    scenario()
    message(covered)
    choice(covered)
end)
