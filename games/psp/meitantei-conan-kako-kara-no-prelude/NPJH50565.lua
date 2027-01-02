-- reader: title 名探偵コナン 過去からの前奏曲
-- reader: reads Story dialogue with furigana and known speakers
-- reader: version NPJH50565 (Japan)
-- reader: no hooks

if reader.build_id ~= "908AC313" then error("NPJH50565: unexpected build") end

local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

-- The two 404-byte records count UTF-16 units, including the trailing LF.
local function row(addr)
    local n = mem.u32(addr)
    if n > 200 then return nil end
    if n == 0 then return "" end
    if mem.u16(addr + 2*n + 2) ~= 10 then return nil end
    return mem.read(addr + 4, 2*n - 2)
end

-- Readings are delimited by DEAD and BEEF before the base character.
-- A reading extends over adjacent kanji up to the next reading marker.
local function append(b, cells, line, y)
    local i, col = 1, 0
    while i <= #line do
        local ruby
        if line:sub(i,i+1) == "\xAD\xDE" then
            local j = line:find("\xEF\xBE", i+2, true)
            if not j or j+2 > #line or (j-i)%2 ~= 0 then return false end
            ruby = text.utf16le(line:sub(i+2,j-1))
            i = j+2
        end
        local start = i
        repeat
            cells[#cells+1] = {40 + col*18, y, 18, 18}
            col, i = col+1, i+2
            local hi = line:byte(i+1)
        until not ruby or not hi or hi < 0x4E or hi > 0x9F
        local base = text.utf16le(line:sub(start,i-1))
        if ruby then b:add_ruby(base, ruby) else b:add(base) end
    end
    return col <= 23
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    -- The advance icon disappears during printing and in the log.
    if mem.u32(0x09D372B8) ~= 1 then return clear() end
    local addr = mem.u32(0x0892A03C)
    if addr < 0x08800000 or addr > 0x09FFFC00 or mem.u32(addr+0x340) ~= addr then
        return clear()
    end
    local first, second = row(addr), row(addr+404)
    if not first or first == "" or not second then return clear() end
    local key = first .. "\n" .. second
    if current == key then return end
    local b, cells = reader.builder(), {}
    if not append(b, cells, first, 212) then return clear() end
    if second ~= "" then
        b:add("\n")
        cells[#cells+1] = false
        if not append(b, cells, second, 242) then return clear() end
    end
    current = key
    local speaker = mem.u32(addr+0x33C) == 3 and "毛利小五郎" or nil
    reader.emit{window="story", text=b:text(), ruby=b:ruby(), speaker=speaker}
    reader.layout("story", {space={480,272}, glyphs=cells})
end)
