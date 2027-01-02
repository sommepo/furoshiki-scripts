-- reader: title 名探偵コナン 蒼き宝石の輪舞曲
-- reader: reads Upper-screen story text and known speakers
-- reader: version TKNJ (Japan)
-- reader: no hooks
-- reader: touch game

-- The DS core has no build ID. Match the ARM9 loop and its data literal.
if mem.u32(0x02006A04) ~= 0xE3550008 or mem.u32(0x02006A08) ~= 0xBAFFFFF9
    or mem.u32(0x02006A0C) ~= 0xE8BD8038 or mem.u32(0x02006A10) ~= 0x02058840 then
    error("TKNJ: unrecognised ARM9 code")
end

local names = { [0x5B] = "ユリエ", [0x15] = "オニマール" }
local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    -- 01 while printing, 11 waiting for input, 19 in the log.
    if mem.u8(0x02058856) ~= 0x11 then return clear() end
    local index = mem.u32(0x020E0358)
    if index >= 100 then return clear() end
    -- Each history slot is two NUL-terminated 41-byte Shift-JIS rows.
    local addr = 0x020DE34D + 82 * index
    local first = mem.read(addr, 40):match("^[^%z]*")
    local second = mem.read(addr + 41, 40):match("^[^%z]*")
    if first == "" or #first % 2 ~= 0 or #second % 2 ~= 0 then return clear() end
    local raw = first .. (second ~= "" and "\n" .. second or "")
    if current == raw then return end
    current = raw

    local cells = {}
    for row, line in ipairs({first, second}) do
        if row == 2 and line ~= "" then cells[#cells + 1] = false end
        for col = 0, #line // 2 - 1 do
            cells[#cells + 1] = {15 + 12 * col, 152 + 18 * (row - 1), 12, 12}
        end
    end
    reader.emit{window="story", speaker=names[mem.u8(0x020E0370 + index)], text=text.sjis(raw)}
    reader.layout("story", {screen="top", space={256, 192}, glyphs=cells})
end)
