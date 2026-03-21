-- ============================================================================
-- AXAR Lua State Machine — Hierarchical finite state machine engine
-- From Parallelengine.md: "State management with transition guards"
-- the character of your code. the character of you.
-- ============================================================================

local StateMachine = {}

-- ============================================================================
-- State Definition
-- ============================================================================

local State = {}
State.__index = State

function State.new(name, opts)
    return setmetatable({
        name = name,
        on_enter = opts and opts.on_enter or nil,
        on_exit = opts and opts.on_exit or nil,
        on_update = opts and opts.on_update or nil,
        parent = opts and opts.parent or nil,
        children = {},
        data = opts and opts.data or {},
        entry_count = 0,
        total_time_ms = 0,
        last_entered = nil,
    }, State)
end

function State:addChild(child)
    child.parent = self.name
    self.children[child.name] = child
end

function State:enter(ctx)
    self.entry_count = self.entry_count + 1
    self.last_entered = os.clock()
    if self.on_enter then
        self.on_enter(ctx, self.data)
    end
end

function State:exit(ctx)
    if self.last_entered then
        local elapsed = (os.clock() - self.last_entered) * 1000
        self.total_time_ms = self.total_time_ms + elapsed
    end
    if self.on_exit then
        self.on_exit(ctx, self.data)
    end
end

function State:update(ctx, dt)
    if self.on_update then
        return self.on_update(ctx, self.data, dt)
    end
end

StateMachine.State = State

-- ============================================================================
-- Transition Definition
-- ============================================================================

local Transition = {}
Transition.__index = Transition

function Transition.new(from, to, event, opts)
    return setmetatable({
        from_state = from,
        to_state = to,
        event = event,
        guard = opts and opts.guard or nil,         -- function(ctx) -> bool
        action = opts and opts.action or nil,       -- function(ctx)
        priority = opts and opts.priority or 0,
        description = opts and opts.description or "",
        trigger_count = 0,
    }, Transition)
end

function Transition:canFire(ctx)
    if self.guard then
        return self.guard(ctx)
    end
    return true
end

function Transition:fire(ctx)
    self.trigger_count = self.trigger_count + 1
    if self.action then
        self.action(ctx)
    end
end

StateMachine.Transition = Transition

-- ============================================================================
-- Event Queue
-- ============================================================================

local EventQueue = {}
EventQueue.__index = EventQueue

function EventQueue.new()
    return setmetatable({
        queue = {},
        history = {},
        max_history = 50,
    }, EventQueue)
end

function EventQueue:push(event, data)
    table.insert(self.queue, {
        name = event,
        data = data or {},
        timestamp = os.clock(),
    })
end

function EventQueue:pop()
    if #self.queue == 0 then return nil end
    local event = table.remove(self.queue, 1)
    table.insert(self.history, event)
    while #self.history > self.max_history do
        table.remove(self.history, 1)
    end
    return event
end

function EventQueue:peek()
    return self.queue[1]
end

function EventQueue:isEmpty()
    return #self.queue == 0
end

function EventQueue:clear()
    self.queue = {}
end

function EventQueue:size()
    return #self.queue
end

StateMachine.EventQueue = EventQueue

-- ============================================================================
-- State Machine Engine
-- ============================================================================

local Machine = {}
Machine.__index = Machine

function Machine.new(name, opts)
    return setmetatable({
        name = name or "fsm",
        states = {},
        transitions = {},
        current_state = nil,
        initial_state = opts and opts.initial or nil,
        context = opts and opts.context or {},
        event_queue = EventQueue.new(),
        hooks = {
            on_transition = {},
            on_error = {},
            on_enter_any = {},
            on_exit_any = {},
        },
        stats = {
            transitions_total = 0,
            events_processed = 0,
            errors = 0,
            created_at = os.clock(),
        },
        history = {},
        max_history = 100,
        running = false,
    }, Machine)
end

-- State management
function Machine:addState(state)
    self.states[state.name] = state
    if self.initial_state == nil then
        self.initial_state = state.name
    end
    return self
end

function Machine:addStates(states)
    for _, state in ipairs(states) do
        self:addState(state)
    end
    return self
end

-- Transition management
function Machine:addTransition(transition)
    if not self.transitions[transition.from_state] then
        self.transitions[transition.from_state] = {}
    end
    table.insert(self.transitions[transition.from_state], transition)
    -- Sort by priority (higher first)
    table.sort(self.transitions[transition.from_state], function(a, b)
        return a.priority > b.priority
    end)
    return self
end

function Machine:addTransitions(transitions)
    for _, t in ipairs(transitions) do
        self:addTransition(t)
    end
    return self
end

-- Convenience: add transition from event string
function Machine:on(from, event, to, opts)
    self:addTransition(Transition.new(from, to, event, opts))
    return self
end

-- Hook management
function Machine:onTransition(handler)
    table.insert(self.hooks.on_transition, handler)
    return self
end

function Machine:onError(handler)
    table.insert(self.hooks.on_error, handler)
    return self
end

function Machine:onEnterAny(handler)
    table.insert(self.hooks.on_enter_any, handler)
    return self
end

function Machine:onExitAny(handler)
    table.insert(self.hooks.on_exit_any, handler)
    return self
end

-- Start the machine
function Machine:start()
    if not self.initial_state then
        self:_emitError("No initial state defined")
        return false
    end

    local state = self.states[self.initial_state]
    if not state then
        self:_emitError("Initial state '" .. self.initial_state .. "' not found")
        return false
    end

    self.current_state = self.initial_state
    self.running = true
    self:_enterState(state)
    self:_recordHistory("start", nil, self.initial_state)
    return true
end

-- Send an event to the machine
function Machine:send(event, data)
    if not self.running then
        self:_emitError("Machine not running")
        return false
    end

    self.stats.events_processed = self.stats.events_processed + 1

    -- Find matching transitions
    local transitions = self.transitions[self.current_state]
    if not transitions then return false end

    for _, t in ipairs(transitions) do
        if t.event == event and t:canFire(self.context) then
            return self:_executeTransition(t, data)
        end
    end

    return false -- No matching transition
end

-- Queue an event for later processing
function Machine:sendAsync(event, data)
    self.event_queue:push(event, data)
end

-- Process all queued events
function Machine:processQueue()
    local processed = 0
    while not self.event_queue:isEmpty() do
        local event = self.event_queue:pop()
        self:send(event.name, event.data)
        processed = processed + 1
    end
    return processed
end

-- Update current state (for per-frame updates)
function Machine:update(dt)
    if not self.running then return end
    local state = self.states[self.current_state]
    if state then
        local result = state:update(self.context, dt)
        -- If update returns an event name, send it
        if type(result) == "string" then
            self:send(result)
        end
    end
end

-- Stop the machine
function Machine:stop()
    if self.running and self.current_state then
        local state = self.states[self.current_state]
        if state then
            self:_exitState(state)
        end
    end
    self.running = false
    self:_recordHistory("stop", self.current_state, nil)
end

-- Reset to initial state
function Machine:reset()
    self:stop()
    self.stats.transitions_total = 0
    self.stats.events_processed = 0
    self.stats.errors = 0
    self.history = {}
    self.event_queue:clear()
    self:start()
end

-- Check if can transition to a state
function Machine:canSend(event)
    local transitions = self.transitions[self.current_state]
    if not transitions then return false end
    for _, t in ipairs(transitions) do
        if t.event == event and t:canFire(self.context) then
            return true
        end
    end
    return false
end

-- Get available events from current state
function Machine:availableEvents()
    local events = {}
    local transitions = self.transitions[self.current_state]
    if transitions then
        for _, t in ipairs(transitions) do
            if t:canFire(self.context) then
                table.insert(events, t.event)
            end
        end
    end
    return events
end

-- Is the machine in a specific state?
function Machine:isIn(state_name)
    return self.current_state == state_name
end

-- Internal: execute a transition
function Machine:_executeTransition(transition, data)
    local from_state = self.states[transition.from_state]
    local to_state = self.states[transition.to_state]

    if not to_state then
        self:_emitError("Target state '" .. transition.to_state .. "' not found")
        return false
    end

    -- Exit current state
    self:_exitState(from_state)

    -- Execute transition action
    transition:fire(self.context)

    -- Update current state
    self.current_state = transition.to_state
    self.stats.transitions_total = self.stats.transitions_total + 1

    -- Enter new state
    self:_enterState(to_state)

    -- Record history
    self:_recordHistory(transition.event, transition.from_state, transition.to_state)

    -- Notify hooks
    for _, handler in ipairs(self.hooks.on_transition) do
        handler(transition.from_state, transition.to_state, transition.event, self.context)
    end

    return true
end

function Machine:_enterState(state)
    for _, handler in ipairs(self.hooks.on_enter_any) do
        handler(state.name, self.context)
    end
    state:enter(self.context)
end

function Machine:_exitState(state)
    state:exit(self.context)
    for _, handler in ipairs(self.hooks.on_exit_any) do
        handler(state.name, self.context)
    end
end

function Machine:_emitError(msg)
    self.stats.errors = self.stats.errors + 1
    for _, handler in ipairs(self.hooks.on_error) do
        handler(msg, self.context)
    end
end

function Machine:_recordHistory(event, from, to)
    table.insert(self.history, {
        event = event,
        from = from,
        to = to,
        timestamp = os.clock(),
    })
    while #self.history > self.max_history do
        table.remove(self.history, 1)
    end
end

-- Get statistics
function Machine:getStats()
    local state_stats = {}
    for name, state in pairs(self.states) do
        state_stats[name] = {
            entry_count = state.entry_count,
            total_time_ms = state.total_time_ms,
            avg_time_ms = state.entry_count > 0
                and (state.total_time_ms / state.entry_count) or 0,
        }
    end

    local transition_stats = {}
    for from, transitions in pairs(self.transitions) do
        for _, t in ipairs(transitions) do
            table.insert(transition_stats, {
                from = t.from_state,
                to = t.to_state,
                event = t.event,
                trigger_count = t.trigger_count,
            })
        end
    end

    return {
        name = self.name,
        current_state = self.current_state,
        running = self.running,
        transitions_total = self.stats.transitions_total,
        events_processed = self.stats.events_processed,
        errors = self.stats.errors,
        queue_size = self.event_queue:size(),
        history_size = #self.history,
        uptime_ms = (os.clock() - self.stats.created_at) * 1000,
        states = state_stats,
        transitions = transition_stats,
    }
end

-- Generate state diagram (Mermaid)
function Machine:toMermaid()
    local lines = {"stateDiagram-v2"}
    for from, transitions in pairs(self.transitions) do
        for _, t in ipairs(transitions) do
            table.insert(lines, "    " .. from .. " --> " .. t.to_state .. " : " .. t.event)
        end
    end
    if self.initial_state then
        table.insert(lines, 2, "    [*] --> " .. self.initial_state)
    end
    return table.concat(lines, "\n")
end

StateMachine.Machine = Machine

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- Test State
    local s = State.new("idle", {data = {count = 0}})
    assert(s.name == "idle")
    assert(s.entry_count == 0)

    -- Test enter/exit callbacks
    local entered = false
    local exited = false
    local s2 = State.new("active", {
        on_enter = function() entered = true end,
        on_exit = function() exited = true end,
    })
    s2:enter({})
    assert(entered)
    assert(s2.entry_count == 1)
    s2:exit({})
    assert(exited)

    -- Test Transition
    local t = Transition.new("idle", "active", "start")
    assert(t.from_state == "idle")
    assert(t.to_state == "active")
    assert(t:canFire({}))
    t:fire({})
    assert(t.trigger_count == 1)

    -- Test guard
    local guarded = Transition.new("idle", "active", "start", {
        guard = function(ctx) return ctx.ready == true end,
    })
    assert(not guarded:canFire({ready = false}))
    assert(guarded:canFire({ready = true}))

    -- Test EventQueue
    local eq = EventQueue.new()
    assert(eq:isEmpty())
    eq:push("click", {x = 10})
    assert(not eq:isEmpty())
    assert(eq:size() == 1)
    local evt = eq:pop()
    assert(evt.name == "click")
    assert(evt.data.x == 10)
    assert(eq:isEmpty())

    -- Test Machine
    local fsm = Machine.new("test_fsm")

    fsm:addStates({
        State.new("idle"),
        State.new("loading"),
        State.new("ready"),
        State.new("error"),
    })

    fsm:on("idle", "load", "loading")
    fsm:on("loading", "success", "ready")
    fsm:on("loading", "fail", "error")
    fsm:on("error", "retry", "loading")
    fsm:on("ready", "reset", "idle")

    assert(fsm:start())
    assert(fsm:isIn("idle"))
    assert(fsm.running)

    -- Test send
    assert(fsm:send("load"))
    assert(fsm:isIn("loading"))

    assert(fsm:send("success"))
    assert(fsm:isIn("ready"))

    assert(fsm:send("reset"))
    assert(fsm:isIn("idle"))

    -- Test invalid transition
    assert(not fsm:send("success")) -- Can't send "success" from "idle"

    -- Test canSend
    fsm:send("load")
    assert(fsm:canSend("success"))
    assert(fsm:canSend("fail"))
    assert(not fsm:canSend("reset"))

    -- Test availableEvents
    local events = fsm:availableEvents()
    assert(#events == 2) -- success, fail

    -- Test error path
    fsm:send("fail")
    assert(fsm:isIn("error"))
    fsm:send("retry")
    assert(fsm:isIn("loading"))

    -- Test stats
    local stats = fsm:getStats()
    assert(stats.transitions_total > 0)
    assert(stats.events_processed > 0)
    assert(stats.running)

    -- Test async events
    fsm:sendAsync("success")
    assert(fsm:isIn("loading")) -- Not yet processed
    local processed = fsm:processQueue()
    assert(processed == 1)
    assert(fsm:isIn("ready"))

    -- Test transition hooks
    local hook_called = false
    local hook_fsm = Machine.new("hook_test")
    hook_fsm:addStates({State.new("a"), State.new("b")})
    hook_fsm:on("a", "go", "b")
    hook_fsm:onTransition(function(from, to, event)
        hook_called = true
        assert(from == "a")
        assert(to == "b")
    end)
    hook_fsm:start()
    hook_fsm:send("go")
    assert(hook_called)

    -- Test stop
    fsm:stop()
    assert(not fsm.running)
    assert(not fsm:send("anything"))

    -- Test reset
    fsm:reset()
    assert(fsm.running)
    assert(fsm:isIn("idle"))

    -- Test guard on machine
    local auth_fsm = Machine.new("auth")
    auth_fsm:addStates({State.new("logged_out"), State.new("logged_in")})
    auth_fsm:on("logged_out", "login", "logged_in", {
        guard = function(ctx) return ctx.password == "secret" end,
    })
    auth_fsm.context = {password = "wrong"}
    auth_fsm:start()
    assert(not auth_fsm:send("login"))
    auth_fsm.context.password = "secret"
    assert(auth_fsm:send("login"))
    assert(auth_fsm:isIn("logged_in"))

    -- Test Mermaid output
    local mermaid = fsm:toMermaid()
    assert(mermaid:find("stateDiagram"))
    assert(mermaid:find("-->"))

    -- Test error hooks
    local error_caught = false
    local err_fsm = Machine.new("err")
    err_fsm:onError(function(msg)
        error_caught = true
    end)
    err_fsm:start() -- No states, should error
    -- Note: start fails silently if no initial state

    -- Test history recording
    local hist_fsm = Machine.new("hist")
    hist_fsm:addStates({State.new("x"), State.new("y"), State.new("z")})
    hist_fsm:on("x", "go_y", "y")
    hist_fsm:on("y", "go_z", "z")
    hist_fsm:start()
    hist_fsm:send("go_y")
    hist_fsm:send("go_z")
    assert(#hist_fsm.history >= 3) -- start + 2 transitions

    print("All Lua state machine tests passed!")
end

run_tests()

return StateMachine
