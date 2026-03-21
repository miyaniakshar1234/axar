// ============================================================================
// AXAR Zig Priority Queue — Min-heap with configurable comparator
// From PRD.md: "Efficient priority scheduling for engine task management"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Priority Queue
// ============================================================================

pub fn PriorityQueue(comptime T: type) type {
    return struct {
        const Self = @This();
        const INITIAL_CAP: usize = 16;

        items: []T,
        count: usize,
        capacity: usize,
        alloc: std.mem.Allocator,
        push_count: u64,
        pop_count: u64,
        is_min_heap: bool,

        pub fn initMin(allocator: std.mem.Allocator) !Self {
            return initWithCapacity(allocator, INITIAL_CAP, true);
        }

        pub fn initMax(allocator: std.mem.Allocator) !Self {
            return initWithCapacity(allocator, INITIAL_CAP, false);
        }

        fn initWithCapacity(allocator: std.mem.Allocator, cap: usize, min_heap: bool) !Self {
            const items = try allocator.alloc(T, cap);
            return Self{
                .items = items,
                .count = 0,
                .capacity = cap,
                .alloc = allocator,
                .push_count = 0,
                .pop_count = 0,
                .is_min_heap = min_heap,
            };
        }

        pub fn deinit(self: *Self) void {
            self.alloc.free(self.items);
        }

        fn compare(self: *const Self, a: T, b: T) bool {
            // Returns true if a should be higher priority than b
            if (self.is_min_heap) return a < b;
            return a > b;
        }

        pub fn push(self: *Self, item: T) !void {
            self.push_count += 1;
            if (self.count >= self.capacity) {
                try self.grow();
            }
            self.items[self.count] = item;
            self.count += 1;
            self.siftUp(self.count - 1);
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            self.pop_count += 1;
            const result = self.items[0];
            self.count -= 1;
            if (self.count > 0) {
                self.items[0] = self.items[self.count];
                self.siftDown(0);
            }
            return result;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.items[0];
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn clear(self: *Self) void {
            self.count = 0;
        }

        pub fn contains(self: *const Self, item: T) bool {
            for (self.items[0..self.count]) |it| {
                if (it == item) return true;
            }
            return false;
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

        pub fn pushMany(self: *Self, items: []const T) !void {
            for (items) |item| {
                try self.push(item);
            }
        }

        fn siftUp(self: *Self, start_idx: usize) void {
            var idx = start_idx;
            while (idx > 0) {
                const parent = (idx - 1) / 2;
                if (self.compare(self.items[idx], self.items[parent])) {
                    const tmp = self.items[idx];
                    self.items[idx] = self.items[parent];
                    self.items[parent] = tmp;
                    idx = parent;
                } else break;
            }
        }

        fn siftDown(self: *Self, start_idx: usize) void {
            var idx = start_idx;
            while (true) {
                var target = idx;
                const left = 2 * idx + 1;
                const right = 2 * idx + 2;

                if (left < self.count and self.compare(self.items[left], self.items[target])) {
                    target = left;
                }
                if (right < self.count and self.compare(self.items[right], self.items[target])) {
                    target = right;
                }
                if (target == idx) break;

                const tmp = self.items[idx];
                self.items[idx] = self.items[target];
                self.items[target] = tmp;
                idx = target;
            }
        }

        fn grow(self: *Self) !void {
            const new_cap = self.capacity * 2;
            const new_items = try self.alloc.alloc(T, new_cap);
            @memcpy(new_items[0..self.count], self.items[0..self.count]);
            self.alloc.free(self.items);
            self.items = new_items;
            self.capacity = new_cap;
        }

        // Convert to sorted array (destructive)
        pub fn toSorted(self: *Self, out: []T) usize {
            return self.drain(out);
        }

        pub fn merge(self: *Self, other: *Self) !void {
            for (other.items[0..other.count]) |item| {
                try self.push(item);
            }
            other.count = 0;
        }
    };
}

// ============================================================================
// Bounded Priority Queue (fixed max size, keeps top-K elements)
// ============================================================================

pub fn BoundedPriorityQueue(comptime T: type) type {
    return struct {
        const Self = @This();

        items: []T,
        count: usize,
        max_size: usize,
        alloc: std.mem.Allocator,
        evictions: u64,
        is_min_heap: bool,

        pub fn init(allocator: std.mem.Allocator, max_size: usize, min_heap: bool) !Self {
            const items = try allocator.alloc(T, max_size);
            return Self{
                .items = items,
                .count = 0,
                .max_size = max_size,
                .alloc = allocator,
                .evictions = 0,
                .is_min_heap = min_heap,
            };
        }

        pub fn deinit(self: *Self) void {
            self.alloc.free(self.items);
        }

        fn compare(self: *const Self, a: T, b: T) bool {
            if (self.is_min_heap) return a < b;
            return a > b;
        }

        fn reverseCompare(self: *const Self, a: T, b: T) bool {
            if (self.is_min_heap) return a > b;
            return a < b;
        }

        pub fn offer(self: *Self, item: T) bool {
            if (self.count < self.max_size) {
                self.items[self.count] = item;
                self.count += 1;
                self.siftUp(self.count - 1);
                return true;
            }

            // Check if new item should replace root
            if (self.count > 0 and self.reverseCompare(item, self.items[0])) {
                self.items[0] = item;
                self.siftDown(0);
                self.evictions += 1;
                return true;
            }

            return false;
        }

        pub fn poll(self: *Self) ?T {
            if (self.count == 0) return null;
            const result = self.items[0];
            self.count -= 1;
            if (self.count > 0) {
                self.items[0] = self.items[self.count];
                self.siftDown(0);
            }
            return result;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.items[0];
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count >= self.max_size;
        }

        fn siftUp(self: *Self, start: usize) void {
            var idx = start;
            while (idx > 0) {
                const parent = (idx - 1) / 2;
                if (self.compare(self.items[idx], self.items[parent])) {
                    const tmp = self.items[idx];
                    self.items[idx] = self.items[parent];
                    self.items[parent] = tmp;
                    idx = parent;
                } else break;
            }
        }

        fn siftDown(self: *Self, start: usize) void {
            var idx = start;
            while (true) {
                var target = idx;
                const left = 2 * idx + 1;
                const right = 2 * idx + 2;
                if (left < self.count and self.compare(self.items[left], self.items[target])) target = left;
                if (right < self.count and self.compare(self.items[right], self.items[target])) target = right;
                if (target == idx) break;
                const tmp = self.items[idx];
                self.items[idx] = self.items[target];
                self.items[target] = tmp;
                idx = target;
            }
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "min heap basic" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    try pq.push(30);
    try pq.push(10);
    try pq.push(20);

    try testing.expectEqual(@as(?u32, 10), pq.peek());
    try testing.expectEqual(@as(?u32, 10), pq.pop());
    try testing.expectEqual(@as(?u32, 20), pq.pop());
    try testing.expectEqual(@as(?u32, 30), pq.pop());
    try testing.expectEqual(@as(?u32, null), pq.pop());
}

test "max heap basic" {
    var pq = try PriorityQueue(u32).initMax(testing.allocator);
    defer pq.deinit();

    try pq.push(10);
    try pq.push(30);
    try pq.push(20);

    try testing.expectEqual(@as(?u32, 30), pq.pop());
    try testing.expectEqual(@as(?u32, 20), pq.pop());
    try testing.expectEqual(@as(?u32, 10), pq.pop());
}

test "size and empty" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    try testing.expect(pq.isEmpty());
    try pq.push(1);
    try testing.expectEqual(@as(usize, 1), pq.size());
    try testing.expect(!pq.isEmpty());
}

test "contains" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    try pq.push(42);
    try testing.expect(pq.contains(42));
    try testing.expect(!pq.contains(99));
}

test "clear" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    try pq.push(1);
    try pq.push(2);
    pq.clear();
    try testing.expect(pq.isEmpty());
}

test "push many" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    const items = [_]u32{ 5, 3, 7, 1, 9 };
    try pq.pushMany(&items);
    try testing.expectEqual(@as(usize, 5), pq.size());
    try testing.expectEqual(@as(?u32, 1), pq.peek());
}

test "drain" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    try pq.push(30);
    try pq.push(10);
    try pq.push(20);

    var buf: [5]u32 = undefined;
    const n = pq.drain(&buf);
    try testing.expectEqual(@as(usize, 3), n);
    try testing.expectEqual(@as(u32, 10), buf[0]);
    try testing.expectEqual(@as(u32, 20), buf[1]);
    try testing.expectEqual(@as(u32, 30), buf[2]);
}

test "grow" {
    var pq = try PriorityQueue(u32).initMin(testing.allocator);
    defer pq.deinit();

    var i: u32 = 0;
    while (i < 100) : (i += 1) {
        try pq.push(100 - i);
    }
    try testing.expectEqual(@as(usize, 100), pq.size());
    try testing.expectEqual(@as(?u32, 1), pq.peek());
}

test "bounded pq basic" {
    var bpq = try BoundedPriorityQueue(u32).init(testing.allocator, 3, true);
    defer bpq.deinit();

    _ = bpq.offer(30);
    _ = bpq.offer(10);
    _ = bpq.offer(20);
    try testing.expect(bpq.isFull());
    try testing.expectEqual(@as(usize, 3), bpq.size());
}

test "bounded pq eviction" {
    var bpq = try BoundedPriorityQueue(u32).init(testing.allocator, 3, true);
    defer bpq.deinit();

    _ = bpq.offer(10);
    _ = bpq.offer(20);
    _ = bpq.offer(30);
    // Offer 5 — smaller than root (10), should NOT replace in min-heap used for top-K
    // Actually for top-K largest, we use a min-heap and replace root if new > root
    _ = bpq.offer(50); // 50 > root(10), replaces
    try testing.expect(bpq.evictions > 0);
}
