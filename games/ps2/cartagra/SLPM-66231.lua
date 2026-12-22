-- reader: no hooks
-- reader: title カルタグラ ～魂ノ苦悩～ (Cartagra)
-- reader: reads Dialogue, narration, speakers, furigana, and choices
-- reader: version SLPM-66231, disc version 1.01
-- reader: touch press
-- reader: buttons start square triangle up down circle cross r1
--
-- The SC3 message is expanded into 32-bit font indices and controls. Its
-- placement list includes the name and small readings, but no controls.
-- The opening film and system screens do not use this window.
if reader.build_id ~= "01F9811F" then
    error("Cartagra requires SLPM-66231 program 01F9811F")
end

local charset = reader.data("charset")
if not charset then error("Cartagra needs SLPM-66231.charset beside the script") end
local font, n = {}, 0
for _, code in utf8.codes(charset) do
    font[n], n = utf8.char(code), n + 1
end
if n ~= 2880 then error("Wrong character table for SLPM-66231") end

local function message(count)
    local b, cells, speaker = reader.builder(), {}, {}
    local name, base, reading
    local i = 0
    for k = 0, 255 do
        local v = mem.u32(0x3bf6f8 + 4*k)
        if not v then return end
        if v == 0x8003 or v == 0x8005 then
            if i ~= count or name or base or #cells == 0 then return end
            local who = table.concat(speaker):gsub("^【", ""):gsub("】$", "")
            reader.emit{ text = b:text(), speaker = who, ruby = b:ruby(), window = "message" }
            reader.layout("message", { space = {640,448}, glyphs = cells })
            return true
        elseif v == 0x8001 then name = true
        elseif v == 0x8002 then name = false
        elseif v == 0x8009 then base = {}
        elseif v == 0x800a then reading = {}
        elseif v == 0x800b then
            if not base or not reading then return end
            b:add_ruby(table.concat(base), table.concat(reading))
            base, reading = nil, nil
        elseif v < 0x8000 then
            local ch = font[v]
            if not ch or i >= count then return end
            local p = 0x3c0730 + i * 40
            i = i + 1
            if name then
                speaker[#speaker+1] = ch
            elseif reading then
                reading[#reading+1] = ch
            else
                if base then base[#base+1] = ch else b:add(ch) end
                local x, y, w = mem.u32(p), mem.u32(p+4), mem.u32(p+16)
                if not x or not y or not w or x > 620 or y > 90 then return end
                cells[#cells+1] = {22+x, 360+y, math.max(w, 10), 24}
            end
        end
        -- 8000 moves the next cell down without breaking the word.
    end
end

local function choices(count)
    local rows, cells = {}, {}
    for row = 1, count do
        local p = mem.u32(0x1b33950 + 4*(row-1))
        if not p or p < 0x100000 or p > 0x1ffff80 then return end
        local chars = {}
        for k = 0, 47 do
            local a, b = mem.u8(p + 2*k), mem.u8(p + 2*k + 1)
            if a == 255 then break end
            if not a or not b or a < 128 then return end
            local ch = font[(a-128)*256+b]
            if not ch then return end
            chars[#chars+1] = ch
        end
        if #chars == 0 or #chars == 48 then return end
        rows[row] = table.concat(chars)
        if row > 1 then cells[#cells+1] = false end
        for k = 1, #chars do
            cells[#cells+1] = {320-12*#chars+24*(k-1), 169+(row-(count+1)/2)*67, 24, 24}
        end
    end
    reader.emit{ text = table.concat(rows, "\n"), channel = "choice", window = "choice" }
    reader.layout("choice", { space = {640,448}, glyphs = cells })
    return true
end

local pending, frames, shown, answers
local function close_choice()
    if answers then
        reader.layout("choice", nil)
        reader.cursor(nil)
        answers = nil
    end
end
local function clear()
    close_choice()
    if shown then reader.layout("message", nil) end
    pending, shown = nil, nil
end
reader.on_state_loaded(clear)
reader.on_frame(function()
    local p = mem.u32(0x1d77a8)
    local count = mem.u32(0x3c5884)
    -- 1d7704 is 5 under the menu and the message log. The bit 0x100000 of
    -- 3fe740 is set while the player has hidden the windows with the cross button.
    if mem.u32(0x1d7704) == 5 or (mem.u32(0x3fe740) or 0) & 0x100000 ~= 0 or not p or p == 0 or not count or count == 0 or count > 192 or
       mem.u32(0x3c5880) ~= 2 or mem.u32(0x3c5888) ~= 1 then
        clear()
        return
    end
    if pending ~= p then clear(); pending, frames = p, 0 end
    frames = frames + 1
    if frames < 4 then return end
    if not shown and not answers then shown = message(count) end

    -- The previous answer pointers survive confirmation. Test the open
    -- selection and its own drawing state before following any of them.
    local number = mem.u32(0x1d7a30)
    if not number or number < 2 or number > 8 or mem.u32(0x3ca9f8) ~= 2 then
        close_choice()
        return
    end
    if not answers then answers = choices(number) end
    if answers then
        local index = mem.u32(0x1b088c4)
        reader.cursor(index and index < number and index or -1)
    end
end)
