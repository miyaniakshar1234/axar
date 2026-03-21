-- ============================================================================
-- AXAR Lua Event System — Publish/Subscribe event bus with middleware
-- From PRD.md: "Event-driven architecture for component communication"
-- the character of your code. the character of you.
-- ============================================================================

local EventSystem = {}
EventSystem.__index = EventSystem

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

EventSystem.Priority = Priority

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
    self.datetime = os.date("%Y-%m-%d %H:%M:%S")
    self.id = math.random(100000, 999999)
    self.cancelled = false
    self.propagation_stopped = false
    self.handled = false
    self.result = nil
    self.tags = {}
    self.meta = {}
    return self
end

function Event:cancel()
    self.cancelled = true
end

function Event:stopPropagation()
    self.propagation_stopped = true
end

function Event:setResult(result)
    self.result = result
    self.handled = true
end

function Event:addTag(tag)
    self.tags[tag] = true
end

function Event:hasTag(tag)
    return self.tags[tag] == true
end

function Event:setMeta(key, value)
    self.meta[key] = value
end

function Event:getMeta(key, default)
    if self.meta[key] ~= nil then
        return self.meta[key]
    end
    return default
end

function Event:toTable()
    return {
        name = self.name,
        source = self.source,
        timestamp = self.datetime,
        id = self.id,
        cancelled = self.cancelled,
        handled = self.handled,
        data = self.data,
    }
end

EventSystem.Event = Event

-- ============================================================================
-- Subscription
-- ============================================================================

local Subscription = {}
Subscription.__index = Subscription

function Subscription.new(event_name, handler, options)
    options = options or {}
    local self = setmetatable({}, Subscription)
    self.event_name = event_name
    self.handler = handler
    self.priority = options.priority or Priority.NORMAL
    self.once = options.once or false
    self.filter = options.filter or nil
    self.group = options.group or nil
    self.enabled = true
    self.call_count = 0
    self.max_calls = options.max_calls or nil
    self.id = math.random(100000, 999999)
    self.created_at = os.clock()
    return self
end

function Subscription:disable()
    self.enabled = false
end

function Subscription:enable()
    self.enabled = true
end

function Subscription:shouldHandle(event)
    if not self.enabled then return false end
    if self.max_calls and self.call_count >= self.max_calls then return false end
    if self.filter and not self.filter(event) then return false end
    return true
end

-- ============================================================================
-- Event Bus
-- ============================================================================

local EventBus = {}
EventBus.__index = EventBus

function EventBus.new(name)
    local self = setmetatable({}, EventBus)
    self.name = name or "default"
    self.subscriptions = {}
    self.middleware = {}
    self.history = {}
    self.max_history = 1000
    self.stats = {
        events_emitted = 0,
        events_handled = 0,
        events_cancelled = 0,
        by_event = {},
    }
    self.dead_letter = {}
    self.interceptors = {}
    self.paused = false
    return self
end

function EventBus:on(event_name, handler, options)
    local sub = Subscription.new(event_name, handler, options)
    if not self.subscriptions[event_name] then
        self.subscriptions[event_name] = {}
    end
    table.insert(self.subscriptions[event_name], sub)
    -- Sort by priority
    table.sort(self.subscriptions[event_name], function(a, b)
        return a.priority < b.priority
    end)
    return sub
end

function EventBus:once(event_name, handler, options)
    options = options or {}
    options.once = true
    return self:on(event_name, handler, options)
end

function EventBus:off(event_name, sub_id)
    local subs = self.subscriptions[event_name]
    if not subs then return false end
    for i, sub in ipairs(subs) do
        if sub.id == sub_id then
            table.remove(subs, i)
            return true
        end
    end
    return false
end

function EventBus:offAll(event_name)
    if event_name then
        self.subscriptions[event_name] = nil
    else
        self.subscriptions = {}
    end
end

function EventBus:emit(event_name, data, source)
    if self.paused then return nil end

    local event = Event.new(event_name, data, source)
    self.stats.events_emitted = self.stats.events_emitted + 1
    self.stats.by_event[event_name] = (self.stats.by_event[event_name] or 0) + 1

    -- Run middleware
    for _, mw in ipairs(self.middleware) do
        local ok, err = pcall(mw, event)
        if not ok then
            -- Middleware error, continue
        end
        if event.cancelled then
            self.stats.events_cancelled = self.stats.events_cancelled + 1
            return event
        end
    end

    -- Run interceptors
    for _, interceptor in ipairs(self.interceptors) do
        local ok, result = pcall(interceptor, event)
        if ok and result == false then
            event:cancel()
            self.stats.events_cancelled = self.stats.events_cancelled + 1
            return event
        end
    end

    -- Dispatch to subscribers
    local subs = self.subscriptions[event_name] or {}
    local wildcard_subs = self.subscriptions["*"] or {}
    local all_subs = {}
    for _, s in ipairs(subs) do table.insert(all_subs, s) end
    for _, s in ipairs(wildcard_subs) do table.insert(all_subs, s) end

    -- Sort combined subscribers by priority
    table.sort(all_subs, function(a, b) return a.priority < b.priority end)

    local handled = false
    local to_remove = {}

    for _, sub in ipairs(all_subs) do
        if event.propagation_stopped then break end
        if sub:shouldHandle(event) then
            local ok, err = pcall(sub.handler, event)
            if ok then
                sub.call_count = sub.call_count + 1
                handled = true
                self.stats.events_handled = self.stats.events_handled + 1
            end
            if sub.once then
                table.insert(to_remove, {event_name = sub.event_name, id = sub.id})
            end
            if sub.max_calls and sub.call_count >= sub.max_calls then
                table.insert(to_remove, {event_name = sub.event_name, id = sub.id})
            end
        end
    end

    -- Remove once/exhausted subscriptions
    for _, info in ipairs(to_remove) do
        self:off(info.event_name, info.id)
    end

    -- Dead letter queue for unhandled events
    if not handled then
        table.insert(self.dead_letter, event:toTable())
        if #self.dead_letter > 100 then
            table.remove(self.dead_letter, 1)
        end
    end

    -- Record history
    table.insert(self.history, event:toTable())
    while #self.history > self.max_history do
        table.remove(self.history, 1)
    end

    return event
end

function EventBus:use(middleware)
    table.insert(self.middleware, middleware)
end

function EventBus:intercept(interceptor)
    table.insert(self.interceptors, interceptor)
end

function EventBus:pause()
    self.paused = true
end

function EventBus:resume()
    self.paused = false
end

function EventBus:listenerCount(event_name)
    if event_name then
        return #(self.subscriptions[event_name] or {})
    end
    local total = 0
    for _, subs in pairs(self.subscriptions) do
        total = total + #subs
    end
    return total
end

function EventBus:eventNames()
    local names = {}
    for name, _ in pairs(self.subscriptions) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

function EventBus:getHistory(event_name, limit)
    limit = limit or 50
    local result = {}
    for i = #self.history, 1, -1 do
        if not event_name or self.history[i].name == event_name then
            table.insert(result, self.history[i])
            if #result >= limit then break end
        end
    end
    return result
end

function EventBus:getStats()
    return {
        name = self.name,
        events_emitted = self.stats.events_emitted,
        events_handled = self.stats.events_handled,
        events_cancelled = self.stats.events_cancelled,
        total_listeners = self:listenerCount(),
        event_types = #self:eventNames(),
        history_size = #self.history,
        dead_letters = #self.dead_letter,
        paused = self.paused,
        by_event = self.stats.by_event,
    }
end

function EventBus:clearHistory()
    self.history = {}
    self.dead_letter = {}
end

EventSystem.EventBus = EventBus

-- ============================================================================
-- Event Emitter Mixin — Add event capabilities to any table
-- ============================================================================

local EventEmitter = {}
EventEmitter.__index = EventEmitter

function EventEmitter.new()
    return setmetatable({
        _bus = EventBus.new("emitter"),
    }, EventEmitter)
end

function EventEmitter:on(name, handler, options)
    return self._bus:on(name, handler, options)
end

function EventEmitter:once(name, handler)
    return self._bus:once(name, handler)
end

function EventEmitter:off(name, id)
    return self._bus:off(name, id)
end

function EventEmitter:emit(name, data)
    return self._bus:emit(name, data, "emitter")
end

function EventEmitter:listenerCount(name)
    return self._bus:listenerCount(name)
end

EventSystem.EventEmitter = EventEmitter

-- ============================================================================
-- Mediator — Event-based request/response pattern
-- ============================================================================

local Mediator = {}
Mediator.__index = Mediator

function Mediator.new()
    return setmetatable({
        handlers = {},
    }, Mediator)
end

function Mediator:register(request_type, handler)
    self.handlers[request_type] = handler
end

function Mediator:send(request_type, data)
    local handler = self.handlers[request_type]
    if not handler then
        return nil, "No handler for: " .. request_type
    end
    local ok, result = pcall(handler, data)
    if not ok then
        return nil, result
    end
    return result
end

function Mediator:has(request_type)
    return self.handlers[request_type] ~= nil
end

function Mediator:unregister(request_type)
    self.handlers[request_type] = nil
end

function Mediator:listRequests()
    local names = {}
    for name, _ in pairs(self.handlers) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

EventSystem.Mediator = Mediator

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Event
    local ev = Event.new("test", {value = 42}, "unit-test")
    assert(ev.name == "test")
    assert(ev.data.value == 42)
    assert(ev.source == "unit-test")
    assert(not ev.cancelled)
    assert(not ev.handled)

    ev:cancel()
    assert(ev.cancelled)

    ev:setResult("done")
    assert(ev.handled)
    assert(ev.result == "done")

    ev:addTag("important")
    assert(ev:hasTag("important"))
    assert(not ev:hasTag("missing"))

    ev:setMeta("key", "value")
    assert(ev:getMeta("key") == "value")
    assert(ev:getMeta("missing", "default") == "default")

    local tbl = ev:toTable()
    assert(tbl.name == "test")
    assert(tbl.id == ev.id)

    -- Subscription
    local sub = Subscription.new("click", function() end, {
        priority = Priority.HIGH,
        once = false,
        group = "ui",
    })
    assert(sub.event_name == "click")
    assert(sub.priority == Priority.HIGH)
    assert(sub.group == "ui")
    assert(sub.enabled)

    sub:disable()
    assert(not sub.enabled)
    sub:enable()
    assert(sub.enabled)

    -- EventBus basic
    local bus = EventBus.new("test-bus")
    local received = {}
    bus:on("greet", function(e) table.insert(received, e.data.msg) end)
    bus:emit("greet", {msg = "hello"})
    assert(#received == 1)
    assert(received[1] == "hello")

    -- Multiple listeners
    local count = 0
    bus:on("count", function() count = count + 1 end)
    bus:on("count", function() count = count + 10 end)
    bus:emit("count")
    assert(count == 11)

    -- Once
    local once_count = 0
    bus:once("once_event", function() once_count = once_count + 1 end)
    bus:emit("once_event")
    bus:emit("once_event")
    assert(once_count == 1)

    -- Priority ordering
    local order = {}
    local bus2 = EventBus.new()
    bus2:on("ordered", function() table.insert(order, "normal") end, {priority = Priority.NORMAL})
    bus2:on("ordered", function() table.insert(order, "high") end, {priority = Priority.HIGH})
    bus2:on("ordered", function() table.insert(order, "critical") end, {priority = Priority.CRITICAL})
    bus2:emit("ordered")
    assert(order[1] == "critical")
    assert(order[2] == "high")
    assert(order[3] == "normal")

    -- Wildcard
    local wild_count = 0
    bus:on("*", function() wild_count = wild_count + 1 end)
    bus:emit("any_event")
    assert(wild_count == 1)

    -- Stop propagation
    local bus3 = EventBus.new()
    local prop_order = {}
    bus3:on("stop_test", function(e)
        table.insert(prop_order, "first")
        e:stopPropagation()
    end, {priority = Priority.HIGH})
    bus3:on("stop_test", function()
        table.insert(prop_order, "second")
    end, {priority = Priority.LOW})
    bus3:emit("stop_test")
    assert(#prop_order == 1)
    assert(prop_order[1] == "first")

    -- Filter
    local bus4 = EventBus.new()
    local filtered_count = 0
    bus4:on("filter_test", function() filtered_count = filtered_count + 1 end, {
        filter = function(e) return e.data.pass == true end,
    })
    bus4:emit("filter_test", {pass = false})
    assert(filtered_count == 0)
    bus4:emit("filter_test", {pass = true})
    assert(filtered_count == 1)

    -- Middleware
    local bus5 = EventBus.new()
    local mw_called = false
    bus5:use(function(event)
        mw_called = true
        event:setMeta("mw", true)
    end)
    bus5:on("mw_test", function() end)
    bus5:emit("mw_test")
    assert(mw_called)

    -- Interceptor
    local bus6 = EventBus.new()
    bus6:intercept(function(event)
        if event.data.block then return false end
    end)
    local intercept_count = 0
    bus6:on("intercept_test", function() intercept_count = intercept_count + 1 end)
    bus6:emit("intercept_test", {block = true})
    assert(intercept_count == 0)
    bus6:emit("intercept_test", {block = false})
    assert(intercept_count == 1)

    -- Pause/Resume
    local bus7 = EventBus.new()
    local pause_count = 0
    bus7:on("pause_test", function() pause_count = pause_count + 1 end)
    bus7:pause()
    bus7:emit("pause_test")
    assert(pause_count == 0)
    bus7:resume()
    bus7:emit("pause_test")
    assert(pause_count == 1)

    -- off / offAll
    local bus8 = EventBus.new()
    local off_count = 0
    local sub_r = bus8:on("off_test", function() off_count = off_count + 1 end)
    bus8:emit("off_test")
    assert(off_count == 1)
    bus8:off("off_test", sub_r.id)
    bus8:emit("off_test")
    assert(off_count == 1)

    bus8:on("x", function() end)
    bus8:on("y", function() end)
    bus8:offAll()
    assert(bus8:listenerCount() == 0)

    -- History
    local bus9 = EventBus.new()
    bus9:on("hist", function() end)
    bus9:emit("hist", {n = 1})
    bus9:emit("hist", {n = 2})
    local hist = bus9:getHistory("hist")
    assert(#hist == 2)
    bus9:clearHistory()
    assert(#bus9:getHistory() == 0)

    -- Stats
    local stats = bus:getStats()
    assert(stats.events_emitted > 0)
    assert(stats.name == "test-bus")

    -- Event names
    local names = bus:eventNames()
    assert(#names > 0)

    -- Listener count
    assert(bus:listenerCount("greet") >= 1)
    assert(bus:listenerCount() > 0)

    -- Max calls
    local bus10 = EventBus.new()
    local max_count = 0
    bus10:on("max_test", function() max_count = max_count + 1 end, {max_calls = 2})
    bus10:emit("max_test")
    bus10:emit("max_test")
    bus10:emit("max_test")
    assert(max_count == 2)

    -- Dead letter
    local bus11 = EventBus.new()
    bus11:emit("nobody_listens")
    assert(#bus11.dead_letter == 1)

    -- EventEmitter
    local emitter = EventEmitter.new()
    local emit_count = 0
    emitter:on("action", function() emit_count = emit_count + 1 end)
    emitter:emit("action")
    assert(emit_count == 1)
    assert(emitter:listenerCount("action") == 1)

    -- Mediator
    local mediator = Mediator.new()
    mediator:register("get_user", function(data)
        return {name = "AXAR", id = data.id}
    end)

    assert(mediator:has("get_user"))
    local result = mediator:send("get_user", {id = 1})
    assert(result.name == "AXAR")

    local r2, err = mediator:send("unknown")
    assert(r2 == nil)
    assert(err:find("No handler"))

    mediator:unregister("get_user")
    assert(not mediator:has("get_user"))

    local requests = mediator:listRequests()
    assert(type(requests) == "table")

    print("All Lua event system tests passed!")
end

run_tests()

return EventSystem
