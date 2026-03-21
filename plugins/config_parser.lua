-- ============================================================================
-- AXAR Lua Config Parser — TOML/INI/ENV configuration file parser
-- From CompleteStack.md: "Configuration management with type coercion"
-- the character of your code. the character of you.
-- ============================================================================

local ConfigParser = {}

-- ============================================================================
-- Value Types
-- ============================================================================

local ValueType = {
    STRING = "string",
    NUMBER = "number",
    BOOLEAN = "boolean",
    TABLE = "table",
    NIL = "nil",
}

-- ============================================================================
-- TOML Parser
-- ============================================================================

local TOMLParser = {}
TOMLParser.__index = TOMLParser

function TOMLParser.new()
    return setmetatable({
        result = {},
        current_section = nil,
        errors = {},
        line_num = 0,
    }, TOMLParser)
end

function TOMLParser:parse(content)
    self.result = {}
    self.errors = {}
    self.line_num = 0
    self.current_section = nil

    for line in content:gmatch("[^\n]+") do
        self.line_num = self.line_num + 1
        self:parseLine(line)
    end

    return self.result, self.errors
end

function TOMLParser:parseLine(line)
    -- Strip comments
    local comment_pos = line:find("#")
    if comment_pos then
        -- Check if # is inside a string
        local in_string = false
        local quote_char = nil
        for i = 1, comment_pos - 1 do
            local c = line:sub(i, i)
            if c == '"' or c == "'" then
                if in_string and c == quote_char then
                    in_string = false
                elseif not in_string then
                    in_string = true
                    quote_char = c
                end
            end
        end
        if not in_string then
            line = line:sub(1, comment_pos - 1)
        end
    end

    line = line:match("^%s*(.-)%s*$") -- trim
    if line == "" then return end

    -- Section header [section]
    local section = line:match("^%[([%w_%.%-]+)%]$")
    if section then
        self.current_section = section
        self:ensureSection(section)
        return
    end

    -- Array of tables [[section]]
    local array_section = line:match("^%[%[([%w_%.%-]+)%]%]$")
    if array_section then
        self.current_section = array_section
        self:ensureArraySection(array_section)
        return
    end

    -- Key = Value
    local key, value = line:match("^([%w_%.%-]+)%s*=%s*(.+)$")
    if key and value then
        local parsed_value = self:parseValue(value)
        self:setValue(key, parsed_value)
        return
    end

    if line ~= "" then
        table.insert(self.errors, {
            line = self.line_num,
            message = "Unrecognized syntax: " .. line
        })
    end
end

function TOMLParser:parseValue(value)
    value = value:match("^%s*(.-)%s*$") -- trim

    -- Boolean
    if value == "true" then return true end
    if value == "false" then return false end

    -- Integer
    local int = value:match("^([+-]?%d+)$")
    if int then return tonumber(int) end

    -- Float
    local float = value:match("^([+-]?%d+%.%d+)$")
    if float then return tonumber(float) end

    -- Quoted string (double quotes)
    local dq = value:match('^"(.*)"$')
    if dq then
        -- Handle escape sequences
        dq = dq:gsub("\\n", "\n")
        dq = dq:gsub("\\t", "\t")
        dq = dq:gsub('\\"', '"')
        dq = dq:gsub("\\\\", "\\")
        return dq
    end

    -- Quoted string (single quotes - literal)
    local sq = value:match("^'(.*)'$")
    if sq then return sq end

    -- Inline array [1, 2, 3]
    local arr = value:match("^%[(.*)%]$")
    if arr then
        return self:parseArray(arr)
    end

    -- Inline table {key = value}
    local tbl = value:match("^{(.*)}$")
    if tbl then
        return self:parseInlineTable(tbl)
    end

    -- Bare string
    return value
end

function TOMLParser:parseArray(content)
    local result = {}
    for item in content:gmatch("[^,]+") do
        item = item:match("^%s*(.-)%s*$")
        if item ~= "" then
            table.insert(result, self:parseValue(item))
        end
    end
    return result
end

function TOMLParser:parseInlineTable(content)
    local result = {}
    for pair in content:gmatch("[^,]+") do
        local key, value = pair:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
        if key and value then
            result[key] = self:parseValue(value)
        end
    end
    return result
end

function TOMLParser:ensureSection(section)
    local parts = {}
    for part in section:gmatch("[^%.]+") do
        table.insert(parts, part)
    end

    local target = self.result
    for _, part in ipairs(parts) do
        if not target[part] then
            target[part] = {}
        end
        target = target[part]
    end
end

function TOMLParser:ensureArraySection(section)
    local parts = {}
    for part in section:gmatch("[^%.]+") do
        table.insert(parts, part)
    end

    local target = self.result
    for i, part in ipairs(parts) do
        if i == #parts then
            if not target[part] then
                target[part] = {}
            end
            if type(target[part]) == "table" then
                table.insert(target[part], {})
            end
        else
            if not target[part] then
                target[part] = {}
            end
            target = target[part]
        end
    end
end

function TOMLParser:setValue(key, value)
    local target = self.result
    if self.current_section then
        local parts = {}
        for part in self.current_section:gmatch("[^%.]+") do
            table.insert(parts, part)
        end
        for _, part in ipairs(parts) do
            if not target[part] then
                target[part] = {}
            end
            target = target[part]
            -- Handle array of tables
            if type(target) == "table" and #target > 0 then
                target = target[#target]
            end
        end
    end
    target[key] = value
end

ConfigParser.TOMLParser = TOMLParser

-- ============================================================================
-- INI Parser
-- ============================================================================

local INIParser = {}
INIParser.__index = INIParser

function INIParser.new()
    return setmetatable({
        result = {},
        current_section = "default",
    }, INIParser)
end

function INIParser:parse(content)
    self.result = {default = {}}
    self.current_section = "default"

    for line in content:gmatch("[^\n]+") do
        line = line:match("^%s*(.-)%s*$")
        if line == "" or line:sub(1, 1) == ";" or line:sub(1, 1) == "#" then
            -- Skip empty lines and comments
        else
            local section = line:match("^%[([%w_%-%.]+)%]$")
            if section then
                self.current_section = section
                if not self.result[section] then
                    self.result[section] = {}
                end
            else
                local key, value = line:match("^([%w_%.%-]+)%s*[=:]%s*(.*)$")
                if key then
                    value = value:match("^%s*(.-)%s*$")
                    self.result[self.current_section][key] = self:coerceValue(value)
                end
            end
        end
    end

    return self.result
end

function INIParser:coerceValue(value)
    if value == "true" or value == "yes" or value == "on" then return true end
    if value == "false" or value == "no" or value == "off" then return false end
    local num = tonumber(value)
    if num then return num end
    -- Remove surrounding quotes
    local unquoted = value:match('^"(.*)"$') or value:match("^'(.*)'$")
    if unquoted then return unquoted end
    return value
end

ConfigParser.INIParser = INIParser

-- ============================================================================
-- ENV Parser (.env files)
-- ============================================================================

local ENVParser = {}
ENVParser.__index = ENVParser

function ENVParser.new()
    return setmetatable({
        result = {},
        interpolate = true,
    }, ENVParser)
end

function ENVParser:parse(content)
    self.result = {}

    for line in content:gmatch("[^\n]+") do
        line = line:match("^%s*(.-)%s*$")

        if line == "" or line:sub(1, 1) == "#" then
            -- Skip
        else
            local key, value = line:match("^([%w_]+)%s*=%s*(.*)$")
            if key then
                value = value:match("^%s*(.-)%s*$")
                -- Remove quotes
                value = value:match('^"(.*)"$') or value:match("^'(.*)'$") or value
                -- Interpolate ${VAR} references
                if self.interpolate then
                    value = value:gsub("%$%{([%w_]+)%}", function(var)
                        return self.result[var] or os.getenv(var) or ""
                    end)
                end
                self.result[key] = value
            end
        end
    end

    return self.result
end

ConfigParser.ENVParser = ENVParser

-- ============================================================================
-- Config Store — Unified configuration management
-- ============================================================================

local ConfigStore = {}
ConfigStore.__index = ConfigStore

function ConfigStore.new(defaults)
    return setmetatable({
        data = defaults or {},
        sources = {},
        watchers = {},
        history = {},
        frozen = false,
    }, ConfigStore)
end

function ConfigStore:loadTOML(content, source)
    local parser = TOMLParser.new()
    local data, errors = parser:parse(content)
    self:merge(data)
    table.insert(self.sources, {type = "toml", source = source or "inline", loaded_at = os.clock()})
    return errors
end

function ConfigStore:loadINI(content, source)
    local parser = INIParser.new()
    local data = parser:parse(content)
    self:merge(data)
    table.insert(self.sources, {type = "ini", source = source or "inline", loaded_at = os.clock()})
end

function ConfigStore:loadENV(content, source)
    local parser = ENVParser.new()
    local data = parser:parse(content)
    self:merge(data)
    table.insert(self.sources, {type = "env", source = source or "inline", loaded_at = os.clock()})
end

function ConfigStore:get(key, default)
    local parts = {}
    for part in key:gmatch("[^%.]+") do
        table.insert(parts, part)
    end

    local current = self.data
    for _, part in ipairs(parts) do
        if type(current) ~= "table" then return default end
        current = current[part]
        if current == nil then return default end
    end
    return current
end

function ConfigStore:set(key, value)
    if self.frozen then
        error("Config store is frozen")
    end

    -- Record history
    local old = self:get(key)
    table.insert(self.history, {
        key = key,
        old_value = old,
        new_value = value,
        timestamp = os.clock(),
    })

    local parts = {}
    for part in key:gmatch("[^%.]+") do
        table.insert(parts, part)
    end

    local current = self.data
    for i = 1, #parts - 1 do
        if not current[parts[i]] then
            current[parts[i]] = {}
        end
        current = current[parts[i]]
    end
    current[parts[#parts]] = value

    -- Notify watchers
    self:notifyWatchers(key, value, old)
end

function ConfigStore:has(key)
    return self:get(key) ~= nil
end

function ConfigStore:delete(key)
    self:set(key, nil)
end

function ConfigStore:freeze()
    self.frozen = true
end

function ConfigStore:unfreeze()
    self.frozen = false
end

function ConfigStore:merge(data)
    if self.frozen then
        error("Config store is frozen")
    end
    self:deepMerge(self.data, data)
end

function ConfigStore:deepMerge(target, source)
    for k, v in pairs(source) do
        if type(v) == "table" and type(target[k]) == "table" then
            self:deepMerge(target[k], v)
        else
            target[k] = v
        end
    end
end

function ConfigStore:watch(pattern, callback)
    table.insert(self.watchers, {pattern = pattern, callback = callback})
end

function ConfigStore:notifyWatchers(key, new_value, old_value)
    for _, watcher in ipairs(self.watchers) do
        if key:find(watcher.pattern) then
            watcher.callback(key, new_value, old_value)
        end
    end
end

function ConfigStore:keys()
    local result = {}
    local function collectKeys(tbl, prefix)
        for k, v in pairs(tbl) do
            local full_key = prefix ~= "" and (prefix .. "." .. k) or k
            if type(v) == "table" and not v[1] then -- Not an array
                collectKeys(v, full_key)
            else
                table.insert(result, full_key)
            end
        end
    end
    collectKeys(self.data, "")
    table.sort(result)
    return result
end

function ConfigStore:toTOML()
    local lines = {}
    local function writeTOML(tbl, prefix)
        local simple = {}
        local tables = {}
        for k, v in pairs(tbl) do
            if type(v) == "table" and not v[1] then
                table.insert(tables, {key = k, value = v})
            else
                table.insert(simple, {key = k, value = v})
            end
        end

        for _, item in ipairs(simple) do
            table.insert(lines, item.key .. " = " .. formatTOMLValue(item.value))
        end

        for _, item in ipairs(tables) do
            local section = prefix ~= "" and (prefix .. "." .. item.key) or item.key
            table.insert(lines, "")
            table.insert(lines, "[" .. section .. "]")
            writeTOML(item.value, section)
        end
    end

    writeTOML(self.data, "")
    return table.concat(lines, "\n")
end

function ConfigStore:toJSON()
    return jsonEncode(self.data)
end

function ConfigStore:getStats()
    return {
        total_keys = #self:keys(),
        sources = #self.sources,
        history_entries = #self.history,
        watchers = #self.watchers,
        frozen = self.frozen,
    }
end

ConfigParser.ConfigStore = ConfigStore

-- ============================================================================
-- Helpers
-- ============================================================================

function formatTOMLValue(v)
    if type(v) == "string" then
        return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
    elseif type(v) == "number" then
        return tostring(v)
    elseif type(v) == "boolean" then
        return tostring(v)
    elseif type(v) == "table" then
        if v[1] ~= nil then -- Array
            local items = {}
            for _, item in ipairs(v) do
                table.insert(items, formatTOMLValue(item))
            end
            return "[" .. table.concat(items, ", ") .. "]"
        else
            local items = {}
            for k, val in pairs(v) do
                table.insert(items, k .. " = " .. formatTOMLValue(val))
            end
            return "{" .. table.concat(items, ", ") .. "}"
        end
    end
    return '""'
end

function jsonEncode(val)
    if type(val) == "string" then
        return '"' .. val:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n') .. '"'
    elseif type(val) == "number" then
        return tostring(val)
    elseif type(val) == "boolean" then
        return tostring(val)
    elseif type(val) == "nil" then
        return "null"
    elseif type(val) == "table" then
        if val[1] ~= nil then -- Array
            local items = {}
            for _, item in ipairs(val) do
                table.insert(items, jsonEncode(item))
            end
            return "[" .. table.concat(items, ",") .. "]"
        else -- Object
            local items = {}
            for k, v in pairs(val) do
                table.insert(items, jsonEncode(k) .. ":" .. jsonEncode(v))
            end
            return "{" .. table.concat(items, ",") .. "}"
        end
    end
    return "null"
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- TOML: Basic key-value
    local toml = TOMLParser.new()
    local result = toml:parse('name = "AXAR"\nversion = "1.0"')
    assert(result.name == "AXAR")
    assert(result.version == "1.0")

    -- TOML: Number and boolean
    local r2 = toml:parse('port = 8080\ndebug = true\npi = 3.14')
    assert(r2.port == 8080)
    assert(r2.debug == true)
    assert(r2.pi == 3.14)

    -- TOML: Section
    local r3 = toml:parse('[server]\nhost = "localhost"\nport = 3000')
    assert(r3.server.host == "localhost")
    assert(r3.server.port == 3000)

    -- TOML: Nested sections
    local r4 = toml:parse('[database.primary]\nhost = "db1"\n[database.replica]\nhost = "db2"')
    assert(r4.database.primary.host == "db1")
    assert(r4.database.replica.host == "db2")

    -- TOML: Arrays
    local r5 = toml:parse('tags = ["rust", "zig", "go"]')
    assert(type(r5.tags) == "table")
    assert(r5.tags[1] == "rust")
    assert(#r5.tags == 3)

    -- TOML: Inline table
    local r6 = toml:parse('point = {x = 10, y = 20}')
    assert(r6.point.x == 10)
    assert(r6.point.y == 20)

    -- TOML: Comments
    local r7 = toml:parse('# This is a comment\nkey = "value" # inline comment')
    assert(r7.key == "value")

    -- TOML: Escape sequences
    local r8 = toml:parse('msg = "hello\\nworld"')
    assert(r8.msg == "hello\nworld")

    -- INI: Basic
    local ini = INIParser.new()
    local ir = ini:parse('[general]\nname = AXAR\nversion = 1.0\n[server]\nport = 8080\ndebug = true')
    assert(ir.general.name == "AXAR")
    assert(ir.server.port == 8080)
    assert(ir.server.debug == true)

    -- INI: Coercion
    local ir2 = ini:parse('enabled = yes\ncount = 42\nname = "quoted"')
    assert(ir2.default.enabled == true)
    assert(ir2.default.count == 42)
    assert(ir2.default.name == "quoted")

    -- ENV: Basic
    local env = ENVParser.new()
    local er = env:parse('APP_NAME=axar\nDEBUG=true\nPORT=3000')
    assert(er.APP_NAME == "axar")
    assert(er.DEBUG == "true")
    assert(er.PORT == "3000")

    -- ENV: Interpolation
    local er2 = env:parse('BASE=/opt\nAPP_DIR=${BASE}/app')
    assert(er2.APP_DIR == "/opt/app")

    -- ENV: Quoted values
    local er3 = env:parse('MSG="hello world"\nKEY=\'single\'')
    assert(er3.MSG == "hello world")
    assert(er3.KEY == "single")

    -- ConfigStore: Basic get/set
    local store = ConfigStore.new({app = {name = "AXAR"}})
    assert(store:get("app.name") == "AXAR")
    assert(store:get("missing", "default") == "default")

    store:set("app.version", "2.0")
    assert(store:get("app.version") == "2.0")

    -- ConfigStore: has/delete
    assert(store:has("app.name"))
    store:delete("app.version")
    assert(not store:has("app.version"))

    -- ConfigStore: freeze
    store:freeze()
    local ok, err = pcall(function() store:set("x", 1) end)
    assert(not ok)
    store:unfreeze()
    store:set("x", 1)
    assert(store:get("x") == 1)

    -- ConfigStore: watch
    local watched = false
    store:watch("app", function(key, new_val)
        watched = true
    end)
    store:set("app.name", "AXAR2")
    assert(watched)

    -- ConfigStore: loadTOML
    local store2 = ConfigStore.new()
    store2:loadTOML('[server]\nport = 9090', "test.toml")
    assert(store2:get("server.port") == 9090)

    -- ConfigStore: loadINI
    local store3 = ConfigStore.new()
    store3:loadINI('[db]\nhost = localhost', "config.ini")
    assert(store3:get("db.host") == "localhost")

    -- ConfigStore: loadENV
    local store4 = ConfigStore.new()
    store4:loadENV('API_KEY=secret123', ".env")
    assert(store4:get("API_KEY") == "secret123")

    -- ConfigStore: keys
    local store5 = ConfigStore.new({a = 1, b = {c = 2, d = 3}})
    local keys = store5:keys()
    assert(#keys == 3) -- a, b.c, b.d

    -- ConfigStore: stats
    local stats = store:getStats()
    assert(stats.total_keys > 0)
    assert(stats.frozen == false)

    -- ConfigStore: toTOML
    local store6 = ConfigStore.new({name = "test", port = 3000})
    local toml_out = store6:toTOML()
    assert(toml_out:find("name"))
    assert(toml_out:find("port"))

    -- ConfigStore: toJSON
    local json_out = store6:toJSON()
    assert(json_out:find("name"))

    -- JSON encode
    assert(jsonEncode("hello") == '"hello"')
    assert(jsonEncode(42) == "42")
    assert(jsonEncode(true) == "true")
    assert(jsonEncode(nil) == "null")

    -- TOML format value
    assert(formatTOMLValue("test") == '"test"')
    assert(formatTOMLValue(42) == "42")
    assert(formatTOMLValue(true) == "true")

    print("All Lua config parser tests passed!")
end

run_tests()

return ConfigParser
