-- reader: no hooks
-- reader: console bgi
-- reader: title 素晴らしき日々～不連続存在～
-- reader: reads Dialogue, speakers and narration
-- reader: version BGI.exe 1.659.2 (10th Anniversary, Japan)
--
-- Subarashiki Hibi ~Furenzoku Sonzai~ 10th Anniversary (KeroQ, 2020 edition), played in the
-- OpenBGI core.
--
-- The core has no processor: the engine writes what it lays out and draws as text into a block
-- that the core shows as its memory (openbgi/src/include/bgi/reader_text.h, from 0x10000000),
-- and this script reads it once a frame.
--
-- The game keeps one message window whose text it lays out a piece at a time: a page is one or
-- more messages, the later ones timed to the voice (up to some three seconds apart, no click
-- between them), each after the click mark ▼ is drawn into picture slot 1084, so the mark does not
-- tell a page from a piece. Where the piece starts does: a page's first piece starts at the
-- window's first character place, a later one where the last ended or on a row below. Before a
-- page the game draws the speaker's name into picture slot 1088 (none for narration). A line once
-- sent cannot grow, so the page is sent when it is whole: at the next page, or once no piece has
-- come for a while (below).
--
-- The game clears other windows too (its CONFIG screen clears two as it opens), while the message
-- window keeps its page and shows it again on the way back. Only a clear of the page's own window
-- ends the page, so its words stay placed for lookups.

local BASE = 0x10000000
local MAGIC = 0x52494742
local HEADER = 32
local MESSAGE, SURFACE, CLEAR = 1, 2, 3
local GLYPHS_AT, TEXT_AT, TEXT_MAX = 64, 64 + 16384, 8192
local NAME_SLOT = 1088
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

local function surface(slot)
    -- The speaker's name, drawn before the page's first piece (nothing for narration).
    if mem.s32(slot + 12) == NAME_SLOT then
        local text = mem.cstr(slot + TEXT_AT, TEXT_MAX) or ""
        name = text ~= "" and text or nil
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
