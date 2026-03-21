-- ============================================================================
-- AXAR Lua Serializer — Multi-format data serialization and schema validation
-- From PRD.md: "Cross-language data interchange for plugin system"
-- the character of your code. the character of you.
-- ============================================================================

local Serializer = {}
Serializer.__index = Serializer

-- ============================================================================
-- Type System
-- ============================================================================

local Types = {
    NIL = "nil",
    BOOLEAN = "boolean",
    INTEGER = "integer",
    NUMBER = "number",
    STRING = "string",
    TABLE = "table",
    ARRAY = "array",
    OBJECT = "object",
    BINARY = "binary",
}

Serializer.Types = Types

local function classifyType(value)
    local t = type(value)
    if t == "nil" then return Types.NIL end
    if t == "boolean" then return Types.BOOLEAN end
    if t == "number" then
        if value == math.floor(value) and value >= -2147483648 and value <= 2147483647 then
            return Types.INTEGER
        end
        return Types.NUMBER
    end
    if t == "string" then return Types.STRING end
    if t == "table" then
        if #value > 0 then return Types.ARRAY end
        return Types.OBJECT
    end
    return Types.NIL
end

-- ============================================================================
-- Schema Definition & Validation
-- ============================================================================

local Schema = {}
Schema.__index = Schema

function Schema.new(name)
    return setmetatable({
        name = name or "unnamed",
        fields = {},
        required_fields = {},
        validators = {},
        defaults = {},
    }, Schema)
end

function Schema:field(name, field_type, opts)
    opts = opts or {}
    self.fields[name] = {
        type = field_type,
        nullable = opts.nullable or false,
        min = opts.min,
        max = opts.max,
        pattern = opts.pattern,
        enum_values = opts.enum_values,
        default = opts.default,
    }
    if opts.required then
        self.required_fields[name] = true
    end
    if opts.default ~= nil then
        self.defaults[name] = opts.default
    end
    return self
end

function Schema:validate(data)
    local errors = {}
    if type(data) ~= "table" then
        return false, {"Expected table, got " .. type(data)}
    end
    -- Check required
    for fname, _ in pairs(self.required_fields) do
        if data[fname] == nil then
            table.insert(errors, "Missing required field: " .. fname)
        end
    end
    -- Validate types and constraints
    for fname, fdef in pairs(self.fields) do
        local value = data[fname]
        if value ~= nil then
            local actual = classifyType(value)
            if fdef.type ~= actual and not (fdef.nullable and value == nil) then
                if not (fdef.type == Types.NUMBER and actual == Types.INTEGER) then
                    table.insert(errors, string.format(
                        "Field '%s': expected %s, got %s", fname, fdef.type, actual))
                end
            end
            if fdef.min and type(value) == "number" and value < fdef.min then
                table.insert(errors, string.format(
                    "Field '%s': value %s below minimum %s", fname, value, fdef.min))
            end
            if fdef.max and type(value) == "number" and value > fdef.max then
                table.insert(errors, string.format(
                    "Field '%s': value %s above maximum %s", fname, value, fdef.max))
            end
            if fdef.min and type(value) == "string" and #value < fdef.min then
                table.insert(errors, string.format(
                    "Field '%s': string length %d below minimum %d", fname, #value, fdef.min))
            end
            if fdef.max and type(value) == "string" and #value > fdef.max then
                table.insert(errors, string.format(
                    "Field '%s': string length %d above maximum %d", fname, #value, fdef.max))
            end
            if fdef.pattern and type(value) == "string" then
                if not value:match(fdef.pattern) then
                    table.insert(errors, string.format(
                        "Field '%s': does not match pattern '%s'", fname, fdef.pattern))
                end
            end
            if fdef.enum_values then
                local found = false
                for _, ev in ipairs(fdef.enum_values) do
                    if ev == value then found = true; break end
                end
                if not found then
                    table.insert(errors, string.format(
                        "Field '%s': value not in allowed values", fname))
                end
            end
        end
    end
    return #errors == 0, errors
end

function Schema:applyDefaults(data)
    local result = {}
    for k, v in pairs(data) do
        result[k] = v
    end
    for fname, default in pairs(self.defaults) do
        if result[fname] == nil then
            result[fname] = default
        end
    end
    return result
end

Serializer.Schema = Schema

-- ============================================================================
-- JSON Serializer (subset — no external deps)
-- ============================================================================

local JSON = {}

function JSON.encode(value, indent, depth)
    depth = depth or 0
    indent = indent or nil
    local t = type(value)
    if value == nil then return "null" end
    if t == "boolean" then return value and "true" or "false" end
    if t == "number" then
        if value ~= value then return "null" end -- NaN
        if value == 1/0 or value == -1/0 then return "null" end
        if value == math.floor(value) then return tostring(math.floor(value)) end
        return string.format("%.14g", value)
    end
    if t == "string" then
        local escaped = value
            :gsub("\\", "\\\\")
            :gsub('"', '\\"')
            :gsub("\n", "\\n")
            :gsub("\r", "\\r")
            :gsub("\t", "\\t")
            :gsub("\b", "\\b")
            :gsub("\f", "\\f")
        return '"' .. escaped .. '"'
    end
    if t == "table" then
        -- Check if array
        local is_array = true
        local max_index = 0
        for k, _ in pairs(value) do
            if type(k) ~= "number" or k ~= math.floor(k) or k < 1 then
                is_array = false
                break
            end
            if k > max_index then max_index = k end
        end
        if max_index == 0 and next(value) ~= nil then is_array = false end

        local newline = indent and "\n" or ""
        local pad = indent and string.rep(indent, depth + 1) or ""
        local close_pad = indent and string.rep(indent, depth) or ""
        local sep = indent and ",\n" or ","

        if is_array then
            local parts = {}
            for i = 1, max_index do
                parts[i] = pad .. JSON.encode(value[i], indent, depth + 1)
            end
            if #parts == 0 then return "[]" end
            return "[" .. newline .. table.concat(parts, sep) .. newline .. close_pad .. "]"
        else
            local parts = {}
            -- Sort keys for deterministic output
            local keys = {}
            for k, _ in pairs(value) do table.insert(keys, k) end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            for _, k in ipairs(keys) do
                table.insert(parts, pad .. JSON.encode(tostring(k), indent, depth + 1) ..
                    (indent and ": " or ":") .. JSON.encode(value[k], indent, depth + 1))
            end
            if #parts == 0 then return "{}" end
            return "{" .. newline .. table.concat(parts, sep) .. newline .. close_pad .. "}"
        end
    end
    return "null"
end

function JSON.encodePretty(value)
    return JSON.encode(value, "  ")
end

Serializer.JSON = JSON

-- ============================================================================
-- INI Serializer
-- ============================================================================

local INI = {}

function INI.encode(data)
    local lines = {}
    -- Global keys first
    for k, v in pairs(data) do
        if type(v) ~= "table" then
            table.insert(lines, k .. " = " .. tostring(v))
        end
    end
    -- Sections
    for section, values in pairs(data) do
        if type(values) == "table" then
            table.insert(lines, "")
            table.insert(lines, "[" .. section .. "]")
            for k, v in pairs(values) do
                table.insert(lines, k .. " = " .. tostring(v))
            end
        end
    end
    return table.concat(lines, "\n")
end

function INI.decode(text)
    local result = {}
    local current_section = nil
    for line in text:gmatch("[^\n]+") do
        line = line:match("^%s*(.-)%s*$") -- Trim
        if line == "" or line:sub(1, 1) == ";" or line:sub(1, 1) == "#" then
            -- Comment or blank
        elseif line:match("^%[(.+)%]$") then
            current_section = line:match("^%[(.+)%]$")
            result[current_section] = result[current_section] or {}
        else
            local key, value = line:match("^([^=]+)%s*=%s*(.+)$")
            if key and value then
                key = key:match("^%s*(.-)%s*$")
                value = value:match("^%s*(.-)%s*$")
                -- Try to parse value
                if value == "true" then value = true
                elseif value == "false" then value = false
                elseif tonumber(value) then value = tonumber(value)
                end
                if current_section then
                    result[current_section][key] = value
                else
                    result[key] = value
                end
            end
        end
    end
    return result
end

Serializer.INI = INI

-- ============================================================================
-- CSV Serializer
-- ============================================================================

local CSV = {}

function CSV.encode(data, headers)
    if #data == 0 then return "" end
    local lines = {}
    -- Auto-detect headers
    if not headers then
        headers = {}
        local seen = {}
        for _, row in ipairs(data) do
            for k, _ in pairs(row) do
                if not seen[k] then
                    seen[k] = true
                    table.insert(headers, k)
                end
            end
        end
        table.sort(headers)
    end
    -- Header row
    table.insert(lines, table.concat(headers, ","))
    -- Data rows
    for _, row in ipairs(data) do
        local cells = {}
        for _, h in ipairs(headers) do
            local val = tostring(row[h] or "")
            if val:find(",") or val:find('"') or val:find("\n") then
                val = '"' .. val:gsub('"', '""') .. '"'
            end
            table.insert(cells, val)
        end
        table.insert(lines, table.concat(cells, ","))
    end
    return table.concat(lines, "\n")
end

function CSV.decode(text)
    local result = {}
    local lines_iter = text:gmatch("[^\n]+")
    local header_line = lines_iter()
    if not header_line then return result end
    local headers = {}
    for field in header_line:gmatch("([^,]+)") do
        table.insert(headers, field:match("^%s*(.-)%s*$"))
    end
    for line in lines_iter do
        local row = {}
        local i = 1
        for field in line:gmatch("([^,]+)") do
            field = field:match("^%s*(.-)%s*$")
            if headers[i] then
                if tonumber(field) then
                    row[headers[i]] = tonumber(field)
                elseif field == "true" then
                    row[headers[i]] = true
                elseif field == "false" then
                    row[headers[i]] = false
                else
                    row[headers[i]] = field
                end
            end
            i = i + 1
        end
        table.insert(result, row)
    end
    return result
end

Serializer.CSV = CSV

-- ============================================================================
-- Key-Value Serializer (simple binary format)
-- ============================================================================

local KV = {}

function KV.encode(data)
    local parts = {}
    -- Sort keys for determinism
    local keys = {}
    for k, _ in pairs(data) do table.insert(keys, k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = data[k]
        local vtype = classifyType(v)
        table.insert(parts, string.format("%s:%s=%s", k, vtype, tostring(v)))
    end
    return table.concat(parts, "\n")
end

function KV.decode(text)
    local result = {}
    for line in text:gmatch("[^\n]+") do
        local key, vtype, val = line:match("^(.+):(.+)=(.+)$")
        if key and vtype and val then
            if vtype == Types.INTEGER or vtype == Types.NUMBER then
                result[key] = tonumber(val)
            elseif vtype == Types.BOOLEAN then
                result[key] = val == "true"
            elseif vtype == Types.NIL then
                result[key] = nil
            else
                result[key] = val
            end
        end
    end
    return result
end

Serializer.KV = KV

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Type classification
    assert(classifyType(nil) == Types.NIL)
    assert(classifyType(true) == Types.BOOLEAN)
    assert(classifyType(42) == Types.INTEGER)
    assert(classifyType(3.14) == Types.NUMBER)
    assert(classifyType("hi") == Types.STRING)
    assert(classifyType({1, 2}) == Types.ARRAY)
    assert(classifyType({a = 1}) == Types.OBJECT)

    -- Schema
    local schema = Schema.new("user")
        :field("name", Types.STRING, {required = true, min = 1, max = 100})
        :field("age", Types.INTEGER, {required = true, min = 0, max = 150})
        :field("email", Types.STRING, {pattern = ".+@.+"})
        :field("role", Types.STRING, {enum_values = {"admin", "user"}, default = "user"})

    local ok, errs = schema:validate({name = "Alice", age = 30, email = "a@b.com"})
    assert(ok, "Valid data should pass: " .. table.concat(errs or {}, ", "))

    local ok2, errs2 = schema:validate({age = 30})
    assert(not ok2, "Missing name should fail")
    assert(#errs2 > 0)

    local ok3, errs3 = schema:validate({name = "Bob", age = 200})
    assert(not ok3, "Age > 150 should fail")

    local ok4, errs4 = schema:validate({name = "C", age = 25, role = "superadmin"})
    assert(not ok4, "Invalid enum should fail")

    -- Defaults
    local with_defs = schema:applyDefaults({name = "Dan", age = 25})
    assert(with_defs.role == "user")

    -- JSON
    assert(JSON.encode(nil) == "null")
    assert(JSON.encode(true) == "true")
    assert(JSON.encode(false) == "false")
    assert(JSON.encode(42) == "42")
    assert(JSON.encode("hello") == '"hello"')
    assert(JSON.encode({1, 2, 3}) == "[1,2,3]")

    local obj = JSON.encode({name = "test", value = 42})
    assert(obj:find('"name"'))
    assert(obj:find('"value"'))

    -- JSON escaping
    local escaped = JSON.encode('line1\nline2\ttab "quoted"')
    assert(escaped:find("\\n"))
    assert(escaped:find("\\t"))
    assert(escaped:find('\\"'))

    -- JSON pretty
    local pretty = JSON.encodePretty({a = 1, b = {2, 3}})
    assert(pretty:find("\n"))

    -- INI
    local ini_data = {
        global_key = "value",
        section1 = {key1 = "val1", key2 = 42},
        section2 = {enabled = true},
    }
    local ini_str = INI.encode(ini_data)
    assert(ini_str:find("%[section1%]"))

    local decoded_ini = INI.decode("[main]\nhost = localhost\nport = 8080\n; comment\ndebug = true")
    assert(decoded_ini.main.host == "localhost")
    assert(decoded_ini.main.port == 8080)
    assert(decoded_ini.main.debug == true)

    -- CSV
    local csv_data = {
        {name = "Alice", age = 30, city = "NYC"},
        {name = "Bob", age = 25, city = "LA"},
    }
    local csv_str = CSV.encode(csv_data)
    assert(csv_str:find("Alice"))
    assert(csv_str:find("Bob"))

    local decoded_csv = CSV.decode("name,age\nAlice,30\nBob,25")
    assert(#decoded_csv == 2)
    assert(decoded_csv[1].name == "Alice")
    assert(decoded_csv[1].age == 30)

    -- KV
    local kv_data = {name = "test", count = 42, active = true}
    local kv_str = KV.encode(kv_data)
    assert(kv_str:find("name"))

    local decoded_kv = KV.decode(kv_str)
    assert(decoded_kv.name == "test")
    assert(decoded_kv.count == 42)
    assert(decoded_kv.active == true)

    print("All Lua serializer tests passed!")
end

run_tests()

return Serializer
