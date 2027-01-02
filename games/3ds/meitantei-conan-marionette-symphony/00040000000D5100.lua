-- reader: title 名探偵コナン マリオネット交響曲
-- reader: version 00040000000D5100 (Japan)
-- reader: reads Opening narration blocks and furigana on the upper screen
-- reader: no hooks
-- reader: touch game

if mem.u32(0x00100000) ~= 0xEB000007 or mem.u32(0x00100004) ~= 0xEB0012A1
    or mem.u32(0x00100008) ~= 0xEB0012D3 or mem.u32(0x0010000C) ~= 0xEB0012DE then
    error("Marionette Symphony: unrecognised ARM code")
end

-- The opening composes several independent blocks on the same picture.
-- Only use slots seen in this mode. The line objects point at separately
-- allocated length-prefixed UTF-16 buffers. X positions are in a parallel
-- array. The underscore before the right-aligned line is not drawn.
local blocks = {
    {slot=2, y=36}, {slot=7, y=63, single=true}, {slot=8, y=99},
    {slot=10, y=99}, {slot=14, y=192}, {slot=18, y=192},
}

local function line(i)
    local p = mem.u32(0x00362420 + 4*i)
    if not p or p < 0x08000000 or p > 0x08FFFFE0 or mem.u32(p) ~= 0x002C8148 then return end
    local buf = mem.u32(p+4)
    if not buf or buf < 0x08000000 or buf > 0x08FFFE00 then return end
    local n = mem.u32(buf)
    if not n or n < 2 or n > 80 or mem.u16(buf+6+2*n) ~= 10 then return end
    local x = mem.u32(0x00362480 + 4*i)
    if x < 1 or x >= 400 then return end
    return mem.read(buf+8, 2*n-2), x
end

-- In these buffers the reading is bracketed by DEAD and BEEF halfwords.
-- Infer its end in the base text from adjacent kanji and the next marker.
local function append(b, cells, raw, x, y)
    local i = 1
    while i <= #raw do
        local ruby
        if raw:sub(i,i+1) == "\xAD\xDE" then
            local j = raw:find("\xEF\xBE", i+2, true)
            if not j or j+2 > #raw or (j-i)%2 ~= 0 then return false end
            ruby = text.utf16le(raw:sub(i+2,j-1))
            i = j+2
        end
        local start = i
        repeat
            if x+16 > 400 then return false end
            cells[#cells+1] = {x, y, 16, 16}
            x, i = x+16, i+2
            local hi = raw:byte(i+1)
        until not ruby or not hi or hi < 0x4E or hi > 0x9F
        local base = text.utf16le(raw:sub(start,i-1))
        if ruby then b:add_ruby(base, ruby) else b:add(base) end
    end
    return true
end

local function clear(block)
    if block.current then reader.layout(block.slot, nil) end
    block.current = nil
end

local function update(block)
    local first, x = line(block.slot)
    if not first then return clear(block) end
    local second, x2
    if not block.single then
        second, x2 = line(block.slot+1)
        if not second then return clear(block) end
    end
    local key = first .. (second or "")
    if key == block.current then return end
    clear(block)
    local b, cells = reader.builder(), {}
    if not append(b, cells, first, x, block.y) then return end
    if second then
        b:add("\n")
        cells[#cells+1] = false
        if not append(b, cells, second, x2, block.y+27) then return end
    end
    block.current = key
    reader.emit{window=block.slot, text=b:text(), ruby=b:ruby()}
    reader.layout(block.slot, {screen="top", space={400,240}, glyphs=cells})
end

local function reset()
    for _, block in ipairs(blocks) do clear(block) end
end
reader.on_state_loaded(reset)
reader.on_frame(function()
    if mem.u32(0x0851DAC8) ~= 1 then return reset() end
    for _, block in ipairs(blocks) do update(block) end
end)
