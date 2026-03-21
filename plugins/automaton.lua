-- AXAR Lua Automaton — Finite state automaton with transitions and guards
-- From PRD.md: "State management for scan lifecycle workflow"

local Automaton = {}
Automaton.__index = Automaton

-- Arc (transition)
local Arc = {}
Arc.__index = Arc

function Arc.new(from, to, trigger, guard, effect)
    return setmetatable({
        from_node = from,
        to_node = to,
        trigger = trigger,
        guard = guard or nil,
        effect = effect or nil,
        traversals = 0,
    }, Arc)
end

function Arc:allowed(ctx) if self.guard then return self.guard(ctx) end; return true end

function Arc:traverse(ctx)
    self.traversals = self.traversals + 1
    if self.effect then return self.effect(ctx) end
    return nil
end

-- Node (state)
local Node = {}
Node.__index = Node

function Node.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        on_arrive = opts.on_arrive or nil,
        on_depart = opts.on_depart or nil,
        terminal = opts.terminal or false,
        origin = opts.origin or false,
        props = opts.props or {},
        visits = 0,
        dwell_time = 0,
        arrived_at = nil,
    }, Node)
end

function Node:arrive(ctx)
    self.visits = self.visits + 1
    self.arrived_at = os.clock()
    if self.on_arrive then self.on_arrive(ctx) end
end

function Node:depart(ctx)
    if self.arrived_at then
        self.dwell_time = self.dwell_time + (os.clock() - self.arrived_at)
        self.arrived_at = nil
    end
    if self.on_depart then self.on_depart(ctx) end
end

-- Automaton
function Automaton.new(label)
    return setmetatable({
        label = label or "automaton",
        nodes = {},
        arcs = {},
        pos = nil,
        origin_name = nil,
        log = {},
        max_log = 500,
        env = {},
        arc_count = 0,
        birth = os.clock(),
    }, Automaton)
end

function Automaton:defNode(name, opts)
    local n = Node.new(name, opts)
    self.nodes[name] = n
    if n.origin then self.origin_name = name end
    return n
end

function Automaton:defArc(from, to, trigger, guard, effect)
    local a = Arc.new(from, to, trigger, guard, effect)
    if not self.arcs[from] then self.arcs[from] = {} end
    if not self.arcs[from][trigger] then self.arcs[from][trigger] = {} end
    table.insert(self.arcs[from][trigger], a)
    return a
end

function Automaton:begin(ctx)
    if self.origin_name and self.nodes[self.origin_name] then
        self.pos = self.origin_name
        self.env = ctx or {}
        self.nodes[self.origin_name]:arrive(self.env)
        self:_log("begin", nil, self.origin_name)
    end
    return self
end

function Automaton:send(trigger)
    if not self.pos then return false, "Not started" end
    if not self.arcs[self.pos] then return false, "No arcs from " .. self.pos end
    if not self.arcs[self.pos][trigger] then return false, "No arc for: " .. trigger end

    for _, arc in ipairs(self.arcs[self.pos][trigger]) do
        if arc:allowed(self.env) then
            local from = self.pos
            local to = arc.to_node
            self.nodes[from]:depart(self.env)
            arc:traverse(self.env)
            self.arc_count = self.arc_count + 1
            self.pos = to
            self.nodes[to]:arrive(self.env)
            self:_log(trigger, from, to)
            return true, nil
        end
    end
    return false, "No valid arc (guards blocked)"
end

function Automaton:_log(trigger, from, to)
    table.insert(self.log, {
        trigger = trigger, from_node = from, to_node = to,
        ts = os.clock(),
    })
    if #self.log > self.max_log then table.remove(self.log, 1) end
end

function Automaton:position() return self.pos end
function Automaton:at(name) return self.pos == name end
function Automaton:done()
    if self.pos and self.nodes[self.pos] then return self.nodes[self.pos].terminal end
    return false
end

function Automaton:canSend(trigger)
    if not self.pos or not self.arcs[self.pos] or not self.arcs[self.pos][trigger] then return false end
    for _, arc in ipairs(self.arcs[self.pos][trigger]) do
        if arc:allowed(self.env) then return true end
    end
    return false
end

function Automaton:triggers()
    if not self.pos or not self.arcs[self.pos] then return {} end
    local out = {}
    for trigger, candidates in pairs(self.arcs[self.pos]) do
        for _, arc in ipairs(candidates) do
            if arc:allowed(self.env) then table.insert(out, trigger); break end
        end
    end
    return out
end

function Automaton:wipe()
    self.pos = nil; self.log = {}; self.arc_count = 0
    for _, n in pairs(self.nodes) do
        n.visits = 0; n.dwell_time = 0; n.arrived_at = nil
    end
end

function Automaton:summary()
    local node_info = {}
    for name, n in pairs(self.nodes) do
        node_info[name] = { visits = n.visits, dwell = n.dwell_time, terminal = n.terminal }
    end
    return {
        label = self.label, pos = self.pos, arcs = self.arc_count,
        log_size = #self.log, done = self:done(), node_info = node_info,
    }
end

function Automaton:report()
    local lines = {}
    table.insert(lines, string.rep("=", 55))
    table.insert(lines, "       AXAR AUTOMATON REPORT")
    table.insert(lines, string.rep("=", 55))
    table.insert(lines, string.format("  Automaton:    %s", self.label))
    table.insert(lines, string.format("  Position:     %s", self.pos or "not started"))
    table.insert(lines, string.format("  Arcs Taken:   %d", self.arc_count))
    table.insert(lines, string.format("  Log:          %d entries", #self.log))
    table.insert(lines, string.format("  Done:         %s", self:done() and "yes" or "no"))
    table.insert(lines, "")
    table.insert(lines, "  Nodes:")
    for name, n in pairs(self.nodes) do
        local marker = ""
        if name == self.pos then marker = " ◀ HERE" end
        if n.origin then marker = marker .. " [ORIGIN]" end
        if n.terminal then marker = marker .. " [TERMINAL]" end
        table.insert(lines, string.format("    %-15s  visits=%d  dwell=%.3fs%s",
            name, n.visits, n.dwell_time, marker))
    end
    table.insert(lines, "")
    table.insert(lines, "  Recent Log:")
    local s = math.max(1, #self.log - 5)
    for i = s, #self.log do
        local e = self.log[i]
        table.insert(lines, string.format("    %s: %s → %s",
            e.trigger, e.from_node or "nil", e.to_node))
    end
    table.insert(lines, string.rep("=", 55))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local a = Automaton.new("scan_lifecycle")
    a:defNode("idle", { origin = true })
    a:defNode("scanning", {}); a:defNode("analyzing", {})
    a:defNode("reporting", {}); a:defNode("done", { terminal = true })
    a:defNode("error", { terminal = true })

    a:defArc("idle", "scanning", "start_scan")
    a:defArc("scanning", "analyzing", "scan_complete")
    a:defArc("scanning", "error", "scan_failed")
    a:defArc("analyzing", "reporting", "analysis_complete")
    a:defArc("reporting", "done", "report_complete")
    a:defArc("error", "idle", "reset")

    a:begin()
    assert(a:position() == "idle"); assert(not a:done())

    local trigs = a:triggers()
    assert(#trigs == 1); assert(trigs[1] == "start_scan")

    local ok = a:send("start_scan"); assert(ok); assert(a:at("scanning"))
    ok = a:send("scan_complete"); assert(ok); assert(a:at("analyzing"))
    ok = a:send("analysis_complete"); assert(ok); assert(a:at("reporting"))
    ok = a:send("report_complete"); assert(ok); assert(a:at("done")); assert(a:done())

    assert(#a.log == 5); assert(a.arc_count == 4)

    ok = a:send("nonexistent"); assert(not ok)

    local a2 = Automaton.new("guarded")
    a2:defNode("locked", { origin = true }); a2:defNode("unlocked", {})
    a2:defArc("locked", "unlocked", "unlock", function(ctx) return ctx.key == true end)
    a2:begin({ key = false })
    ok = a2:send("unlock"); assert(not ok)
    a2.env.key = true
    ok = a2:send("unlock"); assert(ok); assert(a2:at("unlocked"))

    local eff = false
    local a3 = Automaton.new("effect_test")
    a3:defNode("x", { origin = true }); a3:defNode("y", {})
    a3:defArc("x", "y", "go", nil, function() eff = true end)
    a3:begin(); a3:send("go"); assert(eff)

    assert(a:canSend("report_complete") == false) -- already at done

    a:wipe()
    assert(a:position() == nil); assert(a.arc_count == 0)

    a:begin(); a:send("start_scan")
    local rpt = a:report()
    assert(rpt:find("AUTOMATON")); assert(rpt:find("scanning"))

    local sm = a:summary()
    assert(sm.label == "scan_lifecycle")

    print("All Lua automaton tests passed!")
end

run_tests()
return Automaton
