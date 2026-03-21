-- AXAR Lua Data Mapper — Object-relational data mapping and transformation
-- From PRD.md: "Data transformation layer for plugin configuration"

local DataMapper = {}
DataMapper.__index = DataMapper

-- Field Types
local FieldType = {
    STRING = "string",
    INTEGER = "integer",
    FLOAT = "float",
    BOOLEAN = "boolean",
    TABLE = "table",
    DATE = "date",
    JSON = "json",
    ENUM = "enum",
    REF = "reference",
}

-- Field Definition
local FieldDef = {}
FieldDef.__index = FieldDef

function FieldDef.new(name, ftype, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        ftype = ftype,
        required = opts.required or false,
        default_value = opts.default_value,
        transform = opts.transform,
        validate = opts.validate,
        alias = opts.alias,
        enum_values = opts.enum_values,
        min = opts.min,
        max = opts.max,
    }, FieldDef)
end

function FieldDef:getDefault()
    if self.default_value ~= nil then return self.default_value end
    local defaults = {
        [FieldType.STRING] = "",
        [FieldType.INTEGER] = 0,
        [FieldType.FLOAT] = 0.0,
        [FieldType.BOOLEAN] = false,
        [FieldType.TABLE] = {},
        [FieldType.JSON] = "{}",
    }
    return defaults[self.ftype]
end

function FieldDef:coerce(value)
    if value == nil then return self:getDefault() end
    if self.ftype == FieldType.STRING then return tostring(value)
    elseif self.ftype == FieldType.INTEGER then return math.floor(tonumber(value) or 0)
    elseif self.ftype == FieldType.FLOAT then return tonumber(value) or 0.0
    elseif self.ftype == FieldType.BOOLEAN then
        if type(value) == "string" then
            return value == "true" or value == "1" or value == "yes"
        end
        return not not value
    end
    return value
end

function FieldDef:isValid(value)
    if self.required and value == nil then return false, "required field missing" end
    if value == nil then return true, nil end
    if self.ftype == FieldType.ENUM and self.enum_values then
        local found = false
        for _, ev in ipairs(self.enum_values) do
            if ev == value then found = true; break end
        end
        if not found then return false, "invalid enum value: " .. tostring(value) end
    end
    if self.min and type(value) == "number" and value < self.min then
        return false, "value below minimum"
    end
    if self.max and type(value) == "number" and value > self.max then
        return false, "value above maximum"
    end
    if self.validate then return self.validate(value) end
    return true, nil
end

-- Schema
local Schema = {}
Schema.__index = Schema

function Schema.new(name)
    return setmetatable({
        name = name,
        fields = {},
        field_order = {},
    }, Schema)
end

function Schema:addField(field_def)
    self.fields[field_def.name] = field_def
    table.insert(self.field_order, field_def.name)
    return self
end

function Schema:string(name, opts) return self:addField(FieldDef.new(name, FieldType.STRING, opts)) end
function Schema:integer(name, opts) return self:addField(FieldDef.new(name, FieldType.INTEGER, opts)) end
function Schema:float(name, opts) return self:addField(FieldDef.new(name, FieldType.FLOAT, opts)) end
function Schema:boolean(name, opts) return self:addField(FieldDef.new(name, FieldType.BOOLEAN, opts)) end
function Schema:enum(name, values, opts)
    opts = opts or {}
    opts.enum_values = values
    return self:addField(FieldDef.new(name, FieldType.ENUM, opts))
end

-- Mapper
function DataMapper.new(schema)
    return setmetatable({
        schema = schema,
        mappings = {},
        transforms = {},
        total_mapped = 0,
        total_errors = 0,
        created_at = os.clock(),
    }, DataMapper)
end

function DataMapper:addMapping(source_field, target_field, transform)
    table.insert(self.mappings, {
        source = source_field,
        target = target_field,
        transform = transform,
    })
    return self
end

function DataMapper:addTransform(field_name, fn)
    self.transforms[field_name] = fn
    return self
end

function DataMapper:mapOne(input)
    self.total_mapped = self.total_mapped + 1
    local output = {}
    local errors = {}

    -- Apply schema fields
    for _, fname in ipairs(self.schema.field_order) do
        local field_def = self.schema.fields[fname]
        local source_key = field_def.alias or fname
        local value = input[source_key]

        -- Coerce type
        value = field_def:coerce(value)

        -- Apply field transform
        if field_def.transform then
            local ok, result = pcall(field_def.transform, value)
            if ok then value = result end
        end

        -- Validate
        local valid, err = field_def:isValid(value)
        if not valid then
            table.insert(errors, {field = fname, message = err or "validation failed"})
            self.total_errors = self.total_errors + 1
        end

        output[fname] = value
    end

    -- Apply custom mappings
    for _, m in ipairs(self.mappings) do
        local value = input[m.source]
        if m.transform then
            local ok, result = pcall(m.transform, value)
            if ok then value = result end
        end
        output[m.target] = value
    end

    -- Apply post-transforms
    for field_name, fn in pairs(self.transforms) do
        if output[field_name] ~= nil then
            local ok, result = pcall(fn, output[field_name])
            if ok then output[field_name] = result end
        end
    end

    return output, errors
end

function DataMapper:mapMany(inputs)
    local results = {}
    local all_errors = {}
    for i, input in ipairs(inputs) do
        local output, errors = self:mapOne(input)
        table.insert(results, output)
        if #errors > 0 then
            all_errors[i] = errors
        end
    end
    return results, all_errors
end

function DataMapper:getStats()
    return {
        schema = self.schema.name,
        fields = #self.schema.field_order,
        mappings = #self.mappings,
        transforms = 0,
        total_mapped = self.total_mapped,
        total_errors = self.total_errors,
        uptime = os.clock() - self.created_at,
    }
end

function DataMapper:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR DATA MAPPER REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Schema:     %s", st.schema))
    table.insert(lines, string.format("  Fields:     %d", st.fields))
    table.insert(lines, string.format("  Mappings:   %d", st.mappings))
    table.insert(lines, string.format("  Mapped:     %d", st.total_mapped))
    table.insert(lines, string.format("  Errors:     %d", st.total_errors))
    local health = "🟢 Healthy"
    if st.total_errors > 0 then health = "🟡 Some Errors" end
    if st.total_mapped > 0 and st.total_errors / st.total_mapped > 0.1 then
        health = "🔴 High Error Rate"
    end
    table.insert(lines, string.format("\n  Health: %s", health))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    -- Schema creation
    local schema = Schema.new("user")
    schema:string("name", {required = true})
    schema:integer("age", {min = 0, max = 150})
    schema:boolean("active")
    schema:enum("role", {"admin", "user", "viewer"})
    schema:float("score")

    -- Basic mapping
    local mapper = DataMapper.new(schema)
    local output, errors = mapper:mapOne({
        name = "John",
        age = 25,
        active = true,
        role = "admin",
        score = 9.5,
    })
    assert(output.name == "John")
    assert(output.age == 25)
    assert(output.active == true)
    assert(output.role == "admin")
    assert(#errors == 0)

    -- Type coercion
    local o2, _ = mapper:mapOne({
        name = 42,  -- coerced to string
        age = "30", -- coerced to int
        active = "true", -- coerced to bool
        role = "user",
    })
    assert(o2.name == "42")
    assert(o2.age == 30)
    assert(o2.active == true)

    -- Validation errors
    local _, e3 = mapper:mapOne({
        name = nil,  -- required!
        age = 200,   -- above max
        role = "invalid",
    })
    assert(#e3 > 0)

    -- Custom mapping
    local mapper2 = DataMapper.new(schema)
    mapper2:addMapping("full_name", "name", function(v) return v end)
    local o4, _ = mapper2:mapOne({
        full_name = "Jane",
        age = 30,
        role = "viewer",
    })
    assert(o4.name == "Jane")

    -- Transform
    local mapper3 = DataMapper.new(schema)
    mapper3:addTransform("name", function(v) return string.upper(v) end)
    local o5, _ = mapper3:mapOne({name = "test", age = 20, role = "user"})
    assert(o5.name == "TEST")

    -- Map many
    local results, _ = mapper:mapMany({
        {name = "A", age = 1, role = "user"},
        {name = "B", age = 2, role = "admin"},
    })
    assert(#results == 2)

    -- Stats
    local st = mapper:getStats()
    assert(st.total_mapped > 0)
    assert(st.schema == "user")

    -- Report
    local report = mapper:formatReport()
    assert(report:find("DATA MAPPER"))

    -- FieldDef defaults
    local fd = FieldDef.new("test", FieldType.STRING)
    assert(fd:getDefault() == "")
    local fd2 = FieldDef.new("test", FieldType.INTEGER)
    assert(fd2:getDefault() == 0)

    -- Boolean coercion
    local fd3 = FieldDef.new("flag", FieldType.BOOLEAN)
    assert(fd3:coerce("yes") == true)
    assert(fd3:coerce("no") == false)
    assert(fd3:coerce("1") == true)

    print("All Lua data mapper tests passed!")
end

run_tests()
return DataMapper
