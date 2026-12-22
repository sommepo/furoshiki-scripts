-- reader: no hooks
-- reader: title ToHeart
-- reader: reads Dialogue, narration, full-screen pages, some speakers and choices
-- reader: version SLPS-25412, disc version 1.03
-- reader: touch press
-- reader: buttons start square triangle up down left right circle cross
--
-- ToHeart (PS2). The interpreter counts 16-bit words. Characters are Shift-JIS
-- codes, commands are followed by a count and that many pairs of words.
-- Read back from a button wait, matching only the characters on the page.
-- Names are editable. The game prints no speaker labels. Known voices give
-- some speakers. Menus and name entry are outside the story.
if reader.build_id ~= "F83244ED" then
    error("ToHeart SLPS-25412 requires program F83244ED, got " .. tostring(reader.build_id))
end

local SCRIPT, POSITION = 0x338d08, 0x454a90
local VISIBLE, MODE = 0x3375b4, 0x344d28
local GRID, ROWS, COLS = 0x3375c0, 10, 21
local WAIT, PAGE, BREAK = 0x3ea, 0x3ec, 0x3e8
local VOICE = 0x47e
local voices = { [1]="あかり", [4]="志保", [8]="レミィ", [9]="雅史" }
local names = { [0x44d]=0x454aa4, [0x457]=0x454ab0, [0x461]=0x454abc,
                [0x46b]=0x454ac8, [0x475]=0x454ad4 }

local function character(ch)
    if ch == 0x86a2 then return "―" end
    return text.sjis(string.pack(">I2", ch))
end

-- The 28-byte slots include the leading indent, and a spare column for
-- punctuation. Read the real coordinates so a visual wrap adds no newline.
local function grid()
    local raw = mem.read(GRID, ROWS * COLS * 28)
    local cells, colors = {}, {}
    for i = 0, ROWS * COLS - 1 do
        local active, x, y = string.unpack("<I4I4I4", raw, i*28+1)
        if active == 1 then
            colors[#colors+1] = GRID + i*28 + 20
            cells[#cells+1] = {x, y, 26, 28}
        end
    end
    return cells, colors
end

-- Walk backwards over commands of known length. Skip timing and animation
-- commands inside a line. Name commands each insert one character or nothing.
local sizes = { [VOICE]=4, [0x3ef]=1, [0x3f0]=1, [0x40e]=2, [0x413]=3,
                [0x418]=9, [0x406]=1, [0x407]=0, [0x40a]=0, [0x40b]=0,
                [0x3fe]=0, [0x425]=1 }
local counts = {9,4,3,2,1,0}
local function passage(word, i, cells, last)
    local chars, speaker = {}, nil
    local start = last
    while i >= 0 do
        local ch = word(i)
        local length
        for _, n in ipairs(counts) do
            local at = i - 1 - 2*n
            if word(at+1) == n and sizes[word(at)] == n then
                length = 2 + 2*n
                if word(at) == VOICE then speaker = voices[word(at+5)] end
                break
            end
        end
        if length then
            i = i - length
        elseif last > 0 and ch == 0 and word(i-1) >= 0x44d and word(i-1) <= 0x47a then
            local code = word(i-1)
            local base = code - (code-0x44d)%10
            if not names[base] then break end
            ch = mem.u16(names[base] + (code-base)*2)
            i = i - 2
            if ch ~= 0 then
                chars[last] = character(ch)
                last = last - 1
            end
        elseif last > 0 and ch >= 0x8100 then
            chars[last] = character(ch)
            last, i = last-1, i-1
        else
            break
        end
    end
    if start == last then return end
    local first = last+1
    if chars[first] == "　" then first = first+1 end
    if first > start then return end
    local glyphs = {}
    for j = first, start do glyphs[#glyphs+1] = cells[j] end
    return {body=table.concat(chars,"",first,start), speaker=speaker, glyphs=glyphs}, i, last
end

local shown, previous, end_page = {}, nil, false
local function close()
    for i = 1, #shown do reader.layout("page"..i, nil) end
    shown, previous, end_page = {}, nil, false
end

local function page(base, pos, cells)
    local count = math.min(pos, 640)
    local raw = mem.read(base + (pos-count)*2, count*2)
    local function word(i)
        if i < 0 then return -1 end
        return (string.unpack("<I2", raw, i*2+1))
    end
    cells = cells or grid()
    local last, i, parts = #cells, count-1, {}
    while last > 0 do
        local part
        part, i, last = passage(word,i,cells,last)
        if not part then break end
        table.insert(parts,1,part)
        if word(i) == 0 and word(i-1) == BREAK then i = i-2 end
        if word(i) ~= 0 or word(i-1) ~= WAIT then break end
        i = i-2
    end
    if #parts < #shown or (#shown > 0 and parts[1].body ~= shown[1].body) then close() end
    for j = #shown+1, #parts do
        local p, window = parts[j], "page"..j
        reader.emit{window=window, text=p.body, speaker=p.speaker}
        reader.layout(window,{space={640,448},glyphs=p.glyphs})
    end
    shown = parts
end

-- Command 0x50 holds pairs of branch and label offsets relative to the
-- current script. Each label starts with a speed command. Its final break
-- and clear are not part of the answer.
local choice, lit
local function clear_choice()
    if not choice then return end
    reader.layout("choice", nil)
    if reader.cursor then reader.cursor(nil) end
    choice, lit = nil, nil
end

local function answer(base, offset)
    local at = base + offset*2
    if at + 256 > 0x2000000 then return end
    local raw = mem.read(at, 256)
    local function word(i) return (string.unpack("<I2",raw,i*2+1)) end
    local i = word(0) == 0x3ef and 4 or 0
    local chars = {}
    while i < 128 do
        local ch = word(i)
        if ch == BREAK or ch == 0x3f5 then
            if #chars > 0 then return table.concat(chars), #chars end
            return
        end
        if ch < 0x8100 then return end
        chars[#chars+1] = character(ch)
        i = i+1
    end
end

local function options(base, pos)
    local at = base + pos*2
    if at+68 > 0x2000000 then return end
    local count = mem.u16(at+2) / 2
    if count < 2 or count > 8 or count%1 ~= 0 then return end
    local answers, lengths, total = {}, {}, 0
    for i = 1, count do
        answers[i], lengths[i] = answer(base,mem.u16(at+8*i+2))
        if not answers[i] then return end
        total = total + lengths[i]
    end
    local cells, colors = grid()
    local prompt = #cells - total
    if prompt < 0 then return end
    local glyphs, indices, k = {}, {}, prompt
    for i = 1, count do
        if i > 1 then glyphs[#glyphs+1] = false end
        if cells[k+1][1] ~= 47 then return end
        indices[i] = colors[k+1]
        for j = 1, lengths[i] do
            k = k+1
            glyphs[#glyphs+1] = cells[k]
        end
    end
    -- A state loaded at the answers may also have a prompt on this page.
    if #shown == 0 and prompt > 0 and pos >= 4 and mem.u16(at-8) == WAIT then
        for i = #cells, prompt+1, -1 do cells[i] = nil end
        page(base,pos-4,cells)
    end
    choice = {indices=indices, glyphs=glyphs}
    reader.emit{window="choice", channel="choice", text=table.concat(answers,"\n")}
    reader.layout("choice",{space={640,448},glyphs=glyphs})
end

local function cursor()
    local selected = -1
    for i, address in ipairs(choice.indices) do
        if mem.u32(address) == 0x8000007f then selected = i-1 end
    end
    if selected ~= lit and reader.cursor then reader.cursor(selected) end
    lit = selected
end

-- The backlog and options replace the picture but retain the script position.
-- Restore the cells without reporting the lines a second time.
local hidden = false
local function visibility(hide)
    if hide == hidden then return end
    hidden = hide
    local function layout(window, glyphs)
        if hide then reader.layout(window,nil)
        else reader.layout(window,{space={640,448},glyphs=glyphs}) end
    end
    for i, p in ipairs(shown) do layout("page"..i,p.glyphs) end
    if choice then
        layout("choice",choice.glyphs)
        if hide and reader.cursor then reader.cursor(nil); lit = nil end
    end
end

local function reset()
    hidden = false
    clear_choice()
    close()
end

reader.on_frame(function()
    local base, pos = mem.u32(SCRIPT), mem.u32(POSITION)
    if base < 0x100000 or pos < 1 or base + 2*pos >= 0x1fffffe then reset(); return end
    local address = base + pos*2
    if end_page and previous ~= address then close() end
    local op = mem.u16(address)
    local mode = mem.u32(MODE)
    visibility(mode == 10 or mode == 11 or mem.u32(VISIBLE) ~= 1)
    if hidden then return end
    if op == 0x50 then
        if not choice then options(base,pos) end
        if choice then cursor() end
        return
    end
    clear_choice()
    if op == WAIT or op == PAGE then
        if previous ~= address then
            page(base,pos)
            previous, end_page = address, op == PAGE
        end
    elseif op == 0x3f5 or op == 0x410 then close() end
end)
reader.on_state_loaded(reset)
