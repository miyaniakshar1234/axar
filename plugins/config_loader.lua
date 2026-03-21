-- AXAR Lua Config Loader — Multi-format configuration with layered priority
-- From PRD.md: "Flexible configuration for plugin ecosystem"

local ConfigLoader = {}
ConfigLoader.__index = ConfigLoader

local ConfigNode = {}
ConfigNode.__index = ConfigNode

function ConfigNode.new(key, value, opts)
    opts = opts or {}
    return setmetatable({
        key = key, value = value, value_type = type(value),
        default = opts.default, description = opts.description or "",
        required = opts.required or false, hidden = opts.hidden or false,
        deprecated = opts.deprecated or false, env_var = opts.env_var,
        validator = opts.validator, source = opts.source or "default",
        modified_at = os.clock(),
    }, ConfigNode)
end

function ConfigNode:get()
    if self.value ~= nil then return self.value end
    if self.env_var then
        local env = os.getenv(self.env_var)
        if env then return self:_coerce(env) end
    end
    return self.default
end

function ConfigNode:set(value)
    if self.validator and not self.validator(value) then return false end
    self.value = value
    self.modified_at = os.clock()
    return true
end

function ConfigNode:_coerce(str_val)
    if self.value_type == "number" then return tonumber(str_val)
    elseif self.value_type == "boolean" then return str_val == "true" or str_val == "1"
    end
    return str_val
end

function ConfigNode:isSet() return self.value ~= nil end
function ConfigNode:reset() self.value = self.default; self.modified_at = os.clock() end
function ConfigNode:toTable()
    return {key=self.key, value=self:get(), type=self.value_type, source=self.source}
end

local ConfigSchema = {}
ConfigSchema.__index = ConfigSchema

function ConfigSchema.new(name)
    return setmetatable({name=name, fields={}, field_order={}}, ConfigSchema)
end

function ConfigSchema:define(key, opts)
    opts = opts or {}
    self.fields[key] = {
        type = opts.type or "string", default = opts.default,
        required = opts.required or false, description = opts.description or "",
        validator = opts.validator, min = opts.min, max = opts.max,
        choices = opts.choices,
    }
    table.insert(self.field_order, key)
    return self
end

function ConfigSchema:validate(data)
    local errors = {}
    for key, fd in pairs(self.fields) do
        local v = data[key]
        if fd.required and v == nil and fd.default == nil then
            table.insert(errors, "Required: " .. key)
        end
        if v ~= nil then
            if type(v) ~= fd.type and fd.type ~= "any" then
                table.insert(errors, key .. " type mismatch")
            end
            if fd.min and type(v) == "number" and v < fd.min then
                table.insert(errors, key .. " below min")
            end
            if fd.max and type(v) == "number" and v > fd.max then
                table.insert(errors, key .. " above max")
            end
            if fd.choices then
                local ok = false
                for _, c in ipairs(fd.choices) do if c == v then ok = true end end
                if not ok then table.insert(errors, key .. " invalid choice") end
            end
        end
    end
    return #errors == 0, errors
end

function ConfigSchema:applyDefaults(data)
    for k, fd in pairs(self.fields) do
        if data[k] == nil and fd.default ~= nil then data[k] = fd.default end
    end
    return data
end

local ConfigStore = {}
ConfigStore.__index = ConfigStore

function ConfigStore.new()
    return setmetatable({
        layers={}, data={}, watchers={},
        load_count=0, change_count=0, schemas={},
    }, ConfigStore)
end

function ConfigStore:addLayer(name, priority)
    priority = priority or #self.layers + 1
    table.insert(self.layers, {name=name, priority=priority})
    self.data[name] = {}
    table.sort(self.layers, function(a,b) return a.priority < b.priority end)
    return self
end

function ConfigStore:set(layer, key, value)
    if not self.data[layer] then self:addLayer(layer) end
    local old = self:get(key)
    self.data[layer][key] = value
    self.change_count = self.change_count + 1
    if self.watchers[key] and old ~= value then
        for _, cb in ipairs(self.watchers[key]) do pcall(cb, key, old, value) end
    end
end

function ConfigStore:get(key, default)
    for _, layer in ipairs(self.layers) do
        local ld = self.data[layer.name]
        if ld and ld[key] ~= nil then return ld[key] end
    end
    return default
end

function ConfigStore:getAll()
    local result = {}
    for i = #self.layers, 1, -1 do
        local ld = self.data[self.layers[i].name]
        if ld then for k,v in pairs(ld) do result[k] = v end end
    end
    return result
end

function ConfigStore:has(key) return self:get(key) ~= nil end
function ConfigStore:remove(layer, key)
    if self.data[layer] then self.data[layer][key] = nil end
end

function ConfigStore:watch(key, cb)
    if not self.watchers[key] then self.watchers[key] = {} end
    table.insert(self.watchers[key], cb)
end

function ConfigStore:unwatch(key) self.watchers[key] = nil end

function ConfigStore:loadTable(layer, tbl)
    if not self.data[layer] then self:addLayer(layer) end
    for k,v in pairs(tbl) do self:set(layer, k, v) end
    self.load_count = self.load_count + 1
end

function ConfigStore:registerSchema(schema) self.schemas[schema.name] = schema end

function ConfigStore:validate(name)
    local s = self.schemas[name]
    if not s then return false, {"Schema not found"} end
    return s:validate(self:getAll())
end

function ConfigStore:keys()
    local all = self:getAll()
    local keys = {}
    for k in pairs(all) do table.insert(keys, k) end
    table.sort(keys)
    return keys
end

function ConfigStore:layerNames()
    local n = {}
    for _, l in ipairs(self.layers) do table.insert(n, l.name) end
    return n
end

function ConfigStore:getStats()
    local tk = 0
    for _, l in ipairs(self.layers) do
        for _ in pairs(self.data[l.name] or {}) do tk = tk + 1 end
    end
    return {layers=#self.layers, total_keys=tk, unique_keys=#self:keys(),
            load_count=self.load_count, change_count=self.change_count}
end

function ConfigStore:formatReport()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "        AXAR CONFIG LOADER REPORT")
    table.insert(lines, string.rep("=", 50))
    local st = self:getStats()
    table.insert(lines, string.format("  Layers: %d  Keys: %d  Changes: %d",
        st.layers, st.unique_keys, st.change_count))
    for _, l in ipairs(self.layers) do
        local c = 0
        for _ in pairs(self.data[l.name] or {}) do c = c + 1 end
        table.insert(lines, string.format("  %-12s p=%d keys=%d", l.name, l.priority, c))
    end
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local node = ConfigNode.new("host", "localhost")
    assert(node:get() == "localhost")
    node:set("example.com")
    assert(node:get() == "example.com")
    node:reset()

    local schema = ConfigSchema.new("app")
    schema:define("host", {type="string", required=true})
    schema:define("port", {type="number", default=3000, min=1, max=65535})
    schema:define("mode", {type="string", choices={"dev","prod"}})

    local ok, _ = schema:validate({host="a", port=80, mode="dev"})
    assert(ok)
    local ok2, _ = schema:validate({port=80})
    assert(not ok2)

    local store = ConfigStore.new()
    store:addLayer("defaults", 100)
    store:addLayer("env", 50)
    store:addLayer("cli", 10)
    store:set("defaults", "host", "localhost")
    store:set("env", "host", "env.com")
    assert(store:get("host") == "env.com")
    store:set("cli", "host", "cli.com")
    assert(store:get("host") == "cli.com")
    assert(store:has("host"))
    assert(not store:has("missing"))

    local wc = false
    store:watch("host", function() wc = true end)
    store:set("cli", "host", "new.com")
    assert(wc)

    store:loadTable("extra", {debug=true})
    assert(store:get("debug") == true)
    assert(#store:keys() >= 2)
    assert(store:formatReport():find("CONFIG LOADER"))

    print("All Lua config loader tests passed!")
end

run_tests()
return ConfigLoader
