-- ============================================================================
-- AXAR Lua Data Pipeline — Stream processing with transformations
-- From Parallelengine.md: "Data transformation pipeline with composable stages"
-- the character of your code. the character of you.
-- ============================================================================

local Pipeline = {}

-- ============================================================================
-- Data Types
-- ============================================================================

local DataType = {
    STRING = "string",
    NUMBER = "number",
    BOOLEAN = "boolean",
    TABLE = "table",
    NIL = "nil",
    FUNCTION = "function",
}

-- ============================================================================
-- Stage — Individual processing unit
-- ============================================================================

local Stage = {}
Stage.__index = Stage

function Stage.new(name, processor, opts)
    return setmetatable({
        name = name,
        processor = processor, -- function(item) -> item | nil
        opts = opts or {},
        stats = {
            items_in = 0,
            items_out = 0,
            items_filtered = 0,
            errors = 0,
            total_time_ms = 0,
        },
        enabled = true,
    }, Stage)
end

function Stage:process(item)
    if not self.enabled then return item end
    self.stats.items_in = self.stats.items_in + 1
    local start = os.clock()

    local ok, result = pcall(self.processor, item)
    local elapsed = (os.clock() - start) * 1000
    self.stats.total_time_ms = self.stats.total_time_ms + elapsed

    if not ok then
        self.stats.errors = self.stats.errors + 1
        if self.opts.on_error then
            self.opts.on_error(item, result)
        end
        return nil
    end

    if result == nil then
        self.stats.items_filtered = self.stats.items_filtered + 1
        return nil
    end

    self.stats.items_out = self.stats.items_out + 1
    return result
end

function Stage:reset()
    self.stats = {
        items_in = 0,
        items_out = 0,
        items_filtered = 0,
        errors = 0,
        total_time_ms = 0,
    }
end

Pipeline.Stage = Stage

-- ============================================================================
-- Pipeline Builder — Compose processing stages
-- ============================================================================

local PipelineBuilder = {}
PipelineBuilder.__index = PipelineBuilder

function PipelineBuilder.new(name)
    return setmetatable({
        name = name or "pipeline",
        stages = {},
        source = nil,
        sink = nil,
        error_handler = nil,
        stats = {
            runs = 0,
            total_items = 0,
            total_output = 0,
            total_errors = 0,
            total_time_ms = 0,
        },
    }, PipelineBuilder)
end

--- Add a transformation stage
function PipelineBuilder:map(name, fn)
    table.insert(self.stages, Stage.new(name, fn))
    return self
end

--- Add a filter stage
function PipelineBuilder:filter(name, predicate)
    table.insert(self.stages, Stage.new(name, function(item)
        if predicate(item) then return item end
        return nil
    end))
    return self
end

--- Add a flat-map stage (one input -> many outputs)
function PipelineBuilder:flatMap(name, fn)
    table.insert(self.stages, Stage.new(name, function(item)
        local results = fn(item)
        if type(results) == "table" then
            return results -- Return array to be flattened
        end
        return item
    end))
    return self
end

--- Add a reduce/accumulate stage
function PipelineBuilder:reduce(name, reducer, initial)
    local acc = initial
    table.insert(self.stages, Stage.new(name, function(item)
        acc = reducer(acc, item)
        return acc
    end))
    return self
end

--- Add a batch stage (collect N items)
function PipelineBuilder:batch(name, size)
    local buffer = {}
    table.insert(self.stages, Stage.new(name, function(item)
        table.insert(buffer, item)
        if #buffer >= size then
            local batch = {}
            for i = 1, #buffer do batch[i] = buffer[i] end
            buffer = {}
            return batch
        end
        return nil -- Hold until batch is full
    end))
    return self
end

--- Add a deduplicate stage
function PipelineBuilder:dedupe(name, key_fn)
    local seen = {}
    table.insert(self.stages, Stage.new(name, function(item)
        local key = key_fn(item)
        if seen[key] then return nil end
        seen[key] = true
        return item
    end))
    return self
end

--- Add a sort stage (collects all, sorts, emits)
function PipelineBuilder:sort(name, comparator)
    local collected = {}
    local sorted = false
    table.insert(self.stages, Stage.new(name, function(item)
        if item == "__FLUSH__" then
            table.sort(collected, comparator)
            sorted = true
            return collected
        end
        table.insert(collected, item)
        return nil
    end))
    return self
end

--- Add a limit stage
function PipelineBuilder:limit(name, max_count)
    local count = 0
    table.insert(self.stages, Stage.new(name, function(item)
        count = count + 1
        if count <= max_count then return item end
        return nil
    end))
    return self
end

--- Add a tap stage (side-effect, doesn't modify data)
function PipelineBuilder:tap(name, fn)
    table.insert(self.stages, Stage.new(name, function(item)
        fn(item)
        return item
    end))
    return self
end

--- Add a validate stage
function PipelineBuilder:validate(name, validator)
    table.insert(self.stages, Stage.new(name, function(item)
        local ok, err = validator(item)
        if ok then return item end
        error("Validation failed: " .. tostring(err))
    end))
    return self
end

--- Set the data source
function PipelineBuilder:from(source_fn)
    self.source = source_fn
    return self
end

--- Set the data sink
function PipelineBuilder:to(sink_fn)
    self.sink = sink_fn
    return self
end

--- Set error handler
function PipelineBuilder:onError(handler)
    self.error_handler = handler
    return self
end

--- Process a single item through all stages
function PipelineBuilder:processItem(item)
    local current = item
    for _, stage in ipairs(self.stages) do
        current = stage:process(current)
        if current == nil then return nil end
    end
    return current
end

--- Run the pipeline with provided data
function PipelineBuilder:run(data)
    local start = os.clock()
    self.stats.runs = self.stats.runs + 1

    local input = data
    if self.source and not data then
        input = self.source()
    end

    if type(input) ~= "table" then
        return {}
    end

    local results = {}
    for _, item in ipairs(input) do
        self.stats.total_items = self.stats.total_items + 1

        local ok, result = pcall(self.processItem, self, item)
        if ok and result ~= nil then
            if self.sink then
                self.sink(result)
            end
            table.insert(results, result)
            self.stats.total_output = self.stats.total_output + 1
        elseif not ok then
            self.stats.total_errors = self.stats.total_errors + 1
            if self.error_handler then
                self.error_handler(item, result)
            end
        end
    end

    self.stats.total_time_ms = self.stats.total_time_ms + (os.clock() - start) * 1000
    return results
end

--- Get pipeline statistics
function PipelineBuilder:getStats()
    local stage_stats = {}
    for _, stage in ipairs(self.stages) do
        table.insert(stage_stats, {
            name = stage.name,
            items_in = stage.stats.items_in,
            items_out = stage.stats.items_out,
            filtered = stage.stats.items_filtered,
            errors = stage.stats.errors,
            avg_time_ms = stage.stats.items_in > 0
                and (stage.stats.total_time_ms / stage.stats.items_in) or 0,
        })
    end
    return {
        name = self.name,
        runs = self.stats.runs,
        total_items = self.stats.total_items,
        total_output = self.stats.total_output,
        total_errors = self.stats.total_errors,
        total_time_ms = self.stats.total_time_ms,
        throughput = self.stats.total_time_ms > 0
            and (self.stats.total_items / (self.stats.total_time_ms / 1000)) or 0,
        stages = stage_stats,
    }
end

--- Reset all stage statistics
function PipelineBuilder:reset()
    self.stats = {
        runs = 0,
        total_items = 0,
        total_output = 0,
        total_errors = 0,
        total_time_ms = 0,
    }
    for _, stage in ipairs(self.stages) do
        stage:reset()
    end
end

Pipeline.PipelineBuilder = PipelineBuilder

-- ============================================================================
-- Schema Validator
-- ============================================================================

local SchemaValidator = {}
SchemaValidator.__index = SchemaValidator

function SchemaValidator.new(schema)
    return setmetatable({schema = schema}, SchemaValidator)
end

function SchemaValidator:validate(item)
    if type(item) ~= "table" then
        return false, "Expected table, got " .. type(item)
    end

    for field, spec in pairs(self.schema) do
        local value = item[field]

        -- Required check
        if spec.required and value == nil then
            return false, "Missing required field: " .. field
        end

        -- Type check
        if value ~= nil and spec.type and type(value) ~= spec.type then
            return false, "Field " .. field .. ": expected " .. spec.type .. ", got " .. type(value)
        end

        -- Min/max for numbers
        if value ~= nil and type(value) == "number" then
            if spec.min and value < spec.min then
                return false, "Field " .. field .. ": value below minimum " .. spec.min
            end
            if spec.max and value > spec.max then
                return false, "Field " .. field .. ": value above maximum " .. spec.max
            end
        end

        -- Pattern for strings
        if value ~= nil and type(value) == "string" and spec.pattern then
            if not value:match(spec.pattern) then
                return false, "Field " .. field .. ": doesn't match pattern"
            end
        end

        -- Enum/allowed values
        if value ~= nil and spec.enum then
            local found = false
            for _, allowed in ipairs(spec.enum) do
                if value == allowed then found = true; break end
            end
            if not found then
                return false, "Field " .. field .. ": value not in allowed set"
            end
        end
    end
    return true, nil
end

Pipeline.SchemaValidator = SchemaValidator

-- ============================================================================
-- Data Transformers
-- ============================================================================

local Transformers = {}

function Transformers.rename(field_map)
    return function(item)
        local result = {}
        for k, v in pairs(item) do
            local new_key = field_map[k] or k
            result[new_key] = v
        end
        return result
    end
end

function Transformers.pick(fields)
    return function(item)
        local result = {}
        for _, f in ipairs(fields) do result[f] = item[f] end
        return result
    end
end

function Transformers.omit(fields)
    local skip = {}
    for _, f in ipairs(fields) do skip[f] = true end
    return function(item)
        local result = {}
        for k, v in pairs(item) do
            if not skip[k] then result[k] = v end
        end
        return result
    end
end

function Transformers.addField(name, value_fn)
    return function(item)
        item[name] = value_fn(item)
        return item
    end
end

function Transformers.coerce(field, target_type)
    return function(item)
        local v = item[field]
        if v == nil then return item end
        if target_type == "number" then
            item[field] = tonumber(v) or 0
        elseif target_type == "string" then
            item[field] = tostring(v)
        elseif target_type == "boolean" then
            item[field] = v == true or v == "true" or v == 1
        end
        return item
    end
end

function Transformers.default(field, default_value)
    return function(item)
        if item[field] == nil then
            item[field] = default_value
        end
        return item
    end
end

function Transformers.compute(field, compute_fn)
    return function(item)
        item[field] = compute_fn(item)
        return item
    end
end

Pipeline.Transformers = Transformers

-- ============================================================================
-- Aggregators
-- ============================================================================

local Aggregators = {}

function Aggregators.sum(field)
    local total = 0
    return function(item)
        total = total + (item[field] or 0)
        return total
    end
end

function Aggregators.count()
    local c = 0
    return function(_)
        c = c + 1
        return c
    end
end

function Aggregators.avg(field)
    local total = 0
    local count = 0
    return function(item)
        total = total + (item[field] or 0)
        count = count + 1
        return total / count
    end
end

function Aggregators.minVal(field)
    local current = math.huge
    return function(item)
        local v = item[field] or math.huge
        if v < current then current = v end
        return current
    end
end

function Aggregators.maxVal(field)
    local current = -math.huge
    return function(item)
        local v = item[field] or -math.huge
        if v > current then current = v end
        return current
    end
end

function Aggregators.groupBy(field)
    local groups = {}
    return function(item)
        local key = tostring(item[field] or "unknown")
        if not groups[key] then groups[key] = {} end
        table.insert(groups[key], item)
        return groups
    end
end

Pipeline.Aggregators = Aggregators

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test Stage
    local stage = Stage.new("double", function(x) return x * 2 end)
    assert(stage:process(21) == 42)
    assert(stage.stats.items_in == 1)
    assert(stage.stats.items_out == 1)

    -- Test filter stage
    local filter = Stage.new("even", function(x)
        if x % 2 == 0 then return x end
        return nil
    end)
    assert(filter:process(4) == 4)
    assert(filter:process(3) == nil)
    assert(filter.stats.items_filtered == 1)

    -- Test error handling
    local error_stage = Stage.new("fail", function(x)
        error("boom")
    end, {on_error = function() end})
    assert(error_stage:process(1) == nil)
    assert(error_stage.stats.errors == 1)

    -- Test Pipeline
    local p = PipelineBuilder.new("test_pipeline")
        :map("double", function(x) return x * 2 end)
        :filter("positive", function(x) return x > 0 end)
        :map("add_one", function(x) return x + 1 end)

    local results = p:run({1, 2, -3, 4, 5})
    assert(#results == 4) -- -3*2 = -6 is filtered
    assert(results[1] == 3) -- 1*2+1 = 3
    assert(results[2] == 5) -- 2*2+1 = 5

    -- Test pipeline stats
    local stats = p:getStats()
    assert(stats.total_items == 5)
    assert(stats.total_output == 4)
    assert(stats.runs == 1)
    assert(#stats.stages == 3)

    -- Test dedupe
    local dedup_p = PipelineBuilder.new("dedup")
        :dedupe("unique", function(x) return x end)
    local dedup_results = dedup_p:run({1, 2, 2, 3, 3, 3, 4})
    assert(#dedup_results == 4)

    -- Test limit
    local limit_p = PipelineBuilder.new("limit")
        :limit("take_3", 3)
    local limit_results = limit_p:run({1, 2, 3, 4, 5})
    assert(#limit_results == 3)

    -- Test tap
    local tapped = {}
    local tap_p = PipelineBuilder.new("tap")
        :tap("log", function(x) table.insert(tapped, x) end)
    tap_p:run({10, 20, 30})
    assert(#tapped == 3)

    -- Test SchemaValidator
    local validator = SchemaValidator.new({
        name = {type = "string", required = true},
        age = {type = "number", min = 0, max = 150},
        status = {type = "string", enum = {"active", "inactive"}},
    })

    local ok1, _ = validator:validate({name = "Test", age = 25, status = "active"})
    assert(ok1)

    local ok2, err2 = validator:validate({age = 25})
    assert(not ok2)
    assert(err2:find("Missing required"))

    local ok3, err3 = validator:validate({name = "Test", age = -5})
    assert(not ok3)
    assert(err3:find("below minimum"))

    local ok4, err4 = validator:validate({name = "Test", status = "unknown"})
    assert(not ok4)
    assert(err4:find("not in allowed"))

    -- Test Transformers
    local item = {first_name = "John", last_name = "Doe", age = 30}

    local renamed = Transformers.rename({first_name = "name"})({first_name = "John"})
    assert(renamed.name == "John")

    local picked = Transformers.pick({"age"})(item)
    assert(picked.age == 30)
    assert(picked.first_name == nil)

    local omitted = Transformers.omit({"age"})(item)
    assert(omitted.age == nil)
    assert(omitted.first_name == "John")

    local added = Transformers.addField("full", function(i) return i.first_name .. " " .. i.last_name end)(item)
    assert(added.full == "John Doe")

    local coerced = Transformers.coerce("age", "string")({age = 30})
    assert(coerced.age == "30")

    local defaulted = Transformers.default("country", "US")({name = "Test"})
    assert(defaulted.country == "US")

    -- Test Aggregators
    local sum_fn = Aggregators.sum("value")
    assert(sum_fn({value = 10}) == 10)
    assert(sum_fn({value = 20}) == 30)

    local count_fn = Aggregators.count()
    assert(count_fn({}) == 1)
    assert(count_fn({}) == 2)
    assert(count_fn({}) == 3)

    local avg_fn = Aggregators.avg("score")
    assert(avg_fn({score = 10}) == 10)
    assert(avg_fn({score = 20}) == 15)

    local min_fn = Aggregators.minVal("value")
    assert(min_fn({value = 5}) == 5)
    assert(min_fn({value = 3}) == 3)
    assert(min_fn({value = 7}) == 3) -- Still 3

    local max_fn = Aggregators.maxVal("value")
    assert(max_fn({value = 5}) == 5)
    assert(max_fn({value = 8}) == 8)

    -- Test pipeline reset
    p:reset()
    local reset_stats = p:getStats()
    assert(reset_stats.runs == 0)
    assert(reset_stats.total_items == 0)

    -- Test disabled stage
    local s = Stage.new("noop", function(x) return x * 2 end)
    s.enabled = false
    assert(s:process(5) == 5) -- Passthrough when disabled

    -- Test sink
    local sink_results = {}
    local sink_p = PipelineBuilder.new("sink")
        :map("double", function(x) return x * 2 end)
        :to(function(item) table.insert(sink_results, item) end)
    sink_p:run({1, 2, 3})
    assert(#sink_results == 3)
    assert(sink_results[1] == 2)

    print("All Lua data pipeline tests passed!")
end

run_tests()

return Pipeline
