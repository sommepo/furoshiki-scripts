-- reader: no hooks
-- reader: title CROSS†CHANNEL ～To all people～ (Cross Channel - To All People)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-65547
-- reader: touch press
--
-- CROSS†CHANNEL ～To all people～ (KID, PS2, 2004), SLPM-65547. Program A4C3A09B.
--
-- The game copies each message of its script, Shift-JIS with %-commands, into a buffer of its
-- own and draws it one glyph at a time. Every glyph drawn is an entry of one pool of 40-byte
-- entries: the glyph's number in the game's font, how far it has faded in, its place in the
-- 640x448 picture, and the entry drawn before it. The newest entry is kept in the program's
-- data, so the glyphs on the screen are a list from there back to the first. A message in the
-- box takes the box's whole list; on a page of narration the messages before it stay, and the
-- message's glyphs are the list's last ones. A speaker's name is drawn in the text, before 「.

local BUILD = "A4C3A09B"
if reader.build_id ~= BUILD then
    error("this profile is for CROSS CHANNEL SLPM-65547 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

-- Addresses (the program loads at its link address; all of these are in its data).
local MESSAGE = 0x001e4854  -- pointer to the message's text, commands and all, ends with a zero
local NEWEST = 0x001e4720   -- the newest glyph's entry (u16), 0xffff while none is drawn
local POOL = 0x0173ad88     -- the entries
local ENTRY = 40            -- bytes to an entry: +0 the glyph (0x10000 set while it fades out),
                            -- +4 how far it has faded in (from 0 to 0x88, 0x10000 and more while
                            -- it waits for the glyphs before it; the fade stops where it is when
                            -- the game waits for the button), +8 and +10 its left and
                            -- top in the picture (u16), +14 the entry before it (u16, 0xffff: none)
local POOL_SIZE = 160
local CHOOSING = 0x001e4850 -- 1 while a choice waits for an answer
local ANSWERS = 0x001e4890  -- how many answers the choice has (kept after it)
local ANSWERS_END = 0x001e493c -- where the script goes on: just past the choice's answers. An
                            -- answer in the script is a u16 (0x8000 + its number), a u16, the
                            -- u32 place it jumps to, and its text with a zero
local CURSOR = 0x001e47fc   -- the answer lit, from 0; -1 until the d-pad first lights one (i32)
local SCREEN = 0x001e48f8   -- what is up: 1 a message, 2 one typing out, 3 a choice, 10 the window
                            -- hidden (×), 20 the backlog (△), 30 and 50 the menus along the top
                            -- (□, R1; the text stays in view), 100 and up a screen opened from one
local WIDTH, HEIGHT = 24, 24 -- a full-width glyph's cell
local TEXT_MAX = 1024
local OPEN, CLOSE = "「", "」"
local NAME_MAX = 12          -- characters of a speaker's name at most

-- Frames a message must stay complete before it is reported; skipped text is not read.
local SHOWN_FRAMES = 4

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- The characters of a message as the game draws them: the %-commands (%K, %N, %P, %LC,
-- %FS ... %FE, %X77...) are left out. %N and %n begin a new row.
local function characters(raw)
    local out, at = {}, 1
    while at <= #raw do
        local b = raw:byte(at)
        local command = b == 0x25 and raw:match("^%%%a%a?%d*", at)
        if command then
            if command == "%N" or command == "%n" then out[#out + 1] = "\n" end
            at = at + #command
        elseif is_lead(b) and at < #raw then
            out[#out + 1] = text.sjis(raw:sub(at, at + 1))
            at = at + 2
        else
            out[#out + 1] = string.char(b)
            at = at + 1
        end
    end
    return out
end

-- The glyphs on the screen, oldest first: { x, y, shown } each.
local function glyphs()
    local list, at = {}, mem.u16(NEWEST)
    while at and at ~= 0xffff and #list < POOL_SIZE do
        if at >= POOL_SIZE then return nil end
        local entry = POOL + at * ENTRY
        local glyph = mem.u32(entry) or 0
        if glyph & 0x10000 ~= 0 then return nil end -- fading out: the page is being cleared
        local faded = mem.u32(entry + 4) or 0
        list[#list + 1] = { mem.u16(entry + 8), mem.u16(entry + 10), faded < 0x10000 }
        at = mem.u16(entry + 14)
    end
    local out = {}
    for index = #list, 1, -1 do out[#out + 1] = list[index] end
    return out
end

-- The answers of the choice on the screen, as Shift-JIS texts, or nil. They are found going back
-- from where the script goes on: the first place from which `count` answers read to exactly there.
local function answers_of(count)
    local finish = mem.u32(ANSWERS_END)
    if not finish or finish < 0x100000 or finish > 0x2000000 then return nil end
    local span = 64 * count + 8
    local bytes = mem.read(finish - span, span)
    if not bytes or #bytes < span then return nil end
    for start = span - 8, 1, -1 do
        local out, at = {}, start
        for number = 0, count - 1 do
            if at + 9 > span or string.unpack("<I2", bytes, at) ~= 0x8000 + number then break end
            local stop = bytes:find("\0", at + 8, true)
            if not stop or stop == at + 8 then break end
            out[#out + 1] = bytes:sub(at + 8, stop - 1)
            at = stop + 1
        end
        if #out == count and at == span + 1 then return out end
    end
    return nil
end

local function sjis_characters(raw)
    local out, at = {}, 1
    while at <= #raw do
        local width = (is_lead(raw:byte(at)) and at < #raw) and 2 or 1
        out[#out + 1] = text.sjis(raw:sub(at, at + width - 1))
        at = at + width
    end
    return out
end

-- The choice: its answers as one event, one a row, with the cells of their glyphs, which the
-- game draws after the message's. Returns how many of the list's glyphs are the answers'. It is
-- reported only once `ready` (the message under it reported): a message reported after a choice
-- would take the choice's place in the apps.
local choice_shown, cursor_said
local choice_layout -- as given, to give it again after a menu
local function choice(list, ready)
    local count = mem.u32(CHOOSING) == 1 and (mem.u32(ANSWERS) or 0) or 0
    if count < 1 or count > 8 then
        if choice_shown then
            reader.layout("choice", nil)
            if reader.cursor then reader.cursor(nil) end
            choice_shown, cursor_said, choice_layout = nil, nil, nil
        end
        return 0
    end
    local answers = answers_of(count)
    if not answers then return 0 end
    local rows, total = {}, 0
    for index, answer in ipairs(answers) do
        rows[index] = sjis_characters(answer)
        total = total + #rows[index]
    end
    if not list or #list < total then return 0 end
    local key = table.concat(answers, "\n")
    if not ready then return total end
    if key ~= choice_shown then
        local b, cells, at = reader.builder(), {}, #list - total
        for index, row in ipairs(rows) do
            if index > 1 then
                b:add("\n")
                cells[#cells + 1] = false
            end
            for _, ch in ipairs(row) do
                at = at + 1
                b:add(ch)
                cells[#cells + 1] = { list[at][1], list[at][2], WIDTH, HEIGHT }
            end
        end
        choice_shown = key
        reader.emit{ text = b:text(), channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(key) }
        choice_layout = { space = { 640, 448 }, glyphs = cells }
        reader.layout("choice", choice_layout)
    end
    -- Touch play: the answer lit, -1 before the d-pad has lit one.
    if reader.cursor then
        local lit = mem.u32(CURSOR) or 0xffffffff
        if lit >= count then lit = -1 end
        if lit ~= cursor_said then
            cursor_said = lit
            reader.cursor(lit)
        end
    end
    return total
end

local shown_raw      -- the message that was reported, as bytes
local on_page = 0    -- glyphs of the page reported so far
local parts = 0
local layouts = {}   -- each part's layout, to give it again after a menu
local complete_since
local function withdraw()
    for part = 1, parts do reader.layout("message" .. part, nil) end
    parts = 0
    layouts = {}
    on_page = 0
end

local function reset()
    withdraw()
    shown_raw, complete_since = nil, nil
end

local function message(list, frame)
    if not list or #list == 0 then
        if shown_raw then reset() end
        complete_since = nil
        return
    end
    local pointer = mem.u32(MESSAGE)
    local raw = pointer and mem.cstr(pointer, TEXT_MAX) or ""
    if raw == shown_raw and #list == on_page then return end

    local chars = characters(raw)
    local drawn = {}
    for index, ch in ipairs(chars) do
        if ch ~= "\n" then drawn[#drawn + 1] = index end
    end
    -- The message's glyphs are the list's last ones, the last of them begun to fade in.
    if #drawn == 0 or #list < #drawn or not list[#list][3] then
        complete_since = nil
        return
    end
    complete_since = complete_since or frame
    if frame - complete_since < SHOWN_FRAMES then return end
    complete_since = nil

    -- A new page (or the box's next message) when the glyphs before this message are not the
    -- ones reported already.
    local base = #list - #drawn
    if base ~= on_page then withdraw() end

    -- The speaker's name precedes 「, and the message ends with 」.
    local n = #chars
    while n > 0 and chars[n] == "\n" do n = n - 1 end
    local speaker, said = nil, 1
    if n > 2 and chars[n] == CLOSE then
        for index = 2, math.min(n - 1, NAME_MAX + 1) do
            if chars[index] == OPEN then
                speaker = table.concat(chars, "", 1, index - 1)
                said = index
                break
            elseif chars[index] == "\n" then
                break
            end
        end
    end

    -- One cell for each character from 「 on; a row's break is the game's own (a glyph that
    -- stands left of the one before), so a word broken across two rows stays one text. The
    -- script's own %N rows are kept as line breaks.
    local b, cells, glyph = reader.builder(), {}, 0
    local first = true
    for index = 1, n do
        local ch = chars[index]
        if ch == "\n" then
            if index >= said and not first then
                b:add("\n")
                cells[#cells + 1] = false
            end
        else
            glyph = glyph + 1
            if index >= said then
                local g = list[base + glyph]
                local nextg = list[base + glyph + 1]
                local width = WIDTH
                if nextg and nextg[2] == g[2] and nextg[1] > g[1] and nextg[1] - g[1] < WIDTH then
                    width = nextg[1] - g[1]
                end
                b:add(ch)
                cells[#cells + 1] = { g[1], g[2], width, HEIGHT }
                first = false
            end
        end
    end
    parts = parts + 1
    shown_raw, on_page = raw, #list
    local window = "message" .. parts
    reader.emit{ text = b:text(), speaker = speaker, window = window,
                 id = text.hash(raw) .. ":" .. parts }
    layouts[parts] = { space = { 640, 448 }, glyphs = cells }
    reader.layout(window, layouts[parts])
end

-- Takes the places of the text away while it cannot be seen, and gives them back afterwards
-- without a new report. The message and the choice stay as they are in memory meanwhile.
local hidden = false
local function covered()
    local screen = mem.u32(SCREEN) or 0
    if (screen >= 10 and screen < 30) or screen >= 100 then
        if not hidden then
            hidden = true
            for part = 1, parts do reader.layout("message" .. part, nil) end
            if choice_layout then reader.layout("choice", nil) end
            if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
            cursor_said = nil
        end
        complete_since = nil
        return true
    end
    if hidden then
        hidden = false
        for part = 1, parts do reader.layout("message" .. part, layouts[part]) end
        if choice_layout then reader.layout("choice", choice_layout) end
    end
    return false
end

reader.on_state_loaded(function()
    reset()
    if choice_shown then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_shown, cursor_said, choice_layout = nil, nil, nil
    hidden = false
end)

reader.on_frame(function(frame)
    if covered() then return end
    local all = glyphs()
    -- While a choice is up its answers' glyphs follow the message's: the message keeps the rest.
    local answer_glyphs = choice(all, false)
    local list
    if all then
        list = {}
        for index = 1, #all - answer_glyphs do list[index] = all[index] end
    end
    message(list, frame)
    if answer_glyphs > 0 then choice(all, #list == 0 or (shown_raw ~= nil and on_page == #list)) end
end)
