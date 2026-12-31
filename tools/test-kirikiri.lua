-- From the repository root: lua5.4 tools/test-kirikiri.lua games/kirikiri/*/*.lua
-- All pages are invented. This tests the scripts without a game or core.
assert(#arg > 0, "pass one or more game scripts")

-- Model the reader.builder methods used by the scripts.
local function builder()
    local line, spans = "", {}
    local b = {}
    function b:length() return utf8.len(line) end
    function b:add(s) line = line .. s end
    function b:add_ruby(s, reading)
        spans[#spans + 1] = { self:length(), utf8.len(s), reading }
        self:add(s)
    end
    function b:text() return line end
    function b:ruby() return spans end
    return b
end

local function test(path)
    local id = assert(path:match("([A-Z0-9_]+)%.lua$"))
    local frame, load_state, got, source, serial
    local reader = {
        game_id = "WRONG", builder = builder,
        on_frame = function(f) frame = f end,
        on_state_loaded = function(f) load_state = f end,
        module = function(name)
            assert(name == "KAG_PAGE_V1")
            if serial then return { base = 100, size = 16392 } end
        end,
        emit = function(line)
            assert(not got, "duplicate page")
            got = line
        end
    }
    local mem = {
        u32 = function(a)
            if a == 100 then return serial end
            assert(a == 104)
            return #source
        end,
        read = function(a, size)
            assert(a == 108 and size == #source)
            return source
        end
    }
    local env = setmetatable({ reader = reader, mem = mem }, { __index = _G })
    local script = assert(loadfile(path, "t", env))
    assert(not pcall(script) and not frame, "accepted a mismatched game")
    reader.game_id = id
    script()
    frame() -- no module
    assert(not got)
    serial = 0
    local function send(page, expected, speaker, choices)
        serial, source, got = serial + 1, page, nil
        frame()
        frame() -- no second event for this serial
        if not expected then assert(not got) return end
        assert(got and got.text == expected and got.speaker == speaker, path)
        assert(got.window == (choices and "choice" or "message"))
        assert(got.channel == (choices and "choice" or nil))
        return got.ruby
    end
    send("")
    send("\255")
    send(string.rep("a", 16385))
    local z = id == "HITOZUMA_ANIM_167818B3" or id == "KR_D2867EAB"
    if z then
        send('[seladd text="北"]')
        send('[seladd text="北" exp="x++"]\n[seladd text="南"]\n[select]', "北\n南", nil, true)
        send("[vo key]\n【A】\r\n「山の\n上」", "「山の上」", "A")
        if id == "KR_D2867EAB" then
            local r = send("朝[電車'でんしゃ][駅'えき]", "朝電車駅")
            assert(#r == 2 and r[1][1] == 1 and r[1][2] == 2 and r[2][1] == 3)
        end
    else
        send("未完")
        send('[NAME_W n="A"]\\\r\n「山の\n上」[T_NEXT]', "「山の上」", "A")
        send('[START_MPEG file="&a[0][1]"][NAME_M n=""]空[T_NEXT]', "空")
        send('[SELECT_CENTER sel_1="東" sel_3="西"]')
        send('[SELECT_CENTER sel_1="東" sel_2="西"]', "東\n西", nil, true)
        if id == "LPK30004_CF322320" then send("空[L_NEXT]", "空") end
        if id == "LBK30040_5841DFAD" then send('[NAME_M2 n="B"]空[T_NEXT]', "空", "B") end
        if id == "LBK30048_997A5E9A" then
            send('[SELECT_CENTER sel_1="A" sel_2="B" sel_3="C" sel_4="D" sel_5="E"]',
                 "A\nB\nC\nD\nE", nil, true)
        end
    end
    local stop = z and "" or "[T_NEXT]"
    if id ~= "KR_D2867EAB" then
        local r = send('　青い[ruby text="そら"]空' .. stop, "青い空")
        assert(#r == 1 and r[1][1] == 2 and r[1][2] == 1 and r[1][3] == "そら")
    end
    send(";comment\n*label\n　雪" .. stop, "雪")
    send("雪" .. stop, "雪") -- same text, new serial
    got = nil
    load_state()
    frame()
    assert(got and got.text == "雪")
    print(id, "passed")
end

for _, path in ipairs(arg) do test(path) end
