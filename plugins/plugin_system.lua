-- ============================================================================
-- AXAR Lua Plugin System — Extensible plugin framework
-- From CompleteStack.md: "Lua for lightweight scripting and plugin engine"
-- the character of your code. the character of you.
-- ============================================================================

local PluginSystem = {}
PluginSystem.__index = PluginSystem

-- ============================================================================
-- Plugin Registry
-- ============================================================================

--- Plugin metadata structure
---@class PluginMeta
---@field name string Plugin unique name
---@field version string Semantic version
---@field author string Plugin author
---@field description string Short description
---@field api_version string Required AXAR API version
---@field hooks table List of hooks this plugin registers
---@field permissions table Required permissions

--- Plugin lifecycle states
local PluginState = {
    UNLOADED = "unloaded",
    LOADING = "loading",
    ACTIVE = "active",
    ERROR = "error",
    DISABLED = "disabled",
    UNINSTALLING = "uninstalling",
}

--- Create a new plugin system
function PluginSystem.new(config)
    local self = setmetatable({}, PluginSystem)
    self.plugins = {}           -- name -> plugin instance
    self.hooks = {}             -- hook_name -> {plugin_name -> callback}
    self.config = config or {}
    self.plugin_dir = config and config.plugin_dir or "~/.axar/plugins"
    self.sandbox_enabled = config and config.sandbox ~= false
    self.max_memory_kb = config and config.max_memory_kb or 65536
    self.max_exec_ms = config and config.max_exec_ms or 5000
    self.api_version = "1.0.0"
    self.log_entries = {}
    self.event_queue = {}
    return self
end

--- Register a plugin
function PluginSystem:register(plugin_meta, plugin_module)
    if not plugin_meta or not plugin_meta.name then
        return false, "Plugin metadata missing name"
    end

    if self.plugins[plugin_meta.name] then
        return false, "Plugin already registered: " .. plugin_meta.name
    end

    -- Validate API version compatibility
    if plugin_meta.api_version and plugin_meta.api_version ~= self.api_version then
        self:_log("warn", "Plugin " .. plugin_meta.name ..
            " requires API " .. plugin_meta.api_version ..
            " but system is " .. self.api_version)
    end

    local plugin = {
        meta = plugin_meta,
        module = plugin_module,
        state = PluginState.UNLOADED,
        load_time = nil,
        error_msg = nil,
        call_count = 0,
        total_exec_ms = 0,
    }

    self.plugins[plugin_meta.name] = plugin
    self:_log("info", "Registered plugin: " .. plugin_meta.name .. " v" .. (plugin_meta.version or "?"))
    return true, nil
end

--- Load and activate a plugin
function PluginSystem:load(name)
    local plugin = self.plugins[name]
    if not plugin then
        return false, "Plugin not found: " .. name
    end

    if plugin.state == PluginState.ACTIVE then
        return true, nil  -- Already loaded
    end

    plugin.state = PluginState.LOADING

    -- Call plugin's init function if it exists
    if plugin.module and plugin.module.init then
        local ok, err = pcall(plugin.module.init, self:_create_api(name))
        if not ok then
            plugin.state = PluginState.ERROR
            plugin.error_msg = tostring(err)
            self:_log("error", "Failed to init plugin " .. name .. ": " .. tostring(err))
            return false, err
        end
    end

    -- Register plugin hooks
    if plugin.meta.hooks then
        for _, hook_name in ipairs(plugin.meta.hooks) do
            if plugin.module[hook_name] then
                self:_register_hook(hook_name, name, plugin.module[hook_name])
            end
        end
    end

    plugin.state = PluginState.ACTIVE
    plugin.load_time = os.time()
    self:_log("info", "Loaded plugin: " .. name)
    return true, nil
end

--- Unload a plugin
function PluginSystem:unload(name)
    local plugin = self.plugins[name]
    if not plugin then
        return false, "Plugin not found: " .. name
    end

    -- Call plugin's cleanup function
    if plugin.module and plugin.module.cleanup then
        pcall(plugin.module.cleanup)
    end

    -- Remove hooks
    for hook_name, callbacks in pairs(self.hooks) do
        callbacks[name] = nil
    end

    plugin.state = PluginState.UNLOADED
    self:_log("info", "Unloaded plugin: " .. name)
    return true, nil
end

--- Fire a hook, calling all registered plugin callbacks
function PluginSystem:fire_hook(hook_name, ...)
    local callbacks = self.hooks[hook_name]
    if not callbacks then return {} end

    local results = {}
    for plugin_name, callback in pairs(callbacks) do
        local plugin = self.plugins[plugin_name]
        if plugin and plugin.state == PluginState.ACTIVE then
            local start_time = os.clock()
            local ok, result = pcall(callback, ...)
            local elapsed_ms = (os.clock() - start_time) * 1000

            plugin.call_count = plugin.call_count + 1
            plugin.total_exec_ms = plugin.total_exec_ms + elapsed_ms

            if ok then
                results[plugin_name] = result
            else
                self:_log("error", "Hook " .. hook_name .. " failed in " ..
                    plugin_name .. ": " .. tostring(result))
                plugin.error_msg = tostring(result)
            end
        end
    end
    return results
end

--- Get status of all plugins
function PluginSystem:status()
    local statuses = {}
    for name, plugin in pairs(self.plugins) do
        table.insert(statuses, {
            name = name,
            version = plugin.meta.version,
            state = plugin.state,
            error = plugin.error_msg,
            call_count = plugin.call_count,
            total_exec_ms = math.floor(plugin.total_exec_ms),
            load_time = plugin.load_time,
        })
    end
    table.sort(statuses, function(a, b) return a.name < b.name end)
    return statuses
end

--- Count active plugins
function PluginSystem:active_count()
    local count = 0
    for _, plugin in pairs(self.plugins) do
        if plugin.state == PluginState.ACTIVE then
            count = count + 1
        end
    end
    return count
end

-- ============================================================================
-- Internal methods
-- ============================================================================

function PluginSystem:_register_hook(hook_name, plugin_name, callback)
    if not self.hooks[hook_name] then
        self.hooks[hook_name] = {}
    end
    self.hooks[hook_name][plugin_name] = callback
end

function PluginSystem:_create_api(plugin_name)
    local api = {}

    api.log = function(level, message)
        self:_log(level, "[" .. plugin_name .. "] " .. message)
    end

    api.get_config = function(key)
        return self.config[key]
    end

    api.emit_event = function(event_type, data)
        table.insert(self.event_queue, {
            plugin = plugin_name,
            type = event_type,
            data = data,
            timestamp = os.time(),
        })
    end

    api.version = self.api_version

    return api
end

function PluginSystem:_log(level, message)
    table.insert(self.log_entries, {
        level = level,
        message = message,
        timestamp = os.time(),
    })
end

-- ============================================================================
-- Drawing API — TUI extension framework for plugins
-- ============================================================================

local DrawingAPI = {}
DrawingAPI.__index = DrawingAPI

--- Color definitions (matching Rust theme)
DrawingAPI.Colors = {
    brand_primary = {0, 255, 163},    -- #00FFA3
    brand_secondary = {0, 200, 255},  -- #00C8FF
    bg_primary = {13, 17, 23},
    bg_secondary = {22, 27, 34},
    text_primary = {230, 237, 243},
    text_secondary = {125, 133, 144},
    status_online = {0, 255, 163},
    status_warning = {255, 166, 0},
    status_error = {255, 85, 85},
    status_info = {0, 200, 255},
}

--- Language colors (matching Rust theme palette)
DrawingAPI.LanguageColors = {
    Rust = {206, 66, 43},
    Python = {75, 139, 190},
    JavaScript = {247, 223, 30},
    TypeScript = {49, 120, 198},
    Go = {0, 173, 216},
    Java = {231, 111, 0},
    Ruby = {204, 52, 45},
    PHP = {136, 146, 191},
    Swift = {250, 115, 67},
    Kotlin = {127, 82, 255},
    Zig = {247, 164, 29},
    Lua = {0, 0, 128},
    Dart = {84, 197, 248},
    SQL = {227, 140, 0},
    Shell = {78, 170, 37},
    Elixir = {110, 74, 126},
    Haskell = {93, 79, 133},
}

function DrawingAPI.new()
    local self = setmetatable({}, DrawingAPI)
    self.buffer = {}
    self.width = 80
    self.height = 24
    return self
end

--- Draw a box with borders
function DrawingAPI:draw_box(x, y, w, h, title, border_style)
    border_style = border_style or "rounded"
    local chars = DrawingAPI._border_chars(border_style)

    -- Top border
    local top = chars.tl .. string.rep(chars.h, w - 2) .. chars.tr
    table.insert(self.buffer, {x = x, y = y, text = top})

    -- Title
    if title then
        local title_str = " " .. title .. " "
        local title_x = x + math.floor((w - #title_str) / 2)
        table.insert(self.buffer, {x = title_x, y = y, text = title_str})
    end

    -- Sides
    for row = 1, h - 2 do
        table.insert(self.buffer, {x = x, y = y + row, text = chars.v})
        table.insert(self.buffer, {x = x + w - 1, y = y + row, text = chars.v})
    end

    -- Bottom border
    local bottom = chars.bl .. string.rep(chars.h, w - 2) .. chars.br
    table.insert(self.buffer, {x = x, y = y + h - 1, text = bottom})
end

--- Draw a horizontal bar chart
function DrawingAPI:draw_bar(x, y, width, value, max_value, color)
    if max_value <= 0 then return end
    local fill_width = math.floor((value / max_value) * (width - 2))
    fill_width = math.max(0, math.min(fill_width, width - 2))

    local bar = "[" .. string.rep("█", fill_width) ..
        string.rep("░", width - 2 - fill_width) .. "]"
    table.insert(self.buffer, {x = x, y = y, text = bar, color = color})
end

--- Draw a sparkline using Braille patterns
function DrawingAPI:draw_sparkline(x, y, values, width)
    if #values == 0 then return end

    local max_val = 0
    for _, v in ipairs(values) do
        if v > max_val then max_val = v end
    end
    if max_val == 0 then max_val = 1 end

    local braille_base = 0x2800
    local sparkline = ""
    local step = math.max(1, math.ceil(#values / width))

    for i = 1, width do
        local idx = (i - 1) * step + 1
        if idx > #values then break end
        local v = values[idx]
        local normalized = math.floor((v / max_val) * 7)
        -- Map to braille dot patterns (simplified)
        local dots = {0x01, 0x02, 0x04, 0x40, 0x08, 0x10, 0x20, 0x80}
        local pattern = braille_base
        for d = 1, math.min(normalized + 1, 8) do
            pattern = pattern + dots[d]
        end
        -- Use UTF-8 encoding for braille
        sparkline = sparkline .. "▁"  -- Simplified to block chars
    end

    table.insert(self.buffer, {x = x, y = y, text = sparkline})
end

--- Draw text with color
function DrawingAPI:draw_text(x, y, text, color)
    table.insert(self.buffer, {x = x, y = y, text = text, color = color})
end

--- Draw a progress bar with percentage
function DrawingAPI:draw_progress(x, y, width, percent, label)
    local fill = math.floor(percent / 100 * (width - 7))
    fill = math.max(0, math.min(fill, width - 7))
    local pct_str = string.format("%3d%%", math.floor(percent))
    local bar = string.rep("█", fill) .. string.rep("░", width - 7 - fill)
    local text = bar .. " " .. pct_str
    if label then
        text = label .. " " .. text
    end
    table.insert(self.buffer, {x = x, y = y, text = text})
end

--- Clear the drawing buffer
function DrawingAPI:clear()
    self.buffer = {}
end

--- Get border characters for a style
function DrawingAPI._border_chars(style)
    if style == "rounded" then
        return {tl = "╭", tr = "╮", bl = "╰", br = "╯", h = "─", v = "│"}
    elseif style == "double" then
        return {tl = "╔", tr = "╗", bl = "╚", br = "╝", h = "═", v = "║"}
    elseif style == "heavy" then
        return {tl = "┏", tr = "┓", bl = "┗", br = "┛", h = "━", v = "┃"}
    else -- single
        return {tl = "┌", tr = "┐", bl = "└", br = "┘", h = "─", v = "│"}
    end
end

-- ============================================================================
-- Data Formatting Utilities
-- ============================================================================

local Format = {}

--- Format bytes into human-readable string
function Format.bytes(n)
    if n < 1024 then return string.format("%d B", n) end
    if n < 1024 * 1024 then return string.format("%.1f KB", n / 1024) end
    if n < 1024 * 1024 * 1024 then return string.format("%.1f MB", n / (1024 * 1024)) end
    return string.format("%.1f GB", n / (1024 * 1024 * 1024))
end

--- Format duration in seconds to human-readable
function Format.duration(seconds)
    if seconds < 60 then return string.format("%.1fs", seconds) end
    if seconds < 3600 then
        return string.format("%dm %ds", math.floor(seconds / 60), seconds % 60)
    end
    return string.format("%dh %dm", math.floor(seconds / 3600),
        math.floor((seconds % 3600) / 60))
end

--- Format number with thousands separators
function Format.number(n)
    local formatted = tostring(math.floor(n))
    local k
    while true do
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1,%2')
        if k == 0 then break end
    end
    return formatted
end

--- Format percentage
function Format.percent(value, decimals)
    decimals = decimals or 1
    return string.format("%." .. decimals .. "f%%", value)
end

--- Truncate string to max length with ellipsis
function Format.truncate(str, max_len)
    if #str <= max_len then return str end
    return string.sub(str, 1, max_len - 3) .. "..."
end

--- Pad string to fixed width
function Format.pad_right(str, width)
    if #str >= width then return string.sub(str, 1, width) end
    return str .. string.rep(" ", width - #str)
end

function Format.pad_left(str, width)
    if #str >= width then return string.sub(str, 1, width) end
    return string.rep(" ", width - #str) .. str
end

--- Format relative time
function Format.relative_time(timestamp)
    local diff = os.time() - timestamp
    if diff < 60 then return "just now" end
    if diff < 3600 then return math.floor(diff / 60) .. "m ago" end
    if diff < 86400 then return math.floor(diff / 3600) .. "h ago" end
    if diff < 604800 then return math.floor(diff / 86400) .. "d ago" end
    if diff < 2592000 then return math.floor(diff / 604800) .. "w ago" end
    return math.floor(diff / 2592000) .. "mo ago"
end

-- ============================================================================
-- Table Renderer — Format data as terminal tables
-- ============================================================================

local TableRenderer = {}
TableRenderer.__index = TableRenderer

function TableRenderer.new(columns)
    local self = setmetatable({}, TableRenderer)
    self.columns = columns  -- {name, width, align}
    self.rows = {}
    self.border_style = "rounded"
    return self
end

function TableRenderer:add_row(data)
    table.insert(self.rows, data)
end

function TableRenderer:render()
    local chars = DrawingAPI._border_chars(self.border_style)
    local lines = {}

    -- Calculate column widths
    local widths = {}
    for i, col in ipairs(self.columns) do
        widths[i] = col.width or #col.name + 2
    end

    -- Top border
    local top_parts = {}
    for i, w in ipairs(widths) do
        table.insert(top_parts, string.rep(chars.h, w + 2))
    end
    table.insert(lines, chars.tl .. table.concat(top_parts, "┬") .. chars.tr)

    -- Header row
    local header_parts = {}
    for i, col in ipairs(self.columns) do
        local name = Format.pad_right(col.name, widths[i])
        table.insert(header_parts, " " .. name .. " ")
    end
    table.insert(lines, chars.v .. table.concat(header_parts, chars.v) .. chars.v)

    -- Header separator
    local sep_parts = {}
    for i, w in ipairs(widths) do
        table.insert(sep_parts, string.rep(chars.h, w + 2))
    end
    table.insert(lines, "├" .. table.concat(sep_parts, "┼") .. "┤")

    -- Data rows
    for _, row in ipairs(self.rows) do
        local row_parts = {}
        for i, col in ipairs(self.columns) do
            local value = tostring(row[i] or "")
            if col.align == "right" then
                value = Format.pad_left(value, widths[i])
            else
                value = Format.pad_right(value, widths[i])
            end
            table.insert(row_parts, " " .. value .. " ")
        end
        table.insert(lines, chars.v .. table.concat(row_parts, chars.v) .. chars.v)
    end

    -- Bottom border
    local bot_parts = {}
    for i, w in ipairs(widths) do
        table.insert(bot_parts, string.rep(chars.h, w + 2))
    end
    table.insert(lines, chars.bl .. table.concat(bot_parts, "┴") .. chars.br)

    return table.concat(lines, "\n")
end

-- ============================================================================
-- Hook Definitions — Available hooks that plugins can register
-- ============================================================================

local HookDefinitions = {
    -- Lifecycle hooks
    on_startup = {
        description = "Called when AXAR starts up",
        args = {"config"},
    },
    on_shutdown = {
        description = "Called when AXAR is shutting down",
        args = {},
    },

    -- Scan hooks
    on_scan_start = {
        description = "Called before a filesystem scan begins",
        args = {"scan_config"},
    },
    on_project_found = {
        description = "Called when a project is discovered",
        args = {"project_data"},
    },
    on_scan_complete = {
        description = "Called when scan finishes",
        args = {"scan_result"},
    },

    -- Backup hooks
    on_backup_start = {
        description = "Called before backup begins",
        args = {"backup_config"},
    },
    on_backup_complete = {
        description = "Called when backup finishes",
        args = {"backup_summary"},
    },

    -- Health hooks
    on_health_calculated = {
        description = "Called after health score is computed",
        args = {"project_name", "health_score", "components"},
    },

    -- UI hooks
    on_render_dashboard = {
        description = "Called to add custom dashboard widgets",
        args = {"drawing_api"},
    },
    on_render_project = {
        description = "Called to add custom project view widgets",
        args = {"project_data", "drawing_api"},
    },

    -- Export hooks
    on_card_export = {
        description = "Called when developer card is exported",
        args = {"card_data", "format"},
    },

    -- Runtime hooks
    on_runtime_detected = {
        description = "Called when a runtime/SDK is detected",
        args = {"runtime_info"},
    },
    on_version_check = {
        description = "Called when runtime version is checked",
        args = {"tool_name", "current_version", "latest_version"},
    },
}

-- ============================================================================
-- Built-in Plugin: Language Stats Widget
-- ============================================================================

local LanguageStatsPlugin = {}

function LanguageStatsPlugin.init(api)
    api.log("info", "Language stats widget initialized")
end

function LanguageStatsPlugin.on_render_dashboard(drawing_api)
    local sample_data = {
        {name = "Rust", lines = 5000, color = DrawingAPI.LanguageColors.Rust},
        {name = "Python", lines = 3000, color = DrawingAPI.LanguageColors.Python},
        {name = "Go", lines = 2000, color = DrawingAPI.LanguageColors.Go},
        {name = "Zig", lines = 1500, color = DrawingAPI.LanguageColors.Zig},
        {name = "Lua", lines = 1000, color = DrawingAPI.LanguageColors.Lua},
    }

    local total = 0
    for _, lang in ipairs(sample_data) do total = total + lang.lines end

    drawing_api:draw_box(0, 0, 40, #sample_data + 4, "Language Distribution", "rounded")

    for i, lang in ipairs(sample_data) do
        local pct = (lang.lines / total) * 100
        local label = Format.pad_right(lang.name, 12) .. Format.pad_left(Format.number(lang.lines), 8)
        drawing_api:draw_text(2, i + 1, label)
        drawing_api:draw_bar(22, i + 1, 16, pct, 100, lang.color)
    end

    return true
end

function LanguageStatsPlugin.cleanup()
    -- Nothing to clean up
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test PluginSystem
    local ps = PluginSystem.new({plugin_dir = "/tmp/plugins"})
    assert(ps.api_version == "1.0.0")

    -- Test register
    local meta = {
        name = "test_plugin",
        version = "1.0.0",
        author = "Test",
        description = "A test plugin",
        hooks = {"on_startup"},
    }
    local test_mod = {
        init = function(api) api.log("info", "Test init") end,
        on_startup = function(config) return "started" end,
    }
    local ok, err = ps:register(meta, test_mod)
    assert(ok, "Registration failed: " .. tostring(err))

    -- Test load
    ok, err = ps:load("test_plugin")
    assert(ok, "Load failed: " .. tostring(err))
    assert(ps:active_count() == 1)

    -- Test fire hook
    local results = ps:fire_hook("on_startup", {})
    assert(results["test_plugin"] == "started")

    -- Test status
    local statuses = ps:status()
    assert(#statuses == 1)
    assert(statuses[1].name == "test_plugin")
    assert(statuses[1].state == PluginState.ACTIVE)

    -- Test unload
    ok, err = ps:unload("test_plugin")
    assert(ok)
    assert(ps:active_count() == 0)

    -- Test Format utilities
    assert(Format.bytes(1024) == "1.0 KB")
    assert(Format.bytes(1024 * 1024 * 5) == "5.0 MB")
    assert(Format.duration(90) == "1m 30s")
    assert(Format.percent(75.5) == "75.5%")
    assert(Format.truncate("hello world", 8) == "hello...")
    assert(Format.pad_right("hi", 5) == "hi   ")
    assert(Format.pad_left("42", 5) == "   42")
    assert(Format.number(1234567) == "1,234,567")

    -- Test DrawingAPI
    local draw = DrawingAPI.new()
    draw:draw_box(0, 0, 20, 5, "Test Box", "rounded")
    draw:draw_bar(1, 2, 18, 75, 100)
    draw:draw_text(1, 3, "Hello", {255, 0, 0})
    draw:draw_progress(0, 4, 20, 50, "CPU")
    assert(#draw.buffer > 0)
    draw:clear()
    assert(#draw.buffer == 0)

    -- Test TableRenderer
    local tbl = TableRenderer.new({
        {name = "Name", width = 15},
        {name = "Lines", width = 8, align = "right"},
        {name = "Status", width = 10},
    })
    tbl:add_row({"my-project", "12345", "active"})
    tbl:add_row({"other-proj", "5678", "dormant"})
    local rendered = tbl:render()
    assert(#rendered > 0)
    assert(rendered:find("my%-project"))
    assert(rendered:find("12345"))

    -- Test LanguageStatsPlugin
    local draw2 = DrawingAPI.new()
    LanguageStatsPlugin.on_render_dashboard(draw2)
    assert(#draw2.buffer > 0)

    print("All Lua plugin system tests passed!")
end

-- Run tests if executed directly
run_tests()

-- Export modules
return {
    PluginSystem = PluginSystem,
    DrawingAPI = DrawingAPI,
    Format = Format,
    TableRenderer = TableRenderer,
    HookDefinitions = HookDefinitions,
    LanguageStatsPlugin = LanguageStatsPlugin,
    PluginState = PluginState,
}
