-- reader: no hooks
-- reader: title キラ☆キラ ～Rock'n'Roll Show～ (Kira Kira: Rock 'N' Roll Show)
-- reader: reads Dialogue, narration and choices
-- reader: version SLPM-55132, disc version 1.01
-- reader: touch press
--
-- The game shows its text over the whole screen: messages are added to the page until it is
-- cleared. Every character is an entry in a ring (what it is) and a sprite (where it is drawn).
-- A message is reported when the arrow after it is up, and each message of the page has a
-- window of its own, so that a word in an earlier one can be looked up too. A choice's answers
-- stand under the page, a yellow bar behind the one that is lit. The game names no speakers.
-- The menu, the text log and text that is part of a picture are not read.

local BUILD = "D07AA8E8"
if reader.build_id ~= BUILD then
    error("this profile is for SLPM-55132 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local ENTRIES, ENTRY_SIZE, ENTRY_MAX = 0x192640, 8, 484 -- the ring: sprite's number, code, flags (u16)
local OF_MESSAGE = 3           -- the flags' low bits; answers and the text log have 0
local ENTRY_NEXT = 0x18e4c4    -- where in the ring the next text begins
local SPRITES, SPRITE_SIZE = 0x1731e0, 136 -- by the number in the entry: x, y; the state at +18
local SPRITE_STATE = 18
local SHOWN = 1                -- 0 while hidden or not typed out yet, 0xff00 when cleared
local ARROW = 0x1872d2         -- 1 while the arrow after a message is up
local BAR = 0x1871c2           -- 1 while the bar behind the answer that is lit is up
local NUMBER = 0x18f9b4        -- the message's number in the script
local CURSOR = 0x18f9bc        -- the answer that is lit, from 0

local CELL = 22
local LEFT = 34                -- where a row begins, with the space that sets it in
local INDENT = "　"
local FULL_ROW = 23            -- a row shorter than this was not broken by the game
local ARROW_FRAMES = 3         -- a message passed sooner than this is not read

local function entry(i)
    return string.unpack("<HHH", mem.read(ENTRIES + i * ENTRY_SIZE, 6))
end

local function state(sprite)
    return mem.u16(SPRITES + sprite * SPRITE_SIZE + SPRITE_STATE)
end

-- The characters from the ring's place `from` up to `to`, each with its sprite, its place and
-- whether it begins a row.
local function characters(from, to)
    local list = {}
    local i = from
    while i ~= to do
        local sprite, code = entry(i)
        local at = SPRITES + sprite * SPRITE_SIZE
        local x, y = string.unpack("<HH", mem.read(at, 4))
        local last = list[#list]
        list[#list + 1] = {
            c = text.sjis(code < 256 and string.char(code) or string.pack(">H", code)),
            sprite = sprite, x = x, y = y, row = not last or last.y ~= y, at = i,
        }
        i = (i + 1) % ENTRY_MAX
    end
    return list
end

-- Where the last message on the page begins, when it was not seen being typed out (a loaded
-- state): at a row set in by two spaces, or by one before an opening bracket. A row that the
-- game broke is set in by one.
local OPENING = { [INDENT] = true, ["「"] = true, ["『"] = true, ["（"] = true, ["【"] = true }

local function last_message(to)
    local from, count = to, 0
    while count < ENTRY_MAX - 1 do
        local i = (from - 1) % ENTRY_MAX
        local sprite, _, flags = entry(i)
        if flags & OF_MESSAGE ~= OF_MESSAGE or state(sprite) ~= SHOWN then break end
        from, count = i, count + 1
    end
    if count == 0 then return nil end
    local list = characters(from, to)
    for k = #list - 1, 1, -1 do
        if list[k].row and list[k].c == INDENT and OPENING[list[k + 1].c] then return list[k].at end
    end
    return from
end

local lines = {}               -- the page's messages: window, sprite, glyphs, visible
local windows = 0
local next_entry               -- ENTRY_NEXT as it was in the frame before
local start                    -- where the message being typed out begins
local number                   -- its number
local waited = 0               -- frames its arrow has been up
local reported = true

local function hide(line)
    if line.visible then reader.layout(line.window, nil) end
    line.visible = false
end

local function forget()
    for k = #lines, 1, -1 do
        if state(lines[k].sprite) ~= SHOWN then
            hide(lines[k])
            table.remove(lines, k)
        end
    end
end

-- Reports the message that ends at the ring's place `to`. The text log and a choice's answers
-- also write into the ring, and neither is a message.
local function report(to)
    local _, _, flags = entry((to - 1) % ENTRY_MAX)
    if flags & OF_MESSAGE ~= OF_MESSAGE or start == to then return end
    start = start or last_message(to)
    if not start then return end
    forget()
    local out, glyphs, first = {}, {}, nil
    local list = characters(start, to)
    for k, each in ipairs(list) do
        -- The spaces that set a message in, and the one that sets in a row the game broke. Where
        -- the ring starts over that one can be left at the end of the row before.
        local after = list[k + 1]
        local left = after and after.row and after.x > LEFT
        local indent = each.c == INDENT and (each.row or #out == 0 or left)
        if not indent then
            first = first or each.sprite
            out[#out + 1] = each.c
            glyphs[#glyphs + 1] = { each.x, each.y, CELL, CELL }
        end
    end
    if not first then return end
    local body = table.concat(out)
    windows = windows % 40 + 1
    local line = { window = "line" .. windows, sprite = first, glyphs = glyphs, visible = false }
    reader.emit{ text = body, window = line.window, id = number .. ":" .. text.hash(body) }
    lines[#lines + 1] = line
end

-- A message's window follows its first character. The text log clears the page and puts the
-- same sprites back, so a message is forgotten only when it is gone as the next one begins.
local function follow()
    for _, line in ipairs(lines) do
        if state(line.sprite) ~= SHOWN then
            hide(line)
        elseif not line.visible then
            reader.layout(line.window, { space = { 640, 448 }, glyphs = line.glyphs })
            line.visible = true
        end
    end
end

local choice                   -- the choice on the screen: its first sprite, glyphs, visible, cursor

local function hide_choice()
    if choice.visible then
        reader.layout("choice", nil)
        if reader.cursor then reader.cursor(nil) end
    end
    choice.visible, choice.cursor = false, nil
end

-- Where the answers begin in the ring.
local function first_answer(to)
    local from = to
    while (from - 1) % ENTRY_MAX ~= to do
        local i = (from - 1) % ENTRY_MAX
        local sprite, _, flags = entry(i)
        if flags & OF_MESSAGE ~= 0 or state(sprite) ~= SHOWN then break end
        from = i
    end
    return from
end

local function report_choice(from, to)
    local out, glyphs, width, first = {}, {}, 0, nil
    for k, each in ipairs(characters(from, to)) do
        local wrapped = k > 1 and each.row and width >= FULL_ROW and each.c == INDENT
        if each.row then
            if k > 1 and not wrapped then out[#out + 1], glyphs[#glyphs + 1] = "\n", false end
            width = 0
        end
        width = width + 1
        if not (each.row and each.c == INDENT) then
            first = first or each.sprite
            out[#out + 1] = each.c
            glyphs[#glyphs + 1] = { each.x, each.y, CELL, CELL }
        end
    end
    if not first then return end
    local body = table.concat(out)
    choice = { sprite = first, glyphs = glyphs, visible = false }
    reader.emit{ text = body, channel = "choice", window = "choice", id = "choice:" .. text.hash(body) }
end

local function follow_choice()
    if not choice then return end
    if state(choice.sprite) == SHOWN and mem.u8(BAR) == 1 then
        if not choice.visible then
            reader.layout("choice", { space = { 640, 448 }, glyphs = choice.glyphs })
            choice.visible = true
        end
        local cursor = mem.u16(CURSOR)
        if cursor ~= choice.cursor then
            choice.cursor = cursor
            if reader.cursor then reader.cursor(cursor) end
        end
    else
        hide_choice()
    end
end

local loaded = false
reader.on_state_loaded(function() loaded = true end)

reader.on_frame(function()
    if loaded then
        loaded = false
        for _, line in ipairs(lines) do hide(line) end
        if choice then hide_choice() end
        lines, choice, next_entry, start = {}, nil, nil, nil
        reported, waited = true, 0
    end
    local arrow = mem.u8(ARROW) == 1
    local to = mem.u16(ENTRY_NEXT)
    if to >= ENTRY_MAX then return end
    if to ~= next_entry then
        -- A message can come in several parts with no arrow between them.
        local now = mem.u16(NUMBER)
        if reported or now ~= number then start = next_entry end
        number, reported, waited = now, false, 0
        next_entry = to
    end

    local answers
    if mem.u8(BAR) == 1 and not (choice and state(choice.sprite) == SHOWN) then
        local from = first_answer(to)
        if from ~= to then answers = from end
    end
    waited = (arrow or answers) and waited + 1 or 0
    if waited >= ARROW_FRAMES then
        if not reported then report(answers or to) end
        reported = true
        if answers then report_choice(answers, to) end
    end
    follow()
    follow_choice()
end)
