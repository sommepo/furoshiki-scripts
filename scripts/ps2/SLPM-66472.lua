-- reader: no hooks
-- reader: title planetarian ～ちいさなほしのゆめ～ (Planetarian: Chiisa na Hoshi no Yume)
-- reader: reads Dialogue, narration, and speakers
-- reader: version SLPM-66472, disc version 1.01
-- reader: touch press
-- reader: buttons triangle up down circle cross
-- Touch play's buttons (found in the app): △ the system menu (table of contents and bookmarks to
-- load, a bookmark to save, options), up and down for its lists, ○ to choose and to go on, × back.
--
-- planetarian ～ちいさなほしのゆめ～ (PS2), SLPM-66472. Program CEEAC600.
--
-- The game loads its whole script (SCRIPT.PAK) into memory and draws each message straight from
-- it: plain Shift-JIS, with `$n` for every row break. The script breaks the rows itself, both where
-- a sentence ends and where a row of 24 characters is full, even inside a word (神経ガスの噴 / 出音).
-- A message is the command 7, then its kind, then the text:
--   0  the message ends with its own `$n`; the next one starts a new row on the same page
--   1, 2  the next message goes on in the same row
--   3  the last message of the page; the page is cleared after it
--   4  a line of the opening, centred over black (not in the message window)
-- The command before a spoken message is often its voice, the words 6, who, number: who is 0 for
-- ゆめみ, 1 for the junk collector (屑屋), 2 for voices from the past. The game draws no names, so
-- the speaker comes from the voice.
--
-- The message window keeps a page of up to six rows: a list of pointers to the page's messages
-- in the script (from 0x27C7AC, zero after the last), and a word that is 1 while the game waits
-- for the button (0x27D680; 0 while a message is typed out, and with no window). The word at
-- 0x29723C is 0x10 while the system menu (△) covers the window; the page stays as it was under it.
--
-- Not read: the opening's centred lines (kind 4), the title and option menus, the table of
-- contents. The game has no choices.

local BUILD = "CEEAC600"
if reader.build_id ~= BUILD then
    error("this profile is for planetarian SLPM-66472 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local PAGE = 0x0027c7ac       -- pointers to the page's messages, zero after the last
local PAGE_MAX = 16
local WAITING = 0x0027d680    -- 1 while the game waits for the button
local MODE = 0x0029723c       -- 0x10 while the system menu is up
local MENU = 0x10
local SCRIPT_LO, SCRIPT_HI = 0x00100000, 0x02000000
local TEXT_MAX = 512
local VOICE = 6
local SPEAKERS = { [0] = "ゆめみ", [1] = "屑屋" }

-- Where the characters are, in the 640x448 picture (measured).
local LEFT, TOP = 31, 276
local STEP_X, NARROW, STEP_Y, HEIGHT = 24, 12, 25.1, 24
local FULL = 23               -- a row of this many characters or more was full
-- What ends a sentence: a row break after one is a line break, whatever the row's length.
local ENDS = { ["。"] = true, ["」"] = true, ["』"] = true, ["）"] = true, ["？"] = true,
               ["！"] = true, ["…"] = true }
local BOX = { 26, 268, 584, 164 } -- the message window

-- Frames the game must have waited before a message is reported: what a skip runs through is not.
local SHOWN_FRAMES = 4

local IDEOGRAPHIC_SPACE = "\x81\x40"

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

-- The characters of one message, with their cells, from the column and row where the message
-- begins. `$n` begins a new row and is no character. After a sentence's end it is a line break.
-- Otherwise a row of 23 or 24 characters was full (the script breaks one character early so
-- that 、 or 。 does not begin a row: かぶ / せ、), so it goes on in the next, even inside a word,
-- with no line break; a shorter row is a line break. Ideographic spaces that set a row in (under
-- 「) or begin a message in the middle of a row (働く… 　だが) are left out.
local function characters(raw, col, row)
    local out, at = {}, 1
    local indent = true
    while at <= #raw do
        local b = raw:byte(at)
        if raw:sub(at, at + 1) == "$n" then
            local last = #out > 0 and out[#out].text or "\n"
            if last ~= "\n" and (col < FULL or ENDS[last]) then
                out[#out + 1] = { text = "\n", cell = false }
            end
            col, row = 0, row + 1
            indent = true
            at = at + 2
        elseif indent and raw:sub(at, at + 1) == IDEOGRAPHIC_SPACE then
            col = col + 1
            at = at + 2
        elseif is_lead(b) and at < #raw then
            indent = false
            out[#out + 1] = { text = text.sjis(raw:sub(at, at + 1)),
                              cell = { LEFT + col * STEP_X, TOP + row * STEP_Y, STEP_X, HEIGHT } }
            col = col + 1
            at = at + 2
        else
            indent = false
            out[#out + 1] = { text = string.char(b),
                              cell = { LEFT + col * STEP_X, TOP + row * STEP_Y, NARROW, HEIGHT } }
            col = col + 0.5
            at = at + 1
        end
    end
    -- A line break at the end belongs to no word.
    while #out > 0 and out[#out].text == "\n" do out[#out] = nil end
    return out, col, row
end

-- The page's messages: their text, kind, speaker and characters, laid out from the first.
local function read_page(pointers)
    local messages, col, row = {}, 0, 0
    for i, at in ipairs(pointers) do
        local raw = mem.cstr(at, TEXT_MAX) or ""
        local kind = mem.u32(at - 4) or 0
        local speaker
        if mem.u32(at - 20) == VOICE then speaker = SPEAKERS[mem.u32(at - 16) or -1] end
        local chars
        chars, col, row = characters(raw, col, row)
        messages[i] = { raw = raw, kind = kind, speaker = speaker, chars = chars, at = at }
    end
    return messages
end

local page_key     -- the page's pointers, as text
local page         -- what read_page gave for it
local reported = 0 -- how many of the page's messages were reported
local waited = 0
local laid = 0     -- the windows message1 to message<laid> are shown

local function withdraw()
    for i = 1, laid do reader.layout("message" .. i, nil) end
    laid = 0
end

local function reset()
    withdraw()
    page_key, page, reported, waited = nil, nil, 0, 0
end

local function lay_out(i)
    local cells = {}
    for _, c in ipairs(page[i].chars) do cells[#cells + 1] = c.cell end
    if #cells == 0 then return end
    reader.layout("message" .. i, { space = { 640, 448 }, box = BOX, glyphs = cells })
    if i > laid then laid = i end
end

local hidden = false

reader.on_frame(function()
    local pointers = {}
    for i = 0, PAGE_MAX - 1 do
        local at = mem.u32(PAGE + i * 4) or 0
        if at < SCRIPT_LO or at >= SCRIPT_HI then break end
        pointers[#pointers + 1] = at
    end
    if #pointers == 0 then
        if page_key then reset() end
        return
    end
    -- Under the system menu the window is not seen: its cells go, and come back after it.
    if mem.u32(MODE) == MENU then
        if not hidden then withdraw(); hidden = true end
        return
    end
    if hidden then
        hidden = false
        if page and pointers[1] == page[1].at then
            for i = 1, reported do lay_out(i) end
        end
    end
    local key = table.concat(pointers, ",")
    if key ~= page_key then
        -- A new page, or one more message on this page.
        if not page or pointers[1] ~= page[1].at then
            withdraw()
            reported = 0
        end
        page_key, page = key, read_page(pointers)
        waited = 0
    end
    if mem.u32(WAITING) ~= 1 then
        waited = 0
        return
    end
    if reported >= #page then return end
    waited = waited + 1
    if waited < SHOWN_FRAMES then return end

    for i = reported + 1, #page do
        local m = page[i]
        local b = reader.builder()
        for _, c in ipairs(m.chars) do b:add(c.text) end
        if #m.chars > 0 then
            reader.emit{ text = b:text(), speaker = m.speaker, window = "message" .. i,
                         id = text.hash(m.raw) .. ":" .. string.format("%x", m.at) }
            lay_out(i)
        end
    end
    reported = #page
end)

reader.on_state_loaded(function()
    reset()
    hidden = false
end)
