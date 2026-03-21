-- ============================================================================
-- AXAR Lua DSL Engine — Domain-specific language for plugin rules
-- From ProjectUniverse.md: "Plugin DSL for custom scanning rules"
-- the character of your code. the character of you.
-- ============================================================================

local DSL = {}

-- ============================================================================
-- Token Types
-- ============================================================================

local TokenType = {
    -- Literals
    NUMBER = "NUMBER",
    STRING = "STRING",
    BOOLEAN = "BOOLEAN",
    NIL = "NIL",
    IDENTIFIER = "IDENTIFIER",

    -- Operators
    PLUS = "PLUS",
    MINUS = "MINUS",
    STAR = "STAR",
    SLASH = "SLASH",
    PERCENT = "PERCENT",
    CARET = "CARET",
    EQ = "EQ",
    NEQ = "NEQ",
    LT = "LT",
    GT = "GT",
    LTE = "LTE",
    GTE = "GTE",
    AND = "AND",
    OR = "OR",
    NOT = "NOT",
    ASSIGN = "ASSIGN",
    DOT = "DOT",
    COMMA = "COMMA",
    COLON = "COLON",
    PIPE = "PIPE",
    ARROW = "ARROW",

    -- Delimiters
    LPAREN = "LPAREN",
    RPAREN = "RPAREN",
    LBRACKET = "LBRACKET",
    RBRACKET = "RBRACKET",
    LBRACE = "LBRACE",
    RBRACE = "RBRACE",

    -- Keywords
    RULE = "RULE",
    WHEN = "WHEN",
    THEN = "THEN",
    IF = "IF",
    ELSE = "ELSE",
    END = "END",
    FOR = "FOR",
    IN = "IN",
    MATCH = "MATCH",
    EMIT = "EMIT",
    LET = "LET",
    FN = "FN",
    RETURN = "RETURN",

    -- Special
    NEWLINE = "NEWLINE",
    EOF = "EOF",
}

DSL.TokenType = TokenType

-- Keywords lookup
local KEYWORDS = {
    ["rule"] = TokenType.RULE,
    ["when"] = TokenType.WHEN,
    ["then"] = TokenType.THEN,
    ["if"] = TokenType.IF,
    ["else"] = TokenType.ELSE,
    ["end"] = TokenType.END,
    ["for"] = TokenType.FOR,
    ["in"] = TokenType.IN,
    ["match"] = TokenType.MATCH,
    ["emit"] = TokenType.EMIT,
    ["let"] = TokenType.LET,
    ["fn"] = TokenType.FN,
    ["return"] = TokenType.RETURN,
    ["and"] = TokenType.AND,
    ["or"] = TokenType.OR,
    ["not"] = TokenType.NOT,
    ["true"] = TokenType.BOOLEAN,
    ["false"] = TokenType.BOOLEAN,
    ["nil"] = TokenType.NIL,
}

-- ============================================================================
-- Token
-- ============================================================================

local Token = {}
Token.__index = Token

function Token.new(type, value, line, col)
    return setmetatable({
        type = type,
        value = value,
        line = line or 0,
        col = col or 0,
    }, Token)
end

function Token:__tostring()
    return string.format("Token(%s, %s, %d:%d)",
        self.type, tostring(self.value), self.line, self.col)
end

DSL.Token = Token

-- ============================================================================
-- Lexer — Tokenize DSL source
-- ============================================================================

local Lexer = {}
Lexer.__index = Lexer

function Lexer.new(source)
    local self = setmetatable({}, Lexer)
    self.source = source
    self.pos = 1
    self.line = 1
    self.col = 1
    self.tokens = {}
    return self
end

function Lexer:peek()
    if self.pos > #self.source then return nil end
    return self.source:sub(self.pos, self.pos)
end

function Lexer:advance()
    local ch = self:peek()
    self.pos = self.pos + 1
    if ch == "\n" then
        self.line = self.line + 1
        self.col = 1
    else
        self.col = self.col + 1
    end
    return ch
end

function Lexer:match(expected)
    if self:peek() == expected then
        self:advance()
        return true
    end
    return false
end

function Lexer:skipWhitespace()
    while self:peek() and (self:peek() == " " or self:peek() == "\t" or self:peek() == "\r") do
        self:advance()
    end
end

function Lexer:skipComment()
    if self:peek() == "#" then
        while self:peek() and self:peek() ~= "\n" do
            self:advance()
        end
    end
end

function Lexer:readString(quote)
    local start = self.pos
    local line = self.line
    local col = self.col
    while self:peek() and self:peek() ~= quote do
        if self:peek() == "\\" then self:advance() end -- escape
        self:advance()
    end
    local value = self.source:sub(start, self.pos - 1)
    if self:peek() == quote then self:advance() end -- closing quote
    return Token.new(TokenType.STRING, value, line, col)
end

function Lexer:readNumber()
    local start = self.pos - 1
    local line = self.line
    local col = self.col - 1
    while self:peek() and self:peek():match("[0-9.]") do
        self:advance()
    end
    local value = tonumber(self.source:sub(start, self.pos - 1))
    return Token.new(TokenType.NUMBER, value, line, col)
end

function Lexer:readIdentifier()
    local start = self.pos - 1
    local line = self.line
    local col = self.col - 1
    while self:peek() and self:peek():match("[%w_]") do
        self:advance()
    end
    local text = self.source:sub(start, self.pos - 1)
    local token_type = KEYWORDS[text] or TokenType.IDENTIFIER

    local value = text
    if token_type == TokenType.BOOLEAN then
        value = (text == "true")
    elseif token_type == TokenType.NIL then
        value = nil
    end

    return Token.new(token_type, value, line, col)
end

function Lexer:tokenize()
    self.tokens = {}
    while self.pos <= #self.source do
        self:skipWhitespace()
        self:skipComment()

        local ch = self:peek()
        if not ch then break end

        local line = self.line
        local col = self.col

        if ch == "\n" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.NEWLINE, "\\n", line, col))
        elseif ch == "+" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.PLUS, "+", line, col))
        elseif ch == "-" then
            self:advance()
            if self:peek() == ">" then
                self:advance()
                table.insert(self.tokens, Token.new(TokenType.ARROW, "->", line, col))
            else
                table.insert(self.tokens, Token.new(TokenType.MINUS, "-", line, col))
            end
        elseif ch == "*" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.STAR, "*", line, col))
        elseif ch == "/" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.SLASH, "/", line, col))
        elseif ch == "%" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.PERCENT, "%", line, col))
        elseif ch == "^" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.CARET, "^", line, col))
        elseif ch == "=" then
            self:advance()
            if self:match("=") then
                table.insert(self.tokens, Token.new(TokenType.EQ, "==", line, col))
            else
                table.insert(self.tokens, Token.new(TokenType.ASSIGN, "=", line, col))
            end
        elseif ch == "!" then
            self:advance()
            if self:match("=") then
                table.insert(self.tokens, Token.new(TokenType.NEQ, "!=", line, col))
            else
                table.insert(self.tokens, Token.new(TokenType.NOT, "!", line, col))
            end
        elseif ch == "<" then
            self:advance()
            if self:match("=") then
                table.insert(self.tokens, Token.new(TokenType.LTE, "<=", line, col))
            else
                table.insert(self.tokens, Token.new(TokenType.LT, "<", line, col))
            end
        elseif ch == ">" then
            self:advance()
            if self:match("=") then
                table.insert(self.tokens, Token.new(TokenType.GTE, ">=", line, col))
            else
                table.insert(self.tokens, Token.new(TokenType.GT, ">", line, col))
            end
        elseif ch == "(" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.LPAREN, "(", line, col))
        elseif ch == ")" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.RPAREN, ")", line, col))
        elseif ch == "[" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.LBRACKET, "[", line, col))
        elseif ch == "]" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.RBRACKET, "]", line, col))
        elseif ch == "{" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.LBRACE, "{", line, col))
        elseif ch == "}" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.RBRACE, "}", line, col))
        elseif ch == "," then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.COMMA, ",", line, col))
        elseif ch == "." then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.DOT, ".", line, col))
        elseif ch == ":" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.COLON, ":", line, col))
        elseif ch == "|" then
            self:advance()
            table.insert(self.tokens, Token.new(TokenType.PIPE, "|", line, col))
        elseif ch == '"' or ch == "'" then
            self:advance()
            table.insert(self.tokens, self:readString(ch))
        elseif ch:match("[0-9]") then
            self:advance()
            table.insert(self.tokens, self:readNumber())
        elseif ch:match("[%a_]") then
            self:advance()
            table.insert(self.tokens, self:readIdentifier())
        else
            self:advance() -- skip unknown
        end
    end

    table.insert(self.tokens, Token.new(TokenType.EOF, nil, self.line, self.col))
    return self.tokens
end

DSL.Lexer = Lexer

-- ============================================================================
-- AST Node Types
-- ============================================================================

local NodeType = {
    PROGRAM = "PROGRAM",
    RULE_DEF = "RULE_DEF",
    LET_STMT = "LET_STMT",
    IF_STMT = "IF_STMT",
    FOR_STMT = "FOR_STMT",
    EMIT_STMT = "EMIT_STMT",
    RETURN_STMT = "RETURN_STMT",
    FN_DEF = "FN_DEF",
    FN_CALL = "FN_CALL",
    BINARY_EXPR = "BINARY_EXPR",
    UNARY_EXPR = "UNARY_EXPR",
    MEMBER_EXPR = "MEMBER_EXPR",
    INDEX_EXPR = "INDEX_EXPR",
    LITERAL = "LITERAL",
    IDENTIFIER = "IDENTIFIER",
    LIST = "LIST",
    PIPE_EXPR = "PIPE_EXPR",
    MATCH_EXPR = "MATCH_EXPR",
}

DSL.NodeType = NodeType

-- AST Node constructor
local function node(type, props)
    props = props or {}
    props.type = type
    return props
end

-- ============================================================================
-- Rule Engine — Compile and execute DSL rules
-- ============================================================================

local RuleEngine = {}
RuleEngine.__index = RuleEngine

function RuleEngine.new()
    local self = setmetatable({}, RuleEngine)
    self.rules = {}
    self.variables = {}
    self.functions = {}
    self.emissions = {}
    self.stats = {
        rules_evaluated = 0,
        rules_matched = 0,
        emissions = 0,
        errors = 0,
    }

    -- Register built-in functions
    self:registerBuiltins()
    return self
end

function RuleEngine:registerBuiltins()
    self.functions["len"] = function(v)
        if type(v) == "string" then return #v
        elseif type(v) == "table" then return #v
        else return 0 end
    end

    self.functions["upper"] = function(s) return string.upper(tostring(s)) end
    self.functions["lower"] = function(s) return string.lower(tostring(s)) end
    self.functions["trim"] = function(s)
        return tostring(s):match("^%s*(.-)%s*$")
    end

    self.functions["contains"] = function(s, sub)
        return string.find(tostring(s), tostring(sub), 1, true) ~= nil
    end

    self.functions["starts_with"] = function(s, prefix)
        return tostring(s):sub(1, #prefix) == prefix
    end

    self.functions["ends_with"] = function(s, suffix)
        return tostring(s):sub(-#suffix) == suffix
    end

    self.functions["split"] = function(s, sep)
        sep = sep or ","
        local result = {}
        for part in tostring(s):gmatch("[^" .. sep .. "]+") do
            table.insert(result, part)
        end
        return result
    end

    self.functions["join"] = function(t, sep)
        if type(t) ~= "table" then return tostring(t) end
        return table.concat(t, sep or ",")
    end

    self.functions["abs"] = function(n) return math.abs(tonumber(n) or 0) end
    self.functions["max"] = function(a, b) return math.max(tonumber(a) or 0, tonumber(b) or 0) end
    self.functions["min"] = function(a, b) return math.min(tonumber(a) or 0, tonumber(b) or 0) end
    self.functions["floor"] = function(n) return math.floor(tonumber(n) or 0) end
    self.functions["ceil"] = function(n) return math.ceil(tonumber(n) or 0) end
    self.functions["sqrt"] = function(n) return math.sqrt(tonumber(n) or 0) end

    self.functions["print"] = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring(select(i, ...))
        end
        print(table.concat(parts, "\t"))
    end

    self.functions["type"] = function(v) return type(v) end

    self.functions["map"] = function(t, fn)
        if type(t) ~= "table" or type(fn) ~= "function" then return t end
        local result = {}
        for i, v in ipairs(t) do
            result[i] = fn(v)
        end
        return result
    end

    self.functions["filter"] = function(t, fn)
        if type(t) ~= "table" or type(fn) ~= "function" then return t end
        local result = {}
        for _, v in ipairs(t) do
            if fn(v) then table.insert(result, v) end
        end
        return result
    end

    self.functions["reduce"] = function(t, fn, init)
        if type(t) ~= "table" or type(fn) ~= "function" then return init end
        local acc = init
        for _, v in ipairs(t) do acc = fn(acc, v) end
        return acc
    end

    self.functions["range"] = function(start, stop, step)
        step = step or 1
        local result = {}
        for i = start, stop, step do
            table.insert(result, i)
        end
        return result
    end
end

--- Register a custom function
function RuleEngine:registerFunction(name, func)
    self.functions[name] = func
end

--- Add a rule with condition and action
function RuleEngine:addRule(name, condition, action, priority)
    table.insert(self.rules, {
        name = name,
        condition = condition,  -- function(ctx) -> bool
        action = action,        -- function(ctx) -> any
        priority = priority or 0,
        enabled = true,
    })
    -- Sort by priority (higher first)
    table.sort(self.rules, function(a, b)
        return a.priority > b.priority
    end)
end

--- Evaluate all rules against a context
function RuleEngine:evaluate(context)
    self.emissions = {}
    local matched = {}

    for _, rule in ipairs(self.rules) do
        if not rule.enabled then goto continue end
        self.stats.rules_evaluated = self.stats.rules_evaluated + 1

        local ok, result = pcall(rule.condition, context)
        if ok and result then
            self.stats.rules_matched = self.stats.rules_matched + 1

            local action_ok, action_result = pcall(rule.action, context)
            if action_ok then
                table.insert(matched, {
                    rule = rule.name,
                    result = action_result,
                })
            else
                self.stats.errors = self.stats.errors + 1
            end
        end

        ::continue::
    end

    return {
        matched = matched,
        emissions = self.emissions,
        rule_count = #self.rules,
        evaluated = self.stats.rules_evaluated,
    }
end

--- Emit an event from a rule
function RuleEngine:emit(event_type, data)
    table.insert(self.emissions, {
        type = event_type,
        data = data,
        timestamp = os.time(),
    })
    self.stats.emissions = self.stats.emissions + 1
end

--- Disable a rule by name
function RuleEngine:disableRule(name)
    for _, rule in ipairs(self.rules) do
        if rule.name == name then
            rule.enabled = false
            return true
        end
    end
    return false
end

--- Enable a rule by name
function RuleEngine:enableRule(name)
    for _, rule in ipairs(self.rules) do
        if rule.name == name then
            rule.enabled = true
            return true
        end
    end
    return false
end

--- Get engine statistics
function RuleEngine:getStats()
    return {
        total_rules = #self.rules,
        enabled_rules = 0 + (function()
            local c = 0
            for _, r in ipairs(self.rules) do if r.enabled then c = c + 1 end end
            return c
        end)(),
        rules_evaluated = self.stats.rules_evaluated,
        rules_matched = self.stats.rules_matched,
        emissions = self.stats.emissions,
        errors = self.stats.errors,
        match_rate = self.stats.rules_evaluated > 0
            and (self.stats.rules_matched / self.stats.rules_evaluated * 100) or 0,
    }
end

--- Reset all statistics
function RuleEngine:resetStats()
    self.stats = {
        rules_evaluated = 0,
        rules_matched = 0,
        emissions = 0,
        errors = 0,
    }
end

DSL.RuleEngine = RuleEngine

-- ============================================================================
-- Pattern Matcher — Glob and regex matching
-- ============================================================================

local PatternMatcher = {}
PatternMatcher.__index = PatternMatcher

function PatternMatcher.new()
    return setmetatable({
        patterns = {},
        cache = {},
    }, PatternMatcher)
end

function PatternMatcher:addPattern(name, pattern, pattern_type)
    table.insert(self.patterns, {
        name = name,
        pattern = pattern,
        pattern_type = pattern_type or "glob", -- glob, regex, exact
    })
end

function PatternMatcher:match(input)
    local matches = {}
    for _, p in ipairs(self.patterns) do
        if p.pattern_type == "exact" then
            if input == p.pattern then
                table.insert(matches, p.name)
            end
        elseif p.pattern_type == "regex" then
            if string.match(input, p.pattern) then
                table.insert(matches, p.name)
            end
        elseif p.pattern_type == "glob" then
            if self:globMatch(input, p.pattern) then
                table.insert(matches, p.name)
            end
        end
    end
    return matches
end

function PatternMatcher:globMatch(text, pattern)
    -- Convert glob to Lua pattern
    local lua_pattern = "^"
    for i = 1, #pattern do
        local c = pattern:sub(i, i)
        if c == "*" then
            lua_pattern = lua_pattern .. ".*"
        elseif c == "?" then
            lua_pattern = lua_pattern .. "."
        elseif c:match("[%(%)%.%%%+%-%^%$%[%]]") then
            lua_pattern = lua_pattern .. "%" .. c
        else
            lua_pattern = lua_pattern .. c
        end
    end
    lua_pattern = lua_pattern .. "$"

    return string.match(text, lua_pattern) ~= nil
end

DSL.PatternMatcher = PatternMatcher

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test Token
    local tok = Token.new(TokenType.NUMBER, 42, 1, 1)
    assert(tok.type == TokenType.NUMBER)
    assert(tok.value == 42)

    -- Test Lexer basic
    local lexer = Lexer.new("let x = 42")
    local tokens = lexer:tokenize()
    assert(#tokens >= 4) -- let, x, =, 42, EOF
    assert(tokens[1].type == TokenType.LET)
    assert(tokens[2].type == TokenType.IDENTIFIER)
    assert(tokens[3].type == TokenType.ASSIGN)
    assert(tokens[4].type == TokenType.NUMBER)
    assert(tokens[4].value == 42)

    -- Test Lexer operators
    local lexer2 = Lexer.new("a == b and c != d")
    local tokens2 = lexer2:tokenize()
    local found_eq = false
    local found_neq = false
    local found_and = false
    for _, t in ipairs(tokens2) do
        if t.type == TokenType.EQ then found_eq = true end
        if t.type == TokenType.NEQ then found_neq = true end
        if t.type == TokenType.AND then found_and = true end
    end
    assert(found_eq)
    assert(found_neq)
    assert(found_and)

    -- Test Lexer strings
    local lexer3 = Lexer.new('"hello world"')
    local tokens3 = lexer3:tokenize()
    assert(tokens3[1].type == TokenType.STRING)
    assert(tokens3[1].value == "hello world")

    -- Test Lexer keywords
    local lexer4 = Lexer.new("rule when then if else end for in match emit fn return")
    local tokens4 = lexer4:tokenize()
    assert(tokens4[1].type == TokenType.RULE)
    assert(tokens4[2].type == TokenType.WHEN)
    assert(tokens4[3].type == TokenType.THEN)

    -- Test Lexer arrow
    local lexer5 = Lexer.new("a -> b")
    local tokens5 = lexer5:tokenize()
    assert(tokens5[2].type == TokenType.ARROW)

    -- Test RuleEngine
    local engine = RuleEngine.new()

    -- Test built-in functions
    assert(engine.functions["len"]("hello") == 5)
    assert(engine.functions["upper"]("hello") == "HELLO")
    assert(engine.functions["lower"]("HELLO") == "hello")
    assert(engine.functions["trim"]("  hello  ") == "hello")
    assert(engine.functions["contains"]("hello world", "world"))
    assert(engine.functions["starts_with"]("hello", "hel"))
    assert(engine.functions["ends_with"]("hello", "llo"))
    assert(engine.functions["abs"](-5) == 5)
    assert(engine.functions["max"](3, 7) == 7)
    assert(engine.functions["min"](3, 7) == 3)
    assert(engine.functions["floor"](3.7) == 3)
    assert(engine.functions["ceil"](3.2) == 4)
    assert(engine.functions["type"](42) == "number")
    assert(engine.functions["type"]("hi") == "string")

    -- Test split/join
    local parts = engine.functions["split"]("a,b,c", ",")
    assert(#parts == 3)
    assert(parts[1] == "a")
    local joined = engine.functions["join"](parts, "-")
    assert(joined == "a-b-c")

    -- Test range
    local r = engine.functions["range"](1, 5)
    assert(#r == 5)

    -- Test functional: map, filter, reduce
    local doubled = engine.functions["map"]({1, 2, 3}, function(v) return v * 2 end)
    assert(doubled[1] == 2 and doubled[2] == 4 and doubled[3] == 6)

    local evens = engine.functions["filter"]({1, 2, 3, 4, 5}, function(v) return v % 2 == 0 end)
    assert(#evens == 2)

    local sum = engine.functions["reduce"]({1, 2, 3, 4, 5}, function(a, v) return a + v end, 0)
    assert(sum == 15)

    -- Test rule evaluation
    engine:addRule("big_file",
        function(ctx) return ctx.lines > 1000 end,
        function(ctx) return "File " .. ctx.name .. " is large" end,
        10
    )
    engine:addRule("python_file",
        function(ctx) return ctx.language == "Python" end,
        function(ctx) return "Python detected: " .. ctx.name end,
        5
    )

    local result = engine:evaluate({name = "big.py", lines = 2000, language = "Python"})
    assert(#result.matched == 2) -- Both rules should match

    -- Test rule disable/enable
    assert(engine:disableRule("big_file"))
    local result2 = engine:evaluate({name = "big.py", lines = 2000, language = "Python"})
    assert(#result2.matched == 1) -- Only python_file

    assert(engine:enableRule("big_file"))

    -- Test stats
    local stats = engine:getStats()
    assert(stats.total_rules == 2)
    assert(stats.rules_evaluated > 0)
    assert(stats.rules_matched > 0)

    -- Test PatternMatcher
    local matcher = PatternMatcher.new()
    matcher:addPattern("rust", "*.rs", "glob")
    matcher:addPattern("python", "*.py", "glob")
    matcher:addPattern("config", "config.json", "exact")

    local m1 = matcher:match("main.rs")
    assert(#m1 == 1 and m1[1] == "rust")

    local m2 = matcher:match("app.py")
    assert(#m2 == 1 and m2[1] == "python")

    local m3 = matcher:match("config.json")
    assert(#m3 == 1 and m3[1] == "config")

    local m4 = matcher:match("unknown.txt")
    assert(#m4 == 0)

    -- Test register custom function
    engine:registerFunction("double", function(n) return n * 2 end)
    assert(engine.functions["double"](21) == 42)

    -- Test emit
    engine:emit("test_event", {message = "hello"})
    assert(#engine.emissions == 1)

    -- Test reset stats
    engine:resetStats()
    assert(engine:getStats().rules_evaluated == 0)

    print("All Lua DSL engine tests passed!")
end

run_tests()

return DSL
