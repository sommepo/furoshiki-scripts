-- reader: no hooks
-- reader: console system4
-- reader: engine system4-sact2
-- reader: modules SACT2 MsgLogManager
-- reader: reads Dialogue, speakers and narration
--
-- Every System 4.0 game that shows its text with SACT2 and keeps its backlog in MsgLogManager
-- (AliceSoft's games of about 2003 to 2006: written with Rance VI, and Sengoku Rance reads with it), played in
-- xsystem4's core. A game with no script of its own is read by this one when its .ain names
-- both libraries; a game's own script asks for it with "-- reader: uses system4-sact2".
--
-- The core has no processor: the engine writes what it shows into a block that the core shows
-- as its memory (xsystem4-upstream/src/libretro_frontend.h, struct lr_text_memory, from
-- 0x10000000), and this script reads its part events once a frame.
--
-- The game keeps its backlog in MsgLogManager: for each page it adds the lines as strings of
-- type 1001 (a speaker's line first, as 【name】), a number of type 1101 at each line's end and
-- one of type 1102 when the page is whole. Then it types the same lines onto a sprite of its
-- message window with SACT2's SP_TextDraw, a character at a time. So the page is known from
-- the backlog, and the text and each character's place from the sprite that types it. Text
-- drawn on sprites but never added to the backlog (battle status lines, menus) is not read.
-- A reading the game types after a word in a smaller font, between two hyphens (Sengoku Rance:
-- 戦場-ｲｸｻﾊﾞ-), is reported as that word's ruby and left out of the text.
-- The types 1001, 1101 and 1102 are the game code's own numbers, seen in Rance VI: a game of
-- the era that numbers its backlog differently needs them changed in a script of its own.

local BASE = 0x10000000
local MAGIC = 0x52345358
local SPRITE_TEXT, SPRITE_CLEAR, LOG_STRING, LOG_INT = 10, 11, 13, 14
local LOG_LINE_TEXT, LOG_LINE_END, LOG_PAGE_END = 1001, 1101, 1102
local SETTLE_FRAMES = 30   -- a page with no new character for this long is whole

local CHAR = "[%z\1-\127\194-\244][\128-\191]*"

local function length(s)
    local n = 0
    for _ in s:gmatch(CHAR) do n = n + 1 end
    return n
end

local seen_serial = nil    -- the event ring's serial read up to; nil before the first frame
local lines = {}           -- the backlog's lines of the page being added
local page = nil           -- { speaker, need, sprite, chars, last_frame, emitted }

-- Whether a character is a kanji (U+4E00 to U+9FFF, or the repeat mark 々).
local function kanji(c)
    local lead = c:byte(1)
    return (#c == 3 and lead >= 0xE4 and lead <= 0xE9) or c == "々"
end

-- A reading the game types after a word, in a smaller font between two hyphens
-- (戦場-ｲｸｻﾊﾞ-): the index of its closing hyphen when one begins at chars[i], after `before`.
local function reading_end(chars, i, before)
    local open = chars[i]
    if open.text ~= "-" or not before or open.box[4] >= before.box[4] or not kanji(before.text) then
        return nil
    end
    for j = i + 1, #chars do
        if chars[j].box[4] ~= open.box[4] then return nil end
        if chars[j].text == "-" then return j > i + 1 and j or nil end
    end
    return nil
end

local function emit()
    if not page or page.emitted or #page.chars == 0 then return end
    local text, glyphs, ruby, row_y, skip_row = {}, {}, {}, nil, nil
    if page.speaker then
        -- Rance VI types the speaker's name as the message's first row; Sengoku Rance shows
        -- it elsewhere and the first row is speech. The row is left out only when it is the name.
        local first_y, row = page.chars[1].box[2], {}
        for _, c in ipairs(page.chars) do
            if c.box[2] ~= first_y then break end
            row[#row + 1] = c.text
        end
        local name = table.concat(row)
        if name == page.speaker or name == "【" .. page.speaker .. "】" then skip_row = first_y end
    end
    local i, last = 1, nil
    while i <= #page.chars do
        local c = page.chars[i]
        local close = c.box[2] ~= skip_row and reading_end(page.chars, i, last)
        if close then
            -- The reading belongs to the kanji before it: a ruby span, not part of the text.
            local parts, base = {}, 0
            for j = i + 1, close - 1 do parts[#parts + 1] = page.chars[j].text end
            while base < #text and kanji(text[#text - base]) do base = base + 1 end
            ruby[#ruby + 1] = { #text - base, base, table.concat(parts) }
            i = close
        elseif c.box[2] ~= skip_row then
            if row_y and c.box[2] ~= row_y then
                text[#text + 1] = "\n"
                glyphs[#glyphs + 1] = false
            end
            row_y = c.box[2]
            text[#text + 1] = c.text
            glyphs[#glyphs + 1] = c.box[3] > 0 and c.box or false
            last = c
        end
        i = i + 1
    end
    local joined = table.concat(text)
    if joined == "" then return end
    local space = { mem.u32(BASE + 8), mem.u32(BASE + 12) }
    reader.emit({ text = joined, speaker = page.speaker, window = "message", ruby = #ruby > 0 and ruby or nil })
    reader.layout("message", { space = space, glyphs = glyphs })
    page.emitted = true
end

-- Whether the rows typed so far begin with the speaker's name, whole or still being typed.
-- Rance VI types the name as the message's first row; Sengoku Rance draws it on another sprite.
local function name_first()
    local first_y, row = page.chars[1].box[2], {}
    for _, c in ipairs(page.chars) do
        if c.box[2] ~= first_y then break end
        row[#row + 1] = c.text
    end
    local typed = table.concat(row)
    local plain, marked = page.speaker, "【" .. page.speaker .. "】"
    return plain:sub(1, #typed) == typed or marked:sub(1, #typed) == typed
end

local function close_page()
    if page then
        emit()
        reader.layout("message", nil)
    end
    page = nil
end

local function page_whole()
    close_page()
    local speaker, need, body = nil, 0, 0
    for i, line in ipairs(lines) do
        local name = i == 1 and line:match("^【(.+)】$")
        if name then speaker = name else body = body + length(line) end
        need = need + length(line)
    end
    if need > 0 then
        page = { speaker = speaker, need = need, body = body, chars = {}, emitted = false }
    end
    lines = {}
end

local function event(kind, part, value, box, text)
    if kind == LOG_STRING and value == LOG_LINE_TEXT then
        if #lines == 0 or lines.ended then
            lines[#lines + 1] = text
            lines.ended = false
        else
            lines[#lines] = lines[#lines] .. text
        end
    elseif kind == LOG_INT and value == LOG_LINE_END then
        lines.ended = true
    elseif kind == LOG_INT and value == LOG_PAGE_END then
        page_whole()
    elseif kind == SPRITE_TEXT and page and not page.emitted and text ~= "" then
        -- The message sprite is the first one drawn on once the page is whole. Not every line
        -- of the backlog is typed there (a heading such as ★★ 冒険功績ＧＥＴ！ ★★ is not), so
        -- the page is also whole when that sprite is cleared or stops for a while.
        if not page.sprite then page.sprite = part end
        if part == page.sprite then
            page.chars[#page.chars + 1] = { text = text, box = box }
            page.last_frame = reader.frame()
            if #page.chars >= page.need then
                emit()
            elseif page.speaker and #page.chars >= page.body and not name_first() then
                -- The name is not typed here, so the speech alone is the whole page. Without
                -- this the page waited for the settle time and could not be looked up at once.
                emit()
            end
        end
    elseif kind == SPRITE_CLEAR and page and part == page.sprite and #page.chars > 0 then
        close_page()
    end
end

reader.on_frame(function()
    if mem.u32(BASE) ~= MAGIC then return end
    if not seen_serial then
        -- Start where the ring is: after the script is loaded again, the events before it
        -- would be read without the page they belong to.
        seen_serial = mem.u32(BASE + 32)
    end
    local serial = mem.u32(BASE + 32)
    local slots, size, base = mem.u32(BASE + 36), mem.u32(BASE + 40), mem.u32(BASE + 44)
    for s = math.max(seen_serial + 1, serial - slots + 1), serial do
        local slot = base + (s % slots) * size
        if mem.u32(slot) == s then
            local kind = mem.u32(slot + 4)
            if kind >= SPRITE_TEXT and kind <= LOG_INT then
                local box = { mem.s32(slot + 20), mem.s32(slot + 24), mem.s32(slot + 28), mem.s32(slot + 32) }
                event(kind, mem.s32(slot + 8), mem.s32(slot + 12), box, mem.cstr(slot + 48, 464) or "")
            end
        end
    end
    seen_serial = serial
    if page and not page.emitted and page.last_frame and reader.frame() - page.last_frame >= SETTLE_FRAMES then
        emit()
    end
end)
