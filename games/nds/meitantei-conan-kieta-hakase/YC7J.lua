-- reader: title 名探偵コナン 消えた博士とまちがいさがしの塔
-- reader: reads Upper-screen story speech bubbles
-- reader: version YC7J (Japan)
-- reader: no hooks
-- reader: touch game

if mem.u32(0x02000A00) ~= 0xE5901000 or mem.u32(0x02000A04) ~= 0xE5902004
    or mem.u32(0x02000A08) ~= 0xE5903008 or mem.u32(0x02000A0C) ~= 0xE1510002 then
    error("YC7J: unrecognised ARM9 code")
end

-- The game reuses one Shift-JIS buffer for every row of the speech bubble.
-- Keep rows as they print. After a state load in the middle of a page,
-- skip it if we missed a row. The speaker is indicated by the portrait.
local active, shown
local rows = {}
local function reset()
    if shown then reader.layout("story", nil) end
    shown, active, rows = nil, nil, {}
end
reader.on_state_loaded(reset)
reader.on_frame(function()
    local p = mem.u32(0x021E918C)
    if p < 0x02000000 or p > 0x023FFE00 or mem.u32(p) ~= 0x020A035C
        or mem.u32(p+0x4C) ~= 0x020A0408 then return reset() end
    local ready = mem.u32(0x02187CE4) == 1 and mem.u32(p+0x50) == 0
    if active ~= p or (shown and not ready) then reset() end
    active = p
    local count = mem.u16(p+0x162)
    local line = mem.read(p+0x58, 48):match("^([^%z\n]+)\n")
    if not line or #line % 2 ~= 0 then return reset() end
    if not ready then
        if count < 3 then rows[count+1] = line end
        return
    end
    if shown or count < 1 or count > 3 then return end
    rows[count] = line
    local x = mem.u32(p+0x30) // 4096
    local y = mem.u32(p+0x34) // 4096
    local cells = {}
    for row = 1, count do
        if not rows[row] or x + #rows[row]*6 > 256 or y + 12 > 192 then return end
        if row > 1 then cells[#cells+1] = false end
        for col = 0, #rows[row]//2-1 do
            cells[#cells+1] = {x + 12*col, y, 12, 12}
        end
        y = y + 16
    end
    shown = true
    reader.emit{window="story", text=text.sjis(table.concat(rows, "\n", 1, count))}
    reader.layout("story", {screen="top", space={256,192}, glyphs=cells})
end)
