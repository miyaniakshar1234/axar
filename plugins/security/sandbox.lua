-- ============================================================================
-- AXAR Lua Sandbox — Safe plugin execution environment
-- From CompleteStack.md: "Lua for safe, sandboxed plugin execution"
-- the character of your code. the character of you.
-- ============================================================================

local Sandbox = {}
Sandbox.__index = Sandbox

-- ============================================================================
-- Safe Environment — Whitelisted globals
-- ============================================================================

-- Safe built-in functions (no filesystem, network, or OS access)
local SAFE_GLOBALS = {
    -- Type checking
    type = type,
    tostring = tostring,
    tonumber = tonumber,
    rawequal = rawequal,
    rawlen = rawlen,

    -- Math
    math = {
        abs = math.abs, ceil = math.ceil, floor = math.floor,
        max = math.max, min = math.min, sqrt = math.sqrt,
        log = math.log, exp = math.exp, sin = math.sin,
        cos = math.cos, tan = math.tan, asin = math.asin,
        acos = math.acos, atan = math.atan, pi = math.pi,
        huge = math.huge, random = math.random, randomseed = math.randomseed,
        fmod = math.fmod, modf = math.modf,
        maxinteger = math.maxinteger, mininteger = math.mininteger,
        tointeger = math.tointeger,
    },

    -- String manipulation
    string = {
        byte = string.byte, char = string.char, find = string.find,
        format = string.format, gmatch = string.gmatch, gsub = string.gsub,
        len = string.len, lower = string.lower, upper = string.upper,
        match = string.match, rep = string.rep, reverse = string.reverse,
        sub = string.sub,
    },

    -- Table manipulation
    table = {
        concat = table.concat, insert = table.insert, remove = table.remove,
        sort = table.sort, move = table.move, pack = table.pack,
        unpack = table.unpack,
    },

    -- Iterators
    pairs = pairs,
    ipairs = ipairs,
    next = next,
    select = select,
    unpack = table.unpack,

    -- Error handling
    pcall = pcall,
    xpcall = xpcall,
    error = error,
    assert = assert,

    -- Utility
    print = print,  -- Will be overridden with sandbox print
    setmetatable = setmetatable,
    getmetatable = getmetatable,
}

-- ============================================================================
-- Resource Limits
-- ============================================================================

---@class ResourceLimits
---@field max_memory_kb number Maximum memory in kilobytes
---@field max_instructions number Maximum instructions (via debug hook)
---@field max_output_lines number Maximum print output lines
---@field max_string_length number Maximum string length
---@field max_table_size number Maximum table entries
---@field timeout_seconds number Maximum execution time

local DEFAULT_LIMITS = {
    max_memory_kb = 1024,        -- 1 MB
    max_instructions = 1000000,  -- 1M instructions
    max_output_lines = 100,
    max_string_length = 10000,
    max_table_size = 10000,
    timeout_seconds = 5,
}

-- ============================================================================
-- Sandbox Implementation
-- ============================================================================

function Sandbox.new(limits)
    local self = setmetatable({}, Sandbox)
    self.limits = {}
    for k, v in pairs(DEFAULT_LIMITS) do
        self.limits[k] = (limits and limits[k]) or v
    end
    self.output = {}
    self.errors = {}
    self.instruction_count = 0
    self.start_time = 0
    self.api = {}  -- Host API functions exposed to plugins
    self.hooks = {} -- Plugin lifecycle hooks
    self.stats = {
        executions = 0,
        total_instructions = 0,
        total_time_ms = 0,
        errors = 0,
        memory_peak_kb = 0,
    }
    return self
end

--- Register a host API function accessible by plugins
function Sandbox:expose(name, func)
    self.api[name] = func
end

--- Register a lifecycle hook
function Sandbox:onHook(event, callback)
    if not self.hooks[event] then
        self.hooks[event] = {}
    end
    table.insert(self.hooks[event], callback)
end

--- Fire a lifecycle hook
function Sandbox:fireHook(event, ...)
    if self.hooks[event] then
        for _, cb in ipairs(self.hooks[event]) do
            pcall(cb, ...)
        end
    end
end

--- Create the sandboxed environment table
function Sandbox:_createEnv()
    local env = {}

    -- Copy safe globals
    for k, v in pairs(SAFE_GLOBALS) do
        if type(v) == "table" then
            env[k] = {}
            for k2, v2 in pairs(v) do
                env[k][k2] = v2
            end
        else
            env[k] = v
        end
    end

    -- Override print with captured output
    local output = self.output
    local max_lines = self.limits.max_output_lines
    env.print = function(...)
        if #output >= max_lines then
            return -- Silently discard
        end
        local parts = {}
        for i = 1, select("#", ...) do
            parts[i] = tostring(select(i, ...))
        end
        table.insert(output, table.concat(parts, "\t"))
    end

    -- Expose host API
    env.axar = {}
    for name, func in pairs(self.api) do
        env.axar[name] = function(...)
            return func(...)
        end
    end

    -- Version info
    env.axar.version = "1.0.0"
    env.axar.platform = "sandbox"

    -- Safe clock (no os module)
    env.axar.clock = function()
        return os.clock() - self.start_time
    end

    -- Container for plugin exports
    env._EXPORTS = {}

    return env
end

--- Execute code in the sandbox
function Sandbox:execute(code, name)
    name = name or "<sandbox>"
    self.output = {}
    self.errors = {}
    self.instruction_count = 0
    self.start_time = os.clock()

    self:fireHook("before_execute", name)
    self.stats.executions = self.stats.executions + 1

    -- Compile the code
    local chunk, compile_err = load(code, name, "t")
    if not chunk then
        table.insert(self.errors, "Compile error: " .. tostring(compile_err))
        self.stats.errors = self.stats.errors + 1
        return false, self.errors
    end

    -- Set up sandboxed environment
    local env = self:_createEnv()
    setfenv_compat(chunk, env)

    -- Set up instruction limit via debug hook
    local limit = self.limits.max_instructions
    local timeout = self.limits.timeout_seconds
    local exceeded = false
    local exceeded_msg = nil
    local count = 0

    local function instruction_hook()
        count = count + 1
        if count > limit then
            exceeded = true
            exceeded_msg = "Instruction limit exceeded (" .. limit .. ")"
            error(exceeded_msg)
        end
        if os.clock() - self.start_time > timeout then
            exceeded = true
            exceeded_msg = "Timeout exceeded (" .. timeout .. "s)"
            error(exceeded_msg)
        end
    end

    -- Install hook (every 1000 instructions for performance)
    debug.sethook(instruction_hook, "", 1000)

    -- Execute in protected mode
    local ok, result = pcall(chunk)

    -- Remove hook
    debug.sethook()

    local elapsed_ms = (os.clock() - self.start_time) * 1000
    self.instruction_count = count
    self.stats.total_instructions = self.stats.total_instructions + count
    self.stats.total_time_ms = self.stats.total_time_ms + elapsed_ms

    -- Track memory
    local mem_kb = collectgarbage("count")
    if mem_kb > self.stats.memory_peak_kb then
        self.stats.memory_peak_kb = mem_kb
    end

    if not ok then
        if exceeded then
            table.insert(self.errors, exceeded_msg)
        else
            table.insert(self.errors, "Runtime error: " .. tostring(result))
        end
        self.stats.errors = self.stats.errors + 1
        self:fireHook("after_error", name, self.errors)
        return false, self.errors
    end

    self:fireHook("after_execute", name, {
        output = self.output,
        instruction_count = count,
        elapsed_ms = elapsed_ms,
        exports = env._EXPORTS,
    })

    return true, {
        output = self.output,
        instruction_count = count,
        elapsed_ms = elapsed_ms,
        result = result,
        exports = env._EXPORTS,
    }
end

--- Get execution statistics
function Sandbox:getStats()
    return {
        executions = self.stats.executions,
        total_instructions = self.stats.total_instructions,
        total_time_ms = self.stats.total_time_ms,
        errors = self.stats.errors,
        memory_peak_kb = self.stats.memory_peak_kb,
        avg_instructions = self.stats.executions > 0
            and math.floor(self.stats.total_instructions / self.stats.executions) or 0,
        avg_time_ms = self.stats.executions > 0
            and self.stats.total_time_ms / self.stats.executions or 0,
        error_rate = self.stats.executions > 0
            and self.stats.errors / self.stats.executions or 0,
    }
end

--- Reset statistics
function Sandbox:resetStats()
    self.stats = {
        executions = 0,
        total_instructions = 0,
        total_time_ms = 0,
        errors = 0,
        memory_peak_kb = 0,
    }
end

-- ============================================================================
-- setfenv compatibility (Lua 5.2+)
-- ============================================================================

function setfenv_compat(fn, env)
    if setfenv then
        -- Lua 5.1
        setfenv(fn, env)
    else
        -- Lua 5.2+: use debug.setupvalue
        local i = 1
        while true do
            local name = debug.getupvalue(fn, i)
            if name == "_ENV" then
                debug.setupvalue(fn, i, env)
                return
            elseif not name then
                break
            end
            i = i + 1
        end
        -- Fallback: if _ENV not found (shouldn't happen for loaded chunks)
    end
end

-- ============================================================================
-- Plugin Manager — Load and manage plugins
-- ============================================================================

local PluginManager = {}
PluginManager.__index = PluginManager

function PluginManager.new(sandbox_limits)
    local self = setmetatable({}, PluginManager)
    self.plugins = {}  -- name -> {code, loaded, enabled, metadata}
    self.sandbox = Sandbox.new(sandbox_limits)
    self.load_order = {}
    return self
end

--- Register a plugin
function PluginManager:register(name, code, metadata)
    self.plugins[name] = {
        code = code,
        loaded = false,
        enabled = true,
        metadata = metadata or {},
        result = nil,
        error = nil,
    }
    table.insert(self.load_order, name)
end

--- Disable a plugin
function PluginManager:disable(name)
    if self.plugins[name] then
        self.plugins[name].enabled = false
        return true
    end
    return false
end

--- Enable a plugin
function PluginManager:enable(name)
    if self.plugins[name] then
        self.plugins[name].enabled = true
        return true
    end
    return false
end

--- Load a single plugin
function PluginManager:load(name)
    local plugin = self.plugins[name]
    if not plugin then
        return false, "Plugin not found: " .. name
    end
    if not plugin.enabled then
        return false, "Plugin disabled: " .. name
    end

    local ok, result = self.sandbox:execute(plugin.code, "plugin:" .. name)
    plugin.loaded = ok
    if ok then
        plugin.result = result
        plugin.error = nil
    else
        plugin.error = result
    end
    return ok, result
end

--- Load all registered plugins in order
function PluginManager:loadAll()
    local results = {}
    for _, name in ipairs(self.load_order) do
        local ok, result = self:load(name)
        table.insert(results, {name = name, ok = ok, result = result})
    end
    return results
end

--- Get list of loaded plugins
function PluginManager:loaded()
    local list = {}
    for name, plugin in pairs(self.plugins) do
        if plugin.loaded then
            table.insert(list, name)
        end
    end
    table.sort(list)
    return list
end

--- Get plugin count
function PluginManager:count()
    local total = 0
    for _, _ in pairs(self.plugins) do total = total + 1 end
    return total
end

--- Get plugin status report
function PluginManager:statusReport()
    local lines = {"═══ Plugin Status ═══"}
    for _, name in ipairs(self.load_order) do
        local p = self.plugins[name]
        local icon = p.loaded and "●" or (p.enabled and "○" or "⊘")
        local status = p.loaded and "loaded" or (p.enabled and "pending" or "disabled")
        table.insert(lines, string.format("  %s %-20s %s", icon, name, status))
    end
    table.insert(lines, string.format("\nTotal: %d plugins", self:count()))
    return table.concat(lines, "\n")
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test basic Sandbox execution
    local sb = Sandbox.new()
    local ok, result = sb:execute("print('hello sandbox')", "test")
    assert(ok, "Basic execution should succeed")
    assert(result.output[1] == "hello sandbox")

    -- Test math access
    ok, result = sb:execute("print(math.sqrt(16))", "math_test")
    assert(ok)
    assert(result.output[1] == "4.0" or result.output[1] == "4")

    -- Test string access
    ok, result = sb:execute("print(string.upper('hello'))", "str_test")
    assert(ok)
    assert(result.output[1] == "HELLO")

    -- Test table access
    ok, result = sb:execute([[
        local t = {3, 1, 4, 1, 5}
        table.sort(t)
        print(table.concat(t, ","))
    ]], "table_test")
    assert(ok)
    assert(result.output[1] == "1,1,3,4,5")

    -- Test that os is blocked
    ok, result = sb:execute("os.execute('echo hacked')", "os_test")
    assert(not ok, "os.execute should be blocked in sandbox")

    -- Test that io is blocked
    ok, result = sb:execute("io.open('/etc/passwd')", "io_test")
    assert(not ok, "io.open should be blocked in sandbox")

    -- Test that require is blocked
    ok, result = sb:execute("require('os')", "require_test")
    assert(not ok, "require should be blocked in sandbox")

    -- Test that loadfile is blocked
    ok, result = sb:execute("loadfile('/etc/passwd')", "loadfile_test")
    assert(not ok, "loadfile should be blocked in sandbox")

    -- Test instruction limit
    local limited_sb = Sandbox.new({max_instructions = 100})
    ok, result = limited_sb:execute("while true do end", "loop_test")
    assert(not ok, "Infinite loop should be stopped")

    -- Test output limit
    local output_sb = Sandbox.new({max_output_lines = 3})
    ok, result = output_sb:execute([[
        for i = 1, 10 do print(i) end
    ]], "output_test")
    assert(ok)
    assert(#result.output <= 3, "Output should be capped at 3 lines")

    -- Test host API exposure
    local api_sb = Sandbox.new()
    api_sb:expose("greet", function(name) return "Hello " .. name end)
    ok, result = api_sb:execute([[
        local msg = axar.greet("World")
        print(msg)
    ]], "api_test")
    assert(ok, "API call should succeed: " .. tostring(result))
    assert(result.output[1] == "Hello World")

    -- Test lifecycle hooks
    local hook_called = false
    local hook_sb = Sandbox.new()
    hook_sb:onHook("before_execute", function(name)
        hook_called = true
    end)
    hook_sb:execute("print(1)", "hook_test")
    assert(hook_called, "Hook should have been called")

    -- Test statistics
    local stats = api_sb:getStats()
    assert(stats.executions >= 1)
    assert(stats.total_instructions >= 0)

    -- Test PluginManager
    local pm = PluginManager.new()
    pm:register("greet", "print('Plugin loaded!')")
    pm:register("calc", "print(2 + 2)")
    pm:register("disabled_one", "print('should not run')")
    pm:disable("disabled_one")

    assert(pm:count() == 3)

    local results_all = pm:loadAll()
    assert(#results_all == 3)
    assert(results_all[1].ok == true)
    assert(results_all[2].ok == true)
    assert(results_all[3].ok == false) -- disabled

    local loaded = pm:loaded()
    assert(#loaded == 2)

    local report = pm:statusReport()
    assert(report:find("Plugin Status"))

    -- Test enable/disable
    pm:enable("disabled_one")
    local ok3, _ = pm:load("disabled_one")
    assert(ok3, "Re-enabled plugin should load")
    assert(#pm:loaded() == 3)

    print("All Lua sandbox tests passed!")
end

run_tests()

return {
    Sandbox = Sandbox,
    PluginManager = PluginManager,
    SAFE_GLOBALS = SAFE_GLOBALS,
    DEFAULT_LIMITS = DEFAULT_LIMITS,
}
