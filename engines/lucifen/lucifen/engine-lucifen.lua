-- reader: no hooks
-- reader: console lucifen
-- reader: engine lucifen
-- reader: modules LUCIFEN
-- reader: reads Dialogue, speakers, narration and choices
--
-- Every Lucifen game played in the Lucifen core. A game with no script of its own is read by this
-- one, as the core names the engine as the game's module; a game's own script asks for it with
-- "-- reader: uses lucifen". Written with Oretachi ni Tsubasa wa Nai (2009).
--
-- The core has no processor: the engine writes what it lays out as text into a block that the
-- core shows as its memory (reader_text.rs in the engine, from 0x10000000), and this script reads
-- it once a frame.
--
-- A line is given whole when its window opens it, with every character's place in the window's own
-- picture; the header lists the windows on the screen. The story has one window. The backlog
-- shows its lines in several at once, with the story's window gone, and nothing is read then. After
-- a menu or a loaded save the game shows the line at hand again, in the same window or a new one:
-- it is sent only when it is not the line that was sent last.

local BASE = 0x10000000
local MAGIC = 0x5243554C
local HEADER, WINDOWS = 256, 64
local MESSAGE, CHOICES, CHOICES_CLOSED = 1, 2, 3
local NAME_AT, GLYPHS_AT, TEXT_AT = 64, 192, 192 + 16384
local NAME_MAX, TEXT_MAX = 128, 8192
-- What a skip runs through is not read: a line counts once it has stayed this many frames.
local SETTLE = 6

local seen = nil    -- the block's serial read up to; nil before the first frame
local lines = {}    -- window -> { text, speaker, glyphs, frames }
local sent = nil    -- the text and speaker of the line sent last
local placed = nil  -- what the message's places were given for: the line, its x and y
local choice = nil  -- { text, glyphs, frames }
local choice_sent = nil

local function view()
    return { mem.s32(BASE + 16), mem.s32(BASE + 20) }
end

-- The slot's text and its places, a cell per code point (false for a line break). A paragraph's
-- indent, a full-width space, is left out.
local function read(slot)
    local whole = mem.cstr(slot + TEXT_AT, TEXT_MAX) or ""
    local count = mem.u32(slot + 16)
    local kept, glyphs, i = {}, {}, 0
    for _, c in utf8.codes(whole) do
        local box = false
        if c ~= 10 then
            if i < count then
                local at = slot + GLYPHS_AT + i * 16
                box = { mem.s32(at), mem.s32(at + 4), mem.s32(at + 8), mem.s32(at + 12) }
            end
            i = i + 1
        end
        if #kept > 0 or (c ~= 0x3000 and c ~= 10) then
            kept[#kept + 1] = utf8.char(c)
            glyphs[#glyphs + 1] = box
        end
    end
    return table.concat(kept), glyphs
end

local function event(slot)
    local kind = mem.u32(slot + 4)
    if kind == MESSAGE then
        local text, glyphs = read(slot)
        local speaker = mem.cstr(slot + NAME_AT, NAME_MAX) or ""
        lines[mem.s32(slot + 8)] = {
            text = text, glyphs = glyphs, frames = 0,
            speaker = speaker ~= "" and speaker or nil,
            again = mem.s32(slot + 12) ~= 0,
        }
    elseif kind == CHOICES then
        local text, glyphs = read(slot)
        choice = { text = text, glyphs = glyphs, frames = 0 }
    elseif kind == CHOICES_CLOSED then
        if choice then
            reader.layout("choice", nil)
        end
        choice = nil
    end
end

local function message()
    local count = mem.u32(BASE + 32)
    local line = count == 1 and lines[mem.s32(BASE + WINDOWS)] or nil
    if not line or line.text == "" then
        if placed then
            reader.layout("message", nil)
            placed = nil
        end
        return
    end
    line.frames = line.frames + 1
    if line.frames < SETTLE then return end
    local key = (line.speaker or "") .. "\n" .. line.text
    if not line.sent then
        line.sent = true
        if not (line.again and sent == key) then
            reader.emit({ text = line.text, speaker = line.speaker, window = "message" })
            sent = key
            -- A choice is under the line that came before it.
            choice_sent = nil
        end
    end
    local x, y = mem.s32(BASE + WINDOWS + 4), mem.s32(BASE + WINDOWS + 8)
    if not placed or placed.line ~= line or placed.x ~= x or placed.y ~= y then
        local glyphs = {}
        for i, box in ipairs(line.glyphs) do
            glyphs[i] = box and { box[1] + x, box[2] + y, box[3], box[4] }
        end
        reader.layout("message", { space = view(), glyphs = glyphs })
        placed = { line = line, x = x, y = y }
    end
end

local function choices()
    if not choice then return end
    choice.frames = choice.frames + 1
    if choice.frames ~= SETTLE then return end
    -- The list comes up again after a menu: the same choice is not sent twice.
    if choice_sent ~= choice.text then
        reader.emit({ text = choice.text, channel = "choice", window = "choice" })
        choice_sent = choice.text
    end
    reader.layout("choice", { space = view(), glyphs = choice.glyphs })
end

reader.on_frame(function()
    if mem.u32(BASE) ~= MAGIC then return end
    local serial = mem.u32(BASE + 8)
    local slots, size = mem.u32(BASE + 12), mem.u32(BASE + 28)
    for s = math.max((seen or 0) + 1, serial - slots + 1), serial do
        local slot = BASE + HEADER + (s % slots) * size
        if mem.u32(slot) == s then
            event(slot)
        end
    end
    seen = serial
    message()
    choices()
end)
