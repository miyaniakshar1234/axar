-- AXAR Lua Template Renderer — Dynamic HTML/text template engine
-- From PRD.md: "Report and notification output generation"

local TemplateRenderer = {}
TemplateRenderer.__index = TemplateRenderer

-- Token Types
local TokenType = {
    TEXT = "text",
    VARIABLE = "variable",
    IF = "if", ELSEIF = "elseif", ELSE = "else", ENDIF = "endif",
    FOR = "for", ENDFOR = "endfor",
    INCLUDE = "include",
    COMMENT = "comment",
    FILTER = "filter",
    BLOCK = "block", ENDBLOCK = "endblock",
    EXTENDS = "extends",
    RAW = "raw",
}

TemplateRenderer.TokenType = TokenType

-- Token
local Token = {}
Token.__index = Token

function Token.new(type, content, line)
    return setmetatable({type = type, content = content, line = line or 0}, Token)
end

-- Context
local Context = {}
Context.__index = Context

function Context.new(data)
    return setmetatable({
        data = data or {},
        parent = nil,
        filters = {},
    }, Context)
end

function Context:get(key)
    -- Support dotted paths: user.name
    local parts = {}
    for part in key:gmatch("[^%.]+") do table.insert(parts, part) end

    local current = self.data
    for _, part in ipairs(parts) do
        if type(current) ~= "table" then return nil end
        current = current[part]
        if current == nil and self.parent then
            return self.parent:get(key)
        end
    end
    return current
end

function Context:set(key, value)
    self.data[key] = value
end

function Context:child(data)
    local c = Context.new(data or {})
    c.parent = self
    c.filters = self.filters
    return c
end

-- Built-in Filters
local Filters = {}

function Filters.upper(value) return type(value) == "string" and value:upper() or tostring(value) end
function Filters.lower(value) return type(value) == "string" and value:lower() or tostring(value) end
function Filters.capitalize(value)
    if type(value) ~= "string" then return tostring(value) end
    return value:sub(1,1):upper() .. value:sub(2):lower()
end
function Filters.trim(value) return type(value) == "string" and value:match("^%s*(.-)%s*$") or tostring(value) end
function Filters.length(value)
    if type(value) == "table" then return #value
    elseif type(value) == "string" then return #value
    else return 0 end
end
function Filters.reverse(value)
    if type(value) == "string" then return value:reverse()
    elseif type(value) == "table" then
        local r = {}
        for i = #value, 1, -1 do table.insert(r, value[i]) end
        return r
    end
    return value
end
function Filters.default(value, fallback) return (value == nil or value == "") and fallback or value end
function Filters.join(value, sep)
    if type(value) == "table" then return table.concat(value, sep or ", ") end
    return tostring(value)
end
function Filters.truncate(value, len)
    len = tonumber(len) or 50
    if type(value) == "string" and #value > len then
        return value:sub(1, len) .. "..."
    end
    return tostring(value)
end
function Filters.escape_html(value)
    if type(value) ~= "string" then return tostring(value) end
    return value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")
end
function Filters.number_format(value)
    local n = tonumber(value)
    if not n then return tostring(value) end
    local formatted = string.format("%.2f", n)
    return formatted
end

TemplateRenderer.Filters = Filters

-- Tokenizer
local function tokenize(template)
    local tokens = {}
    local pos = 1
    local line = 1

    while pos <= #template do
        -- Comment: {# ... #}
        local cs, ce = template:find("{#", pos, true)
        local vs, ve = template:find("{{", pos, true)
        local ts, te = template:find("{%%", pos)

        -- Find earliest
        local nearest = #template + 1
        local nearest_type = nil
        if cs and cs < nearest then nearest = cs; nearest_type = "comment" end
        if vs and vs < nearest then nearest = vs; nearest_type = "variable" end
        if ts and ts < nearest then nearest = ts; nearest_type = "tag" end

        if nearest_type == nil then
            -- Rest is text
            if pos <= #template then
                table.insert(tokens, Token.new(TokenType.TEXT, template:sub(pos), line))
            end
            break
        end

        -- Text before
        if nearest > pos then
            local text = template:sub(pos, nearest - 1)
            -- Count newlines
            for _ in text:gmatch("\n") do line = line + 1 end
            table.insert(tokens, Token.new(TokenType.TEXT, text, line))
        end

        if nearest_type == "comment" then
            local close = template:find("#}", nearest + 2, true)
            if close then pos = close + 2 else pos = #template + 1 end

        elseif nearest_type == "variable" then
            local close = template:find("}}", nearest + 2, true)
            if close then
                local expr = template:sub(nearest + 2, close - 1):match("^%s*(.-)%s*$")
                table.insert(tokens, Token.new(TokenType.VARIABLE, expr, line))
                pos = close + 2
            else pos = #template + 1 end

        elseif nearest_type == "tag" then
            local close = template:find("%%}", nearest + 2)
            if close then
                local content = template:sub(nearest + 2, close - 1):match("^%s*(.-)%s*$")
                -- Parse tag type
                if content:match("^if%s+") then
                    table.insert(tokens, Token.new(TokenType.IF, content:sub(4):match("^%s*(.-)%s*$"), line))
                elseif content:match("^elseif%s+") then
                    table.insert(tokens, Token.new(TokenType.ELSEIF, content:sub(8):match("^%s*(.-)%s*$"), line))
                elseif content == "else" then
                    table.insert(tokens, Token.new(TokenType.ELSE, "", line))
                elseif content == "endif" then
                    table.insert(tokens, Token.new(TokenType.ENDIF, "", line))
                elseif content:match("^for%s+") then
                    table.insert(tokens, Token.new(TokenType.FOR, content:sub(5):match("^%s*(.-)%s*$"), line))
                elseif content == "endfor" then
                    table.insert(tokens, Token.new(TokenType.ENDFOR, "", line))
                elseif content:match("^block%s+") then
                    table.insert(tokens, Token.new(TokenType.BLOCK, content:sub(7):match("^%s*(.-)%s*$"), line))
                elseif content == "endblock" then
                    table.insert(tokens, Token.new(TokenType.ENDBLOCK, "", line))
                end
                pos = close + 2
            else pos = #template + 1 end
        end
    end
    return tokens
end

-- Renderer
function TemplateRenderer.new(opts)
    opts = opts or {}
    return setmetatable({
        templates = {},
        filters = {},
        globals = {},
        auto_escape = opts.auto_escape or false,
        render_count = 0,
        total_tokens = 0,
    }, TemplateRenderer)
end

function TemplateRenderer:register(name, template)
    self.templates[name] = template
end

function TemplateRenderer:addFilter(name, fn)
    self.filters[name] = fn
end

function TemplateRenderer:setGlobal(key, value)
    self.globals[key] = value
end

function TemplateRenderer:resolveVariable(expr, ctx)
    -- Check for filter pipe: variable | filter
    local var_name, filter_chain = expr:match("^(.-)%s*|%s*(.+)$")
    if not var_name then var_name = expr end

    local value = ctx:get(var_name) or self.globals[var_name]

    if filter_chain then
        for filter_expr in filter_chain:gmatch("[^|]+") do
            filter_expr = filter_expr:match("^%s*(.-)%s*$")
            local fname, fargs = filter_expr:match("^(%w+)%s*:%s*(.+)$")
            if not fname then fname = filter_expr end

            local fn = self.filters[fname] or Filters[fname]
            if fn then
                if fargs then
                    value = fn(value, fargs)
                else
                    value = fn(value)
                end
            end
        end
    end

    if value == nil then return "" end
    if self.auto_escape and type(value) == "string" then
        return Filters.escape_html(value)
    end
    return tostring(value)
end

function TemplateRenderer:evaluateCondition(expr, ctx)
    -- Simple conditions: variable, variable == value, variable != value
    local lhs, op, rhs = expr:match("^(.-)%s*([!=<>]+)%s*(.+)$")
    if lhs and op and rhs then
        local left = ctx:get(lhs:match("^%s*(.-)%s*$"))
        rhs = rhs:match("^%s*(.-)%s*$")
        -- Strip quotes
        if rhs:match('^"(.*)"$') then rhs = rhs:match('^"(.*)"$')
        elseif rhs:match("^'(.*)'$") then rhs = rhs:match("^'(.*)'$")
        else rhs = tonumber(rhs) or rhs end

        if op == "==" then return left == rhs
        elseif op == "!=" then return left ~= rhs
        elseif op == ">" then return (tonumber(left) or 0) > (tonumber(rhs) or 0)
        elseif op == "<" then return (tonumber(left) or 0) < (tonumber(rhs) or 0)
        end
    end

    -- Truthiness check
    local value = ctx:get(expr)
    return value ~= nil and value ~= false and value ~= 0 and value ~= ""
end

function TemplateRenderer:render(template_or_name, data)
    self.render_count = self.render_count + 1
    local template = self.templates[template_or_name] or template_or_name
    local tokens = tokenize(template)
    self.total_tokens = self.total_tokens + #tokens

    local ctx = Context.new(data)
    ctx.filters = self.filters

    return self:_renderTokens(tokens, 1, #tokens, ctx)
end

function TemplateRenderer:_renderTokens(tokens, start, stop, ctx)
    local output = {}
    local i = start

    while i <= stop do
        local t = tokens[i]

        if t.type == TokenType.TEXT then
            table.insert(output, t.content)

        elseif t.type == TokenType.VARIABLE then
            table.insert(output, self:resolveVariable(t.content, ctx))

        elseif t.type == TokenType.IF then
            local result, end_i = self:_renderIf(tokens, i, stop, ctx)
            table.insert(output, result)
            i = end_i

        elseif t.type == TokenType.FOR then
            local result, end_i = self:_renderFor(tokens, i, stop, ctx)
            table.insert(output, result)
            i = end_i
        end

        i = i + 1
    end
    return table.concat(output)
end

function TemplateRenderer:_renderIf(tokens, start, stop, ctx)
    local condition = tokens[start].content
    local depth = 1
    local sections = {{cond = condition, start = start + 1}}
    local i = start + 1

    while i <= stop do
        local t = tokens[i]
        if t.type == TokenType.IF then depth = depth + 1
        elseif t.type == TokenType.ENDIF then
            depth = depth - 1
            if depth == 0 then
                sections[#sections].stop = i - 1
                break
            end
        elseif depth == 1 and t.type == TokenType.ELSEIF then
            sections[#sections].stop = i - 1
            table.insert(sections, {cond = t.content, start = i + 1})
        elseif depth == 1 and t.type == TokenType.ELSE then
            sections[#sections].stop = i - 1
            table.insert(sections, {cond = nil, start = i + 1})
        end
        i = i + 1
    end

    for _, sec in ipairs(sections) do
        if sec.cond == nil or self:evaluateCondition(sec.cond, ctx) then
            if sec.stop and sec.stop >= sec.start then
                return self:_renderTokens(tokens, sec.start, sec.stop, ctx), i
            end
            return "", i
        end
    end
    return "", i
end

function TemplateRenderer:_renderFor(tokens, start, stop, ctx)
    local expr = tokens[start].content
    local var_name, list_name = expr:match("^(%w+)%s+in%s+(.+)$")
    if not var_name then return "", start end

    local depth = 1
    local body_end = start
    local i = start + 1
    while i <= stop do
        if tokens[i].type == TokenType.FOR then depth = depth + 1
        elseif tokens[i].type == TokenType.ENDFOR then
            depth = depth - 1
            if depth == 0 then body_end = i; break end
        end
        i = i + 1
    end

    local list = ctx:get(list_name:match("^%s*(.-)%s*$"))
    if type(list) ~= "table" then return "", body_end end

    local parts = {}
    for idx, item in ipairs(list) do
        local loop_ctx = ctx:child({
            [var_name] = item,
            loop = {index = idx, first = (idx == 1), last = (idx == #list), length = #list},
        })
        table.insert(parts, self:_renderTokens(tokens, start + 1, body_end - 1, loop_ctx))
    end
    return table.concat(parts), body_end
end

function TemplateRenderer:getStats()
    return {
        templates = 0,
        renders = self.render_count,
        tokens = self.total_tokens,
        filters = 0,
    }
end

function TemplateRenderer:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR TEMPLATE RENDERER REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Renders:  %d", st.renders))
    table.insert(lines, string.format("  Tokens:   %d", st.tokens))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local r = TemplateRenderer.new()

    -- Simple variable
    assert(r:render("Hello {{ name }}!", {name = "World"}) == "Hello World!")

    -- Missing variable
    assert(r:render("Hello {{ missing }}!", {}) == "Hello !")

    -- Nested access
    assert(r:render("{{ user.name }}", {user = {name = "Alice"}}) == "Alice")

    -- If/endif
    assert(r:render("{% if show %}yes{% endif %}", {show = true}) == "yes")
    assert(r:render("{% if show %}yes{% endif %}", {show = false}) == "")

    -- If/else
    assert(r:render("{% if admin %}A{% else %}B{% endif %}", {admin = false}) == "B")

    -- If with comparison
    assert(r:render("{% if role == 'admin' %}ok{% endif %}", {role = "admin"}) == "ok")

    -- For loop
    local list_tpl = "{% for item in items %}{{ item }},{% endfor %}"
    assert(r:render(list_tpl, {items = {"a", "b", "c"}}) == "a,b,c,")

    -- Loop variables
    local loop_tpl = "{% for x in items %}{{ loop.index }}{% endfor %}"
    assert(r:render(loop_tpl, {items = {"a", "b"}}) == "12")

    -- Filters
    assert(r:render("{{ name | upper }}", {name = "hello"}) == "HELLO")
    assert(r:render("{{ name | lower }}", {name = "HELLO"}) == "hello")
    assert(r:render("{{ name | capitalize }}", {name = "hello"}) == "Hello")

    -- Custom filter
    r:addFilter("double", function(v) return tostring(v) .. tostring(v) end)
    assert(r:render("{{ x | double }}", {x = "ab"}) == "abab")

    -- Escape HTML
    assert(Filters.escape_html('<script>') == '&lt;script&gt;')

    -- Truncate
    assert(Filters.truncate("hello world", 5) == "hello...")

    -- Join
    assert(Filters.join({"a","b","c"}, "-") == "a-b-c")

    -- Number format
    assert(Filters.number_format(3.14159) == "3.14")

    -- Nested if/for
    local nested = "{% for item in items %}{% if item == 'b' %}found{% endif %}{% endfor %}"
    assert(r:render(nested, {items = {"a", "b", "c"}}) == "found")

    -- Globals
    r:setGlobal("app_name", "AXAR")
    assert(r:render("{{ app_name }}", {}) == "AXAR")

    -- Report
    local report = r:formatReport()
    assert(report:find("TEMPLATE RENDERER"))

    -- Stats
    assert(r:getStats().renders > 0)

    print("All Lua template renderer tests passed!")
end

run_tests()
return TemplateRenderer
