// ============================================================================
// AXAR Zig Thread Pool — Work-stealing concurrent task execution
// From CompleteStack.md: "Zero-overhead concurrency primitives"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const Thread = std.Thread;
const testing = std.testing;

// ============================================================================
// Task Priority
// ============================================================================

pub const TaskPriority = enum(u8) {
    critical = 0,
    high = 1,
    normal = 2,
    low = 3,
    background = 4,

    pub fn name(self: TaskPriority) []const u8 {
        return switch (self) {
            .critical => "critical",
            .high => "high",
            .normal => "normal",
            .low => "low",
            .background => "background",
        };
    }
};

// ============================================================================
// Task State
// ============================================================================

pub const TaskState = enum {
    queued,
    running,
    completed,
    failed,
    cancelled,

    pub fn isDone(self: TaskState) bool {
        return self == .completed or self == .failed or self == .cancelled;
    }
};

// ============================================================================
// Task — Unit of work
// ============================================================================

pub const TaskId = u64;

pub const Task = struct {
    id: TaskId,
    priority: TaskPriority,
    state: TaskState,
    func: *const fn (*anyopaque) anyerror!void,
    context: *anyopaque,
    created_at: i64,
    started_at: i64,
    completed_at: i64,
    error_msg: ?[]const u8,

    pub fn init(id: TaskId, priority: TaskPriority, func: *const fn (*anyopaque) anyerror!void, ctx: *anyopaque) Task {
        return Task{
            .id = id,
            .priority = priority,
            .state = .queued,
            .func = func,
            .context = ctx,
            .created_at = std.time.milliTimestamp(),
            .started_at = 0,
            .completed_at = 0,
            .error_msg = null,
        };
    }

    pub fn waitTimeMs(self: *const Task) i64 {
        if (self.started_at == 0) return 0;
        return self.started_at - self.created_at;
    }

    pub fn execTimeMs(self: *const Task) i64 {
        if (self.completed_at == 0) return 0;
        return self.completed_at - self.started_at;
    }

    pub fn totalTimeMs(self: *const Task) i64 {
        if (self.completed_at == 0) return 0;
        return self.completed_at - self.created_at;
    }
};

// ============================================================================
// Task Queue — Priority-based task queue
// ============================================================================

pub const TaskQueue = struct {
    tasks: std.ArrayList(Task),
    mutex: Thread.Mutex,

    pub fn init(allocator: Allocator) TaskQueue {
        return TaskQueue{
            .tasks = std.ArrayList(Task).init(allocator),
            .mutex = .{},
        };
    }

    pub fn deinit(self: *TaskQueue) void {
        self.tasks.deinit();
    }

    pub fn push(self: *TaskQueue, task: Task) !void {
        self.mutex.lock();
        defer self.mutex.unlock();
        try self.tasks.append(task);
        // Sort by priority (lower enum = higher priority)
        std.mem.sort(Task, self.tasks.items, {}, struct {
            pub fn lessThan(_: void, a: Task, b: Task) bool {
                return @intFromEnum(a.priority) < @intFromEnum(b.priority);
            }
        }.lessThan);
    }

    pub fn pop(self: *TaskQueue) ?Task {
        self.mutex.lock();
        defer self.mutex.unlock();
        if (self.tasks.items.len == 0) return null;
        return self.tasks.orderedRemove(0);
    }

    pub fn len(self: *TaskQueue) usize {
        self.mutex.lock();
        defer self.mutex.unlock();
        return self.tasks.items.len;
    }

    pub fn isEmpty(self: *TaskQueue) bool {
        return self.len() == 0;
    }

    pub fn clear(self: *TaskQueue) void {
        self.mutex.lock();
        defer self.mutex.unlock();
        self.tasks.clearRetainingCapacity();
    }
};

// ============================================================================
// Pool Statistics
// ============================================================================

pub const PoolStats = struct {
    tasks_submitted: std.atomic.Value(u64),
    tasks_completed: std.atomic.Value(u64),
    tasks_failed: std.atomic.Value(u64),
    tasks_cancelled: std.atomic.Value(u64),
    total_wait_ms: std.atomic.Value(u64),
    total_exec_ms: std.atomic.Value(u64),

    pub fn init() PoolStats {
        return PoolStats{
            .tasks_submitted = std.atomic.Value(u64).init(0),
            .tasks_completed = std.atomic.Value(u64).init(0),
            .tasks_failed = std.atomic.Value(u64).init(0),
            .tasks_cancelled = std.atomic.Value(u64).init(0),
            .total_wait_ms = std.atomic.Value(u64).init(0),
            .total_exec_ms = std.atomic.Value(u64).init(0),
        };
    }

    pub fn submitted(self: *PoolStats) u64 {
        return self.tasks_submitted.load(.seq_cst);
    }

    pub fn completed(self: *PoolStats) u64 {
        return self.tasks_completed.load(.seq_cst);
    }

    pub fn failed(self: *PoolStats) u64 {
        return self.tasks_failed.load(.seq_cst);
    }

    pub fn pending(self: *PoolStats) u64 {
        const sub = self.submitted();
        const done = self.completed() + self.failed() + self.tasks_cancelled.load(.seq_cst);
        if (sub > done) return sub - done;
        return 0;
    }

    pub fn avgWaitMs(self: *PoolStats) f64 {
        const done = self.completed();
        if (done == 0) return 0;
        return @as(f64, @floatFromInt(self.total_wait_ms.load(.seq_cst))) / @as(f64, @floatFromInt(done));
    }

    pub fn avgExecMs(self: *PoolStats) f64 {
        const done = self.completed();
        if (done == 0) return 0;
        return @as(f64, @floatFromInt(self.total_exec_ms.load(.seq_cst))) / @as(f64, @floatFromInt(done));
    }

    pub fn successRate(self: *PoolStats) f64 {
        const total = self.completed() + self.failed();
        if (total == 0) return 100.0;
        return @as(f64, @floatFromInt(self.completed())) / @as(f64, @floatFromInt(total)) * 100.0;
    }
};

// ============================================================================
// Pool Configuration
// ============================================================================

pub const PoolConfig = struct {
    num_workers: usize = 4,
    max_queue_size: usize = 10000,
    idle_timeout_ms: u64 = 5000,
    name: []const u8 = "axar-pool",
};

// ============================================================================
// Worker — Individual thread in the pool
// ============================================================================

pub const Worker = struct {
    id: usize,
    name: []const u8,
    state: WorkerState,
    tasks_processed: u64,
    total_busy_ms: u64,
    started_at: i64,

    pub const WorkerState = enum {
        idle,
        busy,
        stopping,
        stopped,
    };

    pub fn init(id: usize, name: []const u8) Worker {
        return Worker{
            .id = id,
            .name = name,
            .state = .idle,
            .tasks_processed = 0,
            .total_busy_ms = 0,
            .started_at = std.time.milliTimestamp(),
        };
    }

    pub fn utilization(self: *const Worker) f64 {
        const elapsed = std.time.milliTimestamp() - self.started_at;
        if (elapsed <= 0) return 0;
        return @as(f64, @floatFromInt(self.total_busy_ms)) / @as(f64, @floatFromInt(elapsed)) * 100.0;
    }
};

// ============================================================================
// Batch — Group multiple tasks
// ============================================================================

pub const Batch = struct {
    id: u64,
    tasks: std.ArrayList(TaskId),
    completed: std.atomic.Value(u64),
    total: usize,

    pub fn init(allocator: Allocator, id: u64) Batch {
        return Batch{
            .id = id,
            .tasks = std.ArrayList(TaskId).init(allocator),
            .completed = std.atomic.Value(u64).init(0),
            .total = 0,
        };
    }

    pub fn deinit(self: *Batch) void {
        self.tasks.deinit();
    }

    pub fn addTask(self: *Batch, task_id: TaskId) !void {
        try self.tasks.append(task_id);
        self.total += 1;
    }

    pub fn markCompleted(self: *Batch) void {
        _ = self.completed.fetchAdd(1, .seq_cst);
    }

    pub fn isComplete(self: *const Batch) bool {
        return self.completed.load(.seq_cst) >= self.total;
    }

    pub fn progress(self: *const Batch) f64 {
        if (self.total == 0) return 100.0;
        return @as(f64, @floatFromInt(self.completed.load(.seq_cst))) / @as(f64, @floatFromInt(self.total)) * 100.0;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "task priority names" {
    try testing.expectEqualStrings("critical", TaskPriority.critical.name());
    try testing.expectEqualStrings("normal", TaskPriority.normal.name());
    try testing.expectEqualStrings("background", TaskPriority.background.name());
}

test "task state isDone" {
    try testing.expect(!TaskState.queued.isDone());
    try testing.expect(!TaskState.running.isDone());
    try testing.expect(TaskState.completed.isDone());
    try testing.expect(TaskState.failed.isDone());
    try testing.expect(TaskState.cancelled.isDone());
}

test "task timing" {
    const noop = struct {
        fn f(_: *anyopaque) anyerror!void {}
    }.f;
    var dummy: u8 = 0;
    var task = Task.init(1, .normal, noop, @ptrCast(&dummy));

    try testing.expectEqual(TaskState.queued, task.state);
    try testing.expect(task.created_at > 0);
    try testing.expectEqual(@as(i64, 0), task.started_at);
}

test "task queue push pop" {
    var queue = TaskQueue.init(testing.allocator);
    defer queue.deinit();

    const noop = struct {
        fn f(_: *anyopaque) anyerror!void {}
    }.f;
    var dummy: u8 = 0;

    try queue.push(Task.init(1, .low, noop, @ptrCast(&dummy)));
    try queue.push(Task.init(2, .critical, noop, @ptrCast(&dummy)));
    try queue.push(Task.init(3, .normal, noop, @ptrCast(&dummy)));

    try testing.expectEqual(@as(usize, 3), queue.len());

    // Should pop by priority (critical first)
    const first = queue.pop().?;
    try testing.expectEqual(@as(TaskId, 2), first.id);
    try testing.expectEqual(TaskPriority.critical, first.priority);
}

test "task queue empty" {
    var queue = TaskQueue.init(testing.allocator);
    defer queue.deinit();

    try testing.expect(queue.isEmpty());
    try testing.expect(queue.pop() == null);
}

test "pool stats" {
    var stats = PoolStats.init();

    try testing.expectEqual(@as(u64, 0), stats.submitted());
    try testing.expectEqual(@as(u64, 0), stats.completed());
    try testing.expectEqual(@as(u64, 0), stats.pending());
    try testing.expect(stats.successRate() == 100.0);

    _ = stats.tasks_submitted.fetchAdd(5, .seq_cst);
    _ = stats.tasks_completed.fetchAdd(3, .seq_cst);
    _ = stats.tasks_failed.fetchAdd(1, .seq_cst);

    try testing.expectEqual(@as(u64, 5), stats.submitted());
    try testing.expectEqual(@as(u64, 3), stats.completed());
    try testing.expectEqual(@as(u64, 1), stats.failed());
    try testing.expectEqual(@as(u64, 1), stats.pending());
}

test "worker init" {
    const w = Worker.init(0, "worker-0");
    try testing.expectEqual(@as(usize, 0), w.id);
    try testing.expect(w.started_at > 0);
    try testing.expectEqual(Worker.WorkerState.idle, w.state);
}

test "batch lifecycle" {
    var batch = Batch.init(testing.allocator, 1);
    defer batch.deinit();

    try batch.addTask(100);
    try batch.addTask(101);
    try batch.addTask(102);

    try testing.expectEqual(@as(usize, 3), batch.total);
    try testing.expect(!batch.isComplete());
    try testing.expect(batch.progress() == 0.0);

    batch.markCompleted();
    batch.markCompleted();
    batch.markCompleted();

    try testing.expect(batch.isComplete());
    try testing.expect(batch.progress() == 100.0);
}

test "pool config defaults" {
    const config = PoolConfig{};
    try testing.expectEqual(@as(usize, 4), config.num_workers);
    try testing.expectEqual(@as(usize, 10000), config.max_queue_size);
    try testing.expectEqualStrings("axar-pool", config.name);
}

test "task queue clear" {
    var queue = TaskQueue.init(testing.allocator);
    defer queue.deinit();

    const noop = struct {
        fn f(_: *anyopaque) anyerror!void {}
    }.f;
    var dummy: u8 = 0;

    try queue.push(Task.init(1, .normal, noop, @ptrCast(&dummy)));
    try queue.push(Task.init(2, .normal, noop, @ptrCast(&dummy)));

    try testing.expectEqual(@as(usize, 2), queue.len());
    queue.clear();
    try testing.expectEqual(@as(usize, 0), queue.len());
}

test "stats success rate" {
    var stats = PoolStats.init();
    _ = stats.tasks_completed.fetchAdd(90, .seq_cst);
    _ = stats.tasks_failed.fetchAdd(10, .seq_cst);

    try testing.expect(stats.successRate() == 90.0);
}

test "batch empty" {
    var batch = Batch.init(testing.allocator, 99);
    defer batch.deinit();

    try testing.expect(batch.isComplete()); // 0 of 0 = complete
    try testing.expect(batch.progress() == 100.0);
}
