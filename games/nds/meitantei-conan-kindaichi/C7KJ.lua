-- reader: title 名探偵コナン＆金田一少年の事件簿 めぐりあう２人の名探偵
-- reader: reads Upper-screen story dialogue and narration, furigana, known speakers
-- reader: version C7KJ (Japan)
-- reader: no hooks
-- reader: touch game
--
-- The message window uses two rows of 18 halfwords. Each contains a big-endian
-- Shift-JIS character stored as a little-endian integer. The next bytes are
-- colour attributes, not a third row. Ruby is stored separately in byte order.
-- Report only pages waiting for input. Movies, menus, investigations and
-- answer selection are outside this reader. Unidentified speakers stay blank.

local ROWS = 0x02059AFC
-- The DS core has no build ID. Check the ARM9 window cleanup code and literal.
if mem.u32(0x0200DE60) ~= 0xE59F0024 or mem.u32(0x0200DE64) ~= 0xE1C01EBC
    or mem.u32(0x0200DE68) ~= 0xE8BD8010 or mem.u32(0x0200DE78) ~= ROWS then
    error("C7KJ: unrecognised ARM9 message code")
end

local speakers = {
    [3] = "阿笠 博士", [4] = "元太・光彦・歩美", [5] = "小嶋 元太",
    [6] = "円谷 光彦", [7] = "吉田 歩美",
}
local current

local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

-- The interpreter advances past the page terminator 70 21 as it waits.
local function page()
    local base, offset = mem.u32(0x0209ACCC), mem.u32(0x0205994C)
    if not base or not offset or base < 0x02000000 or offset < 2 or base + offset > 0x02400000 then return end
    if mem.read(base + offset - 2, 2) == "\x70\x21" then return base + offset end
end

local function readings()
    local at = {}
    local count = mem.u8(0x02059C77) or 0
    if count > 8 then return at end
    for n = 0, count - 1 do
        local x = mem.u16(0x02059B72 + 4*n)
        local y = mem.u16(0x02059B74 + 4*n)
        local len = mem.u8(0x02059C62 + n)
        if x and (y == 18 or y == 39) and len and len > 0 and len <= 13 then
            local raw = mem.read(0x02059B92 + 26*n, 2*len)
            if raw and #raw == 2*len then
                at[(y - 18)//21 * 18 + (x - 16)//13] = text.sjis(raw)
            end
        end
    end
    return at
end

local function kanji(ch)
    if not ch then return false end
    local code = utf8.codepoint(ch)
    return code and ((code >= 0x4e00 and code <= 0x9fff) or code == 0x3005)
end

local function show(buf)
    local ruby, cells, builder = readings(), {}, reader.builder()
    for row = 0, 1 do
        local chars = {}
        for col = 0, 17 do
            local code = string.unpack("<I2", buf, 1 + row*36 + col*2)
            if code == 0 or code >= 0xFFFE then break end
            local ch = text.sjis(string.pack(">I2", code))
            if not ch or utf8.len(ch) ~= 1 then return end
            chars[#chars+1] = ch
        end
        if #chars > 0 and #cells > 0 then
            builder:add("\n")
            cells[#cells+1] = false
        end
        for col = 0, #chars-1 do
            cells[#cells+1] = {16 + 13*col, 153 + 21*row, 13, 12}
        end
        local i = 1
        while i <= #chars do
            local reading = ruby[row*18 + i-1]
            if reading then
                -- The game gives the start cell. Extend over adjacent kanji
                -- until the next reading or kana, without swallowing okurigana.
                local last = i
                while kanji(chars[last+1]) and not ruby[row*18 + last] do last = last + 1 end
                builder:add_ruby(table.concat(chars, "", i, last), reading)
                i = last + 1
            else
                builder:add(chars[i])
                i = i + 1
            end
        end
    end
    if #cells == 0 then return end
    reader.emit{window = "story", text = builder:text(), ruby = builder:ruby(),
                speaker = speakers[mem.u8(0x020594C4)]}
    reader.layout("story", {screen = "top", space = {256,192}, glyphs = cells})
end

reader.on_frame(function()
    local pos = page()
    if not pos then clear(); return end
    local buf = mem.read(ROWS, 72)
    if not buf or #buf ~= 72 or buf:byte(2) == 255 then clear(); return end
    local key = tostring(pos) .. buf
    if current == key then return end
    clear()
    show(buf)
    current = key
end)
reader.on_state_loaded(clear)
