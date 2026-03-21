// ============================================================================
// AXAR Zig Event Loop — Async event handling with timers and signals
// From Parallelengine.md: "Event-driven architecture with zero allocation"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;

// ============================================================================
// Event Types
// ============================================================================

pub const EventKind = enum(u8) {
    timer_fired = 0,
    io_ready = 1,
    signal_received = 2,
    user_event = 3,
    task_complete = 4,
    error_occurred = 5,
    shutdown = 6,
    heartbeat = 7,
    config_changed = 8,
    scan_complete = 9,
    backup_progress = 10,
    ipc_message = 11,

    pub fn toStr(self: EventKind) []const u8 {
        return switch (self) {
            .timer_fired => "TIMER_FIRED",
            .io_ready => "IO_READY",
            .signal_received => "SIGNAL",
            .user_event => "USER",
            .task_complete => "TASK_COMPLETE",
            .error_occurred => "ERROR",
            .shutdown => "SHUTDOWN",
            .heartbeat => "HEARTBEAT",
            .config_changed => "CONFIG_CHANGED",
            .scan_complete => "SCAN_COMPLETE",
            .backup_progress => "BACKUP_PROGRESS",
            .ipc_message => "IPC_MESSAGE",
        };
    }

    pub fn priority(self: EventKind) u8 {
        return switch (self) {
            .shutdown => 0,
            .error_occurred => 1,
            .signal_received => 2,
            .ipc_message => 3,
            .task_complete => 4,
            .io_ready => 5,
            .timer_fired => 6,
            .heartbeat => 7,
            .user_event => 8,
            .config_changed => 9,
            .scan_complete => 10,
            .backup_progress => 11,
        };
    }
};

// ============================================================================
// Event Data
// ============================================================================

pub const Event = struct {
    kind: EventKind,
    id: u64,
    timestamp_ns: i128,
    data: EventData,

    pub const EventData = union {
        timer: TimerData,
        signal: SignalData,
        user: UserData,
        task: TaskData,
        error_info: ErrorData,
        io: IOData,
        none: void,
    };

    pub fn init(kind: EventKind) Event {
        return Event{
            .kind = kind,
            .id = 0,
            .timestamp_ns = std.time.nanoTimestamp(),
            .data = .{ .none = {} },
        };
    }

    pub fn withId(self: Event, id: u64) Event {
        var e = self;
        e.id = id;
        return e;
    }
};

pub const TimerData = struct {
    timer_id: u32,
    interval_ms: u64,
    repetitions: u32,
    is_repeating: bool,
};

pub const SignalData = struct {
    signal_number: i32,
    source_pid: i64,
};

pub const UserData = struct {
    code: u32,
    payload_ptr: ?*const anyopaque,
    payload_len: usize,
};

pub const TaskData = struct {
    task_id: u64,
    success: bool,
    result_code: i32,
};

pub const ErrorData = struct {
    error_code: u32,
    severity: ErrorSeverity,
};

pub const IOData = struct {
    fd: i32,
    readable: bool,
    writable: bool,
    error: bool,
};

pub const ErrorSeverity = enum(u8) {
    info = 0,
    warning = 1,
    err = 2,
    critical = 3,
    fatal = 4,

    pub fn toStr(self: ErrorSeverity) []const u8 {
        return switch (self) {
            .info => "INFO",
            .warning => "WARN",
            .err => "ERROR",
            .critical => "CRITICAL",
            .fatal => "FATAL",
        };
    }
};

// ============================================================================
// Timer Wheel — Hierarchical timer management
// ============================================================================

pub const TimerWheel = struct {
    const WHEEL_SIZE: usize = 256;
    const TICK_MS: u64 = 10;

    slots: [WHEEL_SIZE]?TimerEntry,
    current_tick: u64,
    next_timer_id: u32,
    active_count: u32,

    pub const TimerEntry = struct {
        id: u32,
        expires_at_tick: u64,
        interval_ticks: u64,
        is_repeating: bool,
        callback_id: u64,
        is_active: bool,
    };

    pub fn init() TimerWheel {
        var tw: TimerWheel = undefined;
        tw.current_tick = 0;
        tw.next_timer_id = 1;
        tw.active_count = 0;
        for (&tw.slots) |*slot| {
            slot.* = null;
        }
        return tw;
    }

    pub fn addTimer(self: *TimerWheel, delay_ms: u64, repeating: bool, cb_id: u64) u32 {
        const id = self.next_timer_id;
        self.next_timer_id += 1;
        const delay_ticks = @max(1, delay_ms / TICK_MS);
        const expires = self.current_tick + delay_ticks;
        const slot_idx = expires % WHEEL_SIZE;

        self.slots[slot_idx] = TimerEntry{
            .id = id,
            .expires_at_tick = expires,
            .interval_ticks = delay_ticks,
            .is_repeating = repeating,
            .callback_id = cb_id,
            .is_active = true,
        };
        self.active_count += 1;
        return id;
    }

    pub fn cancelTimer(self: *TimerWheel, timer_id: u32) bool {
        for (&self.slots) |*slot| {
            if (slot.*) |*entry| {
                if (entry.id == timer_id and entry.is_active) {
                    entry.is_active = false;
                    self.active_count -= 1;
                    return true;
                }
            }
        }
        return false;
    }

    pub fn tick(self: *TimerWheel) ?TimerEntry {
        self.current_tick += 1;
        const slot_idx = self.current_tick % WHEEL_SIZE;

        if (self.slots[slot_idx]) |entry| {
            if (entry.is_active and entry.expires_at_tick <= self.current_tick) {
                if (entry.is_repeating) {
                    const next_expires = self.current_tick + entry.interval_ticks;
                    const next_slot = next_expires % WHEEL_SIZE;
                    self.slots[next_slot] = TimerEntry{
                        .id = entry.id,
                        .expires_at_tick = next_expires,
                        .interval_ticks = entry.interval_ticks,
                        .is_repeating = true,
                        .callback_id = entry.callback_id,
                        .is_active = true,
                    };
                    self.slots[slot_idx] = null;
                } else {
                    self.slots[slot_idx] = null;
                    self.active_count -= 1;
                }
                return entry;
            }
        }
        return null;
    }
};

// ============================================================================
// Event Queue — Lock-free SPSC ring buffer
// ============================================================================

pub fn EventQueue(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        buffer: [capacity]Event,
        read_pos: std.atomic.Value(usize),
        write_pos: std.atomic.Value(usize),
        dropped: std.atomic.Value(u64),

        pub fn init() Self {
            var q: Self = undefined;
            q.read_pos = std.atomic.Value(usize).init(0);
            q.write_pos = std.atomic.Value(usize).init(0);
            q.dropped = std.atomic.Value(u64).init(0);
            return q;
        }

        pub fn push(self: *Self, event: Event) bool {
            const write = self.write_pos.load(.acquire);
            const next_write = (write + 1) % capacity;
            const read = self.read_pos.load(.acquire);

            if (next_write == read) {
                _ = self.dropped.fetchAdd(1, .release);
                return false; // Full
            }

            self.buffer[write] = event;
            self.write_pos.store(next_write, .release);
            return true;
        }

        pub fn pop(self: *Self) ?Event {
            const read = self.read_pos.load(.acquire);
            const write = self.write_pos.load(.acquire);

            if (read == write) return null; // Empty

            const event = self.buffer[read];
            self.read_pos.store((read + 1) % capacity, .release);
            return event;
        }

        pub fn len(self: *const Self) usize {
            const write = self.write_pos.load(.acquire);
            const read = self.read_pos.load(.acquire);
            if (write >= read) return write - read;
            return capacity - read + write;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.read_pos.load(.acquire) == self.write_pos.load(.acquire);
        }

        pub fn isFull(self: *const Self) bool {
            const write = self.write_pos.load(.acquire);
            return ((write + 1) % capacity) == self.read_pos.load(.acquire);
        }

        pub fn droppedCount(self: *const Self) u64 {
            return self.dropped.load(.acquire);
        }
    };
}

// ============================================================================
// Event Loop Statistics
// ============================================================================

pub const LoopStats = struct {
    events_processed: std.atomic.Value(u64),
    events_dropped: std.atomic.Value(u64),
    timers_fired: std.atomic.Value(u64),
    errors_handled: std.atomic.Value(u64),
    ticks: std.atomic.Value(u64),
    max_queue_depth: std.atomic.Value(u64),
    total_latency_ns: std.atomic.Value(i64),

    pub fn init() LoopStats {
        return LoopStats{
            .events_processed = std.atomic.Value(u64).init(0),
            .events_dropped = std.atomic.Value(u64).init(0),
            .timers_fired = std.atomic.Value(u64).init(0),
            .errors_handled = std.atomic.Value(u64).init(0),
            .ticks = std.atomic.Value(u64).init(0),
            .max_queue_depth = std.atomic.Value(u64).init(0),
            .total_latency_ns = std.atomic.Value(i64).init(0),
        };
    }

    pub fn recordEvent(self: *LoopStats) void {
        _ = self.events_processed.fetchAdd(1, .release);
    }

    pub fn recordTimer(self: *LoopStats) void {
        _ = self.timers_fired.fetchAdd(1, .release);
    }

    pub fn recordError(self: *LoopStats) void {
        _ = self.errors_handled.fetchAdd(1, .release);
    }

    pub fn recordTick(self: *LoopStats) void {
        _ = self.ticks.fetchAdd(1, .release);
    }

    pub fn updateMaxDepth(self: *LoopStats, depth: u64) void {
        const current_max = self.max_queue_depth.load(.acquire);
        if (depth > current_max) {
            self.max_queue_depth.store(depth, .release);
        }
    }

    pub fn avgLatencyNs(self: *const LoopStats) f64 {
        const processed = self.events_processed.load(.acquire);
        if (processed == 0) return 0;
        return @as(f64, @floatFromInt(self.total_latency_ns.load(.acquire))) /
               @as(f64, @floatFromInt(processed));
    }
};

// ============================================================================
// Interval Helper
// ============================================================================

pub const Interval = struct {
    last_tick: i128,
    interval_ns: i128,

    pub fn init(interval_ms: u64) Interval {
        return Interval{
            .last_tick = std.time.nanoTimestamp(),
            .interval_ns = @as(i128, interval_ms) * 1_000_000,
        };
    }

    pub fn check(self: *Interval) bool {
        const now = std.time.nanoTimestamp();
        if (now - self.last_tick >= self.interval_ns) {
            self.last_tick = now;
            return true;
        }
        return false;
    }

    pub fn elapsed(self: *const Interval) i128 {
        return std.time.nanoTimestamp() - self.last_tick;
    }
};

// ============================================================================
// Rate Counter — Tracks events per second
// ============================================================================

pub const RateCounter = struct {
    const BUCKET_COUNT: usize = 60; // 1 minute of seconds
    
    buckets: [BUCKET_COUNT]std.atomic.Value(u64),
    current_second: std.atomic.Value(u64),
    total: std.atomic.Value(u64),

    pub fn init() RateCounter {
        var rc: RateCounter = undefined;
        for (&rc.buckets) |*b| {
            b.* = std.atomic.Value(u64).init(0);
        }
        rc.current_second = std.atomic.Value(u64).init(0);
        rc.total = std.atomic.Value(u64).init(0);
        return rc;
    }

    pub fn increment(self: *RateCounter) void {
        const now = @as(u64, @intCast(@divFloor(std.time.milliTimestamp(), 1000)));
        const current = self.current_second.load(.acquire);

        if (now != current) {
            self.current_second.store(now, .release);
            const bucket = now % BUCKET_COUNT;
            self.buckets[bucket].store(0, .release);
        }

        const bucket = now % BUCKET_COUNT;
        _ = self.buckets[bucket].fetchAdd(1, .release);
        _ = self.total.fetchAdd(1, .release);
    }

    pub fn rate(self: *const RateCounter) f64 {
        var sum: u64 = 0;
        for (&self.buckets) |*b| {
            sum += b.load(.acquire);
        }
        return @as(f64, @floatFromInt(sum)) / @as(f64, @floatFromInt(BUCKET_COUNT));
    }

    pub fn totalCount(self: *const RateCounter) u64 {
        return self.total.load(.acquire);
    }
};

// ============================================================================
// Tests
// ============================================================================

test "event creation" {
    const event = Event.init(.timer_fired).withId(42);
    try std.testing.expectEqual(EventKind.timer_fired, event.kind);
    try std.testing.expectEqual(@as(u64, 42), event.id);
    try std.testing.expect(event.timestamp_ns > 0);
}

test "event kind priority" {
    try std.testing.expect(EventKind.shutdown.priority() < EventKind.heartbeat.priority());
    try std.testing.expect(EventKind.error_occurred.priority() < EventKind.user_event.priority());
}

test "timer wheel basic" {
    var wheel = TimerWheel.init();
    const id = wheel.addTimer(100, false, 1);
    try std.testing.expect(id > 0);
    try std.testing.expectEqual(@as(u32, 1), wheel.active_count);

    const cancelled = wheel.cancelTimer(id);
    try std.testing.expect(cancelled);
    try std.testing.expectEqual(@as(u32, 0), wheel.active_count);
}

test "timer wheel tick and fire" {
    var wheel = TimerWheel.init();
    _ = wheel.addTimer(10, false, 42); // 1 tick
    try std.testing.expectEqual(@as(u32, 1), wheel.active_count);

    // Tick once to fire
    const fired = wheel.tick();
    try std.testing.expect(fired != null);
    try std.testing.expectEqual(@as(u64, 42), fired.?.callback_id);
}

test "event queue push pop" {
    var queue = EventQueue(16).init();
    try std.testing.expect(queue.isEmpty());

    const e1 = Event.init(.heartbeat).withId(1);
    try std.testing.expect(queue.push(e1));
    try std.testing.expectEqual(@as(usize, 1), queue.len());

    const popped = queue.pop();
    try std.testing.expect(popped != null);
    try std.testing.expectEqual(EventKind.heartbeat, popped.?.kind);
    try std.testing.expect(queue.isEmpty());
}

test "event queue overflow" {
    var queue = EventQueue(4).init();
    try std.testing.expect(queue.push(Event.init(.heartbeat)));
    try std.testing.expect(queue.push(Event.init(.heartbeat)));
    try std.testing.expect(queue.push(Event.init(.heartbeat)));
    // Queue capacity is 4 but usable is 3 (ring buffer)
    try std.testing.expect(!queue.push(Event.init(.heartbeat)));
    try std.testing.expectEqual(@as(u64, 1), queue.droppedCount());
}

test "loop stats" {
    var stats = LoopStats.init();
    stats.recordEvent();
    stats.recordEvent();
    stats.recordTimer();
    stats.recordError();

    try std.testing.expectEqual(@as(u64, 2), stats.events_processed.load(.acquire));
    try std.testing.expectEqual(@as(u64, 1), stats.timers_fired.load(.acquire));
    try std.testing.expectEqual(@as(u64, 1), stats.errors_handled.load(.acquire));
}

test "interval check" {
    var interval = Interval.init(1); // 1ms
    std.time.sleep(2_000_000); // 2ms
    try std.testing.expect(interval.check());
}

test "rate counter" {
    var counter = RateCounter.init();
    counter.increment();
    counter.increment();
    counter.increment();
    try std.testing.expectEqual(@as(u64, 3), counter.totalCount());
}

test "error severity ordering" {
    try std.testing.expect(@intFromEnum(ErrorSeverity.info) < @intFromEnum(ErrorSeverity.fatal));
    try std.testing.expectEqualStrings("CRITICAL", ErrorSeverity.critical.toStr());
}
