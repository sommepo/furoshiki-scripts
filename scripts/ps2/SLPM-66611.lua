-- reader: no hooks
-- reader: title 智代アフター ～It's a Wonderful Life～ CS Edition (Tomoyo After)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-66611, disc version 1.01
-- reader: touch press
-- reader: buttons start square triangle up down circle cross
--
-- Like CLANNAD, the engine copies Shift-JIS into a fixed message buffer.
-- This version draws a separate nameplate selected by a number after the buffer.
if reader.build_id ~= "42E05BAF" then
    error("Tomoyo After SLPM-66611 requires program 42E05BAF, got " .. tostring(reader.build_id))
end

local SPEAKERS = {
    [0] = "朋也", [1] = "智代", [2] = "声", [3] = "鷹文",
    [4] = "親方", [5] = "初老の男", [6] = "智代・朋也",
    [7] = "女の子", [8] = "とも",
}
local function read(at, size)
    return (mem.read(at, size) or ""):match("^[^%z]*")
end

-- Punctuation can occupy the margin. A small kana takes the preceding
-- character to the next row with it. Neither wrap interrupts a word.
local function place(raw, x, y)
    local chars = text.sjis(raw)
    local cells, col = {}, 0
    local indent = chars:sub(1, 3) == "「" and 1 or 0
    for at, code in utf8.codes(chars) do
        local c = utf8.char(code)
        local next_char = chars:sub(at + #c, at + #c + 2)
        local hang = col == 26 and ("。、！？"):find(c, 1, true)
        local early = col == 25 and #next_char == 3 and ("ぁぃぅぇぉっゃゅょァィゥェォッャュョ"):find(next_char, 1, true)
        if early or (col >= 26 and not hang) then
            col, y = indent, y + 25
        end
        cells[#cells + 1] = { x + col * 22.1, y, 22.1, 24 }
        col = col + 1
    end
    return chars, cells
end

-- A selection replaces the message. The eight 100-byte slots precede the count.
local choice, cursor
local function answers()
    local count = mem.u16(0x2ffa08) or 0
    if count < 1 or count > 8 then return end
    if not choice then
        local rows, cells = {}, {}
        for i = 1, count do
            local raw = read(0x2ff6e8 + (i - 1) * 100, 100)
            if raw == "" then return end
            local row, placed = place(raw, 34, 350 + (i - 1) * 25.5)
            rows[i] = row
            if i > 1 then cells[#cells + 1] = false end
            for _, cell in ipairs(placed) do cells[#cells + 1] = cell end
        end
        local body = table.concat(rows, "\n")
        reader.emit{ text = body, window = "choice", channel = "choice", id = "choice:" .. text.hash(body) }
        reader.layout("choice", { space = { 640, 448 }, glyphs = cells })
        choice = true
    end
    local at = mem.u16(0x599e7e) or 0xffff
    if at >= count then at = -1 end
    if at ~= cursor and reader.cursor then reader.cursor(at) end
    cursor = at
end

local previous, visible
reader.on_state_loaded(function()
    previous, visible, choice, cursor = nil, nil, nil, nil
end)

reader.on_frame(function()
    local state = mem.u32(0x2ffa10) or 0
    -- The system menu and backlog leave the script waiting underneath.
    local covered = mem.u16(0x22661e) ~= 0 or mem.u32(0x58e6f8) ~= 0
    local choosing = not covered and state & 0x10 ~= 0
    if choice and not choosing then
        reader.layout("choice", nil)
        if reader.cursor then reader.cursor(nil) end
        choice, cursor = nil, nil
    end
    -- Bit 6 is set at the wait after the typewriter finishes.
    if covered or choosing or state & 0x40 == 0 or mem.u32(0x22eedc) ~= 1 then
        if visible then reader.layout("message", nil) end
        visible = false
        if choosing then answers() end
        return
    end
    -- The script position distinguishes identical consecutive messages.
    local raw = read(0x2ff228, 600)
    if raw == "" then return end
    local key = tostring(mem.u32(0x2ffcfc)) .. ":" .. text.hash(raw)
    if visible and key == previous then return end
    local chars, cells = place(raw, 24, 351)
    if previous ~= key then
        reader.emit{ text = chars, speaker = SPEAKERS[mem.u16(0x2ff484)], window = "message", id = key }
    end
    reader.layout("message", { space = { 640, 448 }, glyphs = cells })
    previous, visible = key, true
end)
