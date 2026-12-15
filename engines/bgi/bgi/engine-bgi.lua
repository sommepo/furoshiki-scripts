-- reader: no hooks
-- reader: console bgi
-- reader: engine bgi
-- reader: modules BGI
-- reader: reads Dialogue, speakers and narration
--
-- Every BGI (Ethornell) game played in the OpenBGI core. A game with no script of its own is read
-- by this one, as the core names the engine as the game's module; a game's own script asks for it
-- with "-- reader: uses bgi". Written with Subarashiki Hibi 10th (BGI.exe 1.659.2) and checked
-- with Sakura no Uta (1.614.1).
--
-- The core has no processor: the engine writes what it lays out and draws as text into a block
-- that the core shows as its memory (openbgi/src/include/bgi/reader_text.h, from 0x10000000),
-- and this script reads it once a frame.
--
-- A game keeps one message window whose text it lays out a piece at a time: a page is one or
-- more messages, the later ones timed to the voice or after a click, with no clear of the window
-- between them. Where the piece starts tells them apart: a page's first piece starts at the
-- window's first character place, a later one where the last ended or on a row below. Before a
-- spoken page the game draws the speaker's name as text into a picture (the name plate), after
-- the last piece and before the next; the picture's slot is each game's own (Subarashiki Hibi:
-- 1088, Sakura no Uta: 1276), so the name is known by when it is drawn and what it is: the last
-- short text with a letter in it, or only question marks, drawn since the last piece (not a mark
-- such as ▼, which Subarashiki Hibi draws after each piece). A line once sent cannot grow, so the page is sent
-- when it is whole: at the next page, or once no piece has come for a while (below).
--
-- A game clears other windows too (Subarashiki Hibi's CONFIG screen clears two as it opens), while
-- the message window keeps its page and shows it again on the way back. Only a clear of the page's
-- own window ends the page, so its words stay placed for lookups.

local BASE = 0x10000000
local MAGIC = 0x52494742
local HEADER = 32
local MESSAGE, SURFACE, CLEAR = 1, 2, 3
local GLYPHS_AT, TEXT_AT, TEXT_MAX = 64, 64 + 16384, 8192
-- A name is at most this many characters, with no sentence marks in it.
local NAME_MAX = 12
-- A page whose text ends a sentence is whole after half a second; one that does not waits up
-- to four for the next piece of the voice.
local SETTLE_ENDED, SETTLE_OPEN = 30, 240
local ENDINGS = { ["」"] = true, ["』"] = true, ["。"] = true, ["？"] = true, ["！"] = true, ["）"] = true }

local seen = nil   -- the block's serial read up to; nil before the first frame
local name = nil   -- the name drawn since the last piece
local page = nil   -- { window, speaker, text = {}, glyphs = {}, last_frame, emitted }

local function view()
    return { mem.s32(BASE + 16), mem.s32(BASE + 20) }
end

-- A message of nothing but spaces (plain or full-width) and line breaks.
local function is_blank(text)
    return text:gsub("%s+", ""):gsub("\227\128\128", "") == ""
end

local function emit()
    if not page or page.emitted or #page.text == 0 then return end
    local joined = table.concat(page.text)
    if is_blank(joined) then return end
    reader.emit({ text = joined, speaker = page.speaker, window = "message" })
    reader.layout("message", { space = view(), glyphs = page.glyphs })
    page.emitted = true
end

local function close_page()
    if not page then return end
    emit()
    reader.layout("message", nil)
    page = nil
end

local function message(slot)
    local count = mem.u32(slot + 32)
    local text = mem.cstr(slot + TEXT_AT, TEXT_MAX) or ""
    -- A blank message after a page must not end that page: its words stay placed for lookups.
    if is_blank(text) then return end
    local first = count > 0 and { mem.s32(slot + GLYPHS_AT), mem.s32(slot + GLYPHS_AT + 4) } or nil
    -- A page starts at the window's first character place; a piece that starts anywhere after it
    -- goes on the page in hand.
    local goes_on = page and first and page.start and
        (first[2] > page.start[2] or (first[2] == page.start[2] and first[1] > page.start[1]))
    if not goes_on or page.emitted then
        -- (A piece after its page was sent, the voice having run long, is a line of its own with
        -- the same speaker.)
        local speaker = goes_on and page.speaker or name
        close_page()
        page = { window = mem.s32(slot + 8), speaker = speaker, text = {}, glyphs = {}, emitted = false, start = first }
    elseif first and page.last_box and first[2] > page.last_box[2] + page.last_box[4] // 2 then
        -- A piece that starts below the page's last character goes on a new line.
        page.text[#page.text + 1] = "\n"
        page.glyphs[#page.glyphs + 1] = false
    end
    name = nil
    local i = 0
    for _, c in utf8.codes(text) do
        local ch = utf8.char(c)
        if ch == "\n" then
            page.glyphs[#page.glyphs + 1] = false
        else
            local at = slot + GLYPHS_AT + i * 16
            local box = i < count and { mem.s32(at), mem.s32(at + 4), mem.s32(at + 8), mem.s32(at + 12) } or false
            page.glyphs[#page.glyphs + 1] = box
            if box then page.last_box = box end
            i = i + 1
        end
    end
    page.text[#page.text + 1] = text
    page.last_frame = reader.frame()
end

local function is_name(text)
    if text == "" or text:find("\n") or utf8.len(text) == nil or utf8.len(text) > NAME_MAX then
        return false
    end
    -- A speaker not yet known is drawn as question marks (Sakura no Uta: ？？？).
    if text:gsub("？", ""):gsub("%?", "") == "" then
        return true
    end
    for _, c in utf8.codes(text) do
        -- sentence marks: 、。「」『』？！…
        if c == 0x3001 or c == 0x3002 or (c >= 0x300C and c <= 0x300F) or c == 0xFF1F or c == 0xFF01
            or c == 0x2026 then
            return false
        end
    end
    for _, c in utf8.codes(text) do
        -- kana, kanji, full-width or ASCII letters
        if (c >= 0x3041 and c <= 0x30FF) or (c >= 0x4E00 and c <= 0x9FFF) or (c >= 0x3400 and c <= 0x4DBF)
            or (c >= 0xFF21 and c <= 0xFF5A) or (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A) then
            return true
        end
    end
    return false
end

local function surface(slot)
    -- The speaker's name, drawn into a picture between the last piece and the page's first
    -- (nothing for narration).
    local text = mem.cstr(slot + TEXT_AT, TEXT_MAX) or ""
    if is_name(text) then
        name = text
    end
end

reader.on_frame(function()
    if mem.u32(BASE) ~= MAGIC then return end
    local serial = mem.u32(BASE + 8)
    if not seen then
        -- Start where the block is: after the script is loaded again, the events before it
        -- would be read without the page they belong to.
        seen = serial
    end
    local slots, size = mem.u32(BASE + 12), mem.u32(BASE + 28)
    for s = math.max(seen + 1, serial - slots + 1), serial do
        local slot = BASE + HEADER + (s % slots) * size
        if mem.u32(slot) == s then
            local kind = mem.u32(slot + 4)
            if kind == MESSAGE then
                message(slot)
            elseif kind == SURFACE then
                surface(slot)
            elseif kind == CLEAR then
                if page and mem.s32(slot + 8) == page.window then
                    close_page()
                end
            end
        end
    end
    seen = serial
    if page and not page.emitted and page.last_frame then
        local last = page.text[#page.text] or ""
        local ending = last:match("[%z\1-\127\194-\244][\128-\191]*$")
        local wait = ENDINGS[ending or ""] and SETTLE_ENDED or SETTLE_OPEN
        if reader.frame() - page.last_frame >= wait then
            emit()
        end
    end
end)
