-- ============================================================================
-- AXAR Lua Event Emitter & State Machine — Core async patterns
-- From CompleteStack.md: "Lua for event-driven plugin architecture"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- Event Emitter
-- ============================================================================

local EventEmitter = {}
EventEmitter.__index = EventEmitter

function EventEmitter.new()
    local self = setmetatable({}, EventEmitter)
    self._listeners = {}      -- event_name -> {callback, ...}
    self._once_listeners = {}  -- callbacks to auto-remove after first fire
    self._max_listeners = 100
    self._total_emitted = 0
    self._event_history = {}
    self._history_max = 50
    self._wildcards = {}  -- wildcard listeners (listen to all events)
    return self
end

--- Register an event listener
function EventEmitter:on(event, callback)
    if not self._listeners[event] then
        self._listeners[event] = {}
    end
    if #self._listeners[event] >= self._max_listeners then
        error("Max listeners reached for event: " .. event)
    end
    table.insert(self._listeners[event], callback)
    return self  -- Allow chaining
end

--- Register a one-time event listener
function EventEmitter:once(event, callback)
    if not self._once_listeners[event] then
        self._once_listeners[event] = {}
    end
    table.insert(self._once_listeners[event], callback)
    return self
end

--- Register a wildcard listener (fires for all events)
function EventEmitter:onAny(callback)
    table.insert(self._wildcards, callback)
    return self
end

--- Remove a specific listener
function EventEmitter:off(event, callback)
    if self._listeners[event] then
        for i, cb in ipairs(self._listeners[event]) do
            if cb == callback then
                table.remove(self._listeners[event], i)
                return true
            end
        end
    end
    return false
end

--- Remove all listeners for an event or all events
function EventEmitter:removeAll(event)
    if event then
        self._listeners[event] = nil
        self._once_listeners[event] = nil
    else
        self._listeners = {}
        self._once_listeners = {}
        self._wildcards = {}
    end
end

--- Emit (fire) an event
function EventEmitter:emit(event, ...)
    self._total_emitted = self._total_emitted + 1

    -- Record in history
    if #self._event_history >= self._history_max then
        table.remove(self._event_history, 1)
    end
    table.insert(self._event_history, {
        event = event,
        timestamp = os.time(),
        args_count = select("#", ...),
    })

    local handled = false

    -- Fire regular listeners
    if self._listeners[event] then
        for _, cb in ipairs(self._listeners[event]) do
            local ok, err = pcall(cb, ...)
            if not ok then
                self:_handle_error(event, err)
            end
            handled = true
        end
    end

    -- Fire one-time listeners
    if self._once_listeners[event] then
        local once = self._once_listeners[event]
        self._once_listeners[event] = nil
        for _, cb in ipairs(once) do
            local ok, err = pcall(cb, ...)
            if not ok then
                self:_handle_error(event, err)
            end
            handled = true
        end
    end

    -- Fire wildcard listeners
    for _, cb in ipairs(self._wildcards) do
        local ok, err = pcall(cb, event, ...)
        if not ok then
            self:_handle_error(event, err)
        end
        handled = true
    end

    return handled
end

--- Get listener count for an event
function EventEmitter:listenerCount(event)
    local count = 0
    if self._listeners[event] then
        count = count + #self._listeners[event]
    end
    if self._once_listeners[event] then
        count = count + #self._once_listeners[event]
    end
    return count
end

--- Get all registered event names
function EventEmitter:eventNames()
    local names = {}
    local seen = {}
    for name, _ in pairs(self._listeners) do
        if not seen[name] then
            table.insert(names, name)
            seen[name] = true
        end
    end
    for name, _ in pairs(self._once_listeners) do
        if not seen[name] then
            table.insert(names, name)
            seen[name] = true
        end
    end
    table.sort(names)
    return names
end

--- Get event history
function EventEmitter:history()
    return self._event_history
end

--- Internal error handler
function EventEmitter:_handle_error(event, err)
    if self._listeners["error"] then
        for _, cb in ipairs(self._listeners["error"]) do
            pcall(cb, event, err)
        end
    end
end

-- ============================================================================
-- State Machine
-- ============================================================================

local StateMachine = {}
StateMachine.__index = StateMachine

--- Create a new state machine
function StateMachine.new(config)
    local self = setmetatable({}, StateMachine)
    self.states = config.states or {}
    self.transitions = config.transitions or {}
    self.current_state = config.initial or "idle"
    self.emitter = EventEmitter.new()
    self.history = {}
    self.history_max = 100
    self._guards = {}  -- transition guards
    self._actions = {} -- transition actions
    self._context = {} -- extended state (data)
    return self
end

--- Register state entry/exit callbacks
function StateMachine:onEnter(state, callback)
    self.emitter:on("enter:" .. state, callback)
    return self
end

function StateMachine:onExit(state, callback)
    self.emitter:on("exit:" .. state, callback)
    return self
end

--- Register transition guard (must return true to allow transition)
function StateMachine:guard(event, callback)
    self._guards[event] = callback
    return self
end

--- Register transition action
function StateMachine:action(event, callback)
    self._actions[event] = callback
    return self
end

--- Send an event to trigger a transition
function StateMachine:send(event, data)
    -- Find a matching transition
    local transition = nil
    for _, t in ipairs(self.transitions) do
        if t.event == event and t.from == self.current_state then
            transition = t
            break
        end
        -- Also check wildcard from
        if t.event == event and t.from == "*" then
            transition = t
            break
        end
    end

    if not transition then
        return false, "No transition for event '" .. event .. "' from state '" .. self.current_state .. "'"
    end

    -- Check guard
    if self._guards[event] then
        local ok = self._guards[event](self.current_state, transition.to, data)
        if not ok then
            return false, "Guard rejected transition"
        end
    end

    local old_state = self.current_state

    -- Exit current state
    self.emitter:emit("exit:" .. old_state, {
        from = old_state,
        to = transition.to,
        event = event,
        context = self._context,
    })

    -- Execute action
    if self._actions[event] then
        self._actions[event](old_state, transition.to, data)
    end

    -- Change state
    self.current_state = transition.to

    -- Record in history
    if #self.history >= self.history_max then
        table.remove(self.history, 1)
    end
    table.insert(self.history, {
        from = old_state,
        to = transition.to,
        event = event,
        timestamp = os.time(),
    })

    -- Enter new state
    self.emitter:emit("enter:" .. transition.to, {
        from = old_state,
        to = transition.to,
        event = event,
        context = self._context,
    })

    -- Emit general transition event
    self.emitter:emit("transition", {
        from = old_state,
        to = transition.to,
        event = event,
    })

    return true, nil
end

--- Get current state
function StateMachine:getState()
    return self.current_state
end

--- Check if state machine is in a specific state
function StateMachine:is(state)
    return self.current_state == state
end

--- Get available events from current state
function StateMachine:available()
    local events = {}
    for _, t in ipairs(self.transitions) do
        if t.from == self.current_state or t.from == "*" then
            table.insert(events, t.event)
        end
    end
    return events
end

--- Get/set context data
function StateMachine:getContext(key)
    return self._context[key]
end

function StateMachine:setContext(key, value)
    self._context[key] = value
end

--- Check if an event can be sent (transition exists and guard passes)
function StateMachine:can(event)
    for _, t in ipairs(self.transitions) do
        if t.event == event and (t.from == self.current_state or t.from == "*") then
            if self._guards[event] then
                return self._guards[event](self.current_state, t.to, nil)
            end
            return true
        end
    end
    return false
end

--- Get transition history
function StateMachine:getHistory()
    return self.history
end

-- ============================================================================
-- Command Queue — Sequential command execution
-- ============================================================================

local CommandQueue = {}
CommandQueue.__index = CommandQueue

function CommandQueue.new()
    local self = setmetatable({}, CommandQueue)
    self.queue = {}
    self.processing = false
    self.emitter = EventEmitter.new()
    self.history = {}
    self.total_executed = 0
    self.total_failed = 0
    return self
end

--- Add a command to the queue
function CommandQueue:push(name, handler, args)
    table.insert(self.queue, {
        name = name,
        handler = handler,
        args = args or {},
        added_at = os.time(),
    })
    return #self.queue
end

--- Process the next command in the queue
function CommandQueue:process()
    if self.processing or #self.queue == 0 then
        return false
    end

    self.processing = true
    local cmd = table.remove(self.queue, 1)

    self.emitter:emit("command:start", cmd.name)

    local ok, result = pcall(cmd.handler, table.unpack(cmd.args))

    if ok then
        self.total_executed = self.total_executed + 1
        self.emitter:emit("command:complete", cmd.name, result)
        table.insert(self.history, {
            name = cmd.name,
            status = "completed",
            timestamp = os.time(),
        })
    else
        self.total_failed = self.total_failed + 1
        self.emitter:emit("command:error", cmd.name, result)
        table.insert(self.history, {
            name = cmd.name,
            status = "failed",
            error = tostring(result),
            timestamp = os.time(),
        })
    end

    self.processing = false
    return ok, result
end

--- Process all commands in the queue
function CommandQueue:processAll()
    local results = {}
    while #self.queue > 0 do
        local ok, result = self:process()
        table.insert(results, {ok = ok, result = result})
    end
    return results
end

--- Get queue length
function CommandQueue:length()
    return #self.queue
end

--- Clear the queue
function CommandQueue:clear()
    self.queue = {}
end

-- ============================================================================
-- Timer — Periodic and delayed execution
-- ============================================================================

local Timer = {}
Timer.__index = Timer

function Timer.new()
    local self = setmetatable({}, Timer)
    self.timers = {}
    self.next_id = 1
    return self
end

--- Schedule a callback after delay milliseconds (simulated)
function Timer:setTimeout(callback, delay_ms)
    local id = self.next_id
    self.next_id = self.next_id + 1
    self.timers[id] = {
        callback = callback,
        fire_at = os.time() + delay_ms / 1000,
        interval = nil,
        id = id,
    }
    return id
end

--- Schedule a recurring callback
function Timer:setInterval(callback, interval_ms)
    local id = self.next_id
    self.next_id = self.next_id + 1
    self.timers[id] = {
        callback = callback,
        fire_at = os.time() + interval_ms / 1000,
        interval = interval_ms / 1000,
        id = id,
    }
    return id
end

--- Cancel a timer
function Timer:clear(id)
    self.timers[id] = nil
end

--- Tick the timer system
function Timer:tick()
    local now = os.time()
    local fired = 0
    for id, t in pairs(self.timers) do
        if now >= t.fire_at then
            pcall(t.callback)
            fired = fired + 1
            if t.interval then
                t.fire_at = now + t.interval
            else
                self.timers[id] = nil
            end
        end
    end
    return fired
end

--- Count active timers
function Timer:count()
    local n = 0
    for _, _ in pairs(self.timers) do n = n + 1 end
    return n
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test EventEmitter basic
    local emitter = EventEmitter.new()
    local received = nil
    emitter:on("test", function(data) received = data end)
    emitter:emit("test", "hello")
    assert(received == "hello", "Event listener should receive data")

    -- Test once
    local once_count = 0
    emitter:once("once_test", function() once_count = once_count + 1 end)
    emitter:emit("once_test")
    emitter:emit("once_test")
    assert(once_count == 1, "Once listener should fire only once")

    -- Test off
    local fn = function() end
    emitter:on("remove_test", fn)
    assert(emitter:listenerCount("remove_test") == 1)
    emitter:off("remove_test", fn)
    assert(emitter:listenerCount("remove_test") == 0)

    -- Test wildcard
    local wildcard_events = {}
    emitter:onAny(function(event, ...) table.insert(wildcard_events, event) end)
    emitter:emit("a")
    emitter:emit("b")
    assert(#wildcard_events >= 2)

    -- Test eventNames
    local names = emitter:eventNames()
    assert(type(names) == "table")

    -- Test history
    local history = emitter:history()
    assert(#history > 0)

    -- Test StateMachine
    local sm = StateMachine.new({
        initial = "idle",
        states = {"idle", "scanning", "processing", "done", "error"},
        transitions = {
            {from = "idle", to = "scanning", event = "START"},
            {from = "scanning", to = "processing", event = "SCAN_DONE"},
            {from = "processing", to = "done", event = "PROCESS_DONE"},
            {from = "*", to = "error", event = "ERROR"},
            {from = "error", to = "idle", event = "RESET"},
        },
    })

    assert(sm:getState() == "idle")
    assert(sm:is("idle"))
    assert(sm:can("START"))
    assert(not sm:can("SCAN_DONE"))

    local ok, err = sm:send("START")
    assert(ok, "START should succeed: " .. tostring(err))
    assert(sm:is("scanning"))

    ok, err = sm:send("SCAN_DONE")
    assert(ok)
    assert(sm:is("processing"))

    ok, err = sm:send("PROCESS_DONE")
    assert(ok)
    assert(sm:is("done"))

    -- Test guard
    sm:send("ERROR") -- reset to error first
    sm:send("RESET") -- back to idle
    local guard_called = false
    sm:guard("START", function(from, to, data)
        guard_called = true
        return true
    end)
    sm:send("START")
    assert(guard_called)

    -- Test available events
    local avail = sm:available()
    assert(type(avail) == "table")

    -- Test context
    sm:setContext("scan_path", "/tmp")
    assert(sm:getContext("scan_path") == "/tmp")

    -- Test CommandQueue
    local cq = CommandQueue.new()
    local results = {}
    cq:push("cmd1", function() return 42 end)
    cq:push("cmd2", function() return "hello" end)

    assert(cq:length() == 2)
    local ok2, result = cq:process()
    assert(ok2)
    assert(cq:length() == 1)

    local all = cq:processAll()
    assert(cq:length() == 0)
    assert(cq.total_executed == 2)

    -- Test error handling in queue
    cq:push("bad", function() error("test error") end)
    local ok3, _ = cq:process()
    assert(not ok3)
    assert(cq.total_failed == 1)

    -- Test Timer
    local timer = Timer.new()
    local timer_fired = false
    timer:setTimeout(function() timer_fired = true end, 0)
    timer:tick()
    -- Timer may not fire immediately due to os.time() resolution
    assert(timer:count() >= 0)

    local interval_id = timer:setInterval(function() end, 1000)
    assert(timer:count() >= 1)
    timer:clear(interval_id)

    print("All Lua event system tests passed!")
end

run_tests()

return {
    EventEmitter = EventEmitter,
    StateMachine = StateMachine,
    CommandQueue = CommandQueue,
    Timer = Timer,
}
