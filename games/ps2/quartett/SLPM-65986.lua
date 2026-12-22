-- reader: no hooks
-- reader: title Quartett! ～THE STAGE OF LOVE～ (Quartett! The Stage of Love)
-- reader: reads Dialogue, narration, speakers, and choices
-- reader: version SLPM-65986
-- reader: touch press
--
-- Quartett! ～THE STAGE OF LOVE～ (Littlewitch / Princess Soft, PS2, 2006), SLPM-65986.
-- Program 7E59532C.
--
-- Floating Frame Director (FFD) engine: the screen is built from comic panels, speech balloons,
-- text boxes, and choice balloons kept in a static 64-slot object pool at 0x00219400 (stride
-- 0x2d38). Each text box (type 3, CreateText) or speech balloon (type 6, CreateBalloon /
-- CSelBalloon) holds:
--   +0x10  u8   object type (3 = text, 6 = balloon)
--   +0x11       object name ("TE_00", "BA_01", "SELECT0", ...)
--   +0x2a0 u32  1 while active on screen
--   +0x2ac i32  x position in 800x600 space (added to +0x2e4 for centred CreateText)
--   +0x2b0 i32  y position in 800x600 space (added to +0x2e8 for centred CreateText)
--   +0x2bc u32  opacity (0..100)
--   +0x350      raw Shift-JIS text with HTML-like tags (<FONT>, <TYPE>, <BR>) and '.'/',' pauses
--   +0x7d4      speaker/voice id string (e.g. "Lina,V_LIN_0001")
--   +0x9cc u32  laid-out glyph count
--   +0x9d8      glyph array (36 bytes each: +0x10 gx, +0x14 gy in 640x448 px; +0x1c max_fade,
--               +0x20 cur_fade)
--
-- Multiple balloons can be on screen at once; each active dialogue slot gets its own window
-- ("text0"..). Visual line breaks (<BR>) inside a balloon are joined so words stay whole while
-- each character's cell sits on its own row.
--
-- Choices are type-6 objects named "SELECT0", "SELECT1", ...; they are collected in index order
-- and emitted together on the "choice" channel (strictly after dialogue), with the 0-based
-- cursor read from 0x001d0bd4.
--
-- Global state flags:
--   0x001d0ce8  1 while text/balloons are hidden (△)
--   0x001d26a0  4 in gameplay (1 in system menu □ or backlog R1)
--   0x001a8ec4  0 in gameplay (14 in system menu □ or backlog R1)
--
-- Not read: title screen, memory card notices, backlog (R1), and system menus (□).

local BUILD = "7E59532C"
if reader.build_id ~= BUILD then
    error("this profile is for Quartett! SLPM-65986 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local POOL_BASE = 0x00219400
local POOL_STRIDE = 0x2d38
local POOL_SLOTS = 64

local OFF_TYPE = 0x10
local OFF_NAME = 0x11
local OFF_ACTIVE = 0x2a0
local OFF_X = 0x2ac
local OFF_Y = 0x2b0
local OFF_ALPHA = 0x2bc
local OFF_OX = 0x2e4
local OFF_OY = 0x2e8
local OFF_TEXT = 0x350
local OFF_TEXT_SIZE = 500
local OFF_SPEAKER = 0x7d4
local OFF_COUNT = 0x9cc
local OFF_GLYPHS = 0x9d8
local GLYPH_STRIDE = 0x24
local MAX_GLYPHS = 200

local CHOICE_CURSOR = 0x001d0bd4
local HIDE_FLAG = 0x001d0ce8
local MODE_FLAG = 0x001d26a0
local OVERLAY_FLAG = 0x001a8ec4

local SPACE = { 640, 448 }
local SCALE_X = 640 / 800
local SCALE_Y = 448 / 600
local SHOWN_FRAMES = 4

local SPEAKERS = {
    Phil = "フィル",
    Char = "シャルロット",
    Juni = "ユニ",
    Shuh = "李淑花",
    Lina = "リーナ",
    May = "メイ",
    Soph = "ソフィ",
    Klar = "クラリサ",
    Hans = "ハンス",
    Luka = "ルカ",
    Mari = "マリウス",
    Maro = "マロット",
    Gise = "ジゼル",
    Sign = "シニーナ",
    Hou = "候鳳海",
    Etc = "",
    None = "",
}

local function i32(addr)
    local v = mem.u32(addr)
    if not v then return 0 end
    if v >= 0x80000000 then return v - 0x100000000 end
    return v
end

local function speaker_of(addr)
    local raw = mem.cstr(addr + OFF_SPEAKER, 48)
    if not raw or raw == "" then return "" end
    local id = raw:match('^"?([^",]+)')
    if not id then return "" end
    return SPEAKERS[id] or ""
end

local function parse_ffd(raw)
    local chars = {}
    local i, n = 1, #raw
    while i <= n do
        local b = raw:byte(i)
        if b == 0 then break end
        if b == 0x3c then -- '<': skip HTML-like tag
            local gt = raw:find(">", i + 1, true)
            i = gt and (gt + 1) or (i + 1)
        elseif ((b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)) and i < n then
            chars[#chars + 1] = text.sjis(raw:sub(i, i + 1)) or ""
            i = i + 2
        elseif b >= 0xa1 and b <= 0xdf then -- half-width katakana (e.g. ･)
            chars[#chars + 1] = text.sjis(raw:sub(i, i)) or ""
            i = i + 1
        elseif b == 0x2e or b == 0x2c or b == 0x0d or b == 0x0a then -- '.' / ',' typing pauses
            i = i + 1
        else
            chars[#chars + 1] = raw:sub(i, i)
            i = i + 1
        end
    end
    return chars
end

local function read_cells(addr, count, require_done)
    local ox = (i32(addr + OFF_X) + i32(addr + OFF_OX)) * SCALE_X
    local oy = (i32(addr + OFF_Y) + i32(addr + OFF_OY)) * SCALE_Y
    local raw = mem.read(addr + OFF_GLYPHS, count * GLYPH_STRIDE)
    if not raw or #raw < count * GLYPH_STRIDE then return nil end

    if require_done then
        local last_off = (count - 1) * GLYPH_STRIDE
        local max_fade, cur_fade = string.unpack("<II", raw, last_off + 29)
        if max_fade == 0 or cur_fade < max_fade then return nil end
    end

    local gxs, gys = {}, {}
    for j = 0, count - 1 do
        local gx, gy = string.unpack("<ii", raw, j * GLYPH_STRIDE + 17)
        gxs[j + 1] = gx
        gys[j + 1] = gy
    end

    local cells = {}
    local last_w = 15
    for j = 1, count do
        local gx, gy = gxs[j], gys[j]
        local w = last_w
        if j < count and gys[j + 1] == gy and gxs[j + 1] > gx and (gxs[j + 1] - gx) <= 32 then
            w = gxs[j + 1] - gx
            last_w = w
        end
        local h = w < 12 and 15 or w
        cells[j] = { ox + gx, oy + gy, w, h }
    end
    return cells
end

local slots = {}
local hidden = false
local choice_said
local choice_layout
local cursor_said

local function choice_gone()
    if choice_said then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_said, choice_layout, cursor_said = nil, nil, nil
end

local function clear_all_layouts()
    for i = 0, POOL_SLOTS - 1 do
        if slots[i] and slots[i].shown then
            reader.layout("text" .. i, nil)
            slots[i].shown = false
        end
    end
    if choice_said then reader.layout("choice", nil) end
end

local function reset_all()
    clear_all_layouts()
    slots = {}
    hidden = false
    choice_gone()
end

reader.on_state_loaded(function()
    reset_all()
end)

reader.on_frame(function(frame)
    local hide = (mem.u32(HIDE_FLAG) or 0) ~= 0
    local overlay = (mem.u32(OVERLAY_FLAG) or 0) ~= 0
    local mode = mem.u32(MODE_FLAG) or 0
    if hide or overlay or mode ~= 4 then
        if not hidden then
            clear_all_layouts()
            hidden = true
        end
        return
    end

    if hidden then
        for i = 0, POOL_SLOTS - 1 do
            local st = slots[i]
            if st and st.layout then
                reader.layout("text" .. i, st.layout)
                st.shown = true
            end
        end
        if choice_said and choice_layout then
            reader.layout("choice", choice_layout)
        end
        hidden = false
    end

    local sel_entries = {}
    local any_pending = false

    for i = 0, POOL_SLOTS - 1 do
        local a = POOL_BASE + i * POOL_STRIDE
        local typ = mem.u8(a + OFF_TYPE)
        local active = (typ == 3 or typ == 6) and mem.u32(a + OFF_ACTIVE) == 1 and (mem.u32(a + OFF_ALPHA) or 0) > 0
        local count = active and (mem.u32(a + OFF_COUNT) or 0) or 0
        local name = active and (mem.cstr(a + OFF_NAME, 16) or "") or ""
        local sel_idx = active and typ == 6 and name:match("^SELECT(%d+)$")
        local st = slots[i]

        if sel_idx and count > 0 and count <= MAX_GLYPHS then
            if st then
                if st.shown then reader.layout("text" .. i, nil) end
                slots[i] = nil
            end
            local raw = mem.cstr(a + OFF_TEXT, OFF_TEXT_SIZE)
            if raw and raw ~= "" then
                sel_entries[#sel_entries + 1] = { idx = tonumber(sel_idx), addr = a, count = count, raw = raw }
            end
        elseif not active or count == 0 or count > MAX_GLYPHS then
            if st then
                if st.shown then reader.layout("text" .. i, nil) end
                slots[i] = nil
            end
        else
            local raw = mem.cstr(a + OFF_TEXT, OFF_TEXT_SIZE)
            if not raw or raw == "" then
                if st then
                    if st.shown then reader.layout("text" .. i, nil) end
                    slots[i] = nil
                end
            else
                if not st or st.raw ~= raw then
                    if st and st.shown then reader.layout("text" .. i, nil) end
                    st = { raw = raw, reported = false, since = nil, shown = false, layout = nil }
                    slots[i] = st
                end
                if not st.reported then
                    local cells = read_cells(a, count, true)
                    if cells then
                        local chars = parse_ffd(raw)
                        if #chars == count then
                            st.since = st.since or frame
                            if frame - st.since >= SHOWN_FRAMES then
                                local joined = table.concat(chars)
                                local spk = speaker_of(a)
                                local win = "text" .. i
                                local layout = { space = SPACE, glyphs = cells }
                                st.reported = true
                                st.shown = true
                                st.layout = layout
                                reader.emit{ text = joined, speaker = spk, window = win, id = text.hash(raw) }
                                reader.layout(win, layout)
                            else
                                any_pending = true
                            end
                        end
                    else
                        st.since = nil
                        any_pending = true
                    end
                end
            end
        end
    end

    if #sel_entries == 0 then
        choice_gone()
    elseif not any_pending then
        table.sort(sel_entries, function(x, y) return x.idx < y.idx end)
        local key_parts = {}
        for _, e in ipairs(sel_entries) do key_parts[#key_parts + 1] = e.raw end
        local key = table.concat(key_parts, "\0")
        if key ~= choice_said then
            local texts, cells = {}, {}
            local ok = true
            for k, e in ipairs(sel_entries) do
                local chars = parse_ffd(e.raw)
                local c = read_cells(e.addr, e.count, false)
                if not c or #chars ~= e.count then ok = false; break end
                if k > 1 then cells[#cells + 1] = false end
                for _, cell in ipairs(c) do cells[#cells + 1] = cell end
                texts[#texts + 1] = table.concat(chars)
            end
            if ok then
                choice_said = key
                choice_layout = { space = SPACE, glyphs = cells }
                reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                             id = "choice:" .. text.hash(key) }
                reader.layout("choice", choice_layout)
            end
        end
        if choice_said then
            local at = mem.u32(CHOICE_CURSOR)
            if not at or at >= #sel_entries then at = -1 end
            if at ~= cursor_said then
                cursor_said = at
                if reader.cursor then reader.cursor(at) end
            end
        end
    end
end)
