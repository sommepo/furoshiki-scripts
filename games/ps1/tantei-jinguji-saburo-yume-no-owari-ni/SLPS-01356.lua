-- reader: title 探偵 神宮寺三郎 夢の終わりに
-- reader: version SLPS-01356 (Japan)
-- reader: reads Opening room narration (partial character table)
-- reader: no hooks

if reader.build_id ~= "9ABDB945" then error("SLPS-01356: unexpected build") end

-- The room has its own font bank. Only use codes verified in this bank.
local glyph = {
    [0x00C]="、", [0x00D]="。", [0x011]="ー", [0x012]="…",
    [0x015]="あ", [0x016]="い", [0x018]="う", [0x01B]="か",
    [0x01C]="が", [0x01D]="き", [0x01E]="く", [0x020]="け",
    [0x022]="こ", [0x026]="じ", [0x027]="す", [0x02A]="そ",
    [0x02B]="た", [0x02C]="だ", [0x02E]="っ", [0x02F]="つ",
    [0x030]="て", [0x032]="と", [0x034]="な", [0x035]="に",
    [0x037]="の", [0x038]="は", [0x040]="ま", [0x041]="み",
    [0x042]="め", [0x044]="ゃ", [0x049]="ら", [0x04A]="り",
    [0x04B]="る", [0x04C]="れ", [0x04F]="を", [0x051]="ァ",
    [0x057]="ソ", [0x05F]="フ", [0x06F]="違", [0x074]="煙",
    [0x075]="遠", [0x078]="俺", [0x07A]="火", [0x083]="間",
    [0x084]="関", [0x086]="机", [0x093]="係", [0x097]="喧",
    [0x09C]="光", [0x09D]="好", [0x0A9]="昨", [0x0AA]="散",
    [0x0AB]="残", [0x0B1]="私", [0x0BB]="室", [0x0BE]="臭",
    [0x0C2]="書", [0x0D8]="染", [0x0DC]="草", [0x0FC]="内",
    [0x0FD]="日", [0x0FF]="念", [0x103]="晩", [0x108]="付",
    [0x11A]="夢", [0x11B]="明", [0x12D]="類", [0x130]="噪",

}
local active
local function clear()
    if active then reader.layout("room", nil) end
    active = nil
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    local scene = mem.u32(0x80089270)
    local rows = mem.u8(0x8008925C)
    if rows < 1 or rows > 4 or scene ~= 0x801DC2CC then return clear() end
    -- Unaligned offsets into the packed room script and its line directory.
    if mem.read(scene+5, 4) ~= "\x59\x0E\x1B\x22" then return clear() end
    local directory = scene+0xE59
    -- The interpreter only waits for input after the final row.
    local pc = mem.u16(0x80089190)
    if pc == 0 or pc > 0xE59 then return clear() end
    local command = mem.u8(scene+pc-1)
    if command ~= 0x4A and command ~= 0x15 then return clear() end
    local page = mem.read(0x8009166A, rows*2)
    if active == page then return end
    local cells, lines = {}, {}
    for row = 0, rows-1 do
        local index = string.unpack("<I2", page, 1+row*2)
        if index >= 230 then return clear() end
        local offset = string.unpack("<I2", mem.read(directory+2+index*2, 2))
        if offset < 0x1027 or offset >= 0x221B then return clear() end
        local line = {}
        if row > 0 then cells[#cells+1] = false end
        for col = 0, 17 do
            local code = string.unpack("<I2", mem.read(scene+offset+col*2, 2))
            if code == 0 then break end
            if not glyph[code] or col == 17 then return clear() end
            line[#line+1] = glyph[code]
            cells[#cells+1] = {68+31.3*col, 308+34*row, 31, 33}
        end
        if #line == 0 then return clear() end
        lines[#lines+1] = table.concat(line)
    end
    active = page
    reader.emit{window="room", text=table.concat(lines, "\n")}
    reader.layout("room", {space={626,480}, glyphs=cells})
end)
