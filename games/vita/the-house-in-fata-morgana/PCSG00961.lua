-- reader: no hooks
-- reader: api 1
-- reader: title ファタモルガーナの館 -COLLECTED EDITION- (The House in Fata Morgana)
-- reader: reads Narration, dialogue, and furigana
-- reader: version PCSG00961, 1.00 (Japan)
-- HuneX keeps the byte count immediately before the live Shift-JIS message.
-- EC 4E followed by @p selects the centered line. EC 4D inserts a pause.
-- Furigana is <reading>base|, as in 時計仕掛けのレイライン (PCSG01015), a game of the same engine.
-- The opening credits, menu labels and illustrated captions are pictures.
-- Names, choices and other window styles are not read.

if reader.build_id ~= "FC89EFB4" then error("Expected PCSG00961 1.00 (FC89EFB4)") end

local BASE = reader.base
local LENGTH = BASE + 0x22E87E
local WINDOW = BASE + 0x14C158
local MENU = BASE + 0x15B260
local STATE = BASE + 0x22EB14 -- 0x501 during reveal, 0x540 at the prompt

local last, visible, parts = nil, false, {}
local function hide()
    if visible then
        for _, part in ipairs(parts) do reader.layout(part.window, nil) end
    end
    visible = false
end

reader.on_frame(function()
    local size = mem.u16(LENGTH)
    if not size or size == 0 or size >= 400 then
        last = nil
        return hide()
    end
    if mem.u32(WINDOW) ~= 0x3F800000 or mem.u32(MENU) ~= 0 or mem.u32(STATE) ~= 0x540 then
        return hide()
    end
    local raw = mem.read(LENGTH + 2, size)
    if not raw or raw:find("\0", 1, true) then return hide() end
    if last == raw and visible then return end
    local centered = raw:sub(1, 4) == "\xEC\x4E@p"
    local body = centered and raw:sub(5) or raw
    body = body:gsub("\xEC\x4D", "")
    local line = text.sjis(body)
    if not line or line == "" then return hide() end

    -- The second-person marker is expanded by the game after this buffer.
    line = line:gsub("＊Ｂ", "あなた")

    -- Take the readings out of the line. Their offsets count drawn characters,
    -- so a row break (^) is left out. A reading of dots is an emphasis mark.
    local plain, readings, drawn, pos = {}, {}, 0, 1
    local function add(s)
        plain[#plain + 1] = s
        drawn = drawn + text.len((s:gsub("%^", "")))
    end
    while true do
        local first, final, reading, base = line:find("<([^<>|]+)>([^<>|]+)|", pos)
        if not first then break end
        add(line:sub(pos, first - 1))
        local at = drawn
        add(base)
        if (reading:gsub("・", "")) ~= "" then
            readings[#readings + 1] = { at, drawn - at, reading }
        end
        pos = final + 1
    end
    add(line:sub(pos))
    line = table.concat(plain)
    if line:find("[@<>|]") then return hide() end

    -- The centered text sits just to the left of screen center to leave
    -- space for the advance prompt. Round each edge separately.
    local cells, pitch = {}, 22.4
    local row, column = 0, 0
    local left = centered and 470 - text.len(line) * pitch / 2 or 90
    for _, code in utf8.codes(line) do
        if code == string.byte("^") then
            row, column = row + 1, 0
        else
            if column == 34 then row, column = row + 1, 0 end
            if row >= 3 then return hide() end
            local x = math.floor(left + column * pitch + 0.5)
            column = column + 1
            cells[#cells + 1] = { x, 451 + 35 * row, math.floor(left + column * pitch + 0.5) - x, 26 }
        end
    end
    if #cells == 0 then return hide() end
    line = line:gsub("%^", "")
    -- A click can add a second sentence to the same page. Keep the
    -- first sentence clickable without sending it to the reader twice.
    if last ~= raw then
        local start = 0
        if last and raw:sub(1, #last) == last and #parts > 0 then
            start = parts[#parts].finish
        else
            hide()
            parts = {}
        end
        if #cells <= start then return hide() end
        local window, ruby = "story" .. (#parts + 1), {}
        for _, r in ipairs(readings) do
            if r[1] >= start then ruby[#ruby + 1] = { r[1] - start, r[2], r[3] } end
        end
        reader.emit{ window = window, text = line:sub(utf8.offset(line, start + 1)), ruby = ruby }
        parts[#parts + 1] = { window = window, finish = #cells }
    end
    local first = 1
    for _, part in ipairs(parts) do
        local glyphs = {}
        for i = first, part.finish do glyphs[#glyphs + 1] = cells[i] end
        reader.layout(part.window, { space = { 960, 544 }, glyphs = glyphs })
        first = part.finish + 1
    end
    last, visible = raw, true
end)
