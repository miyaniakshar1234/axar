-- AXAR Lua Data Serializer — Multi-format data serialization engine
-- From PRD.md: "Data interchange for plugin communication"

local DataSerializer = {}
DataSerializer.__index = DataSerializer

-- JSON Encoder
local JsonEncoder = {}
JsonEncoder.__index = JsonEncoder

function JsonEncoder.new(opts)
    opts = opts or {}
    return setmetatable({
        pretty = opts.pretty or false,
        indent = opts.indent or "  ",
        sort_keys = opts.sort_keys or false,
        max_depth = opts.max_depth or 50,
        null_value = opts.null_value or "null",
        encode_count = 0,
    }, JsonEncoder)
end

function JsonEncoder:encode(value)
    self.encode_count = self.encode_count + 1
    return self:_encode(value, 0)
end

function JsonEncoder:_encode(value, depth)
    if depth > self.max_depth then return '"[MAX DEPTH]"' end
    local t = type(value)
    if t == "nil" then return self.null_value
    elseif t == "boolean" then return value and "true" or "false"
    elseif t == "number" then
        if value ~= value then return '"NaN"' end
        if value == math.huge then return '"Infinity"' end
        return tostring(value)
    elseif t == "string" then return self:_encodeString(value)
    elseif t == "table" then
        if self:_isArray(value) then return self:_encodeArray(value, depth)
        else return self:_encodeObject(value, depth) end
    else return '"[' .. t .. ']"' end
end

function JsonEncoder:_encodeString(s)
    local escaped = s:gsub('\\', '\\\\'):gsub('"', '\\"')
        :gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
    return '"' .. escaped .. '"'
end

function JsonEncoder:_isArray(t)
    local count = 0
    for _ in pairs(t) do count = count + 1 end
    for i = 1, count do if t[i] == nil then return false end end
    return count > 0
end

function JsonEncoder:_encodeArray(arr, depth)
    local parts = {}
    for _, v in ipairs(arr) do table.insert(parts, self:_encode(v, depth + 1)) end
    if self.pretty then
        local ind = string.rep(self.indent, depth + 1)
        local outer = string.rep(self.indent, depth)
        return "[\n" .. ind .. table.concat(parts, ",\n" .. ind) .. "\n" .. outer .. "]"
    end
    return "[" .. table.concat(parts, ",") .. "]"
end

function JsonEncoder:_encodeObject(obj, depth)
    local keys = {}
    for k in pairs(obj) do table.insert(keys, k) end
    if self.sort_keys then table.sort(keys) end
    local parts = {}
    for _, k in ipairs(keys) do
        table.insert(parts, self:_encodeString(tostring(k)) .. ":" .. self:_encode(obj[k], depth + 1))
    end
    if self.pretty then
        local ind = string.rep(self.indent, depth + 1)
        local outer = string.rep(self.indent, depth)
        return "{\n" .. ind .. table.concat(parts, ",\n" .. ind) .. "\n" .. outer .. "}"
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- JSON Decoder
local JsonDecoder = {}
JsonDecoder.__index = JsonDecoder

function JsonDecoder.new() return setmetatable({decode_count = 0}, JsonDecoder) end

function JsonDecoder:decode(json_str)
    self.decode_count = self.decode_count + 1
    self._str = json_str; self._pos = 1
    self:_skip()
    return self:_parseValue()
end

function JsonDecoder:_peek() return self._str:sub(self._pos, self._pos) end
function JsonDecoder:_advance() self._pos = self._pos + 1 end

function JsonDecoder:_skip()
    while self._pos <= #self._str do
        local c = self:_peek()
        if c == " " or c == "\t" or c == "\n" or c == "\r" then self:_advance()
        else break end
    end
end

function JsonDecoder:_parseValue()
    self:_skip()
    local c = self:_peek()
    if c == '"' then return self:_parseString()
    elseif c == '{' then return self:_parseObject()
    elseif c == '[' then return self:_parseArray()
    elseif c == 't' then self._pos = self._pos + 4; return true
    elseif c == 'f' then self._pos = self._pos + 5; return false
    elseif c == 'n' then self._pos = self._pos + 4; return nil
    else return self:_parseNumber() end
end

function JsonDecoder:_parseString()
    self:_advance()
    local parts = {}
    while self._pos <= #self._str do
        local c = self:_peek()
        if c == '"' then self:_advance(); return table.concat(parts)
        elseif c == '\\' then
            self:_advance(); local esc = self:_peek(); self:_advance()
            if esc == 'n' then table.insert(parts, '\n')
            elseif esc == 't' then table.insert(parts, '\t')
            elseif esc == '"' then table.insert(parts, '"')
            elseif esc == '\\' then table.insert(parts, '\\')
            else table.insert(parts, esc) end
        else table.insert(parts, c); self:_advance() end
    end
    return table.concat(parts)
end

function JsonDecoder:_parseNumber()
    local start = self._pos
    while self._pos <= #self._str do
        if self:_peek():match('[%d%.eE%+%-]') then self:_advance() else break end
    end
    return tonumber(self._str:sub(start, self._pos - 1))
end

function JsonDecoder:_parseArray()
    self:_advance(); local arr = {}; self:_skip()
    if self:_peek() == ']' then self:_advance(); return arr end
    while true do
        self:_skip(); table.insert(arr, self:_parseValue()); self:_skip()
        local c = self:_peek()
        if c == ',' then self:_advance()
        elseif c == ']' then self:_advance(); return arr
        else return arr end
    end
end

function JsonDecoder:_parseObject()
    self:_advance(); local obj = {}; self:_skip()
    if self:_peek() == '}' then self:_advance(); return obj end
    while true do
        self:_skip(); local key = self:_parseString()
        self:_skip(); self:_advance(); self:_skip()
        obj[key] = self:_parseValue(); self:_skip()
        local c = self:_peek()
        if c == ',' then self:_advance()
        elseif c == '}' then self:_advance(); return obj
        else return obj end
    end
end

-- INI Codec
local IniCodec = {}
IniCodec.__index = IniCodec
function IniCodec.new() return setmetatable({}, IniCodec) end

function IniCodec:encode(data)
    local lines = {}
    for k, v in pairs(data) do
        if type(v) ~= "table" then table.insert(lines, k .. " = " .. tostring(v)) end
    end
    for k, v in pairs(data) do
        if type(v) == "table" then
            table.insert(lines, "\n[" .. k .. "]")
            for sk, sv in pairs(v) do table.insert(lines, sk .. " = " .. tostring(sv)) end
        end
    end
    return table.concat(lines, "\n")
end

function IniCodec:decode(text)
    local result, current = {}, nil
    current = result
    for line in text:gmatch("[^\r\n]+") do
        line = line:match("^%s*(.-)%s*$")
        if line == "" or line:sub(1,1) == ";" or line:sub(1,1) == "#" then
        elseif line:match("^%[(.+)%]$") then
            local section = line:match("^%[(.+)%]$")
            result[section] = result[section] or {}; current = result[section]
        else
            local k, v = line:match("^([%w_%.]+)%s*=%s*(.+)$")
            if k and v then
                local num = tonumber(v)
                if num then v = num
                elseif v == "true" then v = true
                elseif v == "false" then v = false end
                current[k] = v
            end
        end
    end
    return result
end

-- Serializer Factory
function DataSerializer.new()
    return setmetatable({
        json = JsonEncoder.new(), json_pretty = JsonEncoder.new({pretty=true, sort_keys=true}),
        decoder = JsonDecoder.new(), ini = IniCodec.new(),
    }, DataSerializer)
end

function DataSerializer:toJSON(value, pretty)
    if pretty then return self.json_pretty:encode(value) else return self.json:encode(value) end
end
function DataSerializer:fromJSON(str) return self.decoder:decode(str) end
function DataSerializer:toINI(data) return self.ini:encode(data) end
function DataSerializer:fromINI(str) return self.ini:decode(str) end
function DataSerializer:clone(value) return self:fromJSON(self:toJSON(value)) end

-- Tests
local function run_tests()
    local s = DataSerializer.new()
    assert(s:toJSON(nil) == "null")
    assert(s:toJSON(true) == "true")
    assert(s:toJSON(42) == "42")
    assert(s:toJSON("hi") == '"hi"')
    assert(s:toJSON({1,2,3}) == "[1,2,3]")

    assert(s:fromJSON("42") == 42)
    assert(s:fromJSON('"hi"') == "hi")
    assert(s:fromJSON("true") == true)

    local a = s:fromJSON("[1,2,3]")
    assert(#a == 3 and a[1] == 1)

    local o = s:fromJSON('{"name":"axar","ver":1}')
    assert(o.name == "axar" and o.ver == 1)

    local data = {host="localhost", port=8080, tags={"a","b"}}
    local back = s:fromJSON(s:toJSON(data))
    assert(back.host == "localhost" and back.port == 8080)

    local ini = s:toINI({host="localhost", db={port=5432}})
    assert(ini:find("host = localhost"))

    local id = s:fromINI("host = localhost\nport = 3000\n[db]\nname = axar")
    assert(id.host == "localhost" and id.db.name == "axar")

    local cl = s:clone({a=1, b={c=2}})
    assert(cl.a == 1 and cl.b.c == 2)

    print("All Lua data serializer tests passed!")
end

run_tests()
return DataSerializer
