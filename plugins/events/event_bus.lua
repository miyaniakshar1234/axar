-- ============================================================================
-- AXAR Lua Event Bus — Publish/subscribe event system for plugin orchestration
-- From PRD.md: "Event-driven plugin communication architecture"
-- the character of your code. the character of you.
-- ============================================================================

local EventBus = {}
EventBus.__index = EventBus

-- ============================================================================
-- Event Priority
-- ============================================================================

local Priority = {
    CRITICAL = 0,
    HIGH = 1,
    NORMAL = 2,
    LOW = 3,
    IDLE = 4,
}

EventBus.Priority = Priority

-- ============================================================================
-- Event Object
-- ============================================================================

local Event = {}
Event.__index = Event

function Event.new(name, data, source)
    local self = setmetatable({}, Event)
    self.name = name
    self.data = data or {}
    self.source = source or "unknown"
    self.timestamp = os.clock()
    self.propagating = true
    self.handled = false
    self.id = string.format("%s_%x", name, math.floor(os.clock() * 100000))
    self.metadata = {}
    return self
end

function Event:stopPropagation()
    self.propagating = false
end

function Event:markHandled()
    self.handled = true
end

function Event:setMeta(key, value)
    self.metadata[key] = value
end

function Event:getMeta(key)
    return self.metadata[key]
end

function Event:age()
    return os.clock() - self.timestamp
end

function Event:toTable()
    return {
        id = self.id,
        name = self.name,
        source = self.source,
        data = self.data,
        handled = self.handled,
        timestamp = self.timestamp,
    }
end

EventBus.Event = Event

-- ============================================================================
-- Subscriber
-- ============================================================================

local Subscriber = {}
Subscriber.__index = Subscriber

function Subscriber.new(callback, priority, once, filter)
    return setmetatable({
        callback = callback,
        priority = priority or Priority.NORMAL,
        once = once or false,
        filter = filter,
        call_count = 0,
        last_called = 0,
        active = true,
        id = string.format("sub_%x", math.floor(os.clock() * 100000) + math.random(1000)),
    }, Subscriber)
end

function Subscriber:shouldHandle(event)
    if not self.active then return false end
    if self.filter and type(self.filter) == "function" then
        return self.filter(event)
    end
    return true
end

function Subscriber:invoke(event)
    if not self:shouldHandle(event) then return false end
    self.callback(event)
    self.call_count = self.call_count + 1
    self.last_called = os.clock()
    return true
end

function Subscriber:deactivate()
    self.active = false
end

-- ============================================================================
-- Event Channel — Named event stream
-- ============================================================================

local Channel = {}
Channel.__index = Channel

function Channel.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        subscribers = {},
        history = {},
        max_history = opts.max_history or 100,
        event_count = 0,
        replay_latest = opts.replay_latest or false,
        paused = false,
    }, Channel)
end

function Channel:subscribe(subscriber)
    table.insert(self.subscribers, subscriber)
    -- Sort by priority
    table.sort(self.subscribers, function(a, b)
        return a.priority < b.priority
    end)

    -- Replay latest if configured
    if self.replay_latest and #self.history > 0 then
        local latest = self.history[#self.history]
        subscriber:invoke(latest)
    end

    return subscriber.id
end

function Channel:unsubscribe(sub_id)
    for i, sub in ipairs(self.subscribers) do
        if sub.id == sub_id then
            table.remove(self.subscribers, i)
            return true
        end
    end
    return false
end

function Channel:publish(event)
    if self.paused then return 0 end

    self.event_count = self.event_count + 1

    -- Store in history
    if #self.history >= self.max_history then
        table.remove(self.history, 1)
    end
    table.insert(self.history, event)

    -- Dispatch to subscribers
    local handled = 0
    local to_remove = {}

    for i, sub in ipairs(self.subscribers) do
        if not event.propagating then break end
        if sub:invoke(event) then
            handled = handled + 1
        end
        if sub.once then
            table.insert(to_remove, i)
        end
    end

    -- Remove one-shot subscribers (reverse order)
    for i = #to_remove, 1, -1 do
        table.remove(self.subscribers, to_remove[i])
    end

    return handled
end

function Channel:pause()
    self.paused = true
end

function Channel:resume()
    self.paused = false
end

function Channel:clear()
    self.subscribers = {}
end

function Channel:subscriberCount()
    return #self.subscribers
end

function Channel:stats()
    return {
        name = self.name,
        subscribers = #self.subscribers,
        events = self.event_count,
        history = #self.history,
        paused = self.paused,
    }
end

-- ============================================================================
-- Event Bus — Central event orchestrator
-- ============================================================================

function EventBus.new(opts)
    opts = opts or {}
    local self = setmetatable({}, EventBus)
    self.channels = {}
    self.wildcards = {}
    self.interceptors = {}
    self.event_log = {}
    self.max_log = opts.max_log or 500
    self.error_handler = opts.error_handler or function(err) print("[EventBus Error] " .. tostring(err)) end
    self.stats = {
        total_events = 0,
        total_handled = 0,
        total_errors = 0,
        total_intercepted = 0,
    }
    return self
end

function EventBus:channel(name)
    if not self.channels[name] then
        self.channels[name] = Channel.new(name)
    end
    return self.channels[name]
end

function EventBus:on(event_name, callback, opts)
    opts = opts or {}
    local sub = Subscriber.new(
        callback,
        opts.priority or Priority.NORMAL,
        opts.once or false,
        opts.filter
    )
    local ch = self:channel(event_name)
    return ch:subscribe(sub)
end

function EventBus:once(event_name, callback, opts)
    opts = opts or {}
    opts.once = true
    return self:on(event_name, callback, opts)
end

function EventBus:off(event_name, sub_id)
    local ch = self.channels[event_name]
    if ch then
        return ch:unsubscribe(sub_id)
    end
    return false
end

function EventBus:onAny(callback, priority)
    local sub = Subscriber.new(callback, priority or Priority.NORMAL)
    table.insert(self.wildcards, sub)
    return sub.id
end

function EventBus:addInterceptor(interceptor)
    table.insert(self.interceptors, interceptor)
end

function EventBus:emit(event_name, data, source)
    local event = Event.new(event_name, data, source)
    self.stats.total_events = self.stats.total_events + 1

    -- Run interceptors
    for _, interceptor in ipairs(self.interceptors) do
        local ok, result = pcall(interceptor, event)
        if not ok then
            self.stats.total_errors = self.stats.total_errors + 1
            self.error_handler(result)
        elseif result == false then
            self.stats.total_intercepted = self.stats.total_intercepted + 1
            return 0
        end
    end

    -- Log
    if #self.event_log < self.max_log then
        table.insert(self.event_log, event:toTable())
    end

    -- Channel subscribers
    local handled = 0
    local ch = self.channels[event_name]
    if ch then
        local ok, n = pcall(function() return ch:publish(event) end)
        if ok then
            handled = handled + n
        else
            self.stats.total_errors = self.stats.total_errors + 1
            self.error_handler(n)
        end
    end

    -- Wildcard subscribers
    for _, sub in ipairs(self.wildcards) do
        if event.propagating then
            local ok, _ = pcall(function() sub:invoke(event) end)
            if ok then
                handled = handled + 1
            else
                self.stats.total_errors = self.stats.total_errors + 1
            end
        end
    end

    self.stats.total_handled = self.stats.total_handled + handled
    return handled
end

function EventBus:removeChannel(name)
    self.channels[name] = nil
end

function EventBus:pauseChannel(name)
    local ch = self.channels[name]
    if ch then ch:pause() end
end

function EventBus:resumeChannel(name)
    local ch = self.channels[name]
    if ch then ch:resume() end
end

function EventBus:channelNames()
    local names = {}
    for name, _ in pairs(self.channels) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

function EventBus:channelStats()
    local result = {}
    for name, ch in pairs(self.channels) do
        result[name] = ch:stats()
    end
    return result
end

function EventBus:getStats()
    return {
        total_events = self.stats.total_events,
        total_handled = self.stats.total_handled,
        total_errors = self.stats.total_errors,
        total_intercepted = self.stats.total_intercepted,
        channels = 0,
        log_size = #self.event_log,
    }
end

function EventBus:recentEvents(n)
    n = n or 10
    local start = math.max(1, #self.event_log - n + 1)
    local result = {}
    for i = start, #self.event_log do
        table.insert(result, self.event_log[i])
    end
    return result
end

-- ============================================================================
-- Report
-- ============================================================================

function EventBus:formatReport()
    local lines = {}
    table.insert(lines, string.rep("═", 50))
    table.insert(lines, "         AXAR EVENT BUS REPORT")
    table.insert(lines, string.rep("═", 50))
    table.insert(lines, "")

    local stats = self:getStats()
    table.insert(lines, string.format("  Events:       %d", stats.total_events))
    table.insert(lines, string.format("  Handled:      %d", stats.total_handled))
    table.insert(lines, string.format("  Errors:       %d", stats.total_errors))
    table.insert(lines, string.format("  Intercepted:  %d", stats.total_intercepted))
    table.insert(lines, string.format("  Log Size:     %d", stats.log_size))
    table.insert(lines, "")

    local names = self:channelNames()
    if #names > 0 then
        table.insert(lines, "  ── Channels ─────────────────────────────")
        for _, name in ipairs(names) do
            local ch = self.channels[name]:stats()
            local status = ch.paused and "⏸" or "▶"
            table.insert(lines, string.format("  %s %-16s %d subscribers, %d events",
                status, name, ch.subscribers, ch.events))
        end
        table.insert(lines, "")
    end

    table.insert(lines, string.rep("═", 50))
    return table.concat(lines, "\n")
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Event basics
    local e = Event.new("test.event", {value = 42}, "tester")
    assert(e.name == "test.event")
    assert(e.data.value == 42)
    assert(e.source == "tester")
    assert(e.propagating == true)
    assert(e.handled == false)

    e:stopPropagation()
    assert(e.propagating == false)

    e:markHandled()
    assert(e.handled == true)

    e:setMeta("key", "val")
    assert(e:getMeta("key") == "val")

    local t = e:toTable()
    assert(t.name == "test.event")
    assert(t.source == "tester")

    -- Subscriber
    local count = 0
    local sub = Subscriber.new(function() count = count + 1 end, Priority.HIGH)
    assert(sub.active)
    assert(sub:shouldHandle(e))
    sub:invoke(Event.new("x"))
    assert(count == 1)
    sub:deactivate()
    assert(not sub:shouldHandle(e))

    -- Channel
    local ch = Channel.new("test_channel")
    local ch_count = 0
    local sub1 = Subscriber.new(function() ch_count = ch_count + 1 end)
    ch:subscribe(sub1)
    assert(ch:subscriberCount() == 1)

    local handled = ch:publish(Event.new("test"))
    assert(handled == 1)
    assert(ch_count == 1)

    -- Channel pause
    ch:pause()
    handled = ch:publish(Event.new("test2"))
    assert(handled == 0)

    ch:resume()
    handled = ch:publish(Event.new("test3"))
    assert(handled == 1)

    -- Channel stats
    local st = ch:stats()
    assert(st.name == "test_channel")
    assert(st.subscribers == 1)
    assert(st.events > 0)

    -- Event Bus
    local bus = EventBus.new()
    local bus_count = 0
    bus:on("file.changed", function(evt)
        bus_count = bus_count + 1
    end)

    local n = bus:emit("file.changed", {path = "/test"}, "scanner")
    assert(n >= 1)
    assert(bus_count == 1)

    -- Bus once
    local once_count = 0
    bus:once("one.time", function() once_count = once_count + 1 end)
    bus:emit("one.time")
    bus:emit("one.time")
    assert(once_count == 1)

    -- Bus wildcard
    local wild_count = 0
    bus:onAny(function() wild_count = wild_count + 1 end)
    bus:emit("any.event")
    assert(wild_count >= 1)

    -- Bus interceptor
    local intercepted = false
    bus:addInterceptor(function(event)
        if event.name == "blocked.event" then
            intercepted = true
            return false
        end
        return true
    end)
    n = bus:emit("blocked.event")
    assert(n == 0)
    assert(intercepted)

    -- Bus priority
    local order = {}
    local bus2 = EventBus.new()
    bus2:on("ordered", function() table.insert(order, "normal") end, {priority = Priority.NORMAL})
    bus2:on("ordered", function() table.insert(order, "high") end, {priority = Priority.HIGH})
    bus2:on("ordered", function() table.insert(order, "critical") end, {priority = Priority.CRITICAL})
    bus2:emit("ordered")
    assert(order[1] == "critical")
    assert(order[2] == "high")
    assert(order[3] == "normal")

    -- Bus unsubscribe
    local sub_id = bus:on("temp", function() end)
    assert(bus:off("temp", sub_id))

    -- Bus stats
    local bstats = bus:getStats()
    assert(bstats.total_events > 0)

    -- Bus channel names
    local names = bus:channelNames()
    assert(#names > 0)

    -- Bus report
    local report = bus:formatReport()
    assert(report:find("EVENT BUS"))

    -- Bus recent events
    local recent = bus:recentEvents(3)
    assert(#recent > 0)

    -- Subscriber filter
    local filtered_count = 0
    local bus3 = EventBus.new()
    bus3:on("filtered", function() filtered_count = filtered_count + 1 end, {
        filter = function(evt) return evt.data.important == true end
    })
    bus3:emit("filtered", {important = false})
    assert(filtered_count == 0)
    bus3:emit("filtered", {important = true})
    assert(filtered_count == 1)

    -- Stop propagation
    local prop_count = 0
    local bus4 = EventBus.new()
    bus4:on("stop", function(evt)
        prop_count = prop_count + 1
        evt:stopPropagation()
    end, {priority = Priority.HIGH})
    bus4:on("stop", function() prop_count = prop_count + 1 end, {priority = Priority.LOW})
    bus4:emit("stop")
    assert(prop_count == 1)

    print("All Lua event bus tests passed!")
end

run_tests()

return EventBus
