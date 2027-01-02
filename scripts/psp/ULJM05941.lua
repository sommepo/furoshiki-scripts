-- reader: api 3
-- reader: no hooks
-- reader: title Bullet Butlers -銃弾の彼方-
-- reader: reads Narration, dialogue, speaker names and furigana
-- reader: version ULJM-05941 (Japan)
-- The scenario indexes messages by number. Each pointer leads to a sequence
-- of big-endian font indices and commands, terminated by FFFF. Use the
-- message itself for the text: the draw list can retain the previous line's
-- tail, and the counts used while drawing include control codes.
-- The glyph list supplies positions and the speaker in brackets on row 160.
-- The small reading marks use a separate font. Choices and menus are not read.

if reader.build_id ~= "62584CFE" then error("Expected ULJM-05941 EBOOT 62584CFE") end

local function charset(data)
    local out, i = {}, 0
    for _, cp in utf8.codes(data) do
        if cp ~= 10 and cp ~= 13 then
            out[i] = utf8.char(cp)
            i = i + 1
        end
    end
    return out
end

local chars = charset(assert(reader.data("charset")))
local small = charset(assert(reader.data("ruby.charset")))

local function message(id)
    local ptr = mem.u32(0x08B9CF30 + 4 * id)
    local scenario = mem.u32(0x08C7B214)
    if not ptr or not scenario or scenario == 0 then return end
    -- The scenario starts with the message count, then one byte length per entry.
    local size = mem.u8(scenario + 2 + id)
    if not size or size < 4 or size % 2 ~= 0 then return end
    local raw = mem.read(ptr, size)
    if not raw or #raw ~= size or raw:sub(-2) ~= "\xFF\xFF" then return end

    local body, ruby = {}, {}
    local base
    for i = 1, size - 2, 2 do
        local code = string.unpack(">I2", raw, i)
        local op, arg = code >> 8, code & 255
        if op == 0xF1 then
            base = #body
        elseif op == 0xF2 and base and #body > base and i + arg < size then
            -- Both ruby lengths are in bytes. Each Axxx indexes the small font.
            local reading = {}
            for j = i + 2, i + arg, 2 do
                local ch = small[string.unpack(">I2", raw, j) - 0xA000]
                if not ch then return end
                reading[#reading + 1] = ch
            end
            ruby[#ruby + 1] = { base, #body - base, table.concat(reading) }
            base = nil
        elseif code == 0xF402 then
            body[#body + 1] = "\n"
        elseif code == 0 or code == 0xF320 then
            -- Ignore indentation, keep spaces inside the line.
            if #body > 0 and body[#body] ~= "\n" then body[#body + 1] = "　" end
        elseif op == 0xF3 then
            body[#body + 1] = chars[arg - 0x20]
        elseif chars[code] then
            body[#body + 1] = chars[code]
        end
        -- F0xx selects a speaker. Pauses and the small font add no base cells.
    end
    while body[#body] == "\n" or body[#body] == "　" do body[#body] = nil end
    if #body > 0 then return body, ruby end
end

local function positions(body)
    local cells, name = {}, {}
    for i = 0, 159 do
        local off = i * 4
        local y = mem.u32(0x08BFB450 + off)
        local x = mem.u32(0x08BFC450 + off)
        if not y or not x or x >= 480 or y >= 272 or y == 0 then return end
        if y == 160 then
            local slot = mem.u32(0x08BFE450 + off)
            if not slot or slot >= 512 then return end
            local c = chars[mem.u32(0x08C01450 + slot * 4)]
            if c and c ~= "【" and c ~= "】" then name[#name + 1] = c end
        elseif y >= 184 and mem.u32(0x08BFF450 + off) ~= 2 then
            while body[#cells + 1] == "\n" or body[#cells + 1] == "　" do
                cells[#cells + 1] = false
            end
            cells[#cells + 1] = {x, y, 15, 16}
            if #cells == #body then return cells, table.concat(name) end
        end
    end
end

local last, shown
local function hide()
    if shown then reader.layout("story", nil) end
    shown = false
end

reader.on_frame(function()
    local id = mem.u32(0x08BFB148)
    if not id or id == 0 or id >= 38915 or mem.u32(0x08BFB420) ~= 1 or
       mem.u32(0x08BFB16C) ~= 0 or mem.u32(0x08BFB17C) ~= 0 then
        return hide()
    end
    -- The backlog and save/load screens reuse the draw list.
    local first = mem.u32(0x08BFB450)
    if first ~= 160 and first ~= 184 and first ~= 174 then return hide() end
    if id == last and shown then return end
    local body, ruby = message(id)
    if not body then return hide() end
    local cells, speaker = positions(body)
    if not cells then return hide() end
    if id ~= last then
        reader.emit{ window = "story", text = table.concat(body), speaker = speaker, ruby = ruby }
    end
    reader.layout("story", { space = {480, 272}, glyphs = cells })
    shown, last = true, id
end)

-- Each font texture holds 64 glyphs. The game selects the correct texture
-- but uses the global slot as the row index. PPSSPP can sample empty rows
-- from the second texture onward. Mask the slot before dividing it by two.
-- This is opt-in and affects RAM only. A state includes the instruction.
reader.action("Toggle missing character fix for PPSSPP", function()
    local addr = 0x0883C780
    local original = 0x00431021 -- addu v0, v0, v1
    local fixed = 0x3062003F    -- andi v0, v1, 63
    local current = mem.u32(addr)
    if current ~= original and current ~= fixed then
        return "Unexpected font routine. Nothing changed."
    end
    local enable = current == original
    if not mem.w32(addr, enable and fixed or original) then
        return "Could not update the font routine."
    end
    local status = enable and "Font fix enabled." or "Font fix disabled."
    return status .. " Close Furoshiki normally, then reopen the game and resume to apply the change."
end)
