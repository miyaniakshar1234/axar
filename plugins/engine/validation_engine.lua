-- AXAR Lua Validation Engine — Declarative input validation framework
-- From PRD.md: "Robust input validation for plugin configuration and data"

local Validator = {}
Validator.__index = Validator

-- Validation Rules
local Rule = {}
Rule.__index = Rule

function Rule.new(name, check_fn, message)
    return setmetatable({
        name = name,
        check = check_fn,
        message = message or ("Failed rule: " .. name),
        severity = "error",
    }, Rule)
end

function Rule:withSeverity(s) self.severity = s; return self end
function Rule:withMessage(m) self.message = m; return self end

-- Built-in Rules
local Rules = {}

function Rules.required(field)
    return Rule.new("required", function(data)
        return data[field] ~= nil and data[field] ~= ""
    end, field .. " is required")
end

function Rules.typeOf(field, expected)
    return Rule.new("type_check", function(data)
        if data[field] == nil then return true end -- handled by required
        return type(data[field]) == expected
    end, field .. " must be of type " .. expected)
end

function Rules.minLength(field, min)
    return Rule.new("min_length", function(data)
        local v = data[field]
        if v == nil then return true end
        if type(v) == "string" then return #v >= min
        elseif type(v) == "table" then return #v >= min end
        return true
    end, field .. " must be at least " .. min .. " characters")
end

function Rules.maxLength(field, max)
    return Rule.new("max_length", function(data)
        local v = data[field]
        if v == nil then return true end
        if type(v) == "string" then return #v <= max
        elseif type(v) == "table" then return #v <= max end
        return true
    end, field .. " must not exceed " .. max .. " characters")
end

function Rules.minValue(field, min)
    return Rule.new("min_value", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "number" then return true end
        return v >= min
    end, field .. " must be >= " .. min)
end

function Rules.maxValue(field, max)
    return Rule.new("max_value", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "number" then return true end
        return v <= max
    end, field .. " must be <= " .. max)
end

function Rules.pattern(field, pat)
    return Rule.new("pattern", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "string" then return true end
        return v:match(pat) ~= nil
    end, field .. " does not match pattern")
end

function Rules.oneOf(field, values)
    return Rule.new("one_of", function(data)
        local v = data[field]
        if v == nil then return true end
        for _, allowed in ipairs(values) do
            if v == allowed then return true end
        end
        return false
    end, field .. " must be one of: " .. table.concat(values, ", "))
end

function Rules.email(field)
    return Rule.new("email", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "string" then return true end
        return v:match("^[%w%.%-]+@[%w%.%-]+%.%w+$") ~= nil
    end, field .. " must be a valid email")
end

function Rules.url(field)
    return Rule.new("url", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "string" then return true end
        return v:match("^https?://") ~= nil
    end, field .. " must be a valid URL")
end

function Rules.range(field, min, max)
    return Rule.new("range", function(data)
        local v = data[field]
        if v == nil or type(v) ~= "number" then return true end
        return v >= min and v <= max
    end, field .. " must be between " .. min .. " and " .. max)
end

function Rules.custom(name, fn, msg)
    return Rule.new(name, fn, msg)
end

function Rules.notEmpty(field)
    return Rule.new("not_empty", function(data)
        local v = data[field]
        if v == nil then return false end
        if type(v) == "string" then return #v > 0
        elseif type(v) == "table" then return #v > 0 end
        return true
    end, field .. " must not be empty")
end

function Rules.matches(field, other_field)
    return Rule.new("matches", function(data)
        return data[field] == data[other_field]
    end, field .. " must match " .. other_field)
end

function Rules.unique_in(field, existing_values)
    return Rule.new("unique", function(data)
        local v = data[field]
        if v == nil then return true end
        for _, ex in ipairs(existing_values) do
            if v == ex then return false end
        end
        return true
    end, field .. " must be unique")
end

Validator.Rules = Rules

-- Validation Result
local ValidationResult = {}
ValidationResult.__index = ValidationResult

function ValidationResult.new()
    return setmetatable({
        errors = {},
        warnings = {},
        infos = {},
        passed = 0,
        failed = 0,
    }, ValidationResult)
end

function ValidationResult:addError(msg, rule)
    table.insert(self.errors, {message = msg, rule = rule})
    self.failed = self.failed + 1
end

function ValidationResult:addWarning(msg, rule)
    table.insert(self.warnings, {message = msg, rule = rule})
end

function ValidationResult:addInfo(msg)
    table.insert(self.infos, {message = msg})
end

function ValidationResult:isValid()
    return #self.errors == 0
end

function ValidationResult:errorCount() return #self.errors end
function ValidationResult:warningCount() return #self.warnings end

-- Schema
local Schema = {}
Schema.__index = Schema

function Schema.new(name)
    return setmetatable({
        name = name,
        rules = {},
        nested = {},
    }, Schema)
end

function Schema:addRule(rule)
    table.insert(self.rules, rule)
    return self
end

function Schema:addNested(field, schema)
    self.nested[field] = schema
    return self
end

function Schema:required(field) return self:addRule(Rules.required(field)) end
function Schema:string(field) return self:addRule(Rules.typeOf(field, "string")) end
function Schema:number(field) return self:addRule(Rules.typeOf(field, "number")) end
function Schema:boolean(field) return self:addRule(Rules.typeOf(field, "boolean")) end

-- Validator
function Validator.new()
    return setmetatable({
        schemas = {},
        validated_count = 0,
        passed_count = 0,
        failed_count = 0,
    }, Validator)
end

function Validator:register(name, schema)
    self.schemas[name] = schema
end

function Validator:validate(schema_name, data)
    self.validated_count = self.validated_count + 1
    local schema = self.schemas[schema_name]
    if not schema then
        local result = ValidationResult.new()
        result:addError("Schema '" .. schema_name .. "' not found", "schema")
        return result
    end
    local result = self:_validateSchema(schema, data)
    if result:isValid() then
        self.passed_count = self.passed_count + 1
    else
        self.failed_count = self.failed_count + 1
    end
    return result
end

function Validator:_validateSchema(schema, data)
    local result = ValidationResult.new()

    for _, rule in ipairs(schema.rules) do
        local ok = rule.check(data)
        if ok then
            result.passed = result.passed + 1
        else
            if rule.severity == "error" then
                result:addError(rule.message, rule.name)
            elseif rule.severity == "warning" then
                result:addWarning(rule.message, rule.name)
            else
                result:addInfo(rule.message)
            end
        end
    end

    -- Nested schemas
    for field, nested_schema in pairs(schema.nested) do
        if type(data[field]) == "table" then
            local nested_result = self:_validateSchema(nested_schema, data[field])
            for _, err in ipairs(nested_result.errors) do
                result:addError(field .. "." .. err.message, err.rule)
            end
            for _, warn in ipairs(nested_result.warnings) do
                result:addWarning(field .. "." .. warn.message, warn.rule)
            end
        end
    end

    return result
end

function Validator:getStats()
    return {
        schemas = 0,
        validated = self.validated_count,
        passed = self.passed_count,
        failed = self.failed_count,
    }
end

function Validator:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR VALIDATION ENGINE REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Validated:  %d", st.validated))
    table.insert(lines, string.format("  Passed:     %d", st.passed))
    table.insert(lines, string.format("  Failed:     %d", st.failed))
    local rate = st.validated > 0 and (st.passed / st.validated * 100) or 0
    local health = "🟢 Good"
    if rate < 80 then health = "🟡 Concerns" end
    if rate < 50 then health = "🔴 Poor" end
    table.insert(lines, string.format("\n  Pass Rate: %.1f%%  %s", rate, health))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local v = Validator.new()

    -- Schema
    local user_schema = Schema.new("user")
    user_schema:required("name")
    user_schema:string("name")
    user_schema:required("email")
    user_schema:addRule(Rules.email("email"))
    user_schema:addRule(Rules.minLength("name", 2))
    user_schema:addRule(Rules.maxLength("name", 50))
    user_schema:number("age")
    user_schema:addRule(Rules.range("age", 0, 150))
    user_schema:addRule(Rules.oneOf("role", {"admin", "user", "viewer"}))

    v:register("user", user_schema)

    -- Valid
    local r1 = v:validate("user", {name = "Alice", email = "alice@test.com", age = 30, role = "admin"})
    assert(r1:isValid())

    -- Missing required
    local r2 = v:validate("user", {email = "test@test.com"})
    assert(not r2:isValid())
    assert(r2:errorCount() > 0)

    -- Invalid email
    local r3 = v:validate("user", {name = "Bob", email = "invalid"})
    assert(not r3:isValid())

    -- Range violation
    local r4 = v:validate("user", {name = "Eve", email = "e@t.com", age = -5})
    assert(not r4:isValid())

    -- OneOf violation
    local r5 = v:validate("user", {name = "Dan", email = "d@t.com", role = "superadmin"})
    assert(not r5:isValid())

    -- MinLength
    local r6 = v:validate("user", {name = "A", email = "a@b.com"})
    assert(not r6:isValid())

    -- URL rule
    local url_schema = Schema.new("link")
    url_schema:addRule(Rules.url("href"))
    v:register("link", url_schema)
    local r7 = v:validate("link", {href = "https://example.com"})
    assert(r7:isValid())
    local r8 = v:validate("link", {href = "not-a-url"})
    assert(not r8:isValid())

    -- Matches rule
    local pw_schema = Schema.new("password")
    pw_schema:addRule(Rules.matches("password", "confirm"))
    v:register("password", pw_schema)
    assert(v:validate("password", {password = "abc", confirm = "abc"}):isValid())
    assert(not v:validate("password", {password = "abc", confirm = "xyz"}):isValid())

    -- Custom rule
    local custom_schema = Schema.new("custom")
    custom_schema:addRule(Rules.custom("even", function(d)
        return d.value and d.value % 2 == 0
    end, "Value must be even"))
    v:register("custom", custom_schema)
    assert(v:validate("custom", {value = 4}):isValid())
    assert(not v:validate("custom", {value = 3}):isValid())

    -- Warning severity
    local warn_schema = Schema.new("soft")
    warn_schema:addRule(Rules.maxLength("bio", 100):withSeverity("warning"))
    v:register("soft", warn_schema)
    local rw = v:validate("soft", {bio = string.rep("x", 200)})
    assert(rw:isValid()) -- warnings don't fail
    assert(rw:warningCount() > 0)

    -- Stats
    local st = v:getStats()
    assert(st.validated > 0)

    -- Report
    local report = v:formatReport()
    assert(report:find("VALIDATION ENGINE"))

    print("All Lua validation engine tests passed!")
end

run_tests()
return Validator
