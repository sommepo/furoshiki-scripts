-- reader: no hooks
-- reader: console kirikiri
-- reader: title 対魔忍ムラサキ～くノ一傀儡奴隷に堕つ～ (Taimanin Murasaki Kunoichi Kairai Dorei ni Otsu)
-- reader: reads Untested KAG page parser for dialogue, narration, speakers, ruby and choices
-- reader: version Japanese PC, KiriKiri 2, LBK-30040.exe with data.xp3
-- reader: no layout The offline adapter has no glyph positions.
--
-- Untested in Furoshiki. These notes come from the installed scenario files.
-- Use newgame.ks for the main story. The archive also has a sample
-- scenario with a NAME_M2 plate, so handle that spelling separately.
-- Adjacent ruby tags are frequent. Check that each applies to the next
-- code point after wrapped lines are joined. Test the four main prompts
-- separately from the sample scenario when the core becomes available.
-- Config.tjs specifies 800x600. Verify the actual viewport in game.

-- The ID combines the executable name with a fingerprint of data.xp3.
-- Recompute it with Identify::Kirikiri::IdOf for another edition.
if reader.game_id ~= "LBK30040_5841DFAD" then
    error("Unexpected game ID for Taimanin Murasaki Kunoichi Kairai Dorei ni Otsu")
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

-- The prompt, files and jump targets are metadata. Emit one row per
-- numbered answer, following the same choice channel as NScripter.
local function choices(tag)
    local list = {}
    for number, label in tag:gmatch('%ssel_(%d+)%s*=%s*"([^"]+)"') do
        if tonumber(number) ~= #list + 1 then return end
        list[#list + 1] = label
    end
    if #list > 0 then
        return { window = "choice", channel = "choice", text = table.concat(list, "\n") }
    end
end

-- One executed snippet through the wait, before KAG expands its macros.
-- Ignore comments, labels and command lines. Remove continuation markers
-- without adding spaces to Japanese words split across physical lines.
local function parse_page(source)
    local lines = {}
    for line in source:gmatch("[^\r\n]+") do
        if not line:find("^[;*@]") then
            lines[#lines + 1] = line:gsub("\\$", "")
        end
    end
    source = table.concat(lines)
    local speaker, b = nil, reader.builder()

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
        if tag:find("^%[SELECT_CENTER%s") then
            return choices(tag)
        elseif tag == "[T_NEXT]" then
            if b:length() == 0 then return end
            return { window = "message", text = b:text(), speaker = speaker, ruby = b:ruby() }
        elseif tag == "[NAME_TIPS_OFF]" or tag == "[cm]" then
            speaker = nil
        elseif tag:find("^%[NAME_[WM]%s") or tag:find("^%[NAME_M2%s") then
            speaker = tag:match('%sn%s*=%s*"([^"]+)"')
        elseif tag:find("^%[ruby%s") then
            local reading = tag:match('%stext%s*=%s*"([^"]+)"')
            if not reading or pos > #source or source:sub(pos, pos) == "[" then return end
            local after = utf8.offset(source, 2, pos) or (#source + 1)
            b:add_ruby(source:sub(pos, after - 1), reading)
            pos = after
        end
    end
    -- A partially typed message has no terminating wait yet.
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
