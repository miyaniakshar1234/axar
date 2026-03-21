-- ============================================================================
-- AXAR Lua Configuration Manager — Type-safe config with validation
-- From CompleteStack.md: "Lua for configuration and scripting"
-- the character of your code. the character of you.
-- ============================================================================

local ConfigManager = {}
ConfigManager.__index = ConfigManager

-- ============================================================================
-- Configuration Schema Definition
-- ============================================================================

--- Configuration value types
local ConfigType = {
    STRING = "string",
    INTEGER = "integer",
    FLOAT = "float",
    BOOLEAN = "boolean",
    TABLE = "table",
    ARRAY = "array",
    PATH = "path",
    DURATION = "duration",
    COLOR = "color",
    ENUM = "enum",
}

--- Schema definition for a config key
---@class ConfigSchema
---@field type string ConfigType
---@field default any Default value
---@field description string Human-readable description
---@field required boolean Whether the key is required
---@field min number Minimum value (for numeric types)
---@field max number Maximum value (for numeric types)
---@field pattern string Regex pattern for validation (strings)
---@field choices table Allowed values (for enum type)
---@field deprecated boolean Whether this config is deprecated
---@field deprecated_msg string Deprecation message

--- Default AXAR configuration schema
local DEFAULT_SCHEMA = {
    -- Scanning Configuration
    ["scan.max_depth"] = {
        type = ConfigType.INTEGER, default = 5,
        description = "Maximum directory depth to scan",
        min = 1, max = 50,
    },
    ["scan.workers"] = {
        type = ConfigType.INTEGER, default = 4,
        description = "Number of parallel scan workers",
        min = 1, max = 32,
    },
    ["scan.follow_symlinks"] = {
        type = ConfigType.BOOLEAN, default = false,
        description = "Whether to follow symbolic links",
    },
    ["scan.include_hidden"] = {
        type = ConfigType.BOOLEAN, default = false,
        description = "Whether to scan hidden directories",
    },
    ["scan.auto_rescan_minutes"] = {
        type = ConfigType.INTEGER, default = 0,
        description = "Auto-rescan interval in minutes (0 = disabled)",
        min = 0, max = 1440,
    },

    -- Backup Configuration
    ["backup.default_destination"] = {
        type = ConfigType.PATH, default = "",
        description = "Default backup destination path",
    },
    ["backup.compression"] = {
        type = ConfigType.ENUM, default = "none",
        description = "Backup compression algorithm",
        choices = {"none", "zstd", "gzip", "lz4"},
    },
    ["backup.max_file_size_mb"] = {
        type = ConfigType.INTEGER, default = 100,
        description = "Max file size to backup in megabytes",
        min = 1, max = 10240,
    },
    ["backup.exclude_patterns"] = {
        type = ConfigType.ARRAY, default = {},
        description = "Glob patterns for files to exclude from backup",
    },
    ["backup.verify_checksum"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Verify file checksums after backup",
    },
    ["backup.incremental"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Enable incremental backups",
    },

    -- UI Configuration
    ["ui.theme"] = {
        type = ConfigType.ENUM, default = "dark",
        description = "Color theme for the TUI",
        choices = {"dark", "light", "monokai", "dracula", "solarized", "gruvbox"},
    },
    ["ui.show_borders"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Show box borders in TUI",
    },
    ["ui.animation_speed"] = {
        type = ConfigType.ENUM, default = "normal",
        description = "Animation speed setting",
        choices = {"off", "slow", "normal", "fast"},
    },
    ["ui.unicode_level"] = {
        type = ConfigType.ENUM, default = "full",
        description = "Unicode support level",
        choices = {"ascii", "basic", "full"},
    },
    ["ui.braille_charts"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Use Braille characters for charts",
    },
    ["ui.compact_mode"] = {
        type = ConfigType.BOOLEAN, default = false,
        description = "Use compact layout for smaller terminals",
    },

    -- Telemetry Configuration
    ["telemetry.enabled"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Enable telemetry collection",
    },
    ["telemetry.port"] = {
        type = ConfigType.INTEGER, default = 7331,
        description = "Telemetry server port",
        min = 1024, max = 65535,
    },
    ["telemetry.host"] = {
        type = ConfigType.STRING, default = "127.0.0.1",
        description = "Telemetry server bind address",
    },
    ["telemetry.flush_seconds"] = {
        type = ConfigType.INTEGER, default = 30,
        description = "Telemetry flush interval in seconds",
        min = 5, max = 300,
    },

    -- Security Configuration
    ["security.scan_secrets"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Scan for exposed secrets/credentials",
    },
    ["security.warn_env_files"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Warn about unprotected .env files",
    },
    ["security.audit_log"] = {
        type = ConfigType.BOOLEAN, default = false,
        description = "Enable audit logging for all operations",
    },

    -- Cache Configuration
    ["cache.ttl_seconds"] = {
        type = ConfigType.INTEGER, default = 3600,
        description = "Default cache TTL in seconds",
        min = 60, max = 86400,
    },
    ["cache.max_size_mb"] = {
        type = ConfigType.INTEGER, default = 256,
        description = "Maximum cache size in megabytes",
        min = 16, max = 4096,
    },

    -- Export Configuration
    ["export.default_format"] = {
        type = ConfigType.ENUM, default = "json",
        description = "Default export file format",
        choices = {"json", "yaml", "toml", "csv", "html", "pdf", "svg"},
    },
    ["export.include_metadata"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Include metadata in exports",
    },

    -- Database Configuration
    ["db.path"] = {
        type = ConfigType.PATH, default = "~/.axar/axar.db",
        description = "SQLite database file path",
    },
    ["db.wal_mode"] = {
        type = ConfigType.BOOLEAN, default = true,
        description = "Use WAL journal mode for SQLite",
    },
    ["db.cache_size_mb"] = {
        type = ConfigType.INTEGER, default = 64,
        description = "SQLite page cache size in megabytes",
        min = 4, max = 1024,
    },
}

-- ============================================================================
-- Config Manager
-- ============================================================================

function ConfigManager.new(schema)
    local self = setmetatable({}, ConfigManager)
    self.schema = schema or DEFAULT_SCHEMA
    self.values = {}
    self.overrides = {}  -- CLI flag overrides
    self.env_prefix = "AXAR_"
    self.listeners = {}  -- key -> {callback}
    self.validation_errors = {}
    self._dirty = false

    -- Initialize with defaults
    for key, def in pairs(self.schema) do
        self.values[key] = def.default
    end

    return self
end

--- Get a configuration value
function ConfigManager:get(key)
    -- Priority: cli override > env > config file > default
    if self.overrides[key] ~= nil then
        return self.overrides[key]
    end

    -- Check environment variable
    local env_key = self.env_prefix .. key:upper():gsub("%.", "_")
    local env_val = os.getenv(env_key)
    if env_val then
        local def = self.schema[key]
        if def then
            return self:_coerce(env_val, def.type)
        end
    end

    return self.values[key]
end

--- Set a configuration value with validation
function ConfigManager:set(key, value)
    local def = self.schema[key]
    if not def then
        return false, "Unknown configuration key: " .. key
    end

    -- Deprecation warning
    if def.deprecated then
        local msg = def.deprecated_msg or ("Config key '" .. key .. "' is deprecated")
        table.insert(self.validation_errors, {key = key, message = msg, level = "warning"})
    end

    -- Type validation
    local ok, err = self:_validate(key, value, def)
    if not ok then
        return false, err
    end

    local old_value = self.values[key]
    self.values[key] = value
    self._dirty = true

    -- Notify listeners
    if self.listeners[key] then
        for _, callback in ipairs(self.listeners[key]) do
            callback(key, value, old_value)
        end
    end

    return true, nil
end

--- Set a CLI override (highest priority)
function ConfigManager:set_override(key, value)
    self.overrides[key] = value
end

--- Register a change listener for a config key
function ConfigManager:on_change(key, callback)
    if not self.listeners[key] then
        self.listeners[key] = {}
    end
    table.insert(self.listeners[key], callback)
end

--- Get all config values as a flat table
function ConfigManager:all()
    local result = {}
    for key, _ in pairs(self.schema) do
        result[key] = self:get(key)
    end
    return result
end

--- Get all config values in a category
function ConfigManager:category(prefix)
    local result = {}
    for key, _ in pairs(self.schema) do
        if key:sub(1, #prefix + 1) == prefix .. "." then
            local sub_key = key:sub(#prefix + 2)
            result[sub_key] = self:get(key)
        end
    end
    return result
end

--- List all available config keys with descriptions
function ConfigManager:list_keys()
    local keys = {}
    for key, def in pairs(self.schema) do
        table.insert(keys, {
            key = key,
            type = def.type,
            default = def.default,
            description = def.description,
            required = def.required or false,
            deprecated = def.deprecated or false,
        })
    end
    table.sort(keys, function(a, b) return a.key < b.key end)
    return keys
end

--- Validate all current values
function ConfigManager:validate_all()
    local errors = {}
    for key, def in pairs(self.schema) do
        local value = self.values[key]
        if def.required and value == nil then
            table.insert(errors, {key = key, message = "Required config key missing"})
        elseif value ~= nil then
            local ok, err = self:_validate(key, value, def)
            if not ok then
                table.insert(errors, {key = key, message = err})
            end
        end
    end
    return errors
end

--- Reset a single key to default
function ConfigManager:reset(key)
    local def = self.schema[key]
    if def then
        self.values[key] = def.default
        self.overrides[key] = nil
        self._dirty = true
        return true
    end
    return false
end

--- Reset all values to defaults
function ConfigManager:reset_all()
    for key, def in pairs(self.schema) do
        self.values[key] = def.default
    end
    self.overrides = {}
    self._dirty = true
end

--- Check if config has been modified
function ConfigManager:is_dirty()
    return self._dirty
end

--- Mark config as saved
function ConfigManager:mark_clean()
    self._dirty = false
end

-- ============================================================================
-- Serialization
-- ============================================================================

--- Serialize config to a flat key-value format
function ConfigManager:serialize()
    local lines = {}
    table.insert(lines, "# AXAR Configuration")
    table.insert(lines, "# Generated at: " .. os.date("%Y-%m-%d %H:%M:%S"))
    table.insert(lines, "")

    local current_section = ""
    local sorted_keys = {}
    for key, _ in pairs(self.schema) do
        table.insert(sorted_keys, key)
    end
    table.sort(sorted_keys)

    for _, key in ipairs(sorted_keys) do
        local section = key:match("^([^%.]+)")
        if section ~= current_section then
            if current_section ~= "" then
                table.insert(lines, "")
            end
            table.insert(lines, "# " .. section:upper())
            current_section = section
        end

        local def = self.schema[key]
        local value = self.values[key]

        -- Add description as comment
        if def.description then
            table.insert(lines, "# " .. def.description)
        end

        -- Format value
        if type(value) == "boolean" then
            table.insert(lines, key .. " = " .. tostring(value))
        elseif type(value) == "table" then
            table.insert(lines, key .. " = [" .. table.concat(value, ", ") .. "]")
        else
            table.insert(lines, key .. " = " .. tostring(value))
        end
    end

    return table.concat(lines, "\n")
end

--- Deserialize config from key-value lines
function ConfigManager:deserialize(text)
    local count = 0
    for line in text:gmatch("[^\r\n]+") do
        line = line:match("^%s*(.-)%s*$")  -- trim
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local key, value = line:match("^([%w%.]+)%s*=%s*(.+)$")
            if key and value and self.schema[key] then
                local def = self.schema[key]
                local coerced = self:_coerce(value, def.type)
                if coerced ~= nil then
                    self.values[key] = coerced
                    count = count + 1
                end
            end
        end
    end
    return count
end

-- ============================================================================
-- Internal validation
-- ============================================================================

function ConfigManager:_validate(key, value, def)
    -- Type check
    local expected_lua_type = ({
        [ConfigType.STRING] = "string",
        [ConfigType.INTEGER] = "number",
        [ConfigType.FLOAT] = "number",
        [ConfigType.BOOLEAN] = "boolean",
        [ConfigType.TABLE] = "table",
        [ConfigType.ARRAY] = "table",
        [ConfigType.PATH] = "string",
        [ConfigType.DURATION] = "string",
        [ConfigType.COLOR] = "string",
        [ConfigType.ENUM] = "string",
    })[def.type]

    if expected_lua_type and type(value) ~= expected_lua_type then
        return false, string.format("Expected %s for '%s', got %s", expected_lua_type, key, type(value))
    end

    -- Range check for numbers
    if def.min and type(value) == "number" and value < def.min then
        return false, string.format("Value %d for '%s' is below minimum %d", value, key, def.min)
    end
    if def.max and type(value) == "number" and value > def.max then
        return false, string.format("Value %d for '%s' exceeds maximum %d", value, key, def.max)
    end

    -- Enum check
    if def.type == ConfigType.ENUM and def.choices then
        local found = false
        for _, choice in ipairs(def.choices) do
            if value == choice then found = true; break end
        end
        if not found then
            return false, string.format("Invalid value '%s' for '%s'. Allowed: %s",
                value, key, table.concat(def.choices, ", "))
        end
    end

    -- Pattern check
    if def.pattern and type(value) == "string" then
        if not value:match(def.pattern) then
            return false, string.format("Value '%s' for '%s' doesn't match pattern", value, key)
        end
    end

    return true, nil
end

function ConfigManager:_coerce(str_value, value_type)
    if value_type == ConfigType.BOOLEAN then
        return str_value == "true" or str_value == "1" or str_value == "yes"
    elseif value_type == ConfigType.INTEGER then
        return tonumber(str_value)
    elseif value_type == ConfigType.FLOAT then
        return tonumber(str_value)
    elseif value_type == ConfigType.ARRAY then
        -- Parse "[a, b, c]" format
        local inner = str_value:match("^%[(.-)%]$")
        if inner then
            local items = {}
            for item in inner:gmatch("[^,]+") do
                table.insert(items, item:match("^%s*(.-)%s*$"))
            end
            return items
        end
        return {str_value}
    else
        return str_value
    end
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    local cm = ConfigManager.new()

    -- Test defaults
    assert(cm:get("scan.max_depth") == 5, "Default scan depth should be 5")
    assert(cm:get("ui.theme") == "dark", "Default theme should be dark")
    assert(cm:get("backup.verify_checksum") == true, "Default checksum should be true")
    assert(cm:get("telemetry.port") == 7331, "Default port should be 7331")

    -- Test set with validation
    local ok, err = cm:set("scan.max_depth", 10)
    assert(ok, "Setting valid depth should succeed: " .. tostring(err))
    assert(cm:get("scan.max_depth") == 10)

    -- Test range validation
    ok, err = cm:set("scan.max_depth", 100)
    assert(not ok, "Setting depth > 50 should fail")
    ok, err = cm:set("scan.max_depth", 0)
    assert(not ok, "Setting depth < 1 should fail")

    -- Test enum validation
    ok, err = cm:set("ui.theme", "monokai")
    assert(ok, "Setting valid theme should succeed")
    ok, err = cm:set("ui.theme", "invalid_theme")
    assert(not ok, "Setting invalid theme should fail")

    -- Test boolean
    ok, err = cm:set("scan.follow_symlinks", true)
    assert(ok)
    assert(cm:get("scan.follow_symlinks") == true)

    -- Test override priority
    cm:set("telemetry.port", 8080)
    cm:set_override("telemetry.port", 9090)
    assert(cm:get("telemetry.port") == 9090, "Override should take priority")

    -- Test category
    local scan_config = cm:category("scan")
    assert(scan_config["max_depth"] ~= nil)
    assert(scan_config["workers"] ~= nil)

    -- Test validate_all
    local errors = cm:validate_all()
    assert(type(errors) == "table")

    -- Test reset
    cm:set("scan.max_depth", 20)
    cm:reset("scan.max_depth")
    assert(cm:get("scan.max_depth") == 5)

    -- Test serialization
    local text = cm:serialize()
    assert(text:find("AXAR Configuration"))
    assert(text:find("scan.max_depth"))

    -- Test deserialization
    local cm2 = ConfigManager.new()
    cm2:deserialize("scan.max_depth = 15\nui.theme = monokai")
    assert(cm2:get("scan.max_depth") == 15)
    assert(cm2:get("ui.theme") == "monokai")

    -- Test list_keys
    local keys = cm:list_keys()
    assert(#keys >= 20, "Should have at least 20 config keys")

    -- Test dirty tracking
    local cm3 = ConfigManager.new()
    assert(not cm3:is_dirty())
    cm3:set("scan.max_depth", 10)
    assert(cm3:is_dirty())
    cm3:mark_clean()
    assert(not cm3:is_dirty())

    -- Test change listener
    local listener_called = false
    local cm4 = ConfigManager.new()
    cm4:on_change("ui.theme", function(key, new_val, old_val)
        listener_called = true
        assert(key == "ui.theme")
        assert(new_val == "dracula")
        assert(old_val == "dark")
    end)
    cm4:set("ui.theme", "dracula")
    assert(listener_called, "Listener should have been called")

    -- Test coercion
    assert(cm:_coerce("true", ConfigType.BOOLEAN) == true)
    assert(cm:_coerce("false", ConfigType.BOOLEAN) == false)
    assert(cm:_coerce("42", ConfigType.INTEGER) == 42)
    assert(cm:_coerce("3.14", ConfigType.FLOAT) == 3.14)

    -- Test reset_all
    cm:set("scan.max_depth", 20)
    cm:set("ui.theme", "monokai")
    cm:reset_all()
    assert(cm:get("scan.max_depth") == 5)
    assert(cm:get("ui.theme") == "dark")

    print("All Lua config tests passed!")
end

run_tests()

return {
    ConfigManager = ConfigManager,
    ConfigType = ConfigType,
    DEFAULT_SCHEMA = DEFAULT_SCHEMA,
}
