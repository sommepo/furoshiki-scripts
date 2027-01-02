-- reader: no hooks
-- reader: title 11eyes CrossOver
-- reader: reads Story text and furigana
-- reader: version ULJM-05574 (Japan)
-- The message format and the lead to the buffer came from LunaTranslator's
-- LunaHook (ppsspp_1.cpp, ULJM05574). Read the finished message each frame
-- so that loading a save state in the middle of a page works too.

if reader.build_id ~= "6163A66C" then error("Expected ULJM-05574 EBOOT 6163A66C") end

local function parse(raw)
    local s = text.sjis(raw):gsub("%%N", "")
    local b, pos = reader.builder(), 1
    while true do
        local first, last, base, reading = s:find("%%RS(.-)%%RT(.-)%%RE", pos)
        if not first then break end
        b:add(s:sub(pos, first - 1))
        b:add_ruby(base, reading)
        pos = last + 1
    end
    b:add(s:sub(pos))
    return b:text(), b:ruby()
end

-- The page keeps older messages above the current one. Work backwards
-- from the last row. Each glyph has its horizontal position in game pixels.
-- Ruby belongs to its base character, never a separate lookup target.
local function positions(count, row, n)
    local cells, previous = {}, 480
    for i = count - 1, 0, -1 do
        local p = 0x08EFDCAC + i * 64
        if mem.u32(p + 24) == 0 then
            local x = mem.u32(p)
            if x >= previous then row = row - 1 end
            if row < 1 or x >= 460 then return end
            cells[n] = { 19 + x, 41 + (row - 1) * 24, 14, 14 }
            previous, n = x, n - 1
            if n == 0 then return cells, i end
        end
    end
end

local page, last, visible = {}, nil, false
local function display(show)
    if visible == show then return end
    for _, entry in ipairs(page) do
        reader.layout(entry.window, show and entry.layout or nil)
    end
    visible = show
end

reader.on_frame(function()
    -- The allocated count can include a trailing slot from the old line.
    -- Use the number of glyphs the game has actually drawn.
    local total = mem.u32(0x08EFDC64)
    if not total or total == 0 or total > 448 then
        display(false)
        page, last = {}, nil
        return
    end
    -- The message flag also drops for one frame between two pieces of
    -- the same page. Only the glyph count clearing means the page is gone.
    if mem.u32(0x08EED270) ~= 1 then
        display(false)
        return
    end
    if mem.u32(0x08EED240) ~= 0 or mem.u32(0x08EED238) ~= 0 then
        display(false)
        return
    end
    if mem.u32(0x08EED280) ~= 3 then return end
    local raw = mem.cstr(0x08EED2A0, 1024)
    if not raw or raw == "" then return end
    if last == raw and page[#page].count == total then
        display(true)
        return
    end

    local line, ruby = parse(raw)
    if line == "" then return end
    local cells, start = positions(total, mem.u32(0x08EFDC80), text.len(line))
    if not cells or not last or start ~= page[#page].count then
        display(false)
        page = {}
    end
    local window = "story" .. (#page + 1)
    reader.emit{ window = window, text = line, ruby = ruby }
    page[#page + 1] = { window = window, count = total,
        layout = cells and { space = {480, 272}, glyphs = cells } }
    last, visible = raw, false
    display(true)
end)
