// ============================================================================
// AXAR Zig Ring Buffer — Lock-free circular buffer for streaming data
// From PRD.md: "High-throughput data pipelines for engine core"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Fixed-Size Ring Buffer
// ============================================================================

pub fn RingBuffer(comptime T: type, comptime SIZE: usize) type {
    return struct {
        const Self = @This();
        const CAPACITY = SIZE;

        data: [CAPACITY]T,
        head: usize,     // next write position
        tail: usize,     // next read position
        count: usize,
        total_written: u64,
        total_read: u64,
        overflow_count: u64,

        pub fn init() Self {
            return Self{
                .data = undefined,
                .head = 0,
                .tail = 0,
                .count = 0,
                .total_written = 0,
                .total_read = 0,
                .overflow_count = 0,
            };
        }

        pub fn push(self: *Self, item: T) bool {
            if (self.count >= CAPACITY) {
                self.overflow_count += 1;
                return false;
            }
            self.data[self.head] = item;
            self.head = (self.head + 1) % CAPACITY;
            self.count += 1;
            self.total_written += 1;
            return true;
        }

        pub fn pushForce(self: *Self, item: T) void {
            if (self.count >= CAPACITY) {
                // Overwrite oldest
                self.tail = (self.tail + 1) % CAPACITY;
                self.overflow_count += 1;
            } else {
                self.count += 1;
            }
            self.data[self.head] = item;
            self.head = (self.head + 1) % CAPACITY;
            self.total_written += 1;
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            const item = self.data[self.tail];
            self.tail = (self.tail + 1) % CAPACITY;
            self.count -= 1;
            self.total_read += 1;
            return item;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.data[self.tail];
        }

        pub fn peekBack(self: *const Self) ?T {
            if (self.count == 0) return null;
            const idx = if (self.head == 0) CAPACITY - 1 else self.head - 1;
            return self.data[idx];
        }

        pub fn at(self: *const Self, index: usize) ?T {
            if (index >= self.count) return null;
            return self.data[(self.tail + index) % CAPACITY];
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn capacity(self: *const Self) usize {
            _ = self;
            return CAPACITY;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count >= CAPACITY;
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.count = 0;
        }

        pub fn available(self: *const Self) usize {
            return CAPACITY - self.count;
        }

        pub fn drain(self: *Self, out: []T) usize {
            var i: usize = 0;
            while (i < out.len) {
                if (self.pop()) |val| {
                    out[i] = val;
                    i += 1;
                } else break;
            }
            return i;
        }

        pub fn fillRate(self: *const Self) f64 {
            return @as(f64, @floatFromInt(self.count)) /
                @as(f64, @floatFromInt(CAPACITY));
        }

        // Write multiple items, returns count written
        pub fn pushMany(self: *Self, items: []const T) usize {
            var written: usize = 0;
            for (items) |item| {
                if (self.push(item)) {
                    written += 1;
                } else break;
            }
            return written;
        }

        // Skip n items from front (discard)
        pub fn skip(self: *Self, n: usize) usize {
            var skipped: usize = 0;
            while (skipped < n and self.count > 0) {
                self.tail = (self.tail + 1) % CAPACITY;
                self.count -= 1;
                skipped += 1;
            }
            return skipped;
        }

        // Check if contains a value
        pub fn contains(self: *const Self, value: T) bool {
            var i: usize = 0;
            while (i < self.count) : (i += 1) {
                if (self.data[(self.tail + i) % CAPACITY] == value) return true;
            }
            return false;
        }
    };
}

// ============================================================================
// Dynamic Ring Buffer (heap allocated, resizable)
// ============================================================================

pub fn DynamicRingBuffer(comptime T: type) type {
    return struct {
        const Self = @This();
        const MIN_CAP: usize = 16;

        data: []T,
        head: usize,
        tail: usize,
        count: usize,
        cap: usize,
        alloc: std.mem.Allocator,
        total_written: u64,
        total_read: u64,
        resize_count: u64,

        pub fn init(allocator: std.mem.Allocator) !Self {
            return initWithCapacity(allocator, MIN_CAP);
        }

        pub fn initWithCapacity(allocator: std.mem.Allocator, capacity: usize) !Self {
            const cap = if (capacity < MIN_CAP) MIN_CAP else capacity;
            const data = try allocator.alloc(T, cap);
            return Self{
                .data = data,
                .head = 0,
                .tail = 0,
                .count = 0,
                .cap = cap,
                .alloc = allocator,
                .total_written = 0,
                .total_read = 0,
                .resize_count = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            self.alloc.free(self.data);
        }

        pub fn push(self: *Self, item: T) !void {
            if (self.count >= self.cap) {
                try self.grow();
            }
            self.data[self.head] = item;
            self.head = (self.head + 1) % self.cap;
            self.count += 1;
            self.total_written += 1;
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            const item = self.data[self.tail];
            self.tail = (self.tail + 1) % self.cap;
            self.count -= 1;
            self.total_read += 1;
            return item;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.data[self.tail];
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn capacity(self: *const Self) usize {
            return self.cap;
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.count = 0;
        }

        fn grow(self: *Self) !void {
            const new_cap = self.cap * 2;
            const new_data = try self.alloc.alloc(T, new_cap);

            // Copy elements in order
            var i: usize = 0;
            while (i < self.count) : (i += 1) {
                new_data[i] = self.data[(self.tail + i) % self.cap];
            }

            self.alloc.free(self.data);
            self.data = new_data;
            self.tail = 0;
            self.head = self.count;
            self.cap = new_cap;
            self.resize_count += 1;
        }

        pub fn at(self: *const Self, index: usize) ?T {
            if (index >= self.count) return null;
            return self.data[(self.tail + index) % self.cap];
        }

        pub fn drain(self: *Self, out: []T) usize {
            var i: usize = 0;
            while (i < out.len) {
                if (self.pop()) |val| {
                    out[i] = val;
                    i += 1;
                } else break;
            }
            return i;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "ring buffer push/pop" {
    var rb = RingBuffer(u32, 4).init();
    try testing.expect(rb.push(10));
    try testing.expect(rb.push(20));
    try testing.expect(rb.push(30));
    try testing.expectEqual(@as(?u32, 10), rb.pop());
    try testing.expectEqual(@as(?u32, 20), rb.pop());
    try testing.expectEqual(@as(?u32, 30), rb.pop());
    try testing.expectEqual(@as(?u32, null), rb.pop());
}

test "ring buffer full" {
    var rb = RingBuffer(u32, 2).init();
    try testing.expect(rb.push(1));
    try testing.expect(rb.push(2));
    try testing.expect(!rb.push(3)); // full
    try testing.expect(rb.isFull());
}

test "ring buffer force push" {
    var rb = RingBuffer(u32, 2).init();
    rb.pushForce(1);
    rb.pushForce(2);
    rb.pushForce(3); // overwrites 1
    try testing.expectEqual(@as(?u32, 2), rb.pop());
    try testing.expectEqual(@as(?u32, 3), rb.pop());
}

test "ring buffer peek" {
    var rb = RingBuffer(u32, 4).init();
    try testing.expect(rb.push(42));
    try testing.expectEqual(@as(?u32, 42), rb.peek());
    try testing.expectEqual(@as(usize, 1), rb.size()); // peek doesn't consume
}

test "ring buffer peek back" {
    var rb = RingBuffer(u32, 4).init();
    _ = rb.push(10);
    _ = rb.push(20);
    try testing.expectEqual(@as(?u32, 20), rb.peekBack());
}

test "ring buffer at" {
    var rb = RingBuffer(u32, 4).init();
    _ = rb.push(10);
    _ = rb.push(20);
    _ = rb.push(30);
    try testing.expectEqual(@as(?u32, 10), rb.at(0));
    try testing.expectEqual(@as(?u32, 20), rb.at(1));
    try testing.expectEqual(@as(?u32, 30), rb.at(2));
    try testing.expectEqual(@as(?u32, null), rb.at(3));
}

test "ring buffer clear" {
    var rb = RingBuffer(u32, 4).init();
    _ = rb.push(1);
    _ = rb.push(2);
    rb.clear();
    try testing.expect(rb.isEmpty());
}

test "ring buffer contains" {
    var rb = RingBuffer(u32, 8).init();
    _ = rb.push(42);
    _ = rb.push(99);
    try testing.expect(rb.contains(42));
    try testing.expect(!rb.contains(100));
}

test "ring buffer drain" {
    var rb = RingBuffer(u32, 8).init();
    _ = rb.push(1);
    _ = rb.push(2);
    _ = rb.push(3);
    var buf: [5]u32 = undefined;
    const n = rb.drain(&buf);
    try testing.expectEqual(@as(usize, 3), n);
    try testing.expect(rb.isEmpty());
}

test "ring buffer push many" {
    var rb = RingBuffer(u32, 4).init();
    const items = [_]u32{ 1, 2, 3, 4, 5 };
    const n = rb.pushMany(&items);
    try testing.expectEqual(@as(usize, 4), n); // only 4 fit
}

test "ring buffer skip" {
    var rb = RingBuffer(u32, 8).init();
    _ = rb.push(1);
    _ = rb.push(2);
    _ = rb.push(3);
    try testing.expectEqual(@as(usize, 2), rb.skip(2));
    try testing.expectEqual(@as(?u32, 3), rb.peek());
}

test "dynamic ring buffer" {
    var drb = try DynamicRingBuffer(u32).init(testing.allocator);
    defer drb.deinit();

    try drb.push(10);
    try drb.push(20);
    try testing.expectEqual(@as(?u32, 10), drb.pop());
    try testing.expectEqual(@as(usize, 1), drb.size());
}

test "dynamic ring buffer grow" {
    var drb = try DynamicRingBuffer(u32).initWithCapacity(testing.allocator, 4);
    defer drb.deinit();

    var i: u32 = 0;
    while (i < 100) : (i += 1) {
        try drb.push(i);
    }
    try testing.expectEqual(@as(usize, 100), drb.size());
    try testing.expect(drb.resize_count > 0);

    // Verify order
    i = 0;
    while (i < 100) : (i += 1) {
        try testing.expectEqual(@as(?u32, i), drb.pop());
    }
}

test "dynamic ring buffer at" {
    var drb = try DynamicRingBuffer(u32).init(testing.allocator);
    defer drb.deinit();

    try drb.push(10);
    try drb.push(20);
    try testing.expectEqual(@as(?u32, 10), drb.at(0));
    try testing.expectEqual(@as(?u32, 20), drb.at(1));
}

test "ring buffer fill rate" {
    var rb = RingBuffer(u32, 4).init();
    try testing.expect(rb.fillRate() < 0.01);
    _ = rb.push(1);
    _ = rb.push(2);
    try testing.expect(rb.fillRate() > 0.49);
}
