-- reader: no hooks
-- reader: title ひまわり -Pebble in the Sky- (Himawari: Pebble in the Sky)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-55245, disc version 1.01
-- reader: touch press
--
-- ひまわり -Pebble in the Sky- (Kadokawa Shoten / Regista / blank-note, PS2, 2009), SLPM-55245.
-- Program EDF50C60. Regista's engine, as I/O (SLPM-66272) and H2O+ (SLPM-66921).
--
-- The part of the scenario that is typing out stands in BUFFER, Shift-JIS with commands that
-- begin with `%`. A part ends where the game waits for a press. In the message window a part is
-- the whole message, its speaker's name in front of the 「. In the story told on full pages the
-- parts add up on the page until the game clears it, and each one is reported as a line of its
-- own that keeps its place on the page. In a part:
--   %N              a line break of the scenario's own
--   %FS ... %FE     drawn at once, without typing
--   %Cxxxx, %Xnnn, %LC, %LR, %IS, %IE  colour, position, alignment, slanted: left out
--   ⑳               a narrow space
--
-- PAGE is the table of the characters on the screen, a speaker's name first: how many there are,
-- how many rows, and an entry for each with its x in its row. ROWS has each row's first
-- character, count, x, y and width; the name is in no row. The rows follow the game's setting for
-- the window's position, which can change while a line is up.
--
-- A choice is at CHOICE, its answers' texts at ANSWERS and their characters' places at DRAWN. No
-- answer is lit until the d-pad is used. The lit one stands LIT to the left of the others.
--
-- COVERED: +0 is 1 while the window is hidden (✕, also under the menu), +1 while the menu (□) or
-- the backlog (△) is open. The message and the choice stay in memory meanwhile.
--
-- Not read: the menus, the backlog, the title screen, films.

local BUILD = "EDF50C60"
if reader.build_id ~= BUILD then
    error("this profile is for Himawari SLPM-55245 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local COVERED = 0x00b04fe4
local NEXT = 0x00b05060        -- where in the scenario the part ends: another one for every part
local BUFFER, BUFFER_SIZE = 0x00b05064, 512
local LAST = 0x00b63a60        -- the same part; it stays under a choice, where BUFFER is empty

local PAGE = 0x00b5de6c        -- +0x30 how many characters, +0x50 how many rows
local ENTRIES, ENTRY_SIZE, ENTRY_X, ENTRY_MAX = 0x00b5ded8, 0x34, 0x18, 1000
local ROWS, ROW_SIZE, ROW_MAX = 0x00b63850, 28, 24
local ROW_HEIGHT = 26

local CHOICE = 0x00b640c0      -- +0 1 while up, +2 the answer lit (0xff: none), +8 how many
local ANSWERS, ANSWER_SIZE, ANSWER_MAX = 0x00b64674, 64, 8
local DRAWN, DRAWN_SIZE = 0x00b64e74, 0x444 -- +0x1c how many characters, +0x24 x of each
local DRAWN_WIDTH = 0x42c
local CHOICE_CENTRE, LIT = 336, 32
local CHOICE_MIDDLE, CHOICE_PITCH = 156, 64

local SPACE = { 640, 448 }
local BOX = { -20, -10, 612, 112 } -- the window, from its first row
local WINDOW_TOP = 240         -- the first row is below this in the window, above it on a full page

local SHOWN_FRAMES = 4         -- a part passed sooner than this is not reported
local EMPTY_FRAMES = 30        -- the buffer has been empty this long: the text is gone

local function signed(v)
    return v >= 0x80000000 and v - 0x100000000 or v
end

local CHAR = "[\1-\127\194-\244][\128-\191]*"
local COMMANDS = { "^%%C%x%x%x%x", "^%%X%d%d%d", "^%%L[CR]", "^%%F[SE]", "^%%I[SE]", "^%%[NKPQO]" }

local function command(s, at)
    for _, pattern in ipairs(COMMANDS) do
        local found = s:match(pattern, at)
        if found then return found end
    end
end

-- The characters of a part, and in `breaks` how many line breaks stand in front of each.
local function parse(s)
    local chars, breaks = {}, {}
    local at, waiting = 1, 0
    while at <= #s do
        local found = s:sub(at, at) == "%" and command(s, at)
        if found then
            if found == "%N" then waiting = waiting + 1 end
            at = at + #found
        else
            local c = s:match("^" .. CHAR, at) or s:sub(at, at)
            chars[#chars + 1] = c == "⑳" and " " or c
            breaks[#chars], waiting = waiting, 0
            at = at + #c
        end
    end
    return chars, breaks
end

local function read_rows()
    local rows = {}
    local count = math.min(mem.u32(PAGE + 0x50), ROW_MAX)
    if count == 0 then return rows end
    local raw = mem.read(ROWS, count * ROW_SIZE)
    for i = 1, count do
        local first, n, x, y, width = string.unpack("<i4i4i4i4i4", raw, (i - 1) * ROW_SIZE + 1)
        rows[i] = { first = first, last = first + n - 1, x = x, y = y, width = width }
    end
    return rows
end

-- The cells of the page's characters from number `from` (0 for the page's first) up to `to`,
-- counted from where the first row begins.
local function cells_of(rows, from, to)
    local raw = mem.read(ENTRIES + from * ENTRY_SIZE, (to - from + 1) * ENTRY_SIZE)
    local function x_of(i)
        return (string.unpack("<i4", raw, (i - from) * ENTRY_SIZE + ENTRY_X + 1))
    end
    local cells, row = {}, 1
    for i = from, to do
        while rows[row] and rows[row].last < i do row = row + 1 end
        local r = rows[row]
        if not r or i < r.first then
            cells[#cells + 1] = false
        else
            local x = x_of(i)
            local right = i < r.last and i < to and x_of(i + 1) or r.width
            cells[#cells + 1] = { r.x - rows[1].x + x, r.y - rows[1].y, math.max(right - x, 8),
                                  ROW_HEIGHT }
        end
    end
    return cells
end

local lines = {}               -- the page's lines: window, last (its last character), glyphs, visible
local speaker = ""             -- who speaks on this page
local reported, pending, since, empty_since
local choice                   -- the choice reported: key, visible, cursor

local function hide_lines()
    for _, line in ipairs(lines) do
        if line.visible then reader.layout(line.window, nil) end
        line.visible = false
    end
end

-- The rows move with the game's setting for the window's place, some frames after the
-- settings have closed.
local function show_lines()
    if #lines == 0 then return end
    local x0, y0 = string.unpack("<i4i4", mem.read(ROWS + 8, 8))
    for _, line in ipairs(lines) do
        if not line.visible or line.x ~= x0 or line.y ~= y0 then
            local glyphs = {}
            for i, c in ipairs(line.glyphs) do
                glyphs[i] = c and { x0 + c[1], y0 + c[2], c[3], c[4] }
            end
            reader.layout(line.window, {
                space = SPACE, glyphs = glyphs,
                box = y0 > WINDOW_TOP and { x0 + BOX[1], y0 + BOX[2], BOX[3], BOX[4] } or nil })
            line.visible, line.x, line.y = true, x0, y0
        end
    end
end

local function hide_choice()
    if choice and choice.visible then
        reader.layout("choice", nil)
        if reader.cursor then reader.cursor(nil) end
        choice.visible, choice.cursor = false, nil
    end
end

local BLANK = { [" "] = true, ["　"] = true }

-- Reports the part in the buffer, the last characters of the page's `total`.
local function report(raw, key, total)
    local chars, breaks = parse(text.sjis(raw) or "")
    local rows = read_rows()
    local base = total - #chars -- the page's characters before this part
    local skip = 0
    if base <= 0 then
        lines, speaker = {}, ""
        -- The name in front is in no row.
        skip = base == 0 and rows[1] and rows[1].first or 0
        if skip > 0 and skip < #chars then speaker = table.concat(chars, "", 1, skip) else skip = 0 end
    end
    local first, last = skip + 1, #chars
    while first <= last and BLANK[chars[first]] do first = first + 1 end
    while last >= first and BLANK[chars[last]] do last = last - 1 end
    if first > last then return end

    -- Without a table that matches there are no places, and the text alone is reported.
    local cells = base >= 0 and cells_of(rows, base + first - 1, base + last - 1)
    local out, glyphs = {}, {}
    for i = first, last do
        if i > first and breaks[i] > 0 then
            out[#out + 1], glyphs[#glyphs + 1] = "\n", false
        end
        out[#out + 1] = chars[i]
        glyphs[#glyphs + 1] = cells and cells[i - first + 1]
    end
    local window = #lines == 0 and "message" or "message" .. #lines + 1
    reader.emit{ text = table.concat(out), speaker = speaker, window = window, id = text.hash(key) }
    if cells then
        lines[#lines + 1] = { window = window, last = total, visible = false, glyphs = glyphs }
    end
end

local function follow_message(frame, total)
    if #lines > 0 and total < lines[#lines].last then
        hide_lines() -- the page was cleared
        lines, speaker = {}, ""
    end
    local raw = mem.cstr(BUFFER, BUFFER_SIZE) or ""
    local at_choice = raw == "" and mem.u8(CHOICE) == 1
    if at_choice and #lines == 0 and total > 0 then
        -- The message under a choice, when it was not seen before (a loaded state).
        raw = mem.cstr(LAST, BUFFER_SIZE) or ""
    end
    if raw == "" then
        -- The buffer is empty under a choice too, but the message stays drawn there.
        reported, pending = nil, nil
        if at_choice then
            empty_since = nil
        elseif not empty_since then
            empty_since = frame
        elseif frame - empty_since >= EMPTY_FRAMES then
            hide_lines()
            lines, speaker = {}, ""
        end
        return
    end
    empty_since = nil
    local key = mem.u32(NEXT) .. ":" .. raw
    if key == reported then
        pending = nil
    elseif key ~= pending then
        pending, since = key, frame
    elseif frame - since >= SHOWN_FRAMES then
        reported, pending = key, nil
        if total <= ENTRY_MAX then report(raw, key, total) end
    end
end

local function follow_choice()
    local count = mem.u8(CHOICE) == 1 and mem.u32(CHOICE + 8) or 0
    if count < 1 or count > ANSWER_MAX then
        hide_choice()
        choice = nil
        return
    end
    local key = mem.read(ANSWERS, count * ANSWER_SIZE)
    local cursor = mem.u8(CHOICE + 2)
    if cursor >= count then cursor = -1 end
    if choice and choice.key == key and choice.visible and choice.cursor == cursor then return end
    local out, glyphs = {}, {}
    for i = 1, count do
        local at = (i - 1) * ANSWER_SIZE
        local answer = text.sjis(key:sub(at + 1, at + ANSWER_SIZE):match("^[^\0]*")) or ""
        out[i] = answer
        if i > 1 then glyphs[#glyphs + 1] = false end
        local drawn = DRAWN + (i - 1) * DRAWN_SIZE
        local width = mem.u32(drawn + DRAWN_WIDTH)
        local left = CHOICE_CENTRE - width / 2 - (cursor == i - 1 and LIT or 0)
        local top = CHOICE_MIDDLE + (i - 1 - (count - 1) / 2) * CHOICE_PITCH
        local n = text.len(answer)
        for k = 1, n do
            local x = signed(mem.u32(drawn + 0x24 + (k - 1) * 4))
            local right = k < n and signed(mem.u32(drawn + 0x24 + k * 4)) or width
            glyphs[#glyphs + 1] = { left + x, top, math.max(right - x, 8), ROW_HEIGHT }
        end
    end
    if not choice or choice.key ~= key then
        choice = { key = key }
        reader.emit{ text = table.concat(out, "\n"), channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(key) }
    end
    reader.layout("choice", { space = SPACE, glyphs = glyphs })
    choice.visible = true
    if cursor ~= choice.cursor then
        choice.cursor = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
end

reader.on_state_loaded(function()
    hide_lines()
    hide_choice()
    lines, speaker, choice = {}, "", nil
    reported, pending, since, empty_since = nil, nil, nil, nil
end)

reader.on_frame(function(frame)
    if mem.u16(COVERED) ~= 0 then
        hide_lines()
        hide_choice()
        pending, empty_since = nil, nil
        return
    end
    follow_message(frame, mem.u32(PAGE + 0x30))
    show_lines()
    -- A choice comes after the message under it.
    if not pending then follow_choice() end
end)
