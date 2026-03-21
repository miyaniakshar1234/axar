-- ============================================================================
-- AXAR Lua Logger — Structured logging system with levels, formatters, handlers
-- From PRD.md: "Structured logging with multiple output targets"
-- the character of your code. the character of you.
-- ============================================================================

local Logger = {}
Logger.__index = Logger

-- ============================================================================
-- Log Levels
-- ============================================================================

local LogLevel = {
    TRACE = 0,
    DEBUG = 1,
    INFO = 2,
    WARN = 3,
    ERROR = 4,
    FATAL = 5,
    OFF = 6,
}

local LevelNames = {
    [0] = "TRACE",
    [1] = "DEBUG",
    [2] = "INFO",
    [3] = "WARN",
    [4] = "ERROR",
    [5] = "FATAL",
}

local LevelColors = {
    [0] = "\27[90m",     -- Gray
    [1] = "\27[36m",     -- Cyan
    [2] = "\27[32m",     -- Green
    [3] = "\27[33m",     -- Yellow
    [4] = "\27[31m",     -- Red
    [5] = "\27[35;1m",   -- Bright Magenta
}

local LevelEmoji = {
    [0] = "🔍",
    [1] = "🐛",
    [2] = "ℹ️",
    [3] = "⚠️",
    [4] = "❌",
    [5] = "💀",
}

Logger.Level = LogLevel

-- ============================================================================
-- Log Entry
-- ============================================================================

local LogEntry = {}
LogEntry.__index = LogEntry

function LogEntry.new(level, message, source, data)
    return setmetatable({
        level = level,
        level_name = LevelNames[level] or "UNKNOWN",
        message = message,
        source = source or "",
        data = data or {},
        timestamp = os.clock(),
        datetime = os.date("%Y-%m-%d %H:%M:%S"),
        id = math.random(100000, 999999),
    }, LogEntry)
end

function LogEntry:toTable()
    return {
        level = self.level_name,
        message = self.message,
        source = self.source,
        data = self.data,
        timestamp = self.datetime,
        id = self.id,
    }
end

function LogEntry:toJSON()
    local parts = {}
    table.insert(parts, '"level":"' .. self.level_name .. '"')
    table.insert(parts, '"message":"' .. self.message:gsub('"', '\\"') .. '"')
    table.insert(parts, '"source":"' .. self.source .. '"')
    table.insert(parts, '"timestamp":"' .. self.datetime .. '"')
    table.insert(parts, '"id":' .. self.id)
    if next(self.data) then
        local data_parts = {}
        for k, v in pairs(self.data) do
            local val = type(v) == "string" and ('"' .. v .. '"') or tostring(v)
            table.insert(data_parts, '"' .. k .. '":' .. val)
        end
        table.insert(parts, '"data":{' .. table.concat(data_parts, ",") .. '}')
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- ============================================================================
-- Formatters
-- ============================================================================

local Formatters = {}

function Formatters.plain(entry)
    local parts = {
        entry.datetime,
        "[" .. entry.level_name .. "]",
    }
    if entry.source ~= "" then
        table.insert(parts, "<" .. entry.source .. ">")
    end
    table.insert(parts, entry.message)
    if next(entry.data) then
        local data_items = {}
        for k, v in pairs(entry.data) do
            table.insert(data_items, k .. "=" .. tostring(v))
        end
        table.insert(parts, "(" .. table.concat(data_items, ", ") .. ")")
    end
    return table.concat(parts, " ")
end

function Formatters.colored(entry)
    local color = LevelColors[entry.level] or ""
    local reset = "\27[0m"
    local parts = {
        "\27[90m" .. entry.datetime .. reset,
        color .. "[" .. entry.level_name .. "]" .. reset,
    }
    if entry.source ~= "" then
        table.insert(parts, "\27[34m<" .. entry.source .. ">" .. reset)
    end
    table.insert(parts, entry.message)
    if next(entry.data) then
        local data_items = {}
        for k, v in pairs(entry.data) do
            table.insert(data_items, "\27[90m" .. k .. "=" .. tostring(v) .. reset)
        end
        table.insert(parts, table.concat(data_items, " "))
    end
    return table.concat(parts, " ")
end

function Formatters.json(entry)
    return entry:toJSON()
end

function Formatters.compact(entry)
    local emoji = LevelEmoji[entry.level] or "?"
    return emoji .. " " .. entry.message
end

function Formatters.detailed(entry)
    local lines = {
        "┌─ " .. entry.level_name .. " ──────────────────────────",
        "│ Time:    " .. entry.datetime,
        "│ Source:  " .. (entry.source ~= "" and entry.source or "(none)"),
        "│ Message: " .. entry.message,
    }
    if next(entry.data) then
        table.insert(lines, "│ Data:")
        for k, v in pairs(entry.data) do
            table.insert(lines, "│   " .. k .. " = " .. tostring(v))
        end
    end
    table.insert(lines, "└──────────────────────────────────────")
    return table.concat(lines, "\n")
end

Logger.Formatters = Formatters

-- ============================================================================
-- Handlers — Output targets
-- ============================================================================

local Handlers = {}

function Handlers.console(formatter)
    formatter = formatter or Formatters.colored
    return {
        name = "console",
        formatter = formatter,
        handle = function(self, entry)
            print(self.formatter(entry))
        end,
    }
end

function Handlers.file(filepath, formatter)
    formatter = formatter or Formatters.plain
    return {
        name = "file:" .. filepath,
        filepath = filepath,
        formatter = formatter,
        handle = function(self, entry)
            local f = io.open(self.filepath, "a")
            if f then
                f:write(self.formatter(entry) .. "\n")
                f:close()
            end
        end,
    }
end

function Handlers.jsonFile(filepath)
    return {
        name = "json:" .. filepath,
        filepath = filepath,
        handle = function(self, entry)
            local f = io.open(self.filepath, "a")
            if f then
                f:write(entry:toJSON() .. "\n")
                f:close()
            end
        end,
    }
end

function Handlers.memory(maxEntries)
    maxEntries = maxEntries or 1000
    local entries = {}
    return {
        name = "memory",
        entries = entries,
        handle = function(self, entry)
            table.insert(self.entries, entry:toTable())
            while #self.entries > maxEntries do
                table.remove(self.entries, 1)
            end
        end,
        getEntries = function(self) return self.entries end,
        clear = function(self) self.entries = {} end,
        count = function(self) return #self.entries end,
    }
end

function Handlers.callback(fn)
    return {
        name = "callback",
        handle = function(self, entry)
            fn(entry)
        end,
    }
end

function Handlers.null()
    return {
        name = "null",
        handle = function() end,
    }
end

Logger.Handlers = Handlers

-- ============================================================================
-- Filters
-- ============================================================================

local Filters = {}

function Filters.minLevel(level)
    return function(entry) return entry.level >= level end
end

function Filters.maxLevel(level)
    return function(entry) return entry.level <= level end
end

function Filters.source(source)
    return function(entry) return entry.source == source end
end

function Filters.pattern(pat)
    return function(entry) return entry.message:find(pat) ~= nil end
end

function Filters.exclude(pat)
    return function(entry) return entry.message:find(pat) == nil end
end

function Filters.custom(fn)
    return fn
end

Logger.Filters = Filters

-- ============================================================================
-- Logger Instance
-- ============================================================================

function Logger.new(name, level)
    return setmetatable({
        name = name or "root",
        level = level or LogLevel.INFO,
        handlers = {},
        filters = {},
        children = {},
        stats = {
            total = 0,
            by_level = {},
            errors = 0,
            last_entry = nil,
        },
        enabled = true,
    }, Logger)
end

function Logger:setLevel(level)
    self.level = level
    return self
end

function Logger:addHandler(handler)
    table.insert(self.handlers, handler)
    return self
end

function Logger:addFilter(filter)
    table.insert(self.filters, filter)
    return self
end

function Logger:child(name)
    local child_name = self.name .. "." .. name
    local child = Logger.new(child_name, self.level)
    -- Inherit handlers
    for _, h in ipairs(self.handlers) do
        child:addHandler(h)
    end
    self.children[name] = child
    return child
end

function Logger:enable()
    self.enabled = true
    return self
end

function Logger:disable()
    self.enabled = false
    return self
end

function Logger:log(level, message, data)
    if not self.enabled then return end
    if level < self.level then return end

    local entry = LogEntry.new(level, message, self.name, data)

    -- Apply filters
    for _, filter in ipairs(self.filters) do
        if not filter(entry) then return end
    end

    -- Update stats
    self.stats.total = self.stats.total + 1
    self.stats.by_level[level] = (self.stats.by_level[level] or 0) + 1
    self.stats.last_entry = entry
    if level >= LogLevel.ERROR then
        self.stats.errors = self.stats.errors + 1
    end

    -- Dispatch to handlers
    for _, handler in ipairs(self.handlers) do
        local ok, err = pcall(function() handler:handle(entry) end)
        if not ok then
            self.stats.errors = self.stats.errors + 1
        end
    end
end

-- Convenience methods
function Logger:trace(message, data) self:log(LogLevel.TRACE, message, data) end
function Logger:debug(message, data) self:log(LogLevel.DEBUG, message, data) end
function Logger:info(message, data)  self:log(LogLevel.INFO, message, data) end
function Logger:warn(message, data)  self:log(LogLevel.WARN, message, data) end
function Logger:error(message, data) self:log(LogLevel.ERROR, message, data) end
function Logger:fatal(message, data) self:log(LogLevel.FATAL, message, data) end

function Logger:getStats()
    return self.stats
end

-- ============================================================================
-- Logger Manager — Global logger registry
-- ============================================================================

local LoggerManager = {}
LoggerManager.__index = LoggerManager

function LoggerManager.new()
    return setmetatable({
        loggers = {},
        global_level = LogLevel.INFO,
        global_handlers = {},
    }, LoggerManager)
end

function LoggerManager:getLogger(name)
    if not self.loggers[name] then
        local logger = Logger.new(name, self.global_level)
        for _, h in ipairs(self.global_handlers) do
            logger:addHandler(h)
        end
        self.loggers[name] = logger
    end
    return self.loggers[name]
end

function LoggerManager:setGlobalLevel(level)
    self.global_level = level
    for _, logger in pairs(self.loggers) do
        logger:setLevel(level)
    end
end

function LoggerManager:addGlobalHandler(handler)
    table.insert(self.global_handlers, handler)
    for _, logger in pairs(self.loggers) do
        logger:addHandler(handler)
    end
end

function LoggerManager:allLoggers()
    local result = {}
    for name, logger in pairs(self.loggers) do
        table.insert(result, {name = name, logger = logger})
    end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end

function LoggerManager:globalStats()
    local totals = {total = 0, errors = 0, by_level = {}}
    for _, logger in pairs(self.loggers) do
        local s = logger:getStats()
        totals.total = totals.total + s.total
        totals.errors = totals.errors + s.errors
        for level, count in pairs(s.by_level) do
            totals.by_level[level] = (totals.by_level[level] or 0) + count
        end
    end
    return totals
end

Logger.Manager = LoggerManager

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- LogEntry
    local entry = LogEntry.new(LogLevel.INFO, "Test message", "test", {key = "value"})
    assert(entry.level == LogLevel.INFO)
    assert(entry.message == "Test message")
    assert(entry.source == "test")
    assert(entry.data.key == "value")

    -- toTable
    local tbl = entry:toTable()
    assert(tbl.level == "INFO")
    assert(tbl.message == "Test message")

    -- toJSON
    local json_str = entry:toJSON()
    assert(json_str:find("INFO"))
    assert(json_str:find("Test message"))

    -- Formatters
    local plain = Formatters.plain(entry)
    assert(plain:find("INFO"))
    assert(plain:find("Test message"))

    local compact = Formatters.compact(entry)
    assert(compact:find("Test message"))

    local detailed = Formatters.detailed(entry)
    assert(detailed:find("INFO"))
    assert(detailed:find("Source"))

    local json_fmt = Formatters.json(entry)
    assert(json_fmt:find("INFO"))

    -- Memory handler
    local mem = Handlers.memory(100)
    mem:handle(entry)
    assert(mem:count() == 1)
    assert(#mem:getEntries() == 1)
    mem:clear()
    assert(mem:count() == 0)

    -- Null handler
    local null_h = Handlers.null()
    null_h:handle(entry) -- Should not error

    -- Callback handler
    local captured = nil
    local cb = Handlers.callback(function(e) captured = e end)
    cb:handle(entry)
    assert(captured ~= nil)

    -- Filters
    local min_warn = Filters.minLevel(LogLevel.WARN)
    assert(not min_warn(LogEntry.new(LogLevel.INFO, "info")))
    assert(min_warn(LogEntry.new(LogLevel.WARN, "warn")))
    assert(min_warn(LogEntry.new(LogLevel.ERROR, "error")))

    local max_info = Filters.maxLevel(LogLevel.INFO)
    assert(max_info(LogEntry.new(LogLevel.DEBUG, "debug")))
    assert(max_info(LogEntry.new(LogLevel.INFO, "info")))
    assert(not max_info(LogEntry.new(LogLevel.WARN, "warn")))

    local src_filter = Filters.source("myapp")
    assert(src_filter(LogEntry.new(LogLevel.INFO, "test", "myapp")))
    assert(not src_filter(LogEntry.new(LogLevel.INFO, "test", "other")))

    local pat_filter = Filters.pattern("error")
    assert(pat_filter(LogEntry.new(LogLevel.INFO, "an error occurred")))
    assert(not pat_filter(LogEntry.new(LogLevel.INFO, "all good")))

    local excl_filter = Filters.exclude("debug")
    assert(excl_filter(LogEntry.new(LogLevel.INFO, "normal message")))
    assert(not excl_filter(LogEntry.new(LogLevel.INFO, "debug info")))

    -- Logger
    local logger = Logger.new("test-logger", LogLevel.DEBUG)
    local mem2 = Handlers.memory(100)
    logger:addHandler(mem2)

    logger:info("Hello world")
    logger:debug("Debug info", {details = "test"})
    logger:warn("Warning!")
    assert(mem2:count() == 3)

    -- Level filtering
    local stats = logger:getStats()
    assert(stats.total == 3)
    assert(stats.by_level[LogLevel.INFO] == 1)

    -- Trace should be filtered (logger at DEBUG)
    logger:trace("should not appear")
    assert(mem2:count() == 3)

    -- Error tracking
    logger:error("something broke")
    assert(logger:getStats().errors == 1)

    -- Disable/enable
    logger:disable()
    logger:info("invisible")
    assert(mem2:count() == 4) -- Still 4 from before
    logger:enable()
    logger:info("visible again")
    assert(mem2:count() == 5)

    -- Child logger
    local child = logger:child("sub")
    child:info("child message")
    assert(child.name == "test-logger.sub")

    -- Filter on logger
    local filtered_logger = Logger.new("filtered", LogLevel.DEBUG)
    local mem3 = Handlers.memory(100)
    filtered_logger:addHandler(mem3)
    filtered_logger:addFilter(Filters.exclude("secret"))
    filtered_logger:info("normal message")
    filtered_logger:info("secret information")
    assert(mem3:count() == 1)

    -- LoggerManager
    local manager = LoggerManager.new()
    local app_logger = manager:getLogger("app")
    assert(app_logger.name == "app")
    local same = manager:getLogger("app")
    assert(same == app_logger) -- Same instance

    local db_logger = manager:getLogger("db")
    assert(db_logger.name == "db")

    local all = manager:allLoggers()
    assert(#all == 2)

    -- Global level
    manager:setGlobalLevel(LogLevel.WARN)
    assert(app_logger.level == LogLevel.WARN)

    -- Global stats
    local g_stats = manager:globalStats()
    assert(g_stats.total == 0) -- No messages logged via manager loggers yet

    print("All Lua logger tests passed!")
end

run_tests()

return Logger
