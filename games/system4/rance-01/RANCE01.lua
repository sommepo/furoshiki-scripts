-- reader: no hooks
-- reader: console system4
-- reader: title ランス01
-- reader: reads Dialogue, speakers and narration
-- reader: version Rance01.ain (Japan)
--
-- Rance 01 -光をもとめて- (AliceSoft, 2013), the Japanese release, played in xsystem4's core.
--
-- The core has no processor: the engine writes what it shows into a block that the core shows
-- as its memory (xsystem4-upstream/src/libretro_frontend.h, struct lr_text_memory, from 0x10000000), and
-- this script reads its part events once a frame.
--
-- The game draws a page one character at a time, each character a part of its own given its
-- text with Parts_SetText (part numbers from 1000000000 up, one after another), at its place in
-- the game's 1024x768 view. When the page is typed out, the next part number is made and shown:
-- the mark that waits for the click. On the click every character's part is released.
-- A speaker's name plate is part 1007 with the picture システム／名札／<name>; it is released at
-- every page and made again when someone speaks, so narration has none.

local BASE = 0x10000000
local MAGIC = 0x52345358
local TEXT_SET, LINK, RELEASE, SHOW, CG = 1, 2, 3, 4, 5
local FIRST_TEXT_PART = 1000000000
local SETTLE_FRAMES = 30   -- a page with no new character for this long is whole

-- The plate's picture says a short name; the plate itself shows the full one.
local FULL_NAMES = {
    ["キース"] = "キース・ゴールド",
}

local seen = nil           -- the part ring's serial read up to; nil before the first frame
local speaker = nil
local plate_part = nil
local page = nil           -- { chars = {...}, last_part, last_frame, emitted }

local function single_character(s)
    return s ~= "" and utf8.len(s) == 1
end

local function emit()
    if not page or page.emitted or #page.chars == 0 then return end
    local text, glyphs, row_y = {}, {}, nil
    for _, c in ipairs(page.chars) do
        if row_y and c.box[2] ~= row_y then
            text[#text + 1] = "\n"
            glyphs[#glyphs + 1] = false
        end
        row_y = c.box[2]
        text[#text + 1] = c.text
        glyphs[#glyphs + 1] = c.box[3] > 0 and c.box or false
    end
    local space = { mem.u32(BASE + 8), mem.u32(BASE + 12) }
    reader.emit({ text = table.concat(text), speaker = page.speaker, window = "message" })
    reader.layout("message", { space = space, glyphs = glyphs })
    page.emitted = true
end

local function close_page()
    if not page then return end
    emit()
    reader.layout("message", nil)
    page = nil
end

local function event(s, kind, part, value, box, text)
    if kind == TEXT_SET then
        if part >= FIRST_TEXT_PART and single_character(text) then
            if not page or page.emitted then
                close_page()
                page = { chars = {}, speaker = speaker, emitted = false }
            end
            page.chars[#page.chars + 1] = { text = text, box = box }
            page.last_part = part
            page.last_frame = reader.frame()
        end
    elseif kind == SHOW then
        if value == 1 and page and page.last_part and part == page.last_part + 1 then
            emit()
        end
    elseif kind == RELEASE then
        if part == -1 then
            close_page()
            speaker, plate_part = nil, nil
        elseif part == plate_part then
            speaker, plate_part = nil, nil
        elseif page and part >= FIRST_TEXT_PART and part <= (page.last_part or -1) then
            close_page()
        end
    elseif kind == CG then
        local name = text:match("^システム／名札／(.+)$")
        if name then
            speaker = FULL_NAMES[name] or name
            plate_part = part
            if page and not page.emitted and #page.chars == 0 then page.speaker = speaker end
        end
    end
end

reader.on_frame(function()
    if mem.u32(BASE) ~= MAGIC then return end
    if not seen then
        -- Start where the ring is: at a game's start it is empty, and after the script is
        -- loaded again the events before it would be read without the page they belong to.
        seen = mem.u32(BASE + 32)
    end
    local serial = mem.u32(BASE + 32)
    local slots, size, base = mem.u32(BASE + 36), mem.u32(BASE + 40), mem.u32(BASE + 44)
    for s = math.max(seen + 1, serial - slots + 1), serial do
        local slot = base + (s % slots) * size
        if mem.u32(slot) == s then
            local kind, part, value = mem.u32(slot + 4), mem.s32(slot + 8), mem.s32(slot + 12)
            local box = { mem.s32(slot + 20), mem.s32(slot + 24), mem.s32(slot + 28), mem.s32(slot + 32) }
            local text = (kind == TEXT_SET or kind == CG) and (mem.cstr(slot + 48, 464) or "") or ""
            event(s, kind, part, value, box, text)
        end
    end
    seen = serial
    if page and not page.emitted and page.last_frame and reader.frame() - page.last_frame >= SETTLE_FRAMES then
        emit()
    end
end)
