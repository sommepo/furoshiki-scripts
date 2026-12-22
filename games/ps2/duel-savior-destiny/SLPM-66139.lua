-- reader: no hooks
-- reader: title デュエルセイヴァー デスティニー (Duel Savior Destiny)
-- reader: reads Dialogue, narration, speakers and choices
-- reader: version SLPM-66139, disc version 1.02
-- reader: touch press
--
-- The program keeps each text on the screen as an object of its own with a list of its characters:
-- their Shift-JIS codes, their places on a 640 by 480 picture and whether each is drawn. The
-- list is there as soon as the message starts, while its letters still appear one by one; only a
-- message whose face changes in the middle gets the rest of its list later. The log, the full
-- screens and the hidden window put every character in the hidden state, so the words are left to
-- click only while they can be seen.
--
-- Not read: the fights' labels, the menus, the log, the films and the names of places on scene changes.
--
local BUILD = "EDAF602D"
if reader.build_id ~= BUILD then
    error("this profile is for SLPM-66139 (program " .. BUILD .. "), the game is " ..
          tostring(reader.build_id))
end

local MESSAGE = 0x262fac       -- pointer to the message's text object, 0 when there is none
local NUMBER = 0x253228        -- the message's number
local SCRIPT, SCRIPT_SIZE = 0x252db8, 256 -- the message as the script has it, with its codes
local NAME, NAME_SIZE = 0x252eb8, 40 -- the speaker, empty for narration

local TEXT_LIST = 0x58         -- a text object: pointer to the list of its characters
local LIST_FIRST, LIST_LAST = 4, 8 -- a list: its first and last node; a node: the next one, the one before, the character
local CHAR_STATE = 0x3c        -- a character: how it is drawn
local CHAR_CODE = 0x58         -- its Shift-JIS code
local CHAR_PICTURE = 0x74      -- 1 for a small picture (a drop of sweat, a heart) in the text
local APPEARING, SHOWN = 1, 2  -- 0 before its turn, 5 once hidden

local SPACE = { 640, 480 }
local WIDTH, HEIGHT = 18, 24
local CHAR_MAX = 400
local SHOWN_FRAMES = 8         -- a text passed sooner than this is not read

local function inside(at) return at >= 0x100000 and at < 0x1ffff00 end

local function first_node(object)
    if not inside(object) then return 0 end
    local list = mem.u32(object + TEXT_LIST)
    return inside(list) and mem.u32(list + LIST_FIRST) or 0
end

-- Whether a text is on the screen: a menu or the log hides each of its characters.
local function visible(object)
    local node = first_node(object)
    if not inside(node) then return false end
    local character = mem.u32(node + 8)
    if not inside(character) then return false end
    local state = mem.u32(character + CHAR_STATE)
    return state == APPEARING or state == SHOWN
end

-- The characters of a text with the place of each, without the pictures and the spaces at its end.
local function characters(object)
    local out, cells, node, count = {}, {}, first_node(object), 0
    while inside(node) and count < CHAR_MAX do
        local following, _, at = string.unpack("<I4I4I4", mem.read(node, 12))
        if not inside(at) then break end
        local code = mem.read(at + CHAR_CODE, 2)
        if mem.u16(at + CHAR_PICTURE) == 0 then
            local x, y = string.unpack("<i4i4", mem.read(at + 0x1c, 8))
            out[#out + 1] = text.sjis(code:byte(2) == 0 and code:sub(1, 1) or code) or "？"
            cells[#cells + 1] = { x, y, WIDTH, HEIGHT }
        end
        node, count = following, count + 1
    end
    while out[#out] == " " or out[#out] == "　" do out[#out], cells[#cells] = nil, nil end
    return table.concat(out), cells
end

-- The script's codes: a voice, a face, a small picture, and a letter with a number.
local CODES = { "@v[a-z0-9_]+", "@h%d%d%d%d%u%u", "@g[\1-\127\194-\244][\128-\191]*", "@%l%d*" }

-- The whole of a message. Where the face changes in the middle of one, the program adds the rest of
-- its characters to the list only after a pause for the voice; the script's text has them already.
local function whole(body, script)
    for _, code in ipairs(CODES) do script = script:gsub(code, "") end
    while script:sub(-1) == " " or script:sub(-3) == "　" do
        script = script:sub(1, script:sub(-1) == " " and -2 or -4)
    end
    return script:sub(1, #body) == body and script or body
end

-- The part of a message that is new, with its places. After the code @k the program adds a message to
-- the one before it instead of clearing the window, and only what was added is reported.
local before = {}              -- the message that was read last: its object, number and text

local function added(object, script, body, cells)
    local number = mem.u32(NUMBER)
    if before.object ~= object or before.number ~= number then
        local goes_on = before.object == object and script:find("@k", 1, true) and
                        #body > #before.body and body:sub(1, #before.body) == before.body
        before = { object = object, number = number, start = goes_on and #before.body or 0 }
    end
    before.body = body
    local start = before.start
    while start > 0 and body:sub(start + 1, start + 3) == "　" do start = start + 3 end
    if start == 0 then return body, cells end
    return body:sub(start + 1), table.move(cells, text.len(body:sub(1, start)) + 1, #cells, 1, {})
end

-- `reported` is the last message put out, `placed` the last node of the list its places were
-- read from: they go while
-- something hides it and come back without a second report.
local reported, pending, since, placed

local function message_hidden()
    if placed then reader.layout("message", nil) end
    placed, pending = nil, nil
end

local function message(frame, at_once)
    local object = mem.u32(MESSAGE)
    if not visible(object) then return message_hidden() end
    local key = object .. ":" .. mem.u32(NUMBER)
    if key ~= pending then
        message_hidden()
        pending, since = key, frame
        return
    end
    if not at_once and frame - since < SHOWN_FRAMES then return end
    local last = mem.u32(mem.u32(object + TEXT_LIST) + LIST_LAST)
    if last == placed then return end
    local body, cells = characters(object)
    if body == "" then return end
    local script = text.sjis(mem.read(SCRIPT, SCRIPT_SIZE):match("^[^%z]*")) or ""
    body, cells = added(object, script, body, cells)
    body = whole(body, script)
    local id = mem.u32(NUMBER) .. ":" .. text.hash(body)
    if id ~= reported then
        reported = id
        local name = text.sjis(mem.read(NAME, NAME_SIZE):match("^[^%z]*")) or ""
        reader.emit{ text = body, speaker = name, window = "message", id = id }
    end
    for i = #cells + 1, text.len(body) do cells[i] = false end
    reader.layout("message", { space = SPACE, glyphs = cells })
    placed = last
end

-- Two kinds of choice. On the map the player picks a place to go to, and only the name of the
-- place that is lit is drawn; in a menu of answers all of them are.
local MAP, MAP_CLASS = 0x263020, 0x386e00 -- pointer to the map's object, what that object starts with
local POINTS, POINT_COUNT = 0x58, 15 -- in it: a pointer for each place on offer, 0 for the others
local POINT_LIT = 0x94         -- and the pointer of the place that is lit
local POINT_LABEL = 0x60       -- a place: the text object of its name while it is lit
local PLACES, PLACE_SIZE = 0x25e840, 0x108 -- the places' names
local MENU, MENU_CLASS = 0x263024, 0x386ef0 -- the same for a menu of answers
local ANSWERS, ANSWER_COUNT = 0x58, 10
local ANSWER_LIT = 0x80        -- 0 while the system menu has the buttons
local ANSWER_LABEL = 0x68      -- an answer: its text object

local choice                   -- the choice on the screen: its answers and what is out of it

local function object_of(slot, class)
    local object = mem.u32(slot)
    return inside(object) and mem.u32(object) == class and object or nil
end

local function map_choice(object)
    local found = { object = object, lit = POINT_LIT, label = POINT_LABEL, only_lit = true, items = {}, texts = {} }
    for id = 0, POINT_COUNT - 1 do
        local point = mem.u32(object + POINTS + 4 * id)
        if point ~= 0 then
            found.items[#found.items + 1] = point
            found.texts[#found.texts + 1] = text.sjis(mem.read(PLACES + id * PLACE_SIZE, 32):match("^[^%z]*")) or ""
        end
    end
    return found
end

local function answer_choice(object)
    local found = { object = object, lit = ANSWER_LIT, label = ANSWER_LABEL, items = {}, texts = {} }
    for i = 0, ANSWER_COUNT - 1 do
        local item = mem.u32(object + ANSWERS + 4 * i)
        if inside(item) then
            found.items[#found.items + 1] = item
            found.texts[#found.texts + 1] = (characters(mem.u32(item + ANSWER_LABEL)))
        end
    end
    return found
end

local function choice_hidden()
    if choice.placed then reader.layout("choice", nil) end
    choice.placed = nil
end

local function choice_gone()
    if not choice then return end
    choice_hidden()
    if choice.cursor and reader.cursor then reader.cursor(nil) end
    choice = nil
end

-- The names that are on the screen, as one string: it changes when one is lit, hidden or shown.
-- A place on the map keeps the pointer of its name after it is no longer lit, and the memory there
-- is used again for the next name, so only the lit place's pointer is followed.
local function labels(lit)
    local shown, key = {}, {}
    for i, item in ipairs(choice.items) do
        local label = mem.u32(item + choice.label)
        if (item == lit or not choice.only_lit) and visible(label) then
            shown[i] = label
            key[#key + 1] = i .. ":" .. label
        end
    end
    return shown, table.concat(key, " ")
end

local function open_choice()
    local map = object_of(MAP, MAP_CLASS)
    if map then return map, map_choice end
    return object_of(MENU, MENU_CLASS), answer_choice
end

-- A choice is reported on the second frame that its answers are the same, before they are drawn:
-- while the app goes on to the next choice it presses the button every eight frames, and a choice
-- reported later than that would be answered.
local function choices(object, read)
    if choice and choice.object ~= object then choice_gone() end
    if not object then return end
    if not choice or not choice.reported then
        local found = read(object)
        local body = table.concat(found.texts, "\n")
        local same = choice and choice.body == body
        choice, found.body = found, body
        if not same or #found.texts == 0 or found.texts[#found.texts] == "" then return end
        choice.reported = true
        reader.emit{ text = body, channel = "choice", window = "choice",
                     id = (read == map_choice and "map:" or "answers:") .. text.hash(body) }
    end
    local lit = mem.u32(object + choice.lit)
    local shown, key = labels(lit)
    local cursor = -1
    for i, item in ipairs(choice.items) do
        if item == lit then cursor = i - 1 end
    end
    if cursor ~= choice.cursor then
        choice.cursor = cursor
        if reader.cursor then reader.cursor(cursor) end
    end
    if key ~= (choice.placed or "") then
        choice_hidden()
        if key == "" then return end
        local glyphs = {}
        for i, body in ipairs(choice.texts) do
            local cells = shown[i] and select(2, characters(shown[i])) or {}
            if i > 1 then glyphs[#glyphs + 1] = false end
            for k = 1, text.len(body) do glyphs[#glyphs + 1] = cells[k] or false end
        end
        reader.layout("choice", { space = SPACE, glyphs = glyphs })
        choice.placed = key
    end
end

reader.on_state_loaded(function()
    message_hidden()
    choice_gone()
    reported, before = nil, {}
end)

reader.on_frame(function(frame)
    local object, read = open_choice()
    message(frame, object ~= nil) -- the message under a choice is reported before it
    choices(object, read)
end)
