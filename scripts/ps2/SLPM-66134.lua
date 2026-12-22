-- reader: no hooks
-- reader: title SHUFFLE! ON THE STAGE
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-66134, disc version 1.01
-- reader: touch press
-- reader: buttons start select triangle square up down circle cross r2
--
-- The scenario cursor advances through a page as its characters appear.
-- At the wait, walk back to FFF0 and the page number. FFFF separates
-- the speaker from the body. FFFE wraps to the next 24-pixel row.
if reader.build_id ~= "DBC0FDEA" then
    error("SHUFFLE! requires SLPM-66134 program DBC0FDEA")
end
local charset = reader.data("charset")
if not charset then error("SHUFFLE! needs SLPM-66134.charset beside the script") end
local font, n = {}, 0
for _, code in utf8.codes(charset) do
    font[n], n = utf8.char(code), n + 1
end
if n ~= 3557 then error("Wrong character table for SLPM-66134") end

local function message(p)
    local raw = mem.read(p-512, 514)
    if not raw or #raw ~= 514 then return end
    local first
    for at = 511, 1, -2 do
        local code = string.unpack("<I2", raw, at)
        if code == 0xfff0 then first = at+4; break end
        if code == 0xfffb then return end
    end
    if not first then return end
    -- The size of a character on the screen: the width in sixteenths of a
    -- pixel, the height in eighths. Shouted lines are drawn larger.
    local w, h = (mem.u16(0x373fe4) or 0) / 16, (mem.u16(0x373fec) or 0) / 8
    if w < 12 or w > 64 or h < 12 or h > 64 then w, h = 23, 24 end
    local speaker, body, cells = {}, {}, {}
    local row, column, in_name = 0, 0, true
    for at = first, 513, 2 do
        local code = string.unpack("<I2", raw, at)
        if code == 0xffff then
            in_name = false
        elseif code == 0xff6e then
            -- Pause within the same row.
        elseif code == 0xfffe then
            row, column = row+1, 0
        elseif code == 0xff3b or code == 0xfffb or code == 0xfffd then
            -- A command block can follow the final row before the wait.
            break
        elseif not font[code] then
            return
        elseif in_name then
            speaker[#speaker+1] = font[code]
        else
            if row > 2 or column > 26 then return end
            if column ~= 0 or code ~= 0 then
                body[#body+1] = font[code]
                cells[#cells+1] = {20+w*column, 346+h*row, w, h}
            end
            column = column+1
        end
    end
    if #body == 0 then return end
    reader.emit{ text = table.concat(body), speaker = table.concat(speaker), window = "message" }
    reader.layout("message", { space = {640,448}, glyphs = cells })
    return true
end

-- The choice opcode leaves the question up. Each answer descriptor
-- points to a separate FFFF-terminated string of the same font indices.
local function choices(count)
    local rows, cells = {}, {}
    for i = 0, count-1 do
        local p = mem.u32(0x373e50 + 16*i)
        if not p or p < 0x100000 or p > 0x1ffff80 then return end
        local chars = {}
        for k = 0, 31 do
            local code = mem.u16(p + k*2)
            if code == 0xffff then break end
            if not font[code] then return end
            chars[#chars+1] = font[code]
        end
        if #chars == 0 or #chars == 32 then return end
        rows[i+1] = table.concat(chars)
        if i > 0 then cells[#cells+1] = false end
        for k = 1, #chars do
            cells[#cells+1] = {318 - #chars*12 + (k-1)*24, 168 + (i-(count-1)/2)*26, 24, 24}
        end
    end
    reader.emit{ text = table.concat(rows, "\n"), window = "choice", channel = "choice" }
    reader.layout("choice", { space = {640,448}, glyphs = cells })
    return true
end

local last, frames, shown, answers
local function clear()
    if shown then reader.layout("message", nil) end
    if answers then
        reader.layout("choice", nil)
        reader.cursor(nil)
    end
    last, shown, answers = nil, nil, nil
end
reader.on_state_loaded(clear)
reader.on_frame(function()
    local p = mem.u32(0x373e04)
    local count = mem.u8(0x373edc)
    local choice = count and count >= 2 and count <= 8 and mem.u8(0x373e12) == 1
    -- 24f643 is 1 under the message log, 2 under the menu and 3 under the
    -- button help. 373e48 is 4 while L1 is held to hide the window.
    if mem.u8(0x24f643) ~= 0 or mem.u8(0x373e48) ~= 0 or not p or p < 0x100200 or p >= 0x1fffffe or mem.u8(0x373e14) ~= 1 or
       (not choice and (mem.u8(0x373e08) ~= 3 or mem.u8(0x373e4c) ~= 1)) then
        clear()
        return
    end
    if p ~= last then clear(); last, frames = p, 0 end
    frames = frames + 1
    if frames < 4 then return end
    if frames == 4 then shown = message(p) end
    if choice then
        if not answers then answers = choices(count) end
        local index = mem.u8(0x373ed0)
        if answers then
            reader.cursor(mem.u8(0x373edd) == 1 and index and index < count and index or -1)
        end
    elseif answers then
        reader.layout("choice", nil)
        reader.cursor(nil)
        answers = nil
    end
end)
