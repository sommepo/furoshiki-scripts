-- reader: no hooks
-- reader: title Rewrite
-- reader: reads Dialogue, narration, speakers, choices, and the Memory pages
-- reader: version PCSG00414, 1.00
-- reader: touch press
--
-- Rewrite (Key / Prototype, PS Vita, 2014), PCSG00414 1.00, eboot.bin module NID 4EADE0C6.
-- Notes: docs/reader/games/pcsg00414-rewrite.md.
--
-- Everything is read once a frame from the game's memory; there are no hooks. The game allocates
-- from a heap of its own, and the program keeps no pointer to the objects used here, only one to
-- the heap (HEAP). The heap's list of blocks, 16 bytes each (address, size, used, alignment),
-- gives the scenario task and the system task by their size and class. From the scenario task:
--   +0x00EC  the line as the scenario has it, Shift-JIS: `\f` waits for a press before the rest
--   +0x04EC  the speaker, empty in narration
--   +0x3724  the scene, whose +0x220 is the message window's text
--   +0x3728  the choice screen, whose +0xEC is the text of its eight rows
--   +0x3830  the answer the cursor is on, from 0, or -1
--   +0x38B0  the start and end of the list of answers, 0x20 bytes each
-- The system task's block also holds small objects, which go wherever there is room. A Memory page
-- has ten of one class (PARAGRAPH_CLASS), one a paragraph: +4 is its text, 0 once the page is
-- closed.
-- A text on the screen has a flag that is 1 while it is shown (+0x11), its place (two floats for
-- its picture at +0x80, then x and y in it at +0xF0), how many characters are typed out
-- (+0xEC), and its characters after the game has set them in rows (+0x11C, then +8 and +12, the
-- start and end), 10 bytes each: Shift-JIS code, x, y, width, row.
--
-- Not read: films (the prologue before the title among them), the map's place names and help,
-- which are pictures, the list and the headings of Memory, the menus, the message history.

local BUILD = "4EADE0C6"
if reader.build_id ~= BUILD then
    error("this profile is for Rewrite, PCSG00414 1.00 (" .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local HEAP = reader.base + 0x13A888
local TASK_CLASS = reader.base + 0x133B08
local TASK_SIZE = 0x3910
local SYSTEM_CLASS = reader.base + 0x12FB00
local SYSTEM_SIZE = 0x2000
local PARAGRAPH_CLASS = string.pack("<I4", reader.base + 0x133A38)
local GLYPH = 32    -- the height of a character
local ROWS = 8      -- the most answers the choice screen has room for
local SETTLE = 3    -- frames a line stays the same before it is reported
local LOOK = 30     -- frames between two searches for a task that is not there

local function usable(p)
    return p ~= nil and p >= 0x81000000 and p < 0xA0000000 and p % 4 == 0
end

local function pointer(address)
    local p = mem.u32(address)
    return usable(p) and p or nil
end

-- Two blocks have the task's size and class. The other one runs the system's scripts and has no
-- scene.
local function is_story(p)
    return mem.u32(p) == TASK_CLASS and pointer(p + 0x3724) ~= nil and pointer(p + 0x3728) ~= nil
end

local function is_system(p)
    return mem.u32(p) == SYSTEM_CLASS
end

local function find_task(wanted, is_wanted)
    local heap = pointer(HEAP)
    local first, last = heap and pointer(heap + 0x1C), heap and pointer(heap + 0x20)
    if not first or not last or last <= first or last - first > 0x20000 then return nil end
    local list = mem.read(first, last - first)
    if not list then return nil end
    for at = 1, #list - 15, 16 do
        local p, size, used = string.unpack("<I4I4I4", list, at)
        if used == 1 and size == wanted and usable(p) and is_wanted(p) then return p end
    end
    return nil
end

-- A function that gives a task, and searches for it again only when it is gone.
local function finder(size, is_wanted)
    local task, wait = nil, 0
    return function()
        if task and is_wanted(task) then return task end
        task = nil
        if wait > 0 then
            wait = wait - 1
            return nil
        end
        wait = LOOK
        task = find_task(size, is_wanted)
        return task
    end
end

local story_task = finder(TASK_SIZE, is_story)
local system_task = finder(SYSTEM_SIZE, is_system)

-- The characters of a text on the screen and where it starts, nil while it is not shown.
local function read_text(address)
    local t = pointer(address)
    if not t or mem.u8(t + 0x11) ~= 1 then return nil end
    local rows = pointer(t + 0x11C)
    local first, last = rows and pointer(rows + 8), rows and mem.u32(rows + 12)
    if not first or last <= first or last - first > 8192 or (last - first) % 10 ~= 0 then return nil end
    local x, y = string.unpack("<i2i2", mem.read(t + 0xF0, 4))
    return { glyphs = mem.read(first, last - first), count = (last - first) // 10,
             typed = mem.u32(t + 0xEC), x = x + mem.f32(t + 0x80), y = y + mem.f32(t + 0x84) }
end

-- Characters `from` to `to` of a text, with a cell for each. The next character of the row says
-- how wide one is: punctuation is narrow, and a full row is stretched to the window's edge.
local function add_characters(out, cells, t, from, to, breaks)
    for n = from, to do
        local code, x, y, width = string.unpack("<I2i2i2B", t.glyphs, n * 10 - 9)
        if n < t.count then
            local nx, ny = string.unpack("<i2i2", t.glyphs, n * 10 + 3)
            if ny == y and nx > x then width = math.min(width, nx - x) end
        end
        out[#out + 1] = text.sjis(code > 0xFF and string.char(code >> 8, code & 0xFF) or string.char(code))
        cells[#cells + 1] = { t.x + x, t.y + y, width, GLYPH }
        if breaks and breaks[n] and n < to then
            out[#out + 1] = "\n"
            cells[#cells + 1] = false
        end
    end
end

-- Reads the line of the scenario: its characters as the screen's text has them, how many are up at
-- each wait, the last number being the whole line, and after which the scenario itself starts a
-- new row.
local function read_source(source)
    local codes, stops, breaks = {}, {}, {}
    local n, i = 0, 1
    while i <= #source do
        local c = source:byte(i)
        if c == 0x5C and i < #source then
            local code = source:sub(i + 1, i + 1)
            if code == "f" and n > 0 then stops[#stops + 1] = n end
            if code == "n" then breaks[n] = true end
            i = i + 2
        elseif (c >= 0x81 and c <= 0x9F) or (c >= 0xE0 and c <= 0xFC) then
            n = n + 1
            codes[n] = source:sub(i + 1, i + 1) .. source:sub(i, i)
            i = i + 2
        else
            if c >= 0x20 then
                n = n + 1
                codes[n] = source:sub(i, i) .. "\0"
            end
            i = i + 1
        end
    end
    if stops[#stops] ~= n then stops[#stops + 1] = n end
    return codes, stops, breaks
end

-- Whether the text on the screen is the scenario's line. The two part for a moment when a line
-- starts, and for as long as a choice is up: its answers are put where the line and the speaker
-- were.
local function same_text(t, codes)
    if #codes ~= t.count then return false end
    for n = 1, t.count do
        if t.glyphs:sub(n * 10 - 9, n * 10 - 8) ~= codes[n] then return false end
    end
    return true
end

local seen, stood = nil, 0      -- the text of the last frames, and for how many it has stood
local line, part = nil, 0       -- the text reported, and how many of its characters
local typed = 0                 -- how many were typed out in the last frame
local stops, breaks, speaker
local parts, shown = {}, false  -- its windows, in order, and whether they are up

local function hide_message()
    if not shown then return end
    for _, w in ipairs(parts) do reader.layout(w.name, nil) end
    shown = false
end

local function message(story)
    local t = story and read_text(mem.u32(story + 0x3724) + 0x220)
    if not t then
        hide_message()
        seen = nil
        return
    end
    -- The same words again are a new line when they are typed out again.
    if t.glyphs ~= line or t.typed < typed then
        hide_message()
        line = nil
    end
    typed = t.typed
    if t.glyphs ~= seen then seen, stood = t.glyphs, 0 end
    stood = stood + 1
    if stood < SETTLE then return end
    if not line then
        local codes
        codes, stops, breaks = read_source(mem.cstr(story + 0xEC, 1024) or "")
        if not same_text(t, codes) then return end
        local name = mem.cstr(story + 0x4EC, 64) or ""
        speaker = #name > 0 and text.sjis(name) or nil
        line, part, parts = t.glyphs, 0, {}
    end
    if not shown then
        for _, w in ipairs(parts) do reader.layout(w.name, w.layout) end
        shown = true
    end
    if part >= t.count or t.typed <= part then return end

    local stop = t.count
    for _, n in ipairs(stops) do
        if n >= t.typed then stop = n; break end
    end
    local out, cells = {}, {}
    add_characters(out, cells, t, part + 1, stop, breaks)
    local window = "message" .. (part > 0 and "+" .. part or "")
    local layout = { space = { 960, 544 }, glyphs = cells }
    reader.emit{ text = table.concat(out), speaker = speaker,
                 id = text.hash((speaker or "") .. "\0" .. line .. part), window = window }
    reader.layout(window, layout)
    parts[#parts + 1] = { name = window, layout = layout }
    part = stop
end

-- Several texts as one: each starts a new row. The last result changes with their words and places.
local function join(texts)
    local out, cells, key = {}, {}, {}
    for i, t in ipairs(texts) do
        if i > 1 then
            out[#out + 1] = "\n"
            cells[#cells + 1] = false
        end
        add_characters(out, cells, t, 1, t.count)
        key[#key + 1] = t.x .. " " .. t.y .. t.glyphs
    end
    return table.concat(out), cells, table.concat(key, "\0")
end

local offered, offered_for = nil, 0

local function choice(story)
    local screen = story and pointer(story + 0x3728)
    local first, last = story and pointer(story + 0x38B0), story and mem.u32(story + 0x38B4)
    local count = first and last > first and (last - first) // 0x20 or 0
    local answers = {}
    if screen and count <= ROWS then
        for i = 1, count do
            answers[i] = read_text(screen + 0xE8 + 4 * i)
            if not answers[i] then break end
        end
    end
    if count == 0 or #answers < count then
        if offered then
            reader.layout("choice", nil)
            if reader.cursor then reader.cursor(nil) end
        end
        offered, offered_for = nil, 0
        return
    end
    local words, cells, key = join(answers)
    if key ~= offered then
        offered_for = offered_for + 1
        if offered_for < SETTLE then return end
        offered, offered_for = key, 0
        reader.emit{ text = words, channel = "choice", id = text.hash(key), window = "choice" }
        reader.layout("choice", { space = { 960, 544 }, glyphs = cells })
    end
    if reader.cursor then
        local at = mem.u32(story + 0x3830)
        reader.cursor(at < count and at or -1)
    end
end

-- The paragraphs of the open page of Memory, from the top; none in its list and elsewhere.
local function paragraphs(system)
    local block = mem.read(system, SYSTEM_SIZE) or ""
    local found = {}
    local at = block:find(PARAGRAPH_CLASS, 1, true)
    while at do
        if at % 4 == 1 then
            local t = read_text(system + at + 3)
            if t then found[#found + 1] = t end
        end
        at = block:find(PARAGRAPH_CLASS, at + 4, true)
    end
    table.sort(found, function(a, b) return a.y < b.y end)
    return found
end

-- A page of Memory, the game's notes on its people and words.
local page, page_seen, page_for = nil, nil, 0

local function memory(system)
    local texts = system and paragraphs(system) or {}
    local words, cells, key
    if #texts > 0 then words, cells, key = join(texts) end
    if key ~= page_seen then page_seen, page_for = key, 0 end
    if page and key ~= page then
        reader.layout("memory", nil)
        page = nil
    end
    if not words or page then return end
    page_for = page_for + 1
    if page_for < SETTLE then return end
    page = key
    reader.emit{ text = words, id = text.hash(key), window = "memory" }
    reader.layout("memory", { space = { 960, 544 }, glyphs = cells })
end

reader.on_frame(function()
    local story = story_task()
    message(story)
    choice(story)
    memory(system_task())
end)
