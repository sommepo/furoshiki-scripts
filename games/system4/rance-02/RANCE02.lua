-- reader: no hooks
-- reader: console system4
-- reader: title ランス02
-- reader: reads Dialogue, speakers and narration
-- reader: version ランス０２.ain 1.01 (Japan, Rance 35th Anniversary Box)
--
-- Rance 02 -反逆の少女たち- (AliceSoft, 2009), the Japanese release, played in xsystem4's core.
--
-- The core has no processor: the engine writes what it shows into a block that the core shows
-- as its memory (xsystem4-upstream/src/libretro_frontend.h, struct lr_text_memory, from 0x10000000), and
-- this script reads its event ring once a frame.
--
-- The game is older than Rance 01 and draws with StoatSpriteEngine: every character of a page
-- is a character sprite of its own (CharSprite_SetChar, then its place), typed out one a frame
-- in the game's 800x600 view. When the page is typed out, the click mark ▼ is set on another
-- character sprite. The title menu and other buttons are character sprites too, so only the
-- characters that follow a line the game writes to its backlog are read.
--
-- The backlog (ADVLogList) gets each line of a page as it is shown. A spoken line is preceded
-- by the speaker's name as its own line, 【name】, and a new page starts at each click.

local BASE = 0x10000000
local MAGIC = 0x52345358
local CHAR_SET, LOG = 6, 9
local LOG_TEXT, LOG_LINE, LOG_PAGE = 0, 1, 2
local CLICK_MARK = "▼"
local SETTLE_FRAMES = 30   -- a page with no new character for this long is whole

local seen = nil           -- the event ring's serial read up to; nil before the first frame
local speaker = nil        -- the name from the backlog, for the page it comes before
local page = nil           -- { chars = {...}, speaker, last_frame, emitted }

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

local function event(kind, part, value, box, text)
    if kind == LOG then
        if value == LOG_TEXT then
            local name = text:match("^【(.+)】$")
            if name then
                speaker = name
                if page and not page.emitted and #page.chars == 0 then page.speaker = name end
            elseif text ~= "" then
                if not page or page.emitted then
                    close_page()
                    page = { chars = {}, speaker = speaker, emitted = false }
                end
            end
        elseif value == LOG_PAGE then
            close_page()
            speaker = nil
        end
    elseif kind == CHAR_SET then
        if page and not page.emitted and text ~= "" then
            if text == CLICK_MARK then
                emit()
            else
                page.chars[#page.chars + 1] = { text = text, box = box }
                page.last_frame = reader.frame()
            end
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
            if kind == CHAR_SET or kind == LOG then
                local box = { mem.s32(slot + 20), mem.s32(slot + 24), mem.s32(slot + 28), mem.s32(slot + 32) }
                event(kind, part, value, box, mem.cstr(slot + 48, 464) or "")
            end
        end
    end
    seen = serial
    if page and not page.emitted and page.last_frame and reader.frame() - page.last_frame >= SETTLE_FRAMES then
        emit()
    end
end)
