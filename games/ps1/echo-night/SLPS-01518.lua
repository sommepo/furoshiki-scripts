-- reader: title エコーナイト
-- reader: version SLPS-01518 (Japan)
-- reader: reads Opening letter, telephone call and early police dialogue (partial character table)
-- reader: no hooks

if reader.build_id ~= "216B1E35" then error("Echo Night: unexpected build") end

-- Codes checked against the opening. Drop an entire page on an unknown
-- glyph so missing characters never turn into misleading dictionary words.
local glyph = {
    [0x1000]="あ", [0x1001]="い", [0x1002]="う", [0x1003]="え",
    [0x1004]="お", [0x1005]="か", [0x1008]="け", [0x1009]="こ",
    [0x100A]="さ", [0x100B]="し", [0x100C]="す", [0x1010]="た",
    [0x1011]="ち", [0x1013]="て", [0x1014]="と", [0x1015]="な",
    [0x1016]="に", [0x1019]="の", [0x101A]="は", [0x1020]="ま",
    [0x1024]="も", [0x1027]="よ", [0x1028]="ら", [0x102B]="れ",
    [0x102C]="ろ", [0x102D]="わ", [0x102E]="を", [0x102F]="ん",
    [0x1030]="が", [0x103A]="だ", [0x103D]="で", [0x103E]="ど",
    [0x104E]="ー", [0x104F]="っ", [0x1050]="ア", [0x1054]="オ",
    [0x1055]="カ", [0x105F]="ャ", [0x1061]="チ", [0x106D]="ヘ",
    [0x1074]="モ", [0x1079]="リ", [0x107F]="ン", [0x1081]="ギ",
    [0x1087]="ズ", [0x108E]="ド", [0x109F]="ッ", [0x10AB]="？",
    [0x10AC]="・", [0x10AD]="、", [0x10AE]="。", [0x10AF]="　",
    [0x10B0]="「", [0x10B1]="」", [0x10FA]="町", [0x1100]="一",
    [0x1107]="上", [0x1109]="出", [0x110A]="入", [0x110B]="人",
    [0x1117]="手", [0x111B]="実", [0x1148]="話", [0x114A]="行",
    [0x117A]="々", [0x1183]="親", [0x118C]="私", [0x118F]="分",
    [0x1198]="覚", [0x11A7]="家", [0x11B1]="度", [0x11C5]="見",
    [0x11CA]="封", [0x11CB]="紙", [0x11CF]="差", [0x11E8]="父",
    [0x11F4]="当", [0x11FE]="何", [0x1235]="中", [0x1248]="伝",
    [0x126F]="焼", [0x129B]="故", [0x12AB]="離", [0x12B3]="名",
    [0x12DF]="相", [0x12EB]="自", [0x1301]="少", [0x1303]="小",
    [0x1304]="外", [0x130C]="変", [0x1391]="”", [0x1396]="察",
    [0x13EB]="警", [0x13EC]="官", [0x13F3]="郷", [0x13F4]="筒",
    [0x13F5]="市", [0x13F6]="伺",
}
local active
local function clear()
    if active then reader.layout("message", nil) end
    active = nil
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    local count = mem.u32(0x801BE260)
    if count == 0 or count > 56 or count ~= mem.u32(0x801BE26C) then return clear() end
    local raw = mem.read(0x801BE278, count*2)
    if raw == active then return end

    local speaker, chars, boxes = nil, {}, {}
    local col, row = 0, 0
    for i = 1, #raw, 2 do
        local code = string.unpack("<I2", raw, i)
        if code == 0xFFFF and i == #raw-1 then break end -- even word padding
        if code == 0x2000 then
            if col == 0 or row == 2 then return clear() end
            row, col = row+1, 0
            chars[#chars+1] = "\n"
            boxes[#boxes+1] = false
        elseif code == 0x2001 and col == 0 then
            col = 3
        else
            local ch = glyph[code]
            if not ch or col >= 17 then return clear() end
            if ch == "「" and row == 0 and col == 2 then
                speaker = table.concat(chars)
                chars, boxes = {}, {}
            end
            if ch ~= "　" or col > 0 then
                chars[#chars+1] = ch
                boxes[#boxes+1] = {68+31*col, 341+34*row, 31, 32}
            end
            col = col+1
        end
    end
    if #chars == 0 then return clear() end
    active = raw
    reader.emit{window="message", speaker=speaker, text=table.concat(chars)}
    reader.layout("message", {space={628,480}, glyphs=boxes})
end)
