-- reader: title 名探偵コナン
-- reader: version SLPS-01690 (Japan)
-- reader: reads Active upper or lower portrait dialogue and speakers
-- reader: no hooks

if reader.build_id ~= "F990FA5B" then error("SLPS-01690: unexpected build") end

-- A page ends when the scenario interpreter consumes %KW:. Window numbers
-- select the upper/lower box, while #WINDOW's last parameter selects its side.
-- %LF: ends every row. A row holds eleven characters, the speaker's name included, and a
-- word goes on in the next one: a full row is joined to it, a shorter one ends a line.
-- A new #MESSAGE can reuse a window without repeating its #WINDOW command.
local current
local function clear()
    if current then reader.layout("story", nil) end
    current = nil
end

local function show(pc)
    local size = math.min(1536, pc - 0x80000000)
    local script = mem.read(pc - size, size)
    local start, window = script:match(".*()#MESSAGE:([12])\r\n")
    if not start then return end
    local side = script:sub(1,start):match(".*#WINDOW:" .. window .. ",2,([12])\r\n")
    if not side then return end
    local page = script:sub(start):match(".*%%COL%(5%):(.-)%%KW:$")
    if not page then return end
    local name, body = page:match("^(.-)%%COL%(1%):(.*)$")
    if not body or #name > 22 or #name%2 ~= 0 then return end
    body = body:gsub("%%LF:\r\n", "\n")
    if body:find("%%") or body:find("\r") then return end

    local x = side == "2" and 120 or 26
    local y = window == "1" and 18 or 138
    local cells, chars, col = {}, {}, #name//2
    for _, code in utf8.codes(text.sjis(body)) do
        if code == 10 then
            if col < 11 then
                cells[#cells+1] = false
                chars[#chars+1] = "\n"
            end
            col, y = 0, y+17
        else
            if code < 128 or col >= 12 or y > 220 then return end
            cells[#cells+1] = {x + col*16, y, 16, 16}
            chars[#chars+1] = utf8.char(code)
            col = col+1
        end
    end
    if #cells == 0 then return end
    reader.emit{window="story", text=table.concat(chars), speaker=text.sjis(name)}
    reader.layout("story", {space={320,240}, glyphs=cells})
end

reader.on_state_loaded(clear)
reader.on_frame(function()
    local pc = mem.u32(0x800B714C)
    if pc == current then return end
    clear()
    if not pc or pc < 0x80000004 or pc > 0x80200000 or mem.read(pc-4,4) ~= "%KW:" then return end
    current = pc
    show(pc)
end)
