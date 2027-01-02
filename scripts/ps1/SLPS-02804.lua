-- reader: title 名探偵コナン ３人の名推理
-- reader: version SLPS-02804 (Japan)
-- reader: reads Bottom story dialogue and speakers
-- reader: no hooks

if reader.build_id ~= "F8FB1614" then error("SLPS-02804: unexpected build") end

-- The history contains parallel kanji and kana banks of sixteen 120-byte
-- records. Use the active print pointer to choose the bank. Wait for the
-- advance indicator, since the full string is present before it is drawn.
local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    if mem.u8(0x8006DC30) ~= 1 then return clear() end
    local p = mem.u32(0x8006DC64)
    if p < 0x8009FEE8 or p >= 0x800A0DE8 then return clear() end
    if current == p then return end
    local addr = p - (p - 0x8009FEE8) % 120
    local raw = mem.read(addr,120):match("^[^%z]*")
    if #raw == 0 or #raw%2 ~= 0 or addr+#raw ~= p then return clear() end

    -- The game pads wrapped lines with full-width spaces. The horizontal
    -- pen position gives the final row width including indentation.
    local col = mem.u16(0x8006DC1C)//16
    local row = mem.u16(0x8006DC1E)//16
    if row > 1 or col > 19 then return clear() end
    local message = text.sjis(raw)
    local name = message:match("^(.-)「") or message:match("^(.-)（")
    local skip = name and utf8.len(name) or 0
    if skip > 8 then return clear() end
    local count = utf8.len(message)
    local split = row > 0 and count-col or count
    if split <= skip or split > 19 or (row == 1 and col == 0) then return clear() end
    local cells, chars = {}, {}
    local function add(first, last, y, indent)
        local part = message:sub(utf8.offset(message,first),utf8.offset(message,last+1)-1)
        while part:sub(-3) == "　" do part = part:sub(1,-4) end
        while part:sub(1,3) == "　" do
            indent, part = indent+1, part:sub(4)
        end
        if #chars > 0 then
            cells[#cells+1] = false
            chars[#chars+1] = "\n"
        end
        chars[#chars+1] = part
        for i = 0, utf8.len(part)-1 do
            cells[#cells+1] = {36 + 31*(i+indent), y, 31, 32}
        end
    end
    add(skip+1, split, 368, skip)
    if row == 1 then add(split+1, count, 402, 0) end
    current = p
    reader.emit{window="story", speaker=name, text=table.concat(chars)}
    reader.layout("story", {space={640,480}, glyphs=cells})
end)
