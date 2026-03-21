-- AXAR Lua Codec — Multi-format data encode/decode engine
-- From PRD.md: "Data interchange for plugin communication"

local Codec = {}
Codec.__index = Codec

function Codec.new(opts)
    opts = opts or {}
    return setmetatable({
        pretty = opts.pretty ~= false,
        indent_str = opts.indent or "  ",
        null_val = opts.null_val or "null",
        delim = opts.delim or ",",
        total_encodes = 0,
        total_decodes = 0,
        total_bytes = 0,
        created_at = os.clock(),
    }, Codec)
end

-- ============================================================================
-- JSON Encode
-- ============================================================================

function Codec:encodeJSON(value, depth)
    self.total_encodes = self.total_encodes + 1
    depth = depth or 0
    local result = self:_jsonEnc(value, depth)
    self.total_bytes = self.total_bytes + #result
    return result
end

function Codec:_jsonEnc(v, d)
    local t = type(v)
    if v == nil then return self.null_val
    elseif t == "boolean" then return v and "true" or "false"
    elseif t == "number" then
        if v ~= v then return self.null_val end
        return tostring(v)
    elseif t == "string" then return self:_esc(v)
    elseif t == "table" then
        if self:_isArr(v) then return self:_jsonArr(v, d)
        else return self:_jsonObj(v, d) end
    end
    return self.null_val
end

function Codec:_esc(s)
    local escaped = s:gsub('\\', '\\\\')
        :gsub('"', '\\"'):gsub('\n', '\\n')
        :gsub('\r', '\\r'):gsub('\t', '\\t')
    return '"' .. escaped .. '"'
end

function Codec:_isArr(t)
    if #t == 0 then
        for _ in pairs(t) do return false end
        return true
    end
    local i = 0
    for _ in pairs(t) do i = i + 1; if t[i] == nil then return false end end
    return true
end

function Codec:_jsonArr(arr, d)
    if #arr == 0 then return "[]" end
    local items = {}
    local ind = self.pretty and ("\n" .. string.rep(self.indent_str, d + 1)) or ""
    local close = self.pretty and ("\n" .. string.rep(self.indent_str, d)) or ""
    for _, v in ipairs(arr) do
        table.insert(items, ind .. self:_jsonEnc(v, d + 1))
    end
    return "[" .. table.concat(items, ",") .. close .. "]"
end

function Codec:_jsonObj(obj, d)
    local keys = {}
    for k in pairs(obj) do table.insert(keys, k) end
    table.sort(keys)
    if #keys == 0 then return "{}" end
    local items = {}
    local ind = self.pretty and ("\n" .. string.rep(self.indent_str, d + 1)) or ""
    local close = self.pretty and ("\n" .. string.rep(self.indent_str, d)) or ""
    local sep = self.pretty and ": " or ":"
    for _, k in ipairs(keys) do
        table.insert(items, ind .. self:_esc(tostring(k)) .. sep .. self:_jsonEnc(obj[k], d + 1))
    end
    return "{" .. table.concat(items, ",") .. close .. "}"
end

-- ============================================================================
-- JSON Decode
-- ============================================================================

function Codec:decodeJSON(json)
    self.total_decodes = self.total_decodes + 1
    local pos = 1

    local function ws()
        while pos <= #json do
            local c = json:sub(pos, pos)
            if c == ' ' or c == '\t' or c == '\n' or c == '\r' then pos = pos + 1
            else break end
        end
    end

    local parseVal

    local function parseStr()
        pos = pos + 1
        local start = pos
        local buf = {}
        while pos <= #json do
            local c = json:sub(pos, pos)
            if c == '\\' then
                table.insert(buf, json:sub(start, pos - 1))
                pos = pos + 1
                local e = json:sub(pos, pos)
                if e == 'n' then table.insert(buf, '\n')
                elseif e == 't' then table.insert(buf, '\t')
                elseif e == '"' then table.insert(buf, '"')
                elseif e == '\\' then table.insert(buf, '\\')
                else table.insert(buf, e) end
                pos = pos + 1; start = pos
            elseif c == '"' then
                table.insert(buf, json:sub(start, pos - 1))
                pos = pos + 1
                return table.concat(buf)
            else pos = pos + 1 end
        end
        return table.concat(buf)
    end

    local function parseNum()
        local start = pos
        while pos <= #json do
            if json:sub(pos, pos):match('[%d%.%-eE%+]') then pos = pos + 1
            else break end
        end
        return tonumber(json:sub(start, pos - 1))
    end

    local function parseArr()
        pos = pos + 1; local arr = {}; ws()
        if json:sub(pos, pos) == ']' then pos = pos + 1; return arr end
        while pos <= #json do
            ws(); table.insert(arr, parseVal()); ws()
            if json:sub(pos, pos) == ',' then pos = pos + 1
            elseif json:sub(pos, pos) == ']' then pos = pos + 1; return arr end
        end
        return arr
    end

    local function parseObj()
        pos = pos + 1; local obj = {}; ws()
        if json:sub(pos, pos) == '}' then pos = pos + 1; return obj end
        while pos <= #json do
            ws(); local key = parseStr(); ws()
            pos = pos + 1; ws()
            obj[key] = parseVal(); ws()
            if json:sub(pos, pos) == ',' then pos = pos + 1
            elseif json:sub(pos, pos) == '}' then pos = pos + 1; return obj end
        end
        return obj
    end

    parseVal = function()
        ws()
        local c = json:sub(pos, pos)
        if c == '"' then return parseStr()
        elseif c == '{' then return parseObj()
        elseif c == '[' then return parseArr()
        elseif c == 't' then pos = pos + 4; return true
        elseif c == 'f' then pos = pos + 5; return false
        elseif c == 'n' then pos = pos + 4; return nil
        else return parseNum() end
    end

    return parseVal()
end

-- ============================================================================
-- CSV Encode/Decode
-- ============================================================================

function Codec:encodeCSV(rows, hdrs)
    self.total_encodes = self.total_encodes + 1
    local lines = {}
    if hdrs then table.insert(lines, table.concat(hdrs, self.delim)) end
    for _, row in ipairs(rows) do
        local cells = {}
        for _, c in ipairs(row) do
            local s = tostring(c)
            if s:find(self.delim) or s:find('"') or s:find('\n') then
                s = '"' .. s:gsub('"', '""') .. '"'
            end
            table.insert(cells, s)
        end
        table.insert(lines, table.concat(cells, self.delim))
    end
    local r = table.concat(lines, "\n")
    self.total_bytes = self.total_bytes + #r
    return r
end

function Codec:decodeCSV(csv)
    self.total_decodes = self.total_decodes + 1
    local rows = {}
    for line in csv:gmatch("[^\n]+") do
        local cells = {}
        local p = 1
        while p <= #line do
            local c = line:sub(p, p)
            if c == '"' then
                p = p + 1; local start = p
                while p <= #line do
                    if line:sub(p, p) == '"' then
                        if line:sub(p+1, p+1) == '"' then p = p + 2
                        else break end
                    else p = p + 1 end
                end
                table.insert(cells, line:sub(start, p-1):gsub('""', '"'))
                p = p + 1
                if line:sub(p, p) == self.delim then p = p + 1 end
            else
                local sp = line:find(self.delim, p, true)
                if sp then table.insert(cells, line:sub(p, sp-1)); p = sp + 1
                else table.insert(cells, line:sub(p)); break end
            end
        end
        table.insert(rows, cells)
    end
    return rows
end

-- ============================================================================
-- INI Encode/Decode
-- ============================================================================

function Codec:encodeINI(data)
    self.total_encodes = self.total_encodes + 1
    local lines = {}
    for k, v in pairs(data) do
        if type(v) ~= "table" then table.insert(lines, k .. " = " .. tostring(v)) end
    end
    for k, v in pairs(data) do
        if type(v) == "table" then
            table.insert(lines, ""); table.insert(lines, "[" .. k .. "]")
            for sk, sv in pairs(v) do table.insert(lines, sk .. " = " .. tostring(sv)) end
        end
    end
    local r = table.concat(lines, "\n")
    self.total_bytes = self.total_bytes + #r
    return r
end

function Codec:decodeINI(ini)
    self.total_decodes = self.total_decodes + 1
    local data = {}; local sec = nil
    for line in ini:gmatch("[^\n]+") do
        local s = line:match("^%s*(.-)%s*$")
        if s == "" or s:sub(1,1) == ";" or s:sub(1,1) == "#" then
        elseif s:match("^%[(.+)%]$") then
            sec = s:match("^%[(.+)%]$"); data[sec] = data[sec] or {}
        else
            local k, v = s:match("^(.-)%s*=%s*(.+)$")
            if k then
                if v == "true" then v = true
                elseif v == "false" then v = false
                elseif tonumber(v) then v = tonumber(v) end
                if sec then data[sec][k] = v else data[k] = v end
            end
        end
    end
    return data
end

-- ============================================================================
-- Stats & Report
-- ============================================================================

function Codec:stats()
    return {
        encodes = self.total_encodes,
        decodes = self.total_decodes,
        bytes = self.total_bytes,
        uptime = os.clock() - self.created_at,
    }
end

function Codec:report()
    local st = self:stats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR CODEC REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Encodes:   %d", st.encodes))
    table.insert(lines, string.format("  Decodes:   %d", st.decodes))
    table.insert(lines, string.format("  Bytes:     %d", st.bytes))
    table.insert(lines, string.format("  Uptime:    %.3fs", st.uptime))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local c = Codec.new()

    local obj = {name = "AXAR", version = 1, active = true, tags = {"a", "b"}}
    local j = c:encodeJSON(obj)
    assert(j:find('"name"')); assert(j:find('"AXAR"'))
    local p = c:decodeJSON(j)
    assert(p.name == "AXAR"); assert(p.version == 1); assert(p.active == true)
    assert(#p.tags == 2)

    assert(c:encodeJSON(42) == "42")
    assert(c:encodeJSON(true) == "true")
    assert(c:encodeJSON(nil) == "null")
    assert(c:encodeJSON("hi") == '"hi"')

    local nested = c:decodeJSON('{"a":{"b":1}}')
    assert(nested.a.b == 1)

    local csv = c:encodeCSV({{1,"Alice"},{2,"Bob"}}, {"id","name"})
    assert(csv:find("id,name"))
    local rows = c:decodeCSV(csv)
    assert(#rows == 3)

    local ini = c:encodeINI({app = "AX", db = {host = "local", port = 5432}})
    assert(ini:find("[db]"))
    local id = c:decodeINI(ini)
    assert(id.app == "AX"); assert(id.db.host == "local"); assert(id.db.port == 5432)

    local st = c:stats()
    assert(st.encodes > 0); assert(st.decodes > 0)

    local rpt = c:report()
    assert(rpt:find("CODEC"))

    print("All Lua codec tests passed!")
end

run_tests()
return Codec
