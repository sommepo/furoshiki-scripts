-- reader: no hooks
-- reader: console kirikiri
-- reader: title 対魔忍 紅 (Taimanin Kurenai)
-- reader: reads Untested KAG page parser for dialogue, narration, speakers, ruby and choices
-- reader: version Japanese PC, KiriKiri Z, 対魔忍　紅.exe with data.xp3
-- reader: no layout The offline adapter has no glyph positions.
--
-- Untested in Furoshiki. These notes come from the installed scenario files.
-- Kurenai can put voice= on a character command. Read the separate
-- bracketed plate, since scene and sprite commands also use Japanese tags.
-- Inline [base'reading] groups can cover several characters and can touch
-- one another. Preserve the base even if rubies are disabled in the UI.
-- Choice tags can include exp= side effects. Never run those expressions.

-- The ID combines the executable name with a fingerprint of data.xp3.
-- Recompute it with Identify::Kirikiri::IdOf for another edition.
if reader.game_id ~= "KR_D2867EAB" then
    error("Unexpected game ID for Taimanin Kurenai")
end

-- Core integration point. This is the offline test format, not a published
-- KiriKiri memory map. Like Rance 01, poll once per frame and only consume a
-- stable serial. Replace read_page when the core publishes its text block.
-- Verify its signature, bounds and encoding before reading. If it supplies
-- rendered runs, bypass parse_page and use the rendered speaker and glyphs.
local function read_page(previous)
    local block = reader.module("KAG_PAGE_V1")
    if not block or block.size < 8 then return end
    local serial = mem.u32(block.base)
    if not serial or serial == previous then return end
    local size = mem.u32(block.base + 4)
    if not size or size == 0 or size > math.min(block.size - 8, 16384) then return end
    local source = mem.read(block.base + 8, size)
    if not source or #source ~= size or mem.u32(block.base) ~= serial then return end
    if source:find("\0", 1, true) or not utf8.len(source) then return end
    return serial, source
end

-- Z supplies a paragraph rather than a T_NEXT macro. Keep the speaker
-- local to this paragraph so narration cannot inherit the last plate.
-- Selection labels are collected before the select command opens the menu.
local function parse_page(source)
    local lines, answers, speaker = {}, {}, nil
    for line in source:gmatch("[^\r\n]+") do
        local name = line:match("^【(.+)】$")
        if name then
            speaker = name
        elseif line:find("^%[seladd%s") then
            local label = line:match('%stext%s*=%s*"([^"]+)"')
            if not label then return end
            answers[#answers + 1] = label
        elseif line == "[select]" then
            if #answers == 0 then return end
            return { window = "choice", channel = "choice", text = table.concat(answers, "\n") }
        elseif not line:find("^[;*@]") then
            lines[#lines + 1] = line:gsub("\\$", "")
        end
    end
    if #answers > 0 then return end  -- choices are still being assembled
    source = table.concat(lines)
    local b = reader.builder()

    -- A balanced tag can contain nested indices. Never evaluate a tag.
    -- Keep ruby offsets in code points with the reader's own builder.
    local pos = 1
    while pos <= #source do
        local first = source:find("[", pos, true) or (#source + 1)
        local plain = source:sub(pos, first - 1)
        if b:length() == 0 then plain = plain:gsub("^　", "") end
        b:add(plain)
        if first > #source then break end
        local tag = source:match("^%b[]", first)
        if not tag then return end  -- incomplete capture
        pos = first + #tag
        -- Compact readings belong to the whole base. Ordinary Japanese
        -- control tags without the apostrophe have no text to display.
        local base, reading = tag:match("^%[([^%s%[%]']+)'([^%s%[%]']+)%]$")
        if base then b:add_ruby(base, reading) end
    end
    if b:length() > 0 then
        return { window = "message", text = b:text(), speaker = speaker, ruby = b:ruby() }
    end
end

-- Deduplicate by presentation, since identical text may be spoken twice.
-- Do not forget the serial when a menu temporarily hides this page.
local seen
reader.on_state_loaded(function() seen = nil end)
reader.on_frame(function()
    local serial, source = read_page(seen)
    if not serial then return end
    local line = parse_page(source)
    seen = serial
    if not line or not line.text:find("%S") then return end
    reader.emit(line)
    -- When glyphs are available, call reader.layout here with one cell per
    -- emitted code point. Clear it on hide and restore it without re-emitting.
end)
