-- reader: title 名探偵コナン 過去からの前奏曲
-- reader: reads Upper-screen story text with furigana and known speakers
-- reader: version TMKJ (Japan)
-- reader: no hooks
-- reader: touch game

if mem.u32(0x02004000) ~= 0xE3A00001 or mem.u32(0x02004004) ~= 0xE3540000
    or mem.u32(0x02004008) ~= 0x13A00000 or mem.u32(0x0200400C) ~= 0xE8BD8010 then
    error("TMKJ: unrecognised ARM9 code")
end

local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

local function kanji(ch)
    if not ch then return false end
    local code = utf8.codepoint(ch)
    return (code >= 0x4e00 and code <= 0x9fff) or code == 0x3005
end

-- The start offsets count the leading E001 marker and the newline. Each
-- four-byte record indexes a separate contiguous string of readings.
local function readings()
    local ruby = {}
    for i = 0, 7 do
        local pos, start, len = mem.read(0x02340FC0 + 4*i, 3):byte(1, 3)
        if len == 0 or start + len > 96 then break end
        ruby[pos] = text.utf16le(mem.read(0x02340EF0 + 2*start, 2*len))
    end
    return ruby
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    local n = mem.u32(0x02340A84)
    if mem.u32(0x023480B4) ~= 1 or mem.u32(0x02340A7C) ~= 0x02340E80
        or mem.u16(0x02340E80) ~= 0xE001 or n < 3 or n > 48 then return clear() end
    local raw = mem.read(0x02340E82, 2*(n-1))
    if raw:sub(-2) ~= "\n\0" then return clear() end
    if current == raw then return end
    local chars, cells, row, col = {}, {}, 0, 0
    for _, code in utf8.codes(text.utf16le(raw:sub(1,-3))) do
        chars[#chars+1] = utf8.char(code)
        if code == 10 then
            cells[#cells+1] = false
            row, col = row+1, 0
        else
            if row > 1 or col >= 18 then return clear() end
            cells[#cells+1] = {15 + 13*col, 153 + 21*row, 13, 13}
            col = col+1
        end
    end
    local b, ruby, i = reader.builder(), readings(), 1
    while i <= #chars do
        if ruby[i] then
            local last = i
            while kanji(chars[last+1]) and not ruby[last+1] do last = last+1 end
            b:add_ruby(table.concat(chars, "", i, last), ruby[i])
            i = last+1
        else
            b:add(chars[i])
            i = i+1
        end
    end
    current = raw
    local speaker = mem.u8(0x0233B324) == 3 and "毛利小五郎" or nil
    reader.emit{window="story", text=b:text(), ruby=b:ruby(), speaker=speaker}
    reader.layout("story", {screen="top", space={256,192}, glyphs=cells})
end)
