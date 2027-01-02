-- reader: title 御神楽少女探偵団
-- reader: version SLPS-01611 (Japan, Disc 1)
-- reader: reads First case introduction with furigana (partial character table)
-- reader: no hooks

if reader.build_id ~= "94553131" then error("SLPS-01611: unexpected build") end

-- The introduction uses its own font bank.
local glyph = {
    [0x002]="い", [0x003]="う", [0x004]="え", [0x005]="お",
    [0x006]="か", [0x008]="く", [0x009]="け", [0x00A]="こ",
    [0x00B]="さ", [0x00C]="し", [0x00D]="す", [0x00F]="そ",
    [0x010]="た", [0x011]="ち", [0x012]="つ", [0x013]="て",
    [0x014]="と", [0x015]="な", [0x016]="に", [0x019]="の",
    [0x01A]="は", [0x01D]="へ", [0x01F]="ま", [0x023]="も",
    [0x025]="よ", [0x026]="ら", [0x028]="る", [0x02B]="わ",
    [0x02C]="を", [0x02D]="ん", [0x02E]="ゃ", [0x036]="が",
    [0x039]="ご", [0x03F]="で", [0x05D]="。", [0x05E]="、",
    [0x060]="・", [0x06C]="者", [0x076]="次", [0x09C]="楽",
    [0x09D]="話", [0x0A6]="事", [0x0A9]="手", [0x0AF]="中",
    [0x0B9]="御", [0x0BA]="神", [0x0BB]="探", [0x0BC]="偵",
    [0x0BD]="務", [0x0BE]="所", [0x0C3]="千", [0x0C4]="鶴",
    [0x0C5]="私", [0x0C6]="達", [0x0D3]="怪", [0x0E0]="美",
    [0x0E8]="々", [0x0EC]="嬢", [0x10C]="件", [0x119]="抜",
    [0x11A]="失", [0x134]="令", [0x15A]="発", [0x166]="回",
    [0x16A]="今", [0x185]="奇", [0x194]="掛", [0x195]="犠",
    [0x196]="牲", [0x1A1]="端", [0x1AF]="増", [0x1B4]="残",
    [0x1CD]="紹", [0x1CE]="介", [0x1D8]="軸", [0x1E3]="虐",
    [0x1E4]="群", [0x1E5]="踪",
}
-- The small kana atlas uses ten-pixel tiles. A glyph can have up to
-- four reading sprites, with different readings in different contexts.
local kana = {
    [2]="い", [3]="う", [6]="か", [7]="き", [8]="く", [9]="け", [10]="こ",
    [16]="し", [18]="せ", [19]="そ", [20]="た", [21]="ち", [22]="つ",
    [23]="て", [25]="な", [27]="ぬ", [34]="は", [36]="ふ", [40]="み",
    [41]="む", [51]="ら", [53]="る", [54]="れ", [56]="わ", [58]="ん", [59]="ゃ",
    [65]="ょ", [71]="っ", [72]="が", [73]="ぎ", [74]="ぐ", [81]="ざ",
    [82]="じ", [88]="づ",
}
local function reading(slot,x,y,w)
    local buf = mem.read(0x800B67D4+slot*80,80)
    local result = {}
    for i=9,69,20 do
        local a,b,u,v,tw,th = string.unpack("<I2I2BBxxI2I2",buf,i)
        if tw == 10 and th == 10 and a >= x-6 and a < x+w and b < y and y-b < 35 then
            local k = kana[(v//10)*16+u//10]
            if not k then return nil end
            result[#result+1] = k
        end
    end
    if #result > 0 then return table.concat(result) end
end

local active
local function clear()
    if active then reader.layout("intro",nil) end
    active = nil
end
reader.on_state_loaded(clear)
reader.on_frame(function()
    local script = mem.u32(0x800794E4)
    local pc = mem.u16(0x8007532C)
    -- 8065 waits for input, 8063 clears the page.
    if script ~= 0x800ED220 or pc < 2 or pc > 196
        or mem.u32(script) ~= 0x98966009 or mem.u16(script-2) ~= 0x9001
        or mem.u16(script+pc*2-2) ~= 0x8065 then return clear() end
    if active == pc then return end
    local first = pc-2
    local count = 0
    while first >= 0 do
        local c = mem.u16(script+2*first)
        if c == 0x8063 then break end
        if c < 0x800 then count = count+1 end
        first = first-1
    end
    if count == 0 or count > 56 then return clear() end
    -- The three name glyphs precede the text in the 56-slot sprite ring.
    local slot = (mem.u16(0x80075378)+3-count)%56
    local msg,cells = reader.builder(),{}
    for i=first+1,pc-2 do
        local code = mem.u16(script+2*i)
        if code == 0x806E then
            msg:add("\n")
            cells[#cells+1] = false
        elseif code < 0x800 then
            local ch = glyph[code]
            if not ch then return clear() end
            local on,x,y,w,h = string.unpack("<I2I2I2xxxxI2I2",mem.read(0x800B444C+22*slot,14))
            if on ~= 1 or x >= 480 or y < 276 or y >= 420 or w > 32 or h > 32 then return clear() end
            local ruby = reading(slot,x,y,w)
            if ruby then msg:add_ruby(ch,ruby) else msg:add(ch) end
            cells[#cells+1] = {x,y,w,h}
            slot = (slot+1)%56
        end
    end
    active = pc
    reader.emit{window="intro", speaker="鹿瀬巴", text=msg:text(), ruby=msg:ruby()}
    reader.layout("intro",{space={480,432},glyphs=cells})
end)
