-- reader: title クロス探偵物語１ 後編
-- reader: version SLPM-86639 (Japan)
-- reader: reads Chapter five opening dialogue (partial character table)
-- reader: no hooks

if reader.build_id ~= "A1077DC1" then error("SLPM-86639: unexpected build") end
local box, font = 0x80060F80, 0x80054794
local glyph = {
    [0x006]="は", [0x007]="い", [0x008]="え", [0x009]="し",
    [0x00A]="ま", [0x00B]="す", [0x00D]="ろ", [0x00E]="で",
    [0x00F]="か", [0x010]="た", [0x015]="を", [0x01C]="な",
    [0x01E]="だ", [0x01F]="さ", [0x020]="に", [0x023]="ど",
    [0x024]="の", [0x029]="こ", [0x034]="１", [0x039]="れ",
    [0x03A]="て", [0x03C]="ん", [0x040]="が", [0x041]="あ",
    [0x042]="り", [0x047]="ら", [0x04C]="友", [0x04D]="子",
    [0x04F]="（", [0x051]="と", [0x053]="）", [0x077]="川",
    [0x07D]="ち", [0x085]="う", [0x088]="み", [0x08B]="っ",
    [0x098]="お", [0x099]="ょ", [0x09E]="話", [0x0A8]="じ",
    [0x0B0]="る", [0x100]="そ", [0x116]="電", [0x122]="入",
    [0x131]="聞", [0x137]="査", [0x158]="日", [0x159]="本",
    [0x16F]="ね", [0x179]="ゃ", [0x17A]="剣", [0x17B]="：",
    [0x17C]="・", [0x18E]="大", [0x197]="？", [0x1A0]="警",
    [0x1A1]="察", [0x1AA]="申", [0x1C7]="黒", [0x1C8]="須",
    [0x272]="神", [0x2B3]="城", [0x2B4]="病", [0x2B5]="院",
    [0x2B6]="捜", [0x2B7]="課", [0x2B8]="休",
}

-- Each group of three words stores four 12-bit codes. High codes
-- reference the dictionary in front of the packed script.
local function token(base, i)
    local p = base + 2*(mem.u16(base) + (i//4)*3)
    local lane = i%4
    local v
    if lane == 0 then v = mem.u16(p)>>4
    elseif lane == 1 then v = ((mem.u16(p+2)>>4)&0xFF0) | (mem.u16(p)&15)
    elseif lane == 2 then v = ((mem.u16(p+4)>>4)&0xF00) | mem.u8(p+2)
    else v = mem.u16(p+4)&0xFFF end
    if v >= 0x800 then return mem.u16(base + 2*(0x1000-v)) end
    return v-2
end

local active
local function clear()
    if active then reader.layout("story", nil) end
    active = nil
end
reader.on_state_loaded(clear)
reader.on_frame(function()
    local base = mem.u32(box+16)
    local widths = mem.u32(font)
    local start, rows = mem.u32(box+60), mem.u32(box+64)
    if mem.u8(box) ~= 0 or mem.u32(box+56) ~= 0 or rows < 1 or rows > 3
        or start < 1 or start > 0xFFFF or base < 0x80010000 or base > 0x801C0000
        or widths < 0x80010000 or widths > 0x801FC000 then return clear() end
    -- Glyph indices are local to the chapter.
    if mem.u32(base) ~= 0x8008022C or mem.u32(base+4) ~= 0x80288004
        or mem.u32(widths) ~= 0x02000000 then return clear() end
    if active == start then return end
    local chars, boxes, speaker = {}, {}, nil
    local row, x, i = 0, 0, start
    -- A new message can begin below a line retained from the last one.
    local first = mem.u16(box+48) + 1 - rows
    if first < 0 or first+rows > 3 then return clear() end
    local function append(c, cell)
        chars[#chars+1], boxes[#boxes+1] = c, cell
    end
    while row < rows do
        if i-start >= 100 then return clear() end
        local t = token(base,i)
        i = i+1
        if t == -2 or t == -1 then
            row, x = row+1, 0
            if t == -1 and row < rows then return clear() end
            if row < rows then append("\n", false) end
        elseif t >= 0x8000 and t < 0x8100 then
            local pad = 2*(t&0xFF)
            if x > 0 and pad >= 8 then append("　", false) end
            x = x+pad
        elseif t >= 0x8100 then
            -- Timing, colour and speech cues have no width.
        else
            local ch = glyph[t]
            if not ch then return clear() end
            local w = ({12,10,8})[mem.u8(widths+t*4+3)]
            if not w or x+w > 320 then return clear() end
            if ch == "：" and row == 0 and #chars <= 3 then
                speaker, chars, boxes = table.concat(chars):gsub("　",""), {}, {}
            else
                append(ch, {x, 169+(first+row)*16, w, 15})
            end
            x = x+w
        end
    end
    if #chars == 0 then return clear() end
    active = start
    reader.emit{window="story",speaker=speaker,text=table.concat(chars)}
    reader.layout("story",{space={320,224},glyphs=boxes})
end)
