-- reader: title 名探偵コナン 大英帝国の遺産
-- reader: reads Story message box and speaker names
-- reader: version SLPS-25426 (Japan)
-- reader: no hooks

if reader.build_id ~= "BFFC4507" then error("SLPS-25426: unexpected build") end

local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

-- Read the window's copy, not the queued line. Each line fades in separately
-- so wait for the ready flag and the first row at full opacity.
reader.on_state_loaded(clear)
reader.on_frame(function()
    if mem.u32(0x006916A4) ~= 1 or mem.u16(0x006917BC) ~= 0x80 then return clear() end
    local name = mem.read(0x006916A8, 32):match("^[^%z]*")
    local raw = mem.read(0x006916C8, 240):match("^[^%z]*")
    if raw == "" then return clear() end
    local key = name .. "\0" .. raw
    if current == key then return end
    local cells, row, x = {}, 0, 60
    local line = text.sjis(raw)
    for _, code in utf8.codes(line) do
        if code == 10 then
            row, x = row+1, 60
            cells[#cells+1] = false
        else
            if code < 32 or row > 2 or x >= 600 then return clear() end
            local width = code < 128 and 10 or 20
            cells[#cells+1] = {x, 376 + 24*row, width, 22}
            x = x+width
        end
    end
    current = key
    reader.emit{window="story", speaker=text.sjis(name), text=line}
    reader.layout("story", {space={640,480}, glyphs=cells})
end)
