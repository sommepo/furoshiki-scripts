-- reader: no hooks
-- reader: title ToHeart2
-- reader: reads Full-screen narration and dialogue, some speakers and choices
-- reader: version SLPS-25414, disc version 1.11
-- reader: touch press
-- reader: buttons start l1 r1 square triangle up down left right circle cross
--
-- ToHeart2 (PS2). The page owns a linked list of Shift-JIS fragments.
-- A fragment may be a single character pushed onto the next row.
-- Only a wait ends a passage. Earlier passages stay on the page.
-- The game does not print speaker labels. Identify known voices from
-- the history entry for the same text. Menus and history are not read.
if reader.build_id ~= "2BB1650D" then
    error("ToHeart2 SLPS-25414 requires program 2BB1650D, got " .. tostring(reader.build_id))
end

local PAGE = 0x208450
local HISTORY, VOICES = 0x900640, 0x27f830
local speakers = { ["001"]="このみ", ["007"]="由真" }
local function valid(p)
    return p and p >= 0x100000 and p < 0x1fff000
end

-- A history page alternates voice references and four-byte aligned strings.
-- The voice archive includes a three-digit character number in each filename.
local function voices()
    local p, size = mem.u32(HISTORY), mem.u32(HISTORY+4)
    local names = {}
    if not valid(p) or size < 8 or size > 4096 then return names end
    local data = mem.read(p+4,size)
    local i, part = 1, 1
    while i+4 <= #data do
        local id = string.unpack("<I4",data,i)
        local stop = data:find("\0",i+4,true)
        if not stop then break end
        local s = data:sub(i+4,stop-1)
        if id >= 1047 and id < 24000 then
            local dir = mem.u32(VOICES)
            if valid(dir) and dir+(id-1047)*32 < 0x1ffffc0 then
                local file = mem.cstr(dir+8+(id-1047)*32,24)
                names[part] = speakers[file:match("_%d%d%d(%d%d%d)")]
            end
        end
        -- A single unvoiced history string may span multiple waits.
        for _ in s:gmatch("\\k") do part = part+1 end
        i = ((stop+3)//4)*4+1
    end
    return names
end

local punctuation = { ["\xf0\x40"]="⁉", ["\xf0\x41"]="‼" }
local function fragments(p)
    local parts, chars, cells = {}, {}, {}
    local answers, boxes = {}, {}
    local option = false
    local function finish()
        if #chars == 0 then return end
        if option then
            if #answers > 0 then boxes[#boxes+1] = false end
            answers[#answers+1] = table.concat(chars)
            for _,box in ipairs(cells) do boxes[#boxes+1] = box end
        else
            parts[#parts+1] = {body=table.concat(chars), cells=cells}
        end
        chars, cells = {}, {}
    end
    for j = 1, 96 do
        if not valid(p) then return end
        local r = mem.read(p,0x78)
        local nextp, flags = string.unpack("<I4I4",r,0x1d)
        local n, ptr = string.unpack("<I4I4",r,0x2d)
        local x,y = string.unpack("<ff",r,0x71)
        if n > 128 or x < 0 or y < 0 or x > 640 or y > 448 then return end
        if n > 0 then
            if not valid(ptr) then return end
            option = flags & 0x1000000 ~= 0
            local raw = mem.read(ptr,n)
            -- Drop the printed number and the indent on continuation rows.
            local i = 1
            if option and #chars == 0 and raw:sub(3,4) == string.char(0x81,0x44) then
                i, x = 5, x+52
            end
            local start = true
            while i <= n do
                local c = raw:byte(i)
                local wide = (c >= 0x81 and c <= 0x9f) or c >= 0xe0
                local bytes, width = wide and 2 or 1, wide and 26 or 13
                if i+bytes-1 > n then return end
                local code = raw:sub(i,i+bytes-1)
                local ch = punctuation[code] or text.sjis(code)
                if ch ~= "　" or (#chars > 0 and not (option and start)) then
                    start = false
                    chars[#chars+1] = ch
                    cells[#cells+1] = {x,y,width,28}
                end
                i, x = i+bytes, x+width
            end
        end
        if flags & 0x100 ~= 0 or (option and n == 0) then finish() end
        if nextp == 0 then finish(); return parts,answers,boxes end
        p = nextp
    end
end

local shown, hidden, last = {}, false, nil
local choice, cursor
local function layout(i,part)
    reader.layout("page"..i, {space={640,448},glyphs=part.cells})
end
local function hide()
    if hidden then return end
    for i = 1,#shown do reader.layout("page"..i,nil) end
    if choice then
        reader.layout("choice",nil)
        if reader.cursor then reader.cursor(nil) end
        cursor = nil
    end
    hidden = true
end
local function reset()
    hide()
    shown, last, choice = {}, nil, nil
end
local function page(a)
    local first = mem.u32(a+0x500)
    if first == 0 then reset(); return end
    if mem.u32(a+0x28) & 0xff00 ~= 0 then hide(); return end
    -- The selection controller precedes the page. It waits in state 4
    -- with the ordinary message wait bit off.
    local count = mem.u32(a-0xa0) == 4 and mem.u32(a-0x90) or 0
    if count == 0 then
        if mem.u32(a+0x510) ~= 1 then hide(); return end
    elseif mem.u32(a+0x538) & 0x100 == 0 then
        hide()
        return
    end
    local key = first..":"..mem.u32(a+0x504)..":"..mem.u32(0x20ab10)
    if key ~= last then
        local parts, answers, boxes = fragments(first)
        if not parts or #answers ~= count or (#parts == 0 and count == 0) then return end
        for i,old in ipairs(shown) do
            if not parts[i] or parts[i].body ~= old.body then reset(); break end
        end
        if choice then reset() end
        local names = voices()
        for i = #shown+1,#parts do
            reader.emit{window="page"..i,text=parts[i].body,speaker=names[i]}
            if not hidden then layout(i,parts[i]) end
        end
        if count > 0 then
            choice = {space={640,448},glyphs=boxes}
            reader.emit{window="choice",channel="choice",text=table.concat(answers,"\n")}
            if not hidden then reader.layout("choice",choice) end
        end
        shown, last = parts,key
    end
    if hidden then
        for i,part in ipairs(shown) do layout(i,part) end
        if choice then reader.layout("choice",choice) end
        hidden = false
    end
    if choice and reader.cursor then
        local pos = mem.u32(a-0x88)
        if pos >= count then pos = -1 end
        if cursor ~= pos then reader.cursor(pos); cursor = pos end
    end
end

reader.on_frame(function()
    local a = mem.u32(PAGE)
    if not valid(a) then reset(); return end
    page(a)
end)
reader.on_state_loaded(reset)
