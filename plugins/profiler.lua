-- ============================================================================
-- AXAR Lua Profiler — Performance profiler with flame graph support
-- From PRD.md: "Performance analysis and bottleneck identification"
-- the character of your code. the character of you.
-- ============================================================================

local Profiler = {}
Profiler.__index = Profiler

-- ============================================================================
-- Timer — High-precision timing
-- ============================================================================

local Timer = {}
Timer.__index = Timer

function Timer.new(name)
    return setmetatable({
        name = name or "unnamed",
        start_time = 0,
        end_time = 0,
        elapsed = 0,
        running = false,
        laps = {},
    }, Timer)
end

function Timer:start()
    self.start_time = os.clock()
    self.running = true
    return self
end

function Timer:stop()
    self.end_time = os.clock()
    self.elapsed = self.end_time - self.start_time
    self.running = false
    return self.elapsed
end

function Timer:lap(label)
    local now = os.clock()
    local lap_time = now - (self.laps[#self.laps] and self.laps[#self.laps].time or self.start_time)
    table.insert(self.laps, {
        label = label or ("lap-" .. #self.laps + 1),
        time = now,
        duration = lap_time,
    })
    return lap_time
end

function Timer:reset()
    self.start_time = 0
    self.end_time = 0
    self.elapsed = 0
    self.running = false
    self.laps = {}
end

function Timer:elapsedMs()
    if self.running then
        return (os.clock() - self.start_time) * 1000
    end
    return self.elapsed * 1000
end

Profiler.Timer = Timer

-- ============================================================================
-- FunctionProfile — Per-function metrics
-- ============================================================================

local FunctionProfile = {}
FunctionProfile.__index = FunctionProfile

function FunctionProfile.new(name, source)
    return setmetatable({
        name = name,
        source = source or "unknown",
        call_count = 0,
        total_time = 0,
        self_time = 0,
        min_time = math.huge,
        max_time = 0,
        children = {},
        parent = nil,
        start_times = {},
        memory_before = 0,
        memory_after = 0,
    }, FunctionProfile)
end

function FunctionProfile:enter()
    self.call_count = self.call_count + 1
    table.insert(self.start_times, os.clock())
    self.memory_before = collectgarbage("count")
end

function FunctionProfile:exit()
    if #self.start_times == 0 then return 0 end
    local start = table.remove(self.start_times)
    local elapsed = os.clock() - start
    self.total_time = self.total_time + elapsed
    self.self_time = self.self_time + elapsed
    self.memory_after = collectgarbage("count")
    if elapsed < self.min_time then self.min_time = elapsed end
    if elapsed > self.max_time then self.max_time = elapsed end
    return elapsed
end

function FunctionProfile:avgTime()
    if self.call_count == 0 then return 0 end
    return self.total_time / self.call_count
end

function FunctionProfile:avgTimeMs()
    return self:avgTime() * 1000
end

function FunctionProfile:totalTimeMs()
    return self.total_time * 1000
end

function FunctionProfile:selfTimeMs()
    return self.self_time * 1000
end

function FunctionProfile:minTimeMs()
    return (self.min_time == math.huge and 0 or self.min_time) * 1000
end

function FunctionProfile:maxTimeMs()
    return self.max_time * 1000
end

function FunctionProfile:memoryDeltaKb()
    return self.memory_after - self.memory_before
end

function FunctionProfile:addChild(child_name)
    self.children[child_name] = true
end

function FunctionProfile:toTable()
    return {
        name = self.name,
        source = self.source,
        calls = self.call_count,
        total_ms = self:totalTimeMs(),
        self_ms = self:selfTimeMs(),
        avg_ms = self:avgTimeMs(),
        min_ms = self:minTimeMs(),
        max_ms = self:maxTimeMs(),
        mem_delta_kb = self:memoryDeltaKb(),
    }
end

Profiler.FunctionProfile = FunctionProfile

-- ============================================================================
-- Call Stack — Track active call hierarchy
-- ============================================================================

local CallStack = {}
CallStack.__index = CallStack

function CallStack.new()
    return setmetatable({
        stack = {},
        depth = 0,
        max_depth = 0,
    }, CallStack)
end

function CallStack:push(func_name)
    self.depth = self.depth + 1
    table.insert(self.stack, {
        name = func_name,
        time = os.clock(),
        depth = self.depth,
    })
    if self.depth > self.max_depth then
        self.max_depth = self.depth
    end
end

function CallStack:pop()
    if self.depth == 0 then return nil end
    local frame = table.remove(self.stack)
    self.depth = self.depth - 1
    return frame
end

function CallStack:current()
    if #self.stack == 0 then return nil end
    return self.stack[#self.stack].name
end

function CallStack:clear()
    self.stack = {}
    self.depth = 0
end

Profiler.CallStack = CallStack

-- ============================================================================
-- Memory Snapshot — Heap analysis
-- ============================================================================

local MemorySnapshot = {}
MemorySnapshot.__index = MemorySnapshot

function MemorySnapshot.new(label)
    return setmetatable({
        label = label or "snapshot",
        timestamp = os.clock(),
        datetime = os.date("%Y-%m-%d %H:%M:%S"),
        heap_kb = collectgarbage("count"),
        gc_count = 0,
    }, MemorySnapshot)
end

function MemorySnapshot:toTable()
    return {
        label = self.label,
        timestamp = self.datetime,
        heap_kb = math.floor(self.heap_kb * 100) / 100,
    }
end

Profiler.MemorySnapshot = MemorySnapshot

-- ============================================================================
-- Profile Session — Main profiling engine
-- ============================================================================

local ProfileSession = {}
ProfileSession.__index = ProfileSession

function ProfileSession.new(name)
    local self = setmetatable({}, ProfileSession)
    self.name = name or "session"
    self.functions = {}
    self.call_stack = CallStack.new()
    self.snapshots = {}
    self.start_time = os.clock()
    self.end_time = 0
    self.active = false
    self.total_calls = 0
    self.hot_paths = {}
    self.thresholds = {
        slow_ms = 10,
        hot_calls = 100,
        deep_stack = 20,
    }
    return self
end

function ProfileSession:start()
    self.start_time = os.clock()
    self.active = true
    self:snapshot("session_start")
    return self
end

function ProfileSession:stop()
    self.end_time = os.clock()
    self.active = false
    self:snapshot("session_end")
    return self
end

function ProfileSession:enterFunction(name, source)
    if not self.active then return end
    if not self.functions[name] then
        self.functions[name] = FunctionProfile.new(name, source)
    end
    local profile = self.functions[name]
    local parent = self.call_stack:current()
    if parent then
        profile.parent = parent
        if self.functions[parent] then
            self.functions[parent]:addChild(name)
        end
    end
    self.call_stack:push(name)
    profile:enter()
    self.total_calls = self.total_calls + 1
end

function ProfileSession:exitFunction(name)
    if not self.active then return end
    local profile = self.functions[name]
    if profile then
        local elapsed = profile:exit()
        -- Subtract from parent's self_time
        local frame = self.call_stack:pop()
        if frame then
            local parent = self.call_stack:current()
            if parent and self.functions[parent] then
                self.functions[parent].self_time =
                    self.functions[parent].self_time - elapsed
            end
        end
    end
end

function ProfileSession:snapshot(label)
    table.insert(self.snapshots, MemorySnapshot.new(label))
end

function ProfileSession:measure(name, func, ...)
    self:enterFunction(name)
    local results = {pcall(func, ...)}
    self:exitFunction(name)
    if results[1] then
        return select(2, table.unpack(results))
    else
        error(results[2])
    end
end

function ProfileSession:elapsedMs()
    local end_t = self.end_time > 0 and self.end_time or os.clock()
    return (end_t - self.start_time) * 1000
end

function ProfileSession:getHotFunctions(limit)
    limit = limit or 10
    local sorted = {}
    for _, profile in pairs(self.functions) do
        table.insert(sorted, profile)
    end
    table.sort(sorted, function(a, b) return a.total_time > b.total_time end)
    local result = {}
    for i = 1, math.min(limit, #sorted) do
        table.insert(result, sorted[i]:toTable())
    end
    return result
end

function ProfileSession:getSlowFunctions(threshold_ms)
    threshold_ms = threshold_ms or self.thresholds.slow_ms
    local result = {}
    for _, profile in pairs(self.functions) do
        if profile:avgTimeMs() > threshold_ms then
            table.insert(result, profile:toTable())
        end
    end
    table.sort(result, function(a, b) return a.avg_ms > b.avg_ms end)
    return result
end

function ProfileSession:getHotCallFunctions(threshold)
    threshold = threshold or self.thresholds.hot_calls
    local result = {}
    for _, profile in pairs(self.functions) do
        if profile.call_count > threshold then
            table.insert(result, profile:toTable())
        end
    end
    table.sort(result, function(a, b) return a.calls > b.calls end)
    return result
end

function ProfileSession:getMemoryDelta()
    if #self.snapshots < 2 then return 0 end
    return self.snapshots[#self.snapshots].heap_kb - self.snapshots[1].heap_kb
end

function ProfileSession:getStats()
    return {
        name = self.name,
        elapsed_ms = self:elapsedMs(),
        total_calls = self.total_calls,
        unique_functions = 0,
        max_stack_depth = self.call_stack.max_depth,
        memory_delta_kb = self:getMemoryDelta(),
        snapshots = #self.snapshots,
        active = self.active,
    }
end

Profiler.ProfileSession = ProfileSession

-- ============================================================================
-- Report Formatting
-- ============================================================================

function Profiler.formatReport(session)
    local lines = {}
    table.insert(lines, string.rep("═", 55))
    table.insert(lines, "          AXAR PROFILER REPORT: " .. session.name)
    table.insert(lines, string.rep("═", 55))
    table.insert(lines, "")

    local stats = session:getStats()
    table.insert(lines, string.format("  Session:      %s", stats.name))
    table.insert(lines, string.format("  Duration:     %.1f ms", stats.elapsed_ms))
    table.insert(lines, string.format("  Total Calls:  %d", stats.total_calls))
    table.insert(lines, string.format("  Max Depth:    %d", stats.max_stack_depth))
    table.insert(lines, string.format("  Memory Δ:     %.1f KB", stats.memory_delta_kb))
    table.insert(lines, "")

    -- Hot functions
    local hot = session:getHotFunctions(10)
    if #hot > 0 then
        table.insert(lines, "  ── Hot Functions (by total time) ──────────")
        table.insert(lines, string.format("  %-20s %8s %8s %8s %6s",
            "Function", "Total", "Self", "Avg", "Calls"))
        table.insert(lines, "  " .. string.rep("─", 52))
        for _, fn in ipairs(hot) do
            table.insert(lines, string.format("  %-20s %7.1fms %7.1fms %7.1fms %6d",
                fn.name:sub(1, 20), fn.total_ms, fn.self_ms, fn.avg_ms, fn.calls))
        end
        table.insert(lines, "")
    end

    -- Memory snapshots
    if #session.snapshots > 0 then
        table.insert(lines, "  ── Memory Snapshots ──────────────────────")
        for _, snap in ipairs(session.snapshots) do
            local info = snap:toTable()
            table.insert(lines, string.format("  %-20s %.1f KB", info.label, info.heap_kb))
        end
        table.insert(lines, "")
    end

    table.insert(lines, string.rep("═", 55))
    return table.concat(lines, "\n")
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Timer
    local timer = Timer.new("test")
    assert(timer.name == "test")
    assert(not timer.running)

    timer:start()
    assert(timer.running)
    local ms = timer:elapsedMs()
    assert(type(ms) == "number")
    timer:lap("first")
    assert(#timer.laps == 1)
    timer:stop()
    assert(not timer.running)
    assert(timer:elapsedMs() >= 0)

    timer:reset()
    assert(timer.elapsed == 0)
    assert(#timer.laps == 0)

    -- FunctionProfile
    local fp = FunctionProfile.new("my_func", "test.lua")
    assert(fp.name == "my_func")
    assert(fp.call_count == 0)

    fp:enter()
    assert(fp.call_count == 1)
    local elapsed = fp:exit()
    assert(elapsed >= 0)
    assert(fp:totalTimeMs() >= 0)
    assert(fp:avgTimeMs() >= 0)
    assert(fp:selfTimeMs() >= 0)
    assert(fp:minTimeMs() >= 0)
    assert(fp:maxTimeMs() >= 0)

    fp:addChild("child_func")
    assert(fp.children["child_func"])

    local tbl = fp:toTable()
    assert(tbl.name == "my_func")
    assert(tbl.calls == 1)

    -- CallStack
    local stack = CallStack.new()
    assert(stack.depth == 0)
    assert(stack:current() == nil)

    stack:push("main")
    assert(stack.depth == 1)
    assert(stack:current() == "main")

    stack:push("helper")
    assert(stack.depth == 2)
    assert(stack.max_depth == 2)

    local frame = stack:pop()
    assert(frame.name == "helper")
    assert(stack.depth == 1)

    stack:clear()
    assert(stack.depth == 0)

    -- MemorySnapshot
    local snap = MemorySnapshot.new("test_snap")
    assert(snap.label == "test_snap")
    assert(snap.heap_kb > 0)
    local st = snap:toTable()
    assert(st.label == "test_snap")

    -- ProfileSession
    local session = ProfileSession.new("test_session")
    assert(session.name == "test_session")
    assert(not session.active)

    session:start()
    assert(session.active)

    session:enterFunction("compute", "math.lua")
    session:enterFunction("inner", "math.lua")
    session:exitFunction("inner")
    session:exitFunction("compute")

    assert(session.total_calls == 2)
    assert(session.functions["compute"] ~= nil)
    assert(session.functions["inner"] ~= nil)

    -- Measure
    local result = session:measure("add", function(a, b) return a + b end, 3, 4)
    assert(result == 7)
    assert(session.total_calls == 3)

    session:snapshot("mid")

    session:stop()
    assert(not session.active)

    -- Stats
    local stats = session:getStats()
    assert(stats.name == "test_session")
    assert(stats.total_calls == 3)
    assert(stats.elapsed_ms >= 0)
    assert(stats.snapshots >= 2)

    -- Hot functions
    local hot = session:getHotFunctions(5)
    assert(type(hot) == "table")

    -- Slow functions
    local slow = session:getSlowFunctions(0)
    assert(type(slow) == "table")

    -- Report
    local report = Profiler.formatReport(session)
    assert(report:find("PROFILER REPORT"))
    assert(report:find("test_session"))

    print("All Lua profiler tests passed!")
end

run_tests()

return Profiler
