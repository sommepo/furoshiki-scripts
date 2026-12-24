-- reader: no hooks
-- reader: title CHAOS;HEAD らぶChu☆Chu! (Chaos;Head Love Chu Chu!)
-- reader: reads Dialogue, narration, and furigana
-- reader: touch press
-- reader: buttons up down circle cross square
-- reader: version ULJM-05821
-- CHAOS;HEAD らぶChu☆Chu! (5pb./Nitroplus, PSP, 2011), ULJM-05821. EBOOT.BIN 667BCE2C.
--
-- The game's engine is the one STEINS;GATE for the PSP has (ULJM05887.lua). A line is read
-- from the two lists of what the game drew, one record for everything in the line (each
-- character with the rectangle it was drawn in, the brackets of a word with a reading, the
-- reading's characters, the commands). The list that changed last is the one on screen. When
-- neither has changed yet, as after a loaded state, the list on screen is the one that has
-- the characters of the line the game keeps as plain text.

local BUILD = "667BCE2C"
if reader.build_id ~= BUILD then
    error("this profile is for CHAOS;HEAD Love Chu Chu ULJM-05821 (EBOOT " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

-- Data of the program (it is not relocatable).
local LISTS = { 0x090b0c8e, 0x090b648e } -- the lists of drawn characters, used in turn from line to line
local RECORD = 88        -- bytes: the character's code first, its rectangle (left, top, right, bottom) at +64
local MOST = 240         -- records looked at: a line ends at its %P long before
-- The line on screen as the script has it, in Shift-JIS, ended by a zero: the speaker as 【name】 in
-- front, a word with a reading as {word}[reading], commands as a percent sign and what follows.
local LINE = 0x09eb2454
local LINE_BYTES = 1024
-- How far down the message window has slid: 0 to 2 while it is shown (it sways a little), about
-- 0x11d to 0x120 when the player has hidden it.
local WINDOW_SLIDE = 0x09a25e58
local SLID_AWAY = 0x100
local SCREEN = 0x09a2fb21 -- 1 under the game's menus (main menu, save list, Tips), 2 in the story
local IN_MENU = 1

-- A line is reported when its list has been the same for this many frames: what a skip runs
-- through is not read.
local SHOWN_FRAMES = 4

-- While it is not known which list is on screen, it is looked for once in this many frames.
local LOOK_EVERY = 5

-- The slide has the hidden value for a frame or two while a line is drawn: the window counts as
-- hidden after this many frames.
local HIDDEN_FRAMES = 4

-- The game writes its long dash with two codes that are box-drawing characters elsewhere.
local DASH = { ["\x84\xa5"] = "―", ["\x84\xa7"] = "―" }

-- What a list holds up to the end of its line: the records' codes as one string (which says
-- whether it is the same line), and the records themselves.
local function read_list(address)
    local raw = mem.read(address, MOST * RECORD)
    if #raw < MOST * RECORD then return nil end
    local tokens, codes = {}, {}
    for n = 0, MOST - 1 do
        local at = n * RECORD
        local b0, b1 = raw:byte(at + 1), raw:byte(at + 2)
        -- End of list sentinel (0xFFFF): treat as a valid line only if at least one character was
        -- read. On real PSP hardware (including Adrenaline on Vita), a fresh list terminates its
        -- first line with %K %O followed immediately by 0xFFFF, with no %P.
        if b0 == 0xff and b1 == 0xff then
            for _, t in ipairs(tokens) do
                if t.sjis then return { key = table.concat(codes), tokens = tokens, raw = raw } end
            end
            return nil
        end
        local token = { at = at }
        if b0 == 0x25 then -- a command: the percent sign and its letter
            token.command = string.char(b1)
            codes[#codes + 1] = "%" .. token.command
        elseif b0 < 0x80 or (b0 >= 0xa1 and b0 <= 0xdf) then
            token.sjis = string.char(b0)
            codes[#codes + 1] = token.sjis
        else
            token.sjis = string.char(b0, b1)
            codes[#codes + 1] = token.sjis
        end
        tokens[#tokens + 1] = token
        -- %P terminates lines in PPSSPP, whereas real PSP hardware ends lines with %K %O and omits
        -- %P (which otherwise causes trailing data from a previous longer line to leak in). Stop on
        -- either command.
        if token.command == "P" or token.command == "O" then
            return { key = table.concat(codes), tokens = tokens, raw = raw }
        end
    end
    return nil
end

-- The two-byte characters of the line as the script has it, without the speaker. The commands and
-- their arguments are one-byte characters, so what is left is what a list has as well.
local function plain_line()
    local raw = mem.cstr(LINE, LINE_BYTES)
    if not raw then return "" end
    local out, at = {}, 1
    while at <= #raw do
        local b = raw:byte(at)
        if b < 0x80 or (b >= 0xa1 and b <= 0xdf) then
            at = at + 1
        else
            out[#out + 1] = raw:sub(at, at + 1)
            at = at + 2
        end
    end
    local first = 1
    if out[1] == "\x81\x79" then -- 【
        for n = 2, #out do
            if out[n] == "\x81\x7a" then first = n + 1 break end -- 】
        end
    end
    return table.concat(out, "", first)
end

-- The list that has the line on screen, for when neither list has been seen to change.
local function list_on_screen()
    local line = plain_line()
    if line == "" then return nil end
    for index, address in ipairs(LISTS) do
        local list = read_list(address)
        if list then
            local drawn = {}
            for _, token in ipairs(list.tokens) do
                if token.sjis and #token.sjis == 2 then drawn[#drawn + 1] = token.sjis end
            end
            if table.concat(drawn) == line then return index end
        end
    end
    return nil
end

local function cell_of(list, token)
    local left, top, right, bottom = string.unpack("<I2I2I2I2", list.raw, token.at + 65)
    if right <= left or bottom <= top or right > 480 or bottom > 272 then return false end
    return { left, top, right - left, bottom - top }
end

-- The line's text, its readings and a cell for every character of the text.
local function compose(list)
    local b = reader.builder()
    local ruby, cells = {}, {}
    local word       -- where a {word} began, in characters of the text
    local reading    -- the characters of a [reading] being gathered
    for _, token in ipairs(list.tokens) do
        if token.command then
            -- %N is a new line; the rest (wait for the button, new page, where the line
            -- stands, bold) say nothing that is text.
            if token.command == "N" and b:length() > 0 and not reading then
                b:add("\n")
                cells[#cells + 1] = false
            end
        elseif reading then
            if token.sjis == "]" then
                if word and b:length() > word then
                    ruby[#ruby + 1] = { word, b:length() - word, text.sjis(table.concat(reading)) }
                end
                word, reading = nil, nil
            else
                reading[#reading + 1] = token.sjis
            end
        elseif token.sjis == "{" then
            word = b:length()
        elseif token.sjis == "}" then
            -- the reading follows
        elseif token.sjis == "[" and word then
            reading = {}
        else
            b:add(DASH[token.sjis] or text.sjis(token.sjis))
            -- A space has no place worth pointing at (and the one its record gives is not
            -- where the space is).
            local blank = token.sjis == " " or token.sjis == "\x81\x40"
            cells[#cells + 1] = not blank and cell_of(list, token)
        end
    end
    -- A character's rectangle is as wide as the font's square, which is wider than the step
    -- to the next character: each cell ends where the next one on its row begins.
    for i = 1, #cells - 1 do
        local cell, after = cells[i], cells[i + 1]
        if cell and after and after[2] == cell[2] and after[1] > cell[1] and after[1] < cell[1] + cell[3] then
            cell[3] = after[1] - cell[1]
        end
    end
    return b:text(), ruby, cells
end

-- The message window is along the bottom; a line elsewhere (the middle of a dark screen)
-- has the room its own characters take.
local function box_of(cells)
    local left, top, right, bottom
    for _, cell in ipairs(cells) do
        if cell then
            left = math.min(left or cell[1], cell[1])
            top = math.min(top or cell[2], cell[2])
            right = math.max(right or 0, cell[1] + cell[3])
            bottom = math.max(bottom or 0, cell[2] + cell[4])
        end
    end
    if not left then return nil end
    if top >= 180 then return { 0, 184, 480, 88 } end
    return { math.max(0, left - 8), math.max(0, top - 6), math.min(480, right - left + 16), bottom - top + 12 }
end

local seen = {}      -- each list's line as it was last looked at
local current        -- the list whose line is on screen: the one that changed last
local since          -- the frame its line was first seen as it is
local reported       -- the line that was reported, as its list's codes
local shown = false
local away = 0       -- for how many frames the message has been hidden or under a menu
local sent           -- the places that were sent last, to send them again only when they change

local function withdraw()
    if shown then
        reader.layout("message", nil)
        shown = false
    end
    sent = nil
end

reader.on_frame(function(frame)
    local slide, screen = mem.u32(WINDOW_SLIDE), mem.u8(SCREEN)
    if not slide or not screen then return end
    if slide >= SLID_AWAY or screen == IN_MENU then away = away + 1 else away = 0 end
    for index, address in ipairs(LISTS) do
        local list = read_list(address)
        local key = list and list.key or ""
        if seen[index] == nil then
            seen[index] = key -- what was there when the profile began: not known to be on screen
        elseif key ~= seen[index] then
            seen[index] = key
            current = index
            since = frame
            reported = nil
            withdraw()
        end
    end
    if not current and frame % LOOK_EVERY == 0 then
        current = list_on_screen()
        since = frame
    end
    if not current or seen[current] == "" then return end
    if frame - since < SHOWN_FRAMES then return end
    local list = read_list(LISTS[current])
    if not list or list.key ~= seen[current] then return end
    local line, ruby, cells = compose(list)
    if line == "" then return end
    if reported ~= list.key then
        reported = list.key
        reader.emit{ text = line, speaker = "", ruby = ruby, window = "message", id = text.hash(list.key) }
        sent = nil
    end
    -- Only the places depend on the window being shown: a line is reported either way.
    if away > 0 then
        if away >= HIDDEN_FRAMES then withdraw() end
        return
    end
    -- The characters come up one after another and the game settles a character's place
    -- when it comes up: the places are sent again whenever they have changed.
    if frame % 3 == 0 or not shown then
        local parts = {}
        for i, cell in ipairs(cells) do
            parts[i] = cell and (cell[1] .. "," .. cell[2] .. "," .. cell[3]) or "-"
        end
        local places = table.concat(parts, " ")
        if places ~= sent then
            sent = places
            reader.layout("message", { space = { 480, 272 }, box = box_of(cells), glyphs = cells })
            shown = true
        end
    end
end)

reader.on_state_loaded(function()
    seen = {}
    current, since, reported = nil, nil, nil
    away = 0
    shown = false
    sent = nil
end)
