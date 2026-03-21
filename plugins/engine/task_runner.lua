-- ============================================================================
-- AXAR Lua Task Runner — Declarative task execution with dependencies
-- From PRD.md: "Automated task orchestration for plugin builds"
-- the character of your code. the character of you.
-- ============================================================================

local TaskRunner = {}
TaskRunner.__index = TaskRunner

-- ============================================================================
-- Task Status
-- ============================================================================

local TaskStatus = {
    PENDING = "pending",
    RUNNING = "running",
    COMPLETED = "completed",
    FAILED = "failed",
    SKIPPED = "skipped",
    CANCELLED = "cancelled",
}

TaskRunner.TaskStatus = TaskStatus

-- ============================================================================
-- Task Definition
-- ============================================================================

local TaskDef = {}
TaskDef.__index = TaskDef

function TaskDef.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        description = opts.description or "",
        action = opts.action,
        deps = opts.deps or {},
        tags = opts.tags or {},
        timeout_ms = opts.timeout_ms or 30000,
        retry_count = opts.retry_count or 0,
        max_retries = opts.max_retries or 3,
        status = TaskStatus.PENDING,
        result = nil,
        error_msg = nil,
        started_at = 0,
        completed_at = 0,
        duration_ms = 0,
        run_count = 0,
        condition = opts.condition,
        priority = opts.priority or 0,
        silent = opts.silent or false,
    }, TaskDef)
end

function TaskDef:start()
    self.status = TaskStatus.RUNNING
    self.started_at = os.clock()
    self.run_count = self.run_count + 1
end

function TaskDef:complete(result)
    self.status = TaskStatus.COMPLETED
    self.result = result
    self.completed_at = os.clock()
    self.duration_ms = (self.completed_at - self.started_at) * 1000
end

function TaskDef:fail(err)
    self.status = TaskStatus.FAILED
    self.error_msg = err
    self.completed_at = os.clock()
    self.duration_ms = (self.completed_at - self.started_at) * 1000
end

function TaskDef:skip(reason)
    self.status = TaskStatus.SKIPPED
    self.error_msg = reason
end

function TaskDef:cancel()
    self.status = TaskStatus.CANCELLED
end

function TaskDef:canRetry()
    return self.retry_count < self.max_retries
end

function TaskDef:retry()
    if not self:canRetry() then return false end
    self.retry_count = self.retry_count + 1
    self.status = TaskStatus.PENDING
    self.error_msg = nil
    return true
end

function TaskDef:isDone()
    return self.status == TaskStatus.COMPLETED
        or self.status == TaskStatus.FAILED
        or self.status == TaskStatus.SKIPPED
        or self.status == TaskStatus.CANCELLED
end

function TaskDef:hasDeps()
    return #self.deps > 0
end

function TaskDef:hasTag(tag)
    for _, t in ipairs(self.tags) do
        if t == tag then return true end
    end
    return false
end

function TaskDef:toTable()
    return {
        name = self.name,
        status = self.status,
        duration_ms = self.duration_ms,
        run_count = self.run_count,
        deps = self.deps,
        error = self.error_msg,
    }
end

-- ============================================================================
-- Execution Plan — Topologically sorted execution order
-- ============================================================================

local ExecutionPlan = {}
ExecutionPlan.__index = ExecutionPlan

function ExecutionPlan.new()
    return setmetatable({
        order = {},
        cycle_detected = false,
    }, ExecutionPlan)
end

function ExecutionPlan:build(tasks)
    local visited = {}
    local temp_mark = {}
    self.order = {}
    self.cycle_detected = false

    local function visit(name)
        if temp_mark[name] then
            self.cycle_detected = true
            return
        end
        if visited[name] then return end
        temp_mark[name] = true

        local task = tasks[name]
        if task then
            for _, dep in ipairs(task.deps) do
                visit(dep)
                if self.cycle_detected then return end
            end
        end

        temp_mark[name] = nil
        visited[name] = true
        table.insert(self.order, name)
    end

    for name, _ in pairs(tasks) do
        if not visited[name] then
            visit(name)
            if self.cycle_detected then return self end
        end
    end

    return self
end

-- ============================================================================
-- Task Runner
-- ============================================================================

function TaskRunner.new(opts)
    opts = opts or {}
    local self = setmetatable({}, TaskRunner)
    self.tasks = {}
    self.task_order = {}
    self.results = {}
    self.hooks = {
        before_task = {},
        after_task = {},
        on_error = {},
    }
    self.logger = opts.logger or function(msg) print("[TaskRunner] " .. msg) end
    self.dry_run = opts.dry_run or false
    self.stop_on_error = opts.stop_on_error or true
    self.stats = {
        total_run = 0,
        completed = 0,
        failed = 0,
        skipped = 0,
        total_time_ms = 0,
    }
    return self
end

function TaskRunner:task(name, opts)
    local def = TaskDef.new(name, opts)
    self.tasks[name] = def
    table.insert(self.task_order, name)
    return self
end

function TaskRunner:hasTask(name)
    return self.tasks[name] ~= nil
end

function TaskRunner:getTask(name)
    return self.tasks[name]
end

function TaskRunner:onBeforeTask(hook)
    table.insert(self.hooks.before_task, hook)
end

function TaskRunner:onAfterTask(hook)
    table.insert(self.hooks.after_task, hook)
end

function TaskRunner:onError(hook)
    table.insert(self.hooks.on_error, hook)
end

function TaskRunner:run(target_names)
    local start_time = os.clock()

    -- Build execution plan
    local plan = ExecutionPlan.new():build(self.tasks)
    if plan.cycle_detected then
        self.logger("ERROR: Circular dependency detected!")
        return false
    end

    -- Determine which tasks to run
    local to_run = {}
    if target_names and #target_names > 0 then
        -- Run specific tasks and their deps
        local needed = {}
        local function collect_deps(name)
            if needed[name] then return end
            needed[name] = true
            local task = self.tasks[name]
            if task then
                for _, dep in ipairs(task.deps) do
                    collect_deps(dep)
                end
            end
        end
        for _, name in ipairs(target_names) do
            collect_deps(name)
        end
        for _, name in ipairs(plan.order) do
            if needed[name] then
                table.insert(to_run, name)
            end
        end
    else
        to_run = plan.order
    end

    -- Execute tasks in order
    local all_ok = true
    for _, name in ipairs(to_run) do
        local task = self.tasks[name]
        if not task then goto continue end

        -- Check condition
        if task.condition and not task.condition(self.results) then
            task:skip("Condition not met")
            self.stats.skipped = self.stats.skipped + 1
            if not task.silent then
                self.logger(string.format("⏭ SKIP %s (condition)", name))
            end
            goto continue
        end

        -- Check dependencies completed
        local deps_ok = true
        for _, dep in ipairs(task.deps) do
            local dep_task = self.tasks[dep]
            if not dep_task or dep_task.status ~= TaskStatus.COMPLETED then
                deps_ok = false
                break
            end
        end

        if not deps_ok then
            task:skip("Dependency not met")
            self.stats.skipped = self.stats.skipped + 1
            if not task.silent then
                self.logger(string.format("⏭ SKIP %s (deps)", name))
            end
            goto continue
        end

        -- Before hooks
        for _, hook in ipairs(self.hooks.before_task) do
            pcall(hook, task)
        end

        -- Execute
        if not task.silent then
            self.logger(string.format("▶ RUN  %s", name))
        end

        self.stats.total_run = self.stats.total_run + 1
        task:start()

        if self.dry_run then
            task:complete(nil)
        else
            local ok, result = pcall(function()
                if task.action then
                    return task.action(self.results)
                end
                return nil
            end)

            if ok then
                task:complete(result)
                self.results[name] = result
                self.stats.completed = self.stats.completed + 1
                if not task.silent then
                    self.logger(string.format("✅ DONE %s (%.1fms)", name, task.duration_ms))
                end
            else
                task:fail(tostring(result))
                self.stats.failed = self.stats.failed + 1
                if not task.silent then
                    self.logger(string.format("❌ FAIL %s: %s", name, tostring(result)))
                end
                for _, hook in ipairs(self.hooks.on_error) do
                    pcall(hook, task, result)
                end
                if self.stop_on_error then
                    all_ok = false
                    break
                end
            end
        end

        -- After hooks
        for _, hook in ipairs(self.hooks.after_task) do
            pcall(hook, task)
        end

        ::continue::
    end

    self.stats.total_time_ms = (os.clock() - start_time) * 1000
    return all_ok
end

function TaskRunner:runByTag(tag)
    local names = {}
    for name, task in pairs(self.tasks) do
        if task:hasTag(tag) then
            table.insert(names, name)
        end
    end
    return self:run(names)
end

function TaskRunner:reset()
    for _, task in pairs(self.tasks) do
        task.status = TaskStatus.PENDING
        task.error_msg = nil
        task.result = nil
        task.retry_count = 0
    end
    self.results = {}
end

function TaskRunner:getStats()
    return {
        total_run = self.stats.total_run,
        completed = self.stats.completed,
        failed = self.stats.failed,
        skipped = self.stats.skipped,
        total_time_ms = self.stats.total_time_ms,
        success_rate = self.stats.total_run > 0
            and (self.stats.completed / self.stats.total_run * 100) or 0,
    }
end

-- ============================================================================
-- Report
-- ============================================================================

function TaskRunner:formatReport()
    local lines = {}
    table.insert(lines, string.rep("═", 50))
    table.insert(lines, "          AXAR TASK RUNNER REPORT")
    table.insert(lines, string.rep("═", 50))
    table.insert(lines, "")

    local stats = self:getStats()
    table.insert(lines, string.format("  Total Run:    %d", stats.total_run))
    table.insert(lines, string.format("  Completed:    %d", stats.completed))
    table.insert(lines, string.format("  Failed:       %d", stats.failed))
    table.insert(lines, string.format("  Skipped:      %d", stats.skipped))
    table.insert(lines, string.format("  Success:      %.1f%%", stats.success_rate))
    table.insert(lines, string.format("  Total Time:   %.1fms", stats.total_time_ms))
    table.insert(lines, "")

    table.insert(lines, "  ── Tasks ────────────────────────────────")
    for _, name in ipairs(self.task_order) do
        local task = self.tasks[name]
        local icon = ({
            [TaskStatus.COMPLETED] = "✅",
            [TaskStatus.FAILED] = "❌",
            [TaskStatus.SKIPPED] = "⏭",
            [TaskStatus.PENDING] = "⏳",
            [TaskStatus.RUNNING] = "▶",
            [TaskStatus.CANCELLED] = "🚫",
        })[task.status] or "?"

        local time_str = task.duration_ms > 0 and string.format(" %.1fms", task.duration_ms) or ""
        table.insert(lines, string.format("  %s %-20s %s%s",
            icon, name, task.status, time_str))
        if task.error_msg then
            table.insert(lines, string.format("      → %s", task.error_msg))
        end
    end

    table.insert(lines, "")
    table.insert(lines, string.rep("═", 50))
    return table.concat(lines, "\n")
end

-- ============================================================================
-- Tests
-- ============================================================================

local function run_tests()
    -- TaskDef basics
    local td = TaskDef.new("test", {description = "a test"})
    assert(td.name == "test")
    assert(td.status == TaskStatus.PENDING)
    assert(not td:isDone())

    td:start()
    assert(td.status == TaskStatus.RUNNING)
    assert(td.run_count == 1)

    td:complete("ok")
    assert(td.status == TaskStatus.COMPLETED)
    assert(td:isDone())
    assert(td.result == "ok")
    assert(td.duration_ms >= 0)

    -- Task failure
    local tf = TaskDef.new("fail_task")
    tf:start()
    tf:fail("some error")
    assert(tf.status == TaskStatus.FAILED)
    assert(tf.error_msg == "some error")

    -- Task skip
    local ts = TaskDef.new("skip_task")
    ts:skip("not needed")
    assert(ts.status == TaskStatus.SKIPPED)

    -- Task retry
    local tr = TaskDef.new("retry_task", {max_retries = 2})
    tr:start()
    tr:fail("err")
    assert(tr:canRetry())
    assert(tr:retry())
    assert(tr.status == TaskStatus.PENDING)
    assert(tr.retry_count == 1)

    -- Task tags
    local tt = TaskDef.new("tagged", {tags = {"build", "ci"}})
    assert(tt:hasTag("build"))
    assert(not tt:hasTag("deploy"))

    -- Execution Plan
    local tasks = {
        a = TaskDef.new("a", {deps = {"b"}}),
        b = TaskDef.new("b", {deps = {"c"}}),
        c = TaskDef.new("c"),
    }
    local plan = ExecutionPlan.new():build(tasks)
    assert(not plan.cycle_detected)
    assert(plan.order[1] == "c")
    assert(plan.order[2] == "b")
    assert(plan.order[3] == "a")

    -- Cycle detection
    local cyclic = {
        x = TaskDef.new("x", {deps = {"y"}}),
        y = TaskDef.new("y", {deps = {"x"}}),
    }
    local cp = ExecutionPlan.new():build(cyclic)
    assert(cp.cycle_detected)

    -- TaskRunner basic execution
    local runner = TaskRunner.new({logger = function() end})
    local order = {}
    runner:task("compile", {
        action = function() table.insert(order, "compile"); return true end,
        silent = true,
    })
    runner:task("test", {
        deps = {"compile"},
        action = function() table.insert(order, "test"); return true end,
        silent = true,
    })
    runner:task("deploy", {
        deps = {"test"},
        action = function() table.insert(order, "deploy"); return true end,
        silent = true,
    })

    assert(runner:run())
    assert(order[1] == "compile")
    assert(order[2] == "test")
    assert(order[3] == "deploy")

    -- Stats
    local stats = runner:getStats()
    assert(stats.completed == 3)
    assert(stats.failed == 0)
    assert(stats.success_rate == 100)

    -- Run specific target
    runner:reset()
    order = {}
    assert(runner:run({"test"}))
    -- Should run compile (dep) and test
    assert(#order == 2)

    -- Conditional task
    local runner2 = TaskRunner.new({logger = function() end})
    runner2:task("maybe", {
        condition = function() return false end,
        action = function() error("should not run") end,
        silent = true,
    })
    assert(runner2:run())
    assert(runner2.tasks["maybe"].status == TaskStatus.SKIPPED)

    -- Error handling
    local runner3 = TaskRunner.new({logger = function() end, stop_on_error = true})
    runner3:task("bad", {
        action = function() error("boom") end,
        silent = true,
    })
    runner3:task("after", {
        deps = {"bad"},
        action = function() end,
        silent = true,
    })
    assert(not runner3:run())
    assert(runner3.tasks["bad"].status == TaskStatus.FAILED)

    -- Run by tag
    local runner4 = TaskRunner.new({logger = function() end})
    local tag_count = 0
    runner4:task("t1", {tags = {"build"}, action = function() tag_count = tag_count + 1 end, silent = true})
    runner4:task("t2", {tags = {"test"}, action = function() tag_count = tag_count + 1 end, silent = true})
    runner4:task("t3", {tags = {"build"}, action = function() tag_count = tag_count + 1 end, silent = true})
    runner4:runByTag("build")
    assert(tag_count == 2)

    -- Hooks
    local hook_tasks = {}
    local runner5 = TaskRunner.new({logger = function() end})
    runner5:onAfterTask(function(task) table.insert(hook_tasks, task.name) end)
    runner5:task("h1", {action = function() end, silent = true})
    runner5:task("h2", {action = function() end, silent = true})
    runner5:run()
    assert(#hook_tasks == 2)

    -- Report
    local report = runner:formatReport()
    assert(report:find("TASK RUNNER"))

    -- Dry run
    local dry = TaskRunner.new({logger = function() end, dry_run = true})
    dry:task("noop", {action = function() error("should not run") end, silent = true})
    assert(dry:run())
    assert(dry.tasks["noop"].status == TaskStatus.COMPLETED)

    print("All Lua task runner tests passed!")
end

run_tests()

return TaskRunner
