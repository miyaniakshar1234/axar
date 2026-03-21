-- AXAR Lua Pub/Sub Emitter — Event-driven messaging system
-- From PRD.md: "Plugin lifecycle events and inter-component messaging"

local PubSubEmitter = {}
PubSubEmitter.__index = PubSubEmitter

-- PubSub Event
local PubSubEvent = {}
PubSubEvent.__index = PubSubEvent

function PubSubEvent.new(name, data, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        data = data or {},
        source = opts.source or "unknown",
        timestamp = os.clock(),
        propagating = true,
        handled = false,
        id = tostring(os.clock()) .. "_" .. name,
    }, PubSubEvent)
end

function PubSubEvent:stopPropagation() self.propagating = false end
function PubSubEvent:markHandled() self.handled = true end
function PubSubEvent:age() return os.clock() - self.timestamp end

-- Subscription
local Subscription = {}
Subscription.__index = Subscription

function Subscription.new(event_name, handler, opts)
    opts = opts or {}
    return setmetatable({
        event_name = event_name,
        handler = handler,
        priority = opts.priority or 0,
        once = opts.once or false,
        filter = opts.filter,
        active = true,
        call_count = 0,
        last_called = 0,
        id = tostring(os.clock()) .. "_sub",
    }, Subscription)
end

function Subscription:canHandle(event)
    if not self.active then return false end
    if self.filter and not self.filter(event) then return false end
    return true
end

function Subscription:invoke(event)
    self.call_count = self.call_count + 1
    self.last_called = os.clock()
    self.handler(event)
    if self.once then self.active = false end
end

-- PubSub Emitter
function PubSubEmitter.new(opts)
    opts = opts or {}
    return setmetatable({
        subscriptions = {},
        wildcards = {},
        middleware = {},
        history = {},
        max_history = opts.max_history or 100,

        -- Stats
        total_published = 0,
        total_delivered = 0,
        total_errors = 0,
        created_at = os.clock(),
    }, PubSubEmitter)
end

function PubSubEmitter:subscribe(event_name, handler, opts)
    opts = opts or {}
    local sub = Subscription.new(event_name, handler, opts)
    if not self.subscriptions[event_name] then
        self.subscriptions[event_name] = {}
    end
    table.insert(self.subscriptions[event_name], sub)
    table.sort(self.subscriptions[event_name], function(a, b)
        return a.priority > b.priority
    end)
    return sub.id
end

function PubSubEmitter:subscribeOnce(event_name, handler, opts)
    opts = opts or {}
    opts.once = true
    return self:subscribe(event_name, handler, opts)
end

function PubSubEmitter:subscribeAll(handler)
    table.insert(self.wildcards, Subscription.new("*", handler))
end

function PubSubEmitter:unsubscribe(event_name, sub_id)
    local list = self.subscriptions[event_name]
    if not list then return false end
    for i, s in ipairs(list) do
        if s.id == sub_id then
            table.remove(list, i)
            return true
        end
    end
    return false
end

function PubSubEmitter:removeAll(event_name)
    if event_name then
        self.subscriptions[event_name] = {}
    else
        self.subscriptions = {}
        self.wildcards = {}
    end
end

function PubSubEmitter:useMiddleware(mw_fn)
    table.insert(self.middleware, mw_fn)
end

function PubSubEmitter:publish(event_name, data, opts)
    self.total_published = self.total_published + 1
    local event = PubSubEvent.new(event_name, data, opts)

    -- Middleware
    for _, mw in ipairs(self.middleware) do
        local ok, err = pcall(mw, event)
        if not ok then self.total_errors = self.total_errors + 1 end
        if not event.propagating then return 0 end
    end

    -- History
    table.insert(self.history, {
        name = event.name,
        timestamp = event.timestamp,
        delivered = false,
    })
    if #self.history > self.max_history then
        table.remove(self.history, 1)
    end

    local delivered = 0

    -- Named subscriptions
    local list = self.subscriptions[event_name]
    if list then
        local to_remove = {}
        for i, sub in ipairs(list) do
            if not event.propagating then break end
            if sub:canHandle(event) then
                local ok, err = pcall(sub.invoke, sub, event)
                if ok then
                    delivered = delivered + 1
                else
                    self.total_errors = self.total_errors + 1
                end
                if sub.once and not sub.active then
                    table.insert(to_remove, i)
                end
            end
        end
        for i = #to_remove, 1, -1 do
            table.remove(list, to_remove[i])
        end
    end

    -- Wildcards
    for _, sub in ipairs(self.wildcards) do
        if event.propagating and sub:canHandle(event) then
            local ok, err = pcall(sub.invoke, sub, event)
            if ok then delivered = delivered + 1
            else self.total_errors = self.total_errors + 1 end
        end
    end

    self.total_delivered = self.total_delivered + delivered
    self.history[#self.history].delivered = delivered > 0
    return delivered
end

function PubSubEmitter:subscriberCount(event_name)
    if event_name then
        local list = self.subscriptions[event_name]
        return list and #list or 0
    end
    local total = #self.wildcards
    for _, list in pairs(self.subscriptions) do
        total = total + #list
    end
    return total
end

function PubSubEmitter:channels()
    local names = {}
    for name, _ in pairs(self.subscriptions) do
        table.insert(names, name)
    end
    return names
end

function PubSubEmitter:getHistory(filter_name)
    if not filter_name then return self.history end
    local filtered = {}
    for _, entry in ipairs(self.history) do
        if entry.name == filter_name then
            table.insert(filtered, entry)
        end
    end
    return filtered
end

function PubSubEmitter:getStats()
    return {
        total_published = self.total_published,
        total_delivered = self.total_delivered,
        total_errors = self.total_errors,
        subscriber_count = self:subscriberCount(),
        channel_count = #self:channels(),
        history_size = #self.history,
        uptime = os.clock() - self.created_at,
    }
end

function PubSubEmitter:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR PUB/SUB EMITTER REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Published:    %d", st.total_published))
    table.insert(lines, string.format("  Delivered:    %d", st.total_delivered))
    table.insert(lines, string.format("  Errors:       %d", st.total_errors))
    table.insert(lines, string.format("  Subscribers:  %d", st.subscriber_count))
    table.insert(lines, string.format("  Channels:     %d", st.channel_count))
    table.insert(lines, string.format("  History:      %d entries", st.history_size))
    local health = "🟢 Healthy"
    if st.total_errors > 0 then health = "🟡 Some Errors" end
    if st.total_errors > st.total_published * 0.1 then health = "🔴 High Error Rate" end
    table.insert(lines, string.format("\n  Health: %s", health))
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local ps = PubSubEmitter.new()

    -- Basic subscribe/publish
    local received = nil
    ps:subscribe("test", function(e) received = e.data.msg end)
    ps:publish("test", {msg = "hello"})
    assert(received == "hello")

    -- Multiple
    local count = 0
    ps:subscribe("multi", function(e) count = count + 1 end)
    ps:subscribe("multi", function(e) count = count + 1 end)
    ps:publish("multi")
    assert(count == 2)

    -- Once
    local once_count = 0
    ps:subscribeOnce("once_ev", function(e) once_count = once_count + 1 end)
    ps:publish("once_ev")
    ps:publish("once_ev")
    assert(once_count == 1)

    -- Priority
    local order = {}
    ps:subscribe("prio", function(e) table.insert(order, "low") end, {priority = 1})
    ps:subscribe("prio", function(e) table.insert(order, "high") end, {priority = 10})
    ps:publish("prio")
    assert(order[1] == "high")

    -- Stop propagation
    local prop = {}
    ps:subscribe("stop", function(e)
        table.insert(prop, "first")
        e:stopPropagation()
    end, {priority = 10})
    ps:subscribe("stop", function(e) table.insert(prop, "second") end, {priority = 1})
    ps:publish("stop")
    assert(#prop == 1)

    -- Wildcard
    local wild = {}
    ps:subscribeAll(function(e) table.insert(wild, e.name) end)
    ps:publish("any1")
    ps:publish("any2")
    assert(#wild >= 2)

    -- Unsubscribe
    local sid = ps:subscribe("temp", function(e) end)
    assert(ps:subscriberCount("temp") > 0)
    ps:unsubscribe("temp", sid)

    -- RemoveAll
    ps:subscribe("del", function(e) end)
    ps:removeAll("del")
    assert(ps:subscriberCount("del") == 0)

    -- Middleware
    local mw_hit = false
    ps:useMiddleware(function(e) mw_hit = true end)
    ps:publish("mw_ev")
    assert(mw_hit)

    -- History
    assert(#ps:getHistory() > 0)

    -- Stats
    local st = ps:getStats()
    assert(st.total_published > 0)

    -- Report
    assert(ps:formatReport():find("PUB/SUB"))

    -- Channels
    assert(#ps:channels() > 0)

    print("All Lua pub/sub emitter tests passed!")
end

run_tests()
return PubSubEmitter
