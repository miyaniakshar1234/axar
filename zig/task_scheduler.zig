// ============================================================================
// AXAR Zig Task Scheduler — Priority queue with deadline-aware scheduling
// From PRD.md: "Concurrent task orchestration for the engine core"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Task Priority
// ============================================================================

pub const TaskPriority = enum(u8) {
    critical = 0,
    high = 1,
    normal = 2,
    low = 3,
    idle = 4,

    pub fn label(self: TaskPriority) []const u8 {
        return switch (self) {
            .critical => "CRITICAL",
            .high => "HIGH",
            .normal => "NORMAL",
            .low => "LOW",
            .idle => "IDLE",
        };
    }

    pub fn emoji(self: TaskPriority) []const u8 {
        return switch (self) {
            .critical => "🔴",
            .high => "🟠",
            .normal => "🟡",
            .low => "🟢",
            .idle => "⚪",
        };
    }
};

// ============================================================================
// Task Status
// ============================================================================

pub const TaskStatus = enum {
    pending,
    running,
    completed,
    failed,
    cancelled,
    timeout,

    pub fn label(self: TaskStatus) []const u8 {
        return switch (self) {
            .pending => "pending",
            .running => "running",
            .completed => "completed",
            .failed => "failed",
            .cancelled => "cancelled",
            .timeout => "timeout",
        };
    }

    pub fn isDone(self: TaskStatus) bool {
        return self == .completed or self == .failed or self == .cancelled or self == .timeout;
    }
};

// ============================================================================
// Task
// ============================================================================

pub const Task = struct {
    id: u64,
    name: [64]u8,
    name_len: usize,
    priority: TaskPriority,
    status: TaskStatus,
    created_at: i64,
    started_at: i64,
    completed_at: i64,
    deadline: i64,
    retries: u32,
    max_retries: u32,
    timeout_ms: u64,
    depends_on: u64,
    result_code: i32,
    tags: [4][16]u8,
    tag_count: usize,

    pub fn init(id: u64, name: []const u8, priority: TaskPriority) Task {
        var t = Task{
            .id = id,
            .name = undefined,
            .name_len = @min(name.len, 64),
            .priority = priority,
            .status = .pending,
            .created_at = std.time.milliTimestamp(),
            .started_at = 0,
            .completed_at = 0,
            .deadline = 0,
            .retries = 0,
            .max_retries = 3,
            .timeout_ms = 30000,
            .depends_on = 0,
            .result_code = 0,
            .tags = undefined,
            .tag_count = 0,
        };
        @memcpy(t.name[0..t.name_len], name[0..t.name_len]);
        return t;
    }

    pub fn getName(self: *const Task) []const u8 {
        return self.name[0..self.name_len];
    }

    pub fn start(self: *Task) void {
        self.status = .running;
        self.started_at = std.time.milliTimestamp();
    }

    pub fn complete(self: *Task, code: i32) void {
        self.status = if (code == 0) .completed else .failed;
        self.completed_at = std.time.milliTimestamp();
        self.result_code = code;
    }

    pub fn cancel(self: *Task) void {
        self.status = .cancelled;
        self.completed_at = std.time.milliTimestamp();
    }

    pub fn setDeadline(self: *Task, deadline_ms: i64) void {
        self.deadline = deadline_ms;
    }

    pub fn setDependency(self: *Task, dep_id: u64) void {
        self.depends_on = dep_id;
    }

    pub fn addTag(self: *Task, tag: []const u8) void {
        if (self.tag_count >= 4) return;
        const n = @min(tag.len, 16);
        @memcpy(self.tags[self.tag_count][0..n], tag[0..n]);
        self.tag_count += 1;
    }

    pub fn hasDependency(self: *const Task) bool {
        return self.depends_on != 0;
    }

    pub fn isOverdue(self: *const Task) bool {
        if (self.deadline == 0) return false;
        return std.time.milliTimestamp() > self.deadline;
    }

    pub fn canRetry(self: *const Task) bool {
        return self.retries < self.max_retries;
    }

    pub fn retry(self: *Task) bool {
        if (!self.canRetry()) return false;
        self.retries += 1;
        self.status = .pending;
        self.started_at = 0;
        self.completed_at = 0;
        return true;
    }

    pub fn durationMs(self: *const Task) i64 {
        if (self.started_at == 0) return 0;
        const end = if (self.completed_at > 0) self.completed_at else std.time.milliTimestamp();
        return end - self.started_at;
    }

    pub fn comparePriority(a: *const Task, b: *const Task) bool {
        if (@intFromEnum(a.priority) != @intFromEnum(b.priority)) {
            return @intFromEnum(a.priority) < @intFromEnum(b.priority);
        }
        // Same priority: older tasks first
        return a.created_at < b.created_at;
    }
};

// ============================================================================
// Task Queue — Priority-ordered task queue
// ============================================================================

pub const TaskQueue = struct {
    tasks: std.ArrayList(Task),
    next_id: u64,
    completed: u64,
    failed: u64,
    cancelled: u64,

    pub fn init(allocator: std.mem.Allocator) TaskQueue {
        return .{
            .tasks = std.ArrayList(Task).init(allocator),
            .next_id = 1,
            .completed = 0,
            .failed = 0,
            .cancelled = 0,
        };
    }

    pub fn deinit(self: *TaskQueue) void {
        self.tasks.deinit();
    }

    pub fn enqueue(self: *TaskQueue, name: []const u8, priority: TaskPriority) !u64 {
        const id = self.next_id;
        self.next_id += 1;
        const task = Task.init(id, name, priority);
        try self.tasks.append(task);
        self.sortByPriority();
        return id;
    }

    pub fn dequeue(self: *TaskQueue) ?Task {
        // Find first pending task with no unmet dependencies
        for (self.tasks.items, 0..) |*task, i| {
            if (task.status == .pending and !self.hasUnmetDeps(task)) {
                var t = task.*;
                t.start();
                self.tasks.items[i] = t;
                return t;
            }
        }
        return null;
    }

    pub fn complete(self: *TaskQueue, id: u64, code: i32) bool {
        for (self.tasks.items) |*task| {
            if (task.id == id and task.status == .running) {
                task.complete(code);
                if (code == 0) {
                    self.completed += 1;
                } else {
                    self.failed += 1;
                }
                return true;
            }
        }
        return false;
    }

    pub fn cancel(self: *TaskQueue, id: u64) bool {
        for (self.tasks.items) |*task| {
            if (task.id == id and !task.status.isDone()) {
                task.cancel();
                self.cancelled += 1;
                return true;
            }
        }
        return false;
    }

    pub fn getById(self: *const TaskQueue, id: u64) ?*const Task {
        for (self.tasks.items) |*task| {
            if (task.id == id) return task;
        }
        return null;
    }

    pub fn pendingCount(self: *const TaskQueue) usize {
        var count: usize = 0;
        for (self.tasks.items) |task| {
            if (task.status == .pending) count += 1;
        }
        return count;
    }

    pub fn runningCount(self: *const TaskQueue) usize {
        var count: usize = 0;
        for (self.tasks.items) |task| {
            if (task.status == .running) count += 1;
        }
        return count;
    }

    pub fn totalCount(self: *const TaskQueue) usize {
        return self.tasks.items.len;
    }

    fn hasUnmetDeps(self: *const TaskQueue, task: *const Task) bool {
        if (task.depends_on == 0) return false;
        for (self.tasks.items) |other| {
            if (other.id == task.depends_on) {
                return other.status != .completed;
            }
        }
        return true; // Dependency not found = unmet
    }

    fn sortByPriority(self: *TaskQueue) void {
        std.mem.sort(Task, self.tasks.items, {}, struct {
            fn lessThan(_: void, a: Task, b: Task) bool {
                return Task.comparePriority(&a, &b);
            }
        }.lessThan);
    }

    pub fn overdueIds(self: *const TaskQueue) [16]u64 {
        var ids: [16]u64 = .{0} ** 16;
        var count: usize = 0;
        for (self.tasks.items) |task| {
            if (task.isOverdue() and !task.status.isDone() and count < 16) {
                ids[count] = task.id;
                count += 1;
            }
        }
        return ids;
    }

    pub fn retryFailed(self: *TaskQueue) usize {
        var retried: usize = 0;
        for (self.tasks.items) |*task| {
            if (task.status == .failed and task.canRetry()) {
                if (task.retry()) {
                    retried += 1;
                }
            }
        }
        if (retried > 0) self.sortByPriority();
        return retried;
    }

    pub fn purgeCompleted(self: *TaskQueue) usize {
        var purged: usize = 0;
        var i: usize = 0;
        while (i < self.tasks.items.len) {
            if (self.tasks.items[i].status == .completed) {
                _ = self.tasks.orderedRemove(i);
                purged += 1;
            } else {
                i += 1;
            }
        }
        return purged;
    }
};

// ============================================================================
// Scheduler Stats
// ============================================================================

pub const SchedulerStats = struct {
    total_tasks: usize,
    pending: usize,
    running: usize,
    completed: u64,
    failed: u64,
    cancelled: u64,
    overdue: usize,

    pub fn completionRate(self: *const SchedulerStats) f64 {
        const total = self.completed + self.failed + self.cancelled;
        if (total == 0) return 0;
        return @as(f64, @floatFromInt(self.completed)) / @as(f64, @floatFromInt(total)) * 100.0;
    }

    pub fn healthGrade(self: *const SchedulerStats) []const u8 {
        const rate = self.completionRate();
        if (rate >= 95) return "A";
        if (rate >= 85) return "B";
        if (rate >= 70) return "C";
        return "D";
    }
};

pub fn getStats(queue: *const TaskQueue) SchedulerStats {
    var overdue: usize = 0;
    for (queue.tasks.items) |task| {
        if (task.isOverdue() and !task.status.isDone()) overdue += 1;
    }
    return .{
        .total_tasks = queue.totalCount(),
        .pending = queue.pendingCount(),
        .running = queue.runningCount(),
        .completed = queue.completed,
        .failed = queue.failed,
        .cancelled = queue.cancelled,
        .overdue = overdue,
    };
}

// ============================================================================
// Tests
// ============================================================================

test "task init" {
    const task = Task.init(1, "build", .normal);
    try testing.expectEqual(@as(u64, 1), task.id);
    try testing.expectEqualSlices(u8, "build", task.getName());
    try testing.expectEqual(TaskStatus.pending, task.status);
    try testing.expectEqual(TaskPriority.normal, task.priority);
}

test "task lifecycle" {
    var task = Task.init(1, "test", .high);
    try testing.expect(!task.status.isDone());

    task.start();
    try testing.expectEqual(TaskStatus.running, task.status);
    try testing.expect(task.started_at > 0);

    task.complete(0);
    try testing.expectEqual(TaskStatus.completed, task.status);
    try testing.expect(task.status.isDone());
}

test "task failure" {
    var task = Task.init(1, "fail", .normal);
    task.start();
    task.complete(1);
    try testing.expectEqual(TaskStatus.failed, task.status);
}

test "task cancel" {
    var task = Task.init(1, "cancel", .low);
    task.cancel();
    try testing.expectEqual(TaskStatus.cancelled, task.status);
}

test "task retry" {
    var task = Task.init(1, "retry", .normal);
    task.max_retries = 2;
    task.start();
    task.complete(1); // Fail

    try testing.expect(task.canRetry());
    try testing.expect(task.retry());
    try testing.expectEqual(TaskStatus.pending, task.status);
    try testing.expectEqual(@as(u32, 1), task.retries);
}

test "task tags" {
    var task = Task.init(1, "tagged", .normal);
    task.addTag("build");
    task.addTag("ci");
    try testing.expectEqual(@as(usize, 2), task.tag_count);
}

test "task priority comparison" {
    const a = Task.init(1, "crit", .critical);
    const b = Task.init(2, "norm", .normal);
    try testing.expect(Task.comparePriority(&a, &b));
}

test "queue enqueue dequeue" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    _ = try q.enqueue("task1", .normal);
    _ = try q.enqueue("task2", .high);
    _ = try q.enqueue("task3", .low);

    try testing.expectEqual(@as(usize, 3), q.totalCount());
    try testing.expectEqual(@as(usize, 3), q.pendingCount());

    const next = q.dequeue();
    try testing.expect(next != null);
    try testing.expectEqual(TaskPriority.high, next.?.priority);
}

test "queue complete" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    const id = try q.enqueue("work", .normal);
    _ = q.dequeue(); // Start it
    try testing.expect(q.complete(id, 0));
    try testing.expectEqual(@as(u64, 1), q.completed);
}

test "queue cancel" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    const id = try q.enqueue("cancelme", .normal);
    try testing.expect(q.cancel(id));
    try testing.expectEqual(@as(u64, 1), q.cancelled);
}

test "queue retry failed" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    const id = try q.enqueue("fail", .normal);
    _ = q.dequeue();
    _ = q.complete(id, 1); // Fail
    const retried = q.retryFailed();
    try testing.expectEqual(@as(usize, 1), retried);
}

test "queue purge completed" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    const id = try q.enqueue("done", .normal);
    _ = q.dequeue();
    _ = q.complete(id, 0);
    const purged = q.purgeCompleted();
    try testing.expectEqual(@as(usize, 1), purged);
    try testing.expectEqual(@as(usize, 0), q.totalCount());
}

test "scheduler stats" {
    var q = TaskQueue.init(testing.allocator);
    defer q.deinit();

    _ = try q.enqueue("a", .normal);
    _ = try q.enqueue("b", .high);
    const s = getStats(&q);
    try testing.expectEqual(@as(usize, 2), s.total_tasks);
    try testing.expectEqual(@as(usize, 2), s.pending);
}

test "priority labels" {
    try testing.expectEqualSlices(u8, "CRITICAL", TaskPriority.critical.label());
    try testing.expectEqualSlices(u8, "IDLE", TaskPriority.idle.label());
}

test "status labels" {
    try testing.expectEqualSlices(u8, "pending", TaskStatus.pending.label());
    try testing.expect(!TaskStatus.pending.isDone());
    try testing.expect(TaskStatus.completed.isDone());
}
