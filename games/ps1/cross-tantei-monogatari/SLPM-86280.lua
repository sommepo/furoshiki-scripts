-- reader: title クロス探偵物語
-- reader: version SLPM-86280 (Japan)
-- reader: reads Opening cemetery dialogue (partial character table)
-- reader: no hooks

if reader.build_id ~= "8A846354" then error("SLPM-86280: unexpected build") end
local box, font = 0x80060C50, 0x80054464
local glyph = {
    [0x007]="い", [0x008]="え", [0x009]="し", [0x00A]="ま",
    [0x00B]="す", [0x00C]="よ", [0x00F]="か", [0x010]="た",
    [0x01C]="な", [0x01D]="く", [0x01E]="だ", [0x01F]="さ",
    [0x020]="に", [0x023]="ど", [0x024]="の", [0x029]="こ",
    [0x030]="き", [0x039]="れ", [0x03A]="て", [0x03B]="せ",
    [0x03C]="ん", [0x040]="が", [0x041]="ぁ", [0x042]="り",
    [0x047]="ら", [0x048]="め", [0x049]="「", [0x04D]="子",
    [0x04E]="」", [0x04F]="（", [0x050]="や", [0x051]="と",
    [0x052]="も", [0x053]="）", [0x057]="冴", [0x058]="木",
    [0x059]="探", [0x05A]="偵", [0x05B]="事", [0x05F]="達",
    [0x060]="彦", [0x061]="つ", [0x062]="ひ", [0x067]="剣",
    [0x068]="る", [0x06A]="大", [0x06D]="一", [0x070]="け",
    [0x073]="刑", [0x074]="父", [0x077]="っ", [0x07D]="学",
    [0x085]="人", [0x08B]="そ", [0x096]="動", [0x0A1]="入",
    [0x0A5]="み", [0x0A7]="オ", [0x0B5]="う", [0x0D2]="レ",
    [0x0E6]="業", [0x120]="：", [0x124]="思", [0x12B]="ね",
    [0x12F]="行", [0x13D]="・", [0x170]="会", [0x173]="手",
    [0x17E]="方", [0x182]="ご", [0x187]="回", [0x1B2]="ぜ",
    [0x1B8]="高", [0x1D0]="親", [0x1E2]="向", [0x25D]="校",
    [0x25E]="卒", [0x25F]="ぱ", [0x260]="道", [0x261]="集",
    [0x262]="団", [0x263]="苦", [0x264]="超", [0x265]="流",
    [0x266]="弟",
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
    if mem.u32(base) ~= 0x800801CE or mem.u32(base+4) ~= 0x84068004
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
            if ch == "：" and row == 0 and (#chars == 1 or (#chars == 2 and chars[2] == "　")) then
                speaker, chars, boxes = chars[1], {}, {}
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
