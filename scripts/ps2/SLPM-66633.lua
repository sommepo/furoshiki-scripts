-- reader: no hooks
-- reader: title 少女魔法学 リトルウィッチロマネスク ～アリアとカヤと黒の塔～ (Shoujo Mahou Gaku Littlewitch Romanesque)
-- reader: reads Dialogue in balloons and message windows, narration, speakers, and furigana
-- reader: version SLPM-66633
-- reader: touch press
--
-- 少女魔法学 リトルウィッチロマネスク ～アリアとカヤと黒の塔～ (Littlewitch, PS2), SLPM-66633.
-- Program 841F7E7F.
--
-- The screen is a tree of C++ objects from the root at 0x004e3750. A screen (a story scene, the
-- lesson plan, the message history) is one branch of the root. In each object:
--   +0x60  f32  x, y, from the parent's
--   +0x84  f32  width, height (a balloon's)
--   +0x164 f32  opacity, 0 to 1 (pictures, balloons and texts)
--   +0x260 u32  first child, next sibling, parent; +0x274 the class (its virtual table)
-- A story scene's objects are under a CLWTalkDecor. Balloons (CBalloonDecor, the shape's name at
-- +0x380) and message windows hold a CTextDecor:
--   +0x380      the text as the game's script writes it: Shift-JIS, <BR>, <RUBY text='...'>,
--               <FONT ...>, and '.' for a pause in the typing (pointer, length)
--   +0x570 u32  begin and end of the list of its parts, one object for each character, pause,
--               row's end and reading; a character has its text at +0x4 (pointer, length) and
--               its box at +0x14 (i32 left, top, right, bottom, from the CTextDecor)
--   +0x5b4 u32  how many parts have been typed
-- Places are pixels of a 640x448 picture.
--
-- The speaker is not kept with the text. The game's script is read by a CLineTokenizer on the
-- script's own stack (address at 0x005ac474); the name is in the last command before the place it
-- has read to: @balloon id="..." or @message id="...", followed by the same text.

local BUILD = "841F7E7F"
if reader.build_id ~= BUILD then
    error("this profile is for Littlewitch Romanesque SLPM-66633 (program " .. BUILD ..
          "), the game is " .. tostring(reader.build_id))
end

local ROOT = 0x004e3750
local STACK = 0x005ac474
local STACK_SIZE = 0x8000

local VT_TALK = 0x00605718
local VT_BALLOON = 0x005fe8c0
local VT_TEXT = 0x005ff678
local VT_DRAW = 0x005ff7d0
local VT_RUBY = 0x005ff730
local VT_RUBY_END = 0x005ff710
local VT_LINES = 0x0061ae08

local SPACE = { 640, 448 }
local SHOWN_FRAMES = 3

local function pointer(v) return v and v >= 0x00640000 and v < 0x02000000 and v % 4 == 0 end

-- child, next, class
local function links(o)
    local raw = mem.read(o + 0x260, 0x18)
    if not raw then return nil end
    local child, next_, _, _, _, class = string.unpack("<IIIIII", raw)
    return child, next_, class
end

local function place(o, class)
    local raw = mem.read(o + 0x60, 8)
    local a = mem.read(o + 0x164, 4)
    if not raw or not a then return 0, 0, 0 end
    local x, y = string.unpack("<ff", raw)
    if class ~= VT_BALLOON and class ~= VT_TEXT then return x, y, 1 end
    return x, y, (string.unpack("<f", a))
end

-- The names the game shows for a character whose name in the script differs.
local NAMES = {
    ["None"] = "", ["カヤ影"] = "影", ["カヤ＝タリル"] = "？", ["オリヴィア女"] = "女",
    ["オルガ女"] = "女", ["ハイゼル男"] = "男", ["X＆Y"] = "二人", ["ウサギ"] = "うさぎ",
    ["ローブ男"] = "男", ["ローブ女"] = "女", ["古代魔法使い依頼"] = "男", ["賞金首"] = "男",
    ["偽ドミノ"] = "ドミノ", ["コンスタンティーヌ左"] = "コンスタンティーヌ",
    ["コンスタンティーヌ右"] = "コンスタンティーヌ",
}
-- Characters that are numbered in the script and shown without the number.
local NUMBERED = {
    { "トゥピ" }, { "子猫" }, { "魔犬" }, { "観客" }, { "子供" }, { "男" }, { "村人" }, { "少女" },
    { "敵兵士", "敵兵" }, { "ヴァンクリフ騎士", "ヴァンクリフ兵" }, { "ナイルの民" },
}
local NUMBERS = { ["１"] = true, ["２"] = true, ["３"] = true, ["４"] = true, ["５"] = true, ["６"] = true,
    ["Ａ"] = true, ["Ｂ"] = true, ["Ｃ"] = true, ["Ｄ"] = true }

local function shown_name(id)
    if NAMES[id] then return NAMES[id] end
    if id:sub(-3) == "？" then return "？" end
    for _, n in ipairs(NUMBERED) do
        local rest = id:sub(1, #n[1]) == n[1] and id:sub(#n[1] + 1)
        if rest and (NUMBERS[rest] or rest:match("^[%dA-D]$")) then return n[2] or n[1] end
    end
    return id
end

local function std_string(at, limit)
    local raw = mem.read(at, 8)
    if not raw then return "" end
    local p, n = string.unpack("<II", raw)
    if n == 0 or n > limit or p < 0x640000 or p + n > 0x2000000 then return "" end
    return mem.read(p, n) or ""
end

-- Collects the texts under a story scene with their places, opacity and the balloon each is in.
local function visit(first, x, y, alpha, depth, found, board)
    local o, n = first, 0
    while pointer(o) and n < 200 do
        local child, next_, class = links(o)
        if not child then return end
        if class == VT_TEXT or pointer(child) then
            local ox, oy, a = place(o, class)
            ox, oy, a = x + ox, y + oy, alpha * a
            if class == VT_TEXT then
                found[#found + 1] = { at = o, x = ox, y = oy, alpha = a, board = board }
            elseif depth > 0 then
                local own = board
                if class == VT_BALLOON then
                    local size = mem.read(o + 0x84, 8)
                    if size then
                        local w, h = string.unpack("<ff", size)
                        own = { ox, oy, ox + w, oy + h, alpha = a,
                                round = std_string(o + 0x380, 32) ~= "RoundRect" }
                    end
                end
                visit(child, ox, oy, a, depth - 1, found, own)
            end
        end
        o, n = next_, n + 1
    end
end

-- The first child of the story scene under `first`, with the scene's place.
local function find_talk(first, x, y, alpha, depth)
    local o, n = first, 0
    while pointer(o) and n < 200 do
        local child, next_, class = links(o)
        if not child then return nil end
        if class == VT_TALK or (depth > 0 and pointer(child)) then
            local ox, oy, a = place(o, class)
            ox, oy, a = x + ox, y + oy, alpha * a
            if class == VT_TALK then return child, ox, oy, a end
            local c, cx, cy, ca = find_talk(child, ox, oy, a, depth - 1)
            if c then return c, cx, cy, ca end
        end
        o, n = next_, n + 1
    end
end

local function squeeze(s)
    return (s:gsub("<BR>", ""):gsub("[\r\n\t ]", ""))
end

-- The speaker of the balloon or message whose text is `raw`, from the script being read.
local function speaker_of(raw)
    local stack = mem.u32(STACK)
    if not pointer(stack) then return "" end
    local want = squeeze(raw)
    for top = STACK_SIZE - 0x1000, 0, -0x1000 do
        local part = mem.read(stack + top, 0x1000)
        local from = 1
        while part do
            local at = part:find("\x08\xae\x61\x00", from, true)
            if not at or at + 15 > #part then break end
            if at % 4 == 1 then
                local buffer, size, pos = string.unpack("<III", part, at + 4)
                if pointer(buffer) and pos > 0 and pos <= size and size < 0x40000 then
                    local start = math.max(0, pos - 1024)
                    local source = mem.read(buffer + start, pos - start) or ""
                    local id
                    for w, i, b in source:gmatch('@(%a+)[ \t]+id="([^"]*)"[^\n]*\n()') do
                        if (w == "balloon" or w == "message") and
                           squeeze(source:sub(b, b + 2 * #raw + 64)):sub(1, #want) == want then
                            id = i
                        end
                    end
                    if id then return shown_name(text.sjis(id) or "") end
                end
            end
            from = at + 4
        end
    end
    return ""
end

-- The text, its readings and one box for each character, and the number of parts. Rows are joined:
-- a break is only where the balloon's shape needs it, sometimes inside a phrase.
local function read_text(o, raw)
    local v = mem.read(o + 0x570, 8)
    if not v then return nil end
    local first, last = string.unpack("<II", v)
    local count = (last - first) // 4
    if not pointer(first) or count < 1 or count > 400 then return nil end
    local list = mem.read(first, count * 4)
    if not list then return nil end
    local b, cells = reader.builder(), {}
    local readings = raw:gmatch("<RUBY text='([^']*)'")
    local base, reading
    for i = 0, count - 1 do
        local g = string.unpack("<I", list, i * 4 + 1)
        local part = pointer(g) and mem.read(g, 0x24)
        if not part then return nil end
        local class, str, len, _, _, x0, y0, x1, y1 = string.unpack("<IIIIIiiii", part)
        if class == VT_DRAW and len > 0 and len <= 16 then
            local s = (text.sjis(mem.read(str, len) or "") or ""):gsub("･", "・")
            if base then base = base .. s else b:add(s) end
            for _ in utf8.codes(s) do cells[#cells + 1] = { x0, y0, x1 - x0, y1 - y0 } end
        elseif class == VT_RUBY then
            base = ""
            -- A reading is padded with full-width spaces where the game spreads it over its base.
            reading = (text.sjis(readings() or "") or ""):gsub("　", "")
        elseif class == VT_RUBY_END and base then
            if reading ~= "" and base ~= "" then
                b:add_ruby(base, (reading:gsub("･", "・")))
            else
                b:add(base)
            end
            base = nil
        end
    end
    if base then b:add(base) end
    return b, cells, count
end

-- The texts on screen, by address, and the window numbers in use.
local shown, free = {}, {}

-- A balloon that came later is drawn over the earlier ones: what it covers is no longer on screen.
-- Every shape but the box is taken as an ellipse.
local function covered(cx, cy, index, found)
    for j = index + 1, #found do
        local b = found[j].board
        if b and b ~= found[index].board and b.alpha >= 0.5 then
            local w, h = (b[3] - b[1]) / 2, (b[4] - b[2]) / 2
            local dx, dy = math.abs(cx - b[1] - w), math.abs(cy - b[2] - h)
            if b.round then
                if w > 0 and h > 0 and (dx / w) ^ 2 + (dy / h) ^ 2 < 1 then return true end
            elseif dx < w - 4 and dy < h - 4 then
                return true
            end
        end
    end
    return false
end

local function place_cells(s, f, index, found, visible)
    local x, y = math.floor(f.x + 0.5), math.floor(f.y + 0.5)
    local glyphs, key, any = {}, { x, y }, false
    if visible then
        for i, c in ipairs(s.cells) do
            local cx, cy = x + c[1], y + c[2]
            local hidden = covered(cx + c[3] / 2, cy + c[4] / 2, index, found)
            glyphs[i] = not hidden and { cx, cy, c[3], c[4] }
            key[#key + 1] = hidden and "-" or "+"
            any = any or not hidden
        end
    end
    local signature = any and table.concat(key, " ") or ""
    if signature == s.signature then return end
    s.signature = signature
    s.layout_on = any
    reader.layout(s.window, any and { space = SPACE, glyphs = glyphs } or nil)
end

local function forget(at)
    local s = shown[at]
    if s.layout_on then reader.layout(s.window, nil) end
    free[s.number] = nil
    shown[at] = nil
end

reader.on_state_loaded(function()
    for i = 0, 15 do reader.layout("text" .. i, nil) end
    shown, free = {}, {}
end)

reader.on_frame(function(frame)
    local root = mem.u32(ROOT)
    local found = {}
    local below = false
    if pointer(root) then
        -- Each screen is a branch of the root, drawn in order. The message history and the other
        -- full screens are branches after the story's.
        local branch, n, talk = links(root), 0, nil
        while pointer(branch) and n < 32 do
            local child, next_ = links(branch)
            if not child then break end
            if talk then
                below = below or pointer(child)
            elseif pointer(child) then
                local x, y, a
                talk, x, y, a = find_talk(child, 0, 0, 1, 2)
                if talk then visit(talk, x, y, a, 3, found) end
            end
            branch, n = next_, n + 1
        end
    end
    local here = {}
    for _, f in ipairs(found) do here[f.at] = true end
    local gone = {}
    for at in pairs(shown) do if not here[at] then gone[#gone + 1] = at end end
    table.sort(gone)
    for _, at in ipairs(gone) do forget(at) end

    for i, f in ipairs(found) do
        local raw = std_string(f.at + 0x380, 2000)
        local typed = mem.u32(f.at + 0x5b4) or 0
        local s = shown[f.at]
        if s and (s.raw ~= raw or typed < s.typed) then forget(f.at); s = nil end
        if raw ~= "" then
            if not s then
                local n = 0
                while free[n] do n = n + 1 end
                free[n] = true
                s = { raw = raw, number = n, window = "text" .. n, typed = 0, speaker = speaker_of(raw) }
                shown[f.at] = s
            end
            s.typed = typed
            local visible = f.alpha >= 0.5 and not below
            if visible and not s.reported then
                local b, cells, count = read_text(f.at, raw)
                if b and typed >= count then
                    -- A line skipped over is gone within a frame or two and is not reported.
                    s.since = s.since or frame
                    if frame - s.since >= SHOWN_FRAMES then
                        s.reported = true
                        reader.emit{ text = b:text(), ruby = b:ruby(), speaker = s.speaker, window = s.window,
                                     id = text.hash(raw) }
                        s.cells = cells
                    end
                end
            end
            if s.cells then place_cells(s, f, i, found, visible) end
        end
    end
end)
