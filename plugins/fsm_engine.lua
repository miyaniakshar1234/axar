-- AXAR Lua FSM Engine — Finite state machine with transitions and guards
-- From PRD.md: "State management for plugin lifecycle and workflow control"

local FSMEngine = {}
FSMEngine.__index = FSMEngine

-- FSM State
local FSMState = {}
FSMState.__index = FSMState

function FSMState.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        description = opts.description or "",
        is_initial = opts.is_initial or false,
        is_final = opts.is_final or false,
        on_enter = opts.on_enter,
        on_exit = opts.on_exit,
        data = opts.data or {},
        entered_count = 0,
        total_time = 0,
        last_entered = 0,
    }, FSMState)
end

function FSMState:enter(context)
    self.entered_count = self.entered_count + 1
    self.last_entered = os.clock()
    if self.on_enter then self.on_enter(context) end
end

function FSMState:exit(context)
    if self.last_entered > 0 then
        self.total_time = self.total_time + (os.clock() - self.last_entered)
    end
    if self.on_exit then self.on_exit(context) end
end

-- FSM Transition
local FSMTransition = {}
FSMTransition.__index = FSMTransition

function FSMTransition.new(from, to, event, opts)
    opts = opts or {}
    return setmetatable({
        from = from,
        to = to,
        event = event,
        guard = opts.guard,
        action = opts.action,
        priority = opts.priority or 0,
        trigger_count = 0,
        description = opts.description or "",
    }, FSMTransition)
end

function FSMTransition:canFire(context)
    if self.guard then return self.guard(context) end
    return true
end

function FSMTransition:fire(context)
    self.trigger_count = self.trigger_count + 1
    if self.action then self.action(context) end
end

-- FSM Engine
function FSMEngine.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        states = {},
        transitions = {},
        current_state = nil,
        initial_state = nil,
        history = {},
        max_history = opts.max_history or 100,
        context = opts.context or {},
        hooks = {
            before_transition = {},
            after_transition = {},
            on_error = {},
        },

        -- Stats
        total_transitions = 0,
        created_at = os.clock(),
    }, FSMEngine)
end

function FSMEngine:addState(state)
    self.states[state.name] = state
    if state.is_initial then
        self.initial_state = state.name
    end
    return self
end

function FSMEngine:addTransition(transition)
    local key = transition.from .. ":" .. transition.event
    if not self.transitions[key] then
        self.transitions[key] = {}
    end
    table.insert(self.transitions[key], transition)
    -- Sort by priority
    table.sort(self.transitions[key], function(a, b)
        return a.priority > b.priority
    end)
    return self
end

function FSMEngine:start()
    if not self.initial_state then
        error("No initial state defined")
    end
    self.current_state = self.initial_state
    local state = self.states[self.current_state]
    if state then state:enter(self.context) end
    return self
end

function FSMEngine:send(event, payload)
    if not self.current_state then
        error("FSM not started")
    end

    local key = self.current_state .. ":" .. event
    local transitions = self.transitions[key]
    if not transitions then return false, "No transition for event: " .. event end

    for _, transition in ipairs(transitions) do
        if transition:canFire(self.context) then
            -- Before hooks
            for _, hook in ipairs(self.hooks.before_transition) do
                hook(self.current_state, transition.to, event, self.context)
            end

            -- Exit current state
            local from_state = self.states[self.current_state]
            if from_state then from_state:exit(self.context) end

            -- Fire transition
            if payload then
                for k, v in pairs(payload) do
                    self.context[k] = v
                end
            end
            transition:fire(self.context)

            -- Record history
            table.insert(self.history, {
                from = self.current_state,
                to = transition.to,
                event = event,
                timestamp = os.clock(),
            })
            if #self.history > self.max_history then
                table.remove(self.history, 1)
            end

            -- Enter new state
            self.current_state = transition.to
            local to_state = self.states[self.current_state]
            if to_state then to_state:enter(self.context) end

            self.total_transitions = self.total_transitions + 1

            -- After hooks
            for _, hook in ipairs(self.hooks.after_transition) do
                hook(transition.from, self.current_state, event, self.context)
            end

            return true, nil
        end
    end

    return false, "Guard blocked transition"
end

function FSMEngine:can(event)
    if not self.current_state then return false end
    local key = self.current_state .. ":" .. event
    local transitions = self.transitions[key]
    if not transitions then return false end
    for _, t in ipairs(transitions) do
        if t:canFire(self.context) then return true end
    end
    return false
end

function FSMEngine:is(state_name)
    return self.current_state == state_name
end

function FSMEngine:isFinal()
    local state = self.states[self.current_state]
    return state and state.is_final
end

function FSMEngine:availableEvents()
    local events = {}
    for key, transitions in pairs(self.transitions) do
        local from, event = key:match("^(.+):(.+)$")
        if from == self.current_state then
            for _, t in ipairs(transitions) do
                if t:canFire(self.context) then
                    table.insert(events, event)
                    break
                end
            end
        end
    end
    return events
end

function FSMEngine:onBeforeTransition(fn)
    table.insert(self.hooks.before_transition, fn)
end

function FSMEngine:onAfterTransition(fn)
    table.insert(self.hooks.after_transition, fn)
end

function FSMEngine:getHistory()
    return self.history
end

function FSMEngine:reset()
    local state = self.states[self.current_state]
    if state then state:exit(self.context) end
    self.current_state = self.initial_state
    self.history = {}
    local initial = self.states[self.initial_state]
    if initial then initial:enter(self.context) end
end

function FSMEngine:getStats()
    local state_stats = {}
    for name, state in pairs(self.states) do
        state_stats[name] = {
            entered = state.entered_count,
            total_time = state.total_time,
        }
    end
    return {
        name = self.name,
        current = self.current_state,
        total_transitions = self.total_transitions,
        history_size = #self.history,
        states = state_stats,
        uptime = os.clock() - self.created_at,
    }
end

function FSMEngine:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR FSM ENGINE REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Machine:     %s", st.name))
    table.insert(lines, string.format("  Current:     %s", st.current or "none"))
    table.insert(lines, string.format("  Transitions: %d", st.total_transitions))
    table.insert(lines, string.format("  History:     %d entries", st.history_size))
    table.insert(lines, "")
    for name, ss in pairs(st.states) do
        local current = (name == st.current) and " ◄" or ""
        table.insert(lines, string.format("    %-15s entered=%d  time=%.3fs%s", name, ss.entered, ss.total_time, current))
    end
    local events = self:availableEvents()
    if #events > 0 then
        table.insert(lines, string.format("\n  Available: %s", table.concat(events, ", ")))
    end
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    -- Basic FSM
    local fsm = FSMEngine.new("traffic_light")

    fsm:addState(FSMState.new("red", {is_initial = true}))
    fsm:addState(FSMState.new("yellow"))
    fsm:addState(FSMState.new("green"))

    fsm:addTransition(FSMTransition.new("red", "green", "next"))
    fsm:addTransition(FSMTransition.new("green", "yellow", "next"))
    fsm:addTransition(FSMTransition.new("yellow", "red", "next"))

    fsm:start()
    assert(fsm:is("red"))
    assert(fsm:can("next"))

    fsm:send("next")
    assert(fsm:is("green"))

    fsm:send("next")
    assert(fsm:is("yellow"))

    fsm:send("next")
    assert(fsm:is("red"))

    -- History
    assert(#fsm:getHistory() == 3)

    -- Guard
    local guarded = FSMEngine.new("door")
    guarded:addState(FSMState.new("locked", {is_initial = true}))
    guarded:addState(FSMState.new("unlocked"))
    guarded:addState(FSMState.new("open"))

    guarded:addTransition(FSMTransition.new("locked", "unlocked", "unlock", {
        guard = function(ctx) return ctx.has_key == true end
    }))
    guarded:addTransition(FSMTransition.new("unlocked", "open", "push"))
    guarded:addTransition(FSMTransition.new("open", "unlocked", "close"))
    guarded:addTransition(FSMTransition.new("unlocked", "locked", "lock"))

    guarded:start()
    local ok, err = guarded:send("unlock")
    assert(not ok) -- no key

    guarded.context.has_key = true
    ok, err = guarded:send("unlock")
    assert(ok)
    assert(guarded:is("unlocked"))

    -- Available events
    local events = guarded:availableEvents()
    assert(#events > 0)

    -- Final state
    local workflow = FSMEngine.new("order")
    workflow:addState(FSMState.new("created", {is_initial = true}))
    workflow:addState(FSMState.new("completed", {is_final = true}))
    workflow:addTransition(FSMTransition.new("created", "completed", "finish"))
    workflow:start()
    assert(not workflow:isFinal())
    workflow:send("finish")
    assert(workflow:isFinal())

    -- Hooks
    local log = {}
    fsm:onAfterTransition(function(from, to, event, ctx)
        table.insert(log, from .. "->" .. to)
    end)
    fsm:send("next")
    assert(#log > 0)

    -- Reset
    fsm:reset()
    assert(fsm:is("red"))

    -- Stats
    local st = fsm:getStats()
    assert(st.total_transitions > 0)

    -- Report
    local report = fsm:formatReport()
    assert(report:find("FSM ENGINE"))

    -- Payload
    local data_fsm = FSMEngine.new("data")
    data_fsm:addState(FSMState.new("a", {is_initial = true}))
    data_fsm:addState(FSMState.new("b"))
    data_fsm:addTransition(FSMTransition.new("a", "b", "go"))
    data_fsm:start()
    data_fsm:send("go", {msg = "hello"})
    assert(data_fsm.context.msg == "hello")

    print("All Lua FSM engine tests passed!")
end

run_tests()
return FSMEngine
