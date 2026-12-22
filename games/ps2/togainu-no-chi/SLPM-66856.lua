-- reader: no hooks
-- reader: title 咎狗の血 True Blood (Togainu no Chi: True Blood)
-- reader: reads Dialogue, narration, speakers, furigana, and choices
-- reader: version SLPM-66856
-- reader: touch press
--
-- 咎狗の血 True Blood (Kadokawa Shoten / Nitro+CHiRAL, PS2, 2008), SLPM-66856. Program 9D9C0DB5.
--
-- Same engine family as Higurashi (SLPM-66913). The script is held in memory; a message is a
-- string with one-letter commands (k waits for the button, r starts a new line, v names a voice,
-- w waits N frames, b gives the reading of the word between < and >, ! escapes an ASCII byte).
-- Bytes 0xA0..0xDF index a 64-entry Shift-JIS table in the program; the rest is Shift-JIS.
-- Speaker IDs (0..54, 0xFFFFFFFF on narration) index a table of { name_ptr, color } entries.
--
-- When a message starts, the game lays it out into 48-byte glyph entries with each character's
-- box relative to the text window and the time (ms) it appears; ruby glyphs are 10 px high
-- (< 15 px) and follow their base word. A clock runs while characters appear and stops at each k.
--
-- While a choice is up, the scene object points to a CSelectWindow whose cursor is at +0x68
-- (0xFFFFFFFF until the d-pad lights an answer, then 0-based) and whose item array at +0x58
-- holds each answer's laid-out glyph boxes. The answer strings are plain Shift-JIS pointers in
-- the scene object's active command union.
--
-- Not read: the title screen, the backlog, and the system menus (セーブ, ロード, 環境設定, ゲーム終了).

local BUILD = "9D9C0DB5"
if reader.build_id ~= BUILD then
    error("this profile is for 咎狗の血 True Blood SLPM-66856 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local KANA_TABLE = 0x0021afa8    -- 64 Shift-JIS u16 entries for bytes 0xA0..0xDF
local SPEAKER_TABLE = 0x00214540 -- 55 entries of { u32 name_ptr, u32 color }
local SPEAKER_COUNT = 55

local SCENE = 0x0022d3b4         -- pointer to the scene object
local SPEAKER_ID = 0xcb4         -- u32 speaker index (0..54, 0xFFFFFFFF on narration)
local MESSAGE_TEXT = 0xcbc       -- pointer to the current message string in the script
local BOX_LEFT = 0x1bbc          -- u32 text box left edge in the 640x448 picture
local BOX_TOP = 0x1bc0           -- u32 text box top edge
local GLYPHS = 0x1be0            -- begin pointer of 48-byte glyph entries
local GLYPHS_END = 0x1be4        -- end pointer of 48-byte glyph entries
local BOX_OPEN = 0x1c0c          -- 1 while the message box is open
local BOX_ALPHA = 0x1c10         -- 100 while the message box is open, 0 when closed
local VIS_ALPHA = 0x1c14         -- 100 while visible, 0 while hidden (×), backlog (△), or menu (□)
local CLOCK = 0x1c54             -- milliseconds elapsed in the current message

local SELECT_WIN = 0x1cf8        -- pointer to CSelectWindow while a choice is up (0 otherwise)
local CMD_VTABLE = 0x1dd4        -- active script command vtable
local CMD_CHOICE_VT = 0x001f3e78 -- vtable while a choice command is active
local CHOICE_COUNT = 0x1de8      -- number of answers in the active choice
local CHOICE_PTRS = 0x1dec       -- array of u32 pointers to Shift-JIS answer strings
local CHOICE_MAX = 8

local SEL_ITEMS = 0x58           -- begin/end of CSelectWindow's item pointer array
local SEL_CURSOR = 0x68          -- 0-based cursor (0xFFFFFFFF until d-pad is pressed)
local SEL_GLYPH_ENTRY = 28       -- bytes per glyph entry in a choice item
local SEL_LEFT = 57              -- choice bar x offset in the 640x448 picture
local CHOICE_MIDDLE = 158        -- vertical centre of the choice block (measured for 2 answers)
local CHOICE_PITCH = 40          -- vertical spacing between answer rows (measured)
local CHOICE_CHAR_W = 22         -- fallback character width
local CHOICE_HEIGHT = 24         -- answer glyph height

local ENTRY = 48                 -- bytes per message glyph entry
local SMALL = 15                 -- entries shorter than this are ruby glyphs
local SPACE = { 640, 448 }
local SHOWN_FRAMES = 4

local kana
local speakers = {}

local function valid_ptr(p)
    return p and p >= 0x00100000 and p < 0x02000000
end

local function scene_ptr()
    local s = mem.u32(SCENE)
    if not valid_ptr(s) then return nil end
    return s
end

local function load_kana()
    local raw = mem.read(KANA_TABLE, 128)
    if not raw or #raw < 128 then return false end
    kana = {}
    for i = 0, 63 do
        local lo, hi = raw:byte(i * 2 + 1, i * 2 + 2)
        kana[0xa0 + i] = text.sjis(string.char(hi, lo))
    end
    return true
end

local function speaker_name(id)
    if not id or id >= SPEAKER_COUNT then return "" end
    local cached = speakers[id]
    if cached ~= nil then return cached end
    local p = mem.u32(SPEAKER_TABLE + id * 8)
    local name = valid_ptr(p) and (text.sjis(mem.cstr(p, 64) or "") or "") or ""
    speakers[id] = name
    return name
end

local WITH_ARGUMENT = {}
for c in ("vbfozscaw$"):gmatch(".") do WITH_ARGUMENT[c:byte()] = true end

local function is_lead(b)
    return (b >= 0x81 and b <= 0x9f) or (b >= 0xe0 and b <= 0xfc)
end

local function character(raw, at)
    local b = raw:byte(at)
    if b >= 0xa0 and b <= 0xdf then
        return kana[b], at + 1
    elseif is_lead(b) and at < #raw then
        return text.sjis(raw:sub(at, at + 1)), at + 2
    end
    return nil, at
end

-- Parses a message into parts split at `k` waits. Each part has `pieces` and `ruby` groups.
local function parse(raw)
    local parts, pieces, ruby = {}, {}, {}
    local reading, word
    local function flush()
        if #pieces > 0 then
            parts[#parts + 1] = { pieces = pieces, ruby = ruby }
        end
        pieces, ruby = {}, {}
    end
    local at = 1
    while at <= #raw do
        local b = raw:byte(at)
        if b == 0 then break end
        local c, after = character(raw, at)
        if c then
            pieces[#pieces + 1] = { text = c }
            at = after
        elseif b == 0x21 then -- !: literal ASCII byte
            if at < #raw then pieces[#pieces + 1] = { text = raw:sub(at + 1, at + 1) } end
            at = at + 2
        elseif b == 0x72 then -- r: explicit line break
            pieces[#pieces + 1] = { text = "\n", newline = true }
            at = at + 1
        elseif b == 0x6b then -- k: wait for button
            flush()
            at = at + 1
        elseif WITH_ARGUMENT[b] then
            local stop = raw:find(".", at + 1, true) or #raw
            if b == 0x62 then -- b: furigana reading for the <...> word that follows
                local out, i = {}, at + 1
                while i < stop do
                    local rc, ri = character(raw, i)
                    if rc then
                        out[#out + 1] = rc
                        i = ri
                    else
                        if raw:byte(i) ~= 0x21 then out[#out + 1] = raw:sub(i, i) end
                        i = i + 1
                    end
                end
                reading = table.concat(out)
            end
            at = stop + 1
        elseif b == 0x3c then -- <
            word = #pieces + 1
            at = at + 1
        elseif b == 0x3e then -- >
            if word and reading and #pieces >= word then
                ruby[#ruby + 1] = { word, #pieces, reading }
            end
            word, reading = nil, nil
            at = at + 1
        else
            at = at + 1
        end
    end
    flush()
    return parts
end

local function entries(s, first, last, total)
    local list = mem.u32(s + GLYPHS)
    local stop = mem.u32(s + GLYPHS_END)
    if not valid_ptr(list) or not valid_ptr(stop) or stop <= list then return nil end
    local size = stop - list
    if size > 400 * ENTRY or size % ENTRY ~= 0 then return nil end
    local raw = mem.read(list, size)
    if not raw or #raw < size then return nil end
    local out, index = {}, 0
    for i = 0, size // ENTRY - 1 do
        local x0, y0, x1, y1 = string.unpack("<ffff", raw, i * ENTRY + 5)
        local moment = string.unpack("<I4", raw, i * ENTRY + 45)
        if not (x0 >= 0 and x0 < 640 and y0 >= 0 and y0 < 448 and x1 > x0 and y1 > y0) then
            return nil
        end
        if y1 - y0 >= SMALL then
            if index >= first and index <= last then
                out[#out + 1] = { x0, y0, x1 - x0, y1 - y0, moment }
            end
            index = index + 1
        end
    end
    if index ~= total then return nil end
    return out
end

-- Message state
local current
local parts
local speaker = ""
local raw_text
local reported = 0
local complete_since
local shown_count = 0
local saved_layouts = {}
local hidden = false

local function clear_message_layouts()
    for i = 1, shown_count do
        reader.layout("message" .. i, nil)
    end
end

local function reset_message()
    clear_message_layouts()
    current, parts, raw_text = nil, nil, nil
    speaker = ""
    reported, complete_since, shown_count = 0, nil, 0
    saved_layouts = {}
    hidden = false
end

-- Choice state
local choice_said
local cursor_said

local function choice_gone()
    if choice_said then reader.layout("choice", nil) end
    if cursor_said ~= nil and reader.cursor then reader.cursor(nil) end
    choice_said, cursor_said = nil, nil
end

local function choice_item_cells(item_ptr, expected_chars, row_top)
    if not valid_ptr(item_ptr) then return nil end
    local beg = mem.u32(item_ptr)
    local stop = mem.u32(item_ptr + 4)
    if not valid_ptr(beg) or not valid_ptr(stop) or stop <= beg then return nil end
    local size = stop - beg
    if size ~= expected_chars * SEL_GLYPH_ENTRY then return nil end
    local raw = mem.read(beg, size)
    if not raw or #raw < size then return nil end
    local out = {}
    for i = 0, expected_chars - 1 do
        local x0, y0, x1, y1 = string.unpack("<ffff", raw, i * SEL_GLYPH_ENTRY + 5)
        if not (x0 >= 0 and x0 < 640 and x1 > x0 and y1 > y0) then return nil end
        out[#out + 1] = { SEL_LEFT + x0, row_top + y0, x1 - x0, y1 - y0 }
    end
    return out
end

local function update_choice(s, message_pending)
    local sel = mem.u32(s + SELECT_WIN)
    if not valid_ptr(sel) or mem.u32(s + CMD_VTABLE) ~= CMD_CHOICE_VT then
        return choice_gone()
    end
    -- Emit choices strictly after the message underneath has been reported.
    if message_pending then return end

    local count = mem.u32(s + CHOICE_COUNT)
    if not count or count == 0 or count > CHOICE_MAX then return choice_gone() end

    local answers = {}
    for i = 0, count - 1 do
        local p = mem.u32(s + CHOICE_PTRS + i * 4)
        if not valid_ptr(p) then return choice_gone() end
        local raw = mem.cstr(p, 128)
        if not raw or raw == "" then return choice_gone() end
        answers[#answers + 1] = raw
    end

    local key = table.concat(answers, "\0")
    if key ~= choice_said then
        choice_said = key
        local items_beg = mem.u32(sel + SEL_ITEMS)
        local items_end = mem.u32(sel + SEL_ITEMS + 4)
        local has_items = valid_ptr(items_beg) and valid_ptr(items_end) and
                          (items_end - items_beg) == count * 4

        local texts, cells = {}, {}
        for i, raw in ipairs(answers) do
            local str = text.sjis(raw) or ""
            local chars = {}
            for ch in str:gmatch("[\1-\127\194-\244][\128-\191]*") do
                chars[#chars + 1] = ch
            end
            local row_top = CHOICE_MIDDLE + (i - 1 - (count - 1) / 2) * CHOICE_PITCH - CHOICE_HEIGHT / 2
            if i > 1 then cells[#cells + 1] = false end
            local item_cells = has_items and choice_item_cells(mem.u32(items_beg + (i - 1) * 4), #chars, row_top)
            if item_cells then
                for _, cell in ipairs(item_cells) do cells[#cells + 1] = cell end
            else
                local width = 0
                for _, ch in ipairs(chars) do
                    width = width + (#ch == 1 and CHOICE_CHAR_W / 2 or CHOICE_CHAR_W)
                end
                local x = 320 - width / 2
                for _, ch in ipairs(chars) do
                    local w = #ch == 1 and CHOICE_CHAR_W / 2 or CHOICE_CHAR_W
                    cells[#cells + 1] = { x, row_top, w, CHOICE_HEIGHT }
                    x = x + w
                end
            end
            texts[#texts + 1] = str
        end

        reader.emit{ text = table.concat(texts, "\n"), channel = "choice", window = "choice",
                     id = "choice:" .. text.hash(key) }
        reader.layout("choice", { space = SPACE, glyphs = cells })
    end

    local at = mem.u32(sel + SEL_CURSOR)
    if not at or at == 0xffffffff or at >= count then at = -1 end
    if at ~= cursor_said then
        cursor_said = at
        if reader.cursor then reader.cursor(at) end
    end
end

reader.on_state_loaded(function()
    reset_message()
    choice_gone()
end)

reader.on_frame(function(frame)
    if not kana and not load_kana() then return end
    local s = scene_ptr()
    if not s then
        reset_message()
        choice_gone()
        return
    end

    local box_open = mem.u32(s + BOX_OPEN) == 1 and (mem.u32(s + BOX_ALPHA) or 0) > 0
    local vis_ok = (mem.u32(s + VIS_ALPHA) or 0) > 0
    local pointer = mem.u32(s + MESSAGE_TEXT)
    local message_pending = false

    if not box_open or not valid_ptr(pointer) then
        if current then reset_message() end
    elseif not vis_ok then
        if not hidden then
            clear_message_layouts()
            hidden = true
        end
        complete_since = nil
    else
        if pointer ~= current then
            reset_message()
            current = pointer
            if mem.u8(pointer - 11) == 0x86 then
                local length = mem.u16(pointer - 2)
                if length and length > 0 and length <= 4096 then
                    local raw = mem.read(pointer, length)
                    if raw then
                        raw_text = raw
                        speaker = speaker_name(mem.u32(s + SPEAKER_ID))
                        parts = parse(raw)
                    end
                end
            end
        elseif hidden then
            for i = 1, shown_count do
                if saved_layouts[i] then
                    reader.layout("message" .. i, saved_layouts[i])
                end
            end
            hidden = false
        end

        if parts and reported < #parts then
            local first = 0
            for i = 1, reported do
                for _, piece in ipairs(parts[i].pieces) do
                    if not piece.newline then first = first + 1 end
                end
            end
            local part = parts[reported + 1]
            local count = 0
            for _, piece in ipairs(part.pieces) do
                if not piece.newline then count = count + 1 end
            end
            if count == 0 then
                reported = reported + 1
            else
                local total = 0
                for _, each in ipairs(parts) do
                    for _, piece in ipairs(each.pieces) do
                        if not piece.newline then total = total + 1 end
                    end
                end
                local list = entries(s, first, first + count - 1, total)
                local clock = mem.u32(s + CLOCK)
                if list and clock and clock >= list[#list][5] then
                    complete_since = complete_since or frame
                    if frame - complete_since >= SHOWN_FRAMES then
                        local left = mem.u32(s + BOX_LEFT) or 32
                        local top = mem.u32(s + BOX_TOP) or 303
                        local b = reader.builder()
                        local cells, ruby = {}, {}
                        local starts = {}
                        local entry = 0
                        for index, piece in ipairs(part.pieces) do
                            starts[index] = b:length()
                            b:add(piece.text)
                            if piece.newline then
                                cells[#cells + 1] = false
                            else
                                entry = entry + 1
                                local e = list[entry]
                                cells[#cells + 1] = { left + e[1], top + e[2], e[3], e[4] }
                            end
                        end
                        for _, group in ipairs(part.ruby) do
                            local from = starts[group[1]]
                            local to = starts[group[2] + 1] or b:length()
                            ruby[#ruby + 1] = { from, to - from, group[3] }
                        end
                        reported = reported + 1
                        complete_since = nil
                        shown_count = reported
                        local window = "message" .. reported
                        local layout = { space = SPACE, glyphs = cells }
                        saved_layouts[reported] = layout
                        reader.emit{ text = b:text(), speaker = speaker, ruby = ruby, window = window,
                                     id = text.hash(raw_text) .. ":" .. reported }
                        reader.layout(window, layout)
                    else
                        message_pending = true
                    end
                else
                    complete_since = nil
                    message_pending = true
                end
            end
        end
    end

    update_choice(s, message_pending)
end)
