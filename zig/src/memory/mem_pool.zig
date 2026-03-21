// ============================================================================
// AXAR Zig Memory Pool — Arena allocator and slab allocator for engine
// From PRD.md: "High-performance memory management for the core engine"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;
const mem = std.mem;
const Allocator = std.mem.Allocator;

// ============================================================================
// Arena Allocator — Bump allocator with mass-free
// ============================================================================

pub const ArenaBlock = struct {
    data: []u8,
    used: usize,

    pub fn init(allocator: Allocator, size: usize) !ArenaBlock {
        const data = try allocator.alloc(u8, size);
        return .{ .data = data, .used = 0 };
    }

    pub fn deinit(self: *ArenaBlock, allocator: Allocator) void {
        allocator.free(self.data);
    }

    pub fn remaining(self: *const ArenaBlock) usize {
        return self.data.len - self.used;
    }

    pub fn alloc_bytes(self: *ArenaBlock, size: usize, alignment: usize) ?[]u8 {
        const aligned_offset = (self.used + alignment - 1) & ~(alignment - 1);
        if (aligned_offset + size > self.data.len) return null;
        const result = self.data[aligned_offset .. aligned_offset + size];
        self.used = aligned_offset + size;
        return result;
    }

    pub fn reset(self: *ArenaBlock) void {
        self.used = 0;
    }

    pub fn usage_pct(self: *const ArenaBlock) f64 {
        if (self.data.len == 0) return 0;
        return @as(f64, @floatFromInt(self.used)) / @as(f64, @floatFromInt(self.data.len)) * 100.0;
    }
};

pub const Arena = struct {
    blocks: std.ArrayList(ArenaBlock),
    backing: Allocator,
    block_size: usize,
    total_allocated: usize,
    total_used: usize,
    allocation_count: u64,

    const DEFAULT_BLOCK_SIZE: usize = 64 * 1024; // 64 KB

    pub fn init(backing: Allocator) Arena {
        return .{
            .blocks = std.ArrayList(ArenaBlock).init(backing),
            .backing = backing,
            .block_size = DEFAULT_BLOCK_SIZE,
            .total_allocated = 0,
            .total_used = 0,
            .allocation_count = 0,
        };
    }

    pub fn initSized(backing: Allocator, block_size: usize) Arena {
        var arena = init(backing);
        arena.block_size = if (block_size < 256) 256 else block_size;
        return arena;
    }

    pub fn deinit(self: *Arena) void {
        for (self.blocks.items) |*block| {
            block.deinit(self.backing);
        }
        self.blocks.deinit();
    }

    pub fn alloc_bytes(self: *Arena, size: usize) ![]u8 {
        return try self.alloc_aligned(size, 8);
    }

    pub fn alloc_aligned(self: *Arena, size: usize, alignment: usize) ![]u8 {
        self.allocation_count += 1;

        // Try existing blocks (last first)
        if (self.blocks.items.len > 0) {
            const last = &self.blocks.items[self.blocks.items.len - 1];
            if (last.alloc_bytes(size, alignment)) |result| {
                self.total_used += size;
                return result;
            }
        }

        // Need a new block
        const blk_size = @max(self.block_size, size + alignment);
        var new_block = try ArenaBlock.init(self.backing, blk_size);
        const result = new_block.alloc_bytes(size, alignment) orelse return error.OutOfMemory;
        try self.blocks.append(new_block);
        self.total_allocated += blk_size;
        self.total_used += size;
        return result;
    }

    pub fn reset(self: *Arena) void {
        for (self.blocks.items) |*block| {
            block.reset();
        }
        self.total_used = 0;
    }

    pub fn block_count(self: *const Arena) usize {
        return self.blocks.items.len;
    }

    pub fn usage_pct(self: *const Arena) f64 {
        if (self.total_allocated == 0) return 0;
        return @as(f64, @floatFromInt(self.total_used)) /
               @as(f64, @floatFromInt(self.total_allocated)) * 100.0;
    }

    pub fn stats(self: *const Arena) ArenaStats {
        return .{
            .blocks = self.block_count(),
            .total_allocated = self.total_allocated,
            .total_used = self.total_used,
            .allocation_count = self.allocation_count,
            .usage_pct = self.usage_pct(),
        };
    }
};

pub const ArenaStats = struct {
    blocks: usize,
    total_allocated: usize,
    total_used: usize,
    allocation_count: u64,
    usage_pct: f64,
};

// ============================================================================
// Slab Allocator — Fixed-size object pool
// ============================================================================

pub fn Slab(comptime T: type) type {
    return struct {
        slots: []SlabSlot,
        free_list: std.ArrayList(usize),
        capacity: usize,
        active: usize,
        backing: Allocator,
        stats: SlabStats,

        const Self = @This();

        const SlabSlot = struct {
            data: T,
            in_use: bool,
        };

        pub const SlabStats = struct {
            total_allocs: u64,
            total_frees: u64,
            high_watermark: usize,
            reuse_count: u64,
        };

        pub fn init(backing: Allocator, capacity: usize) !Self {
            const cap = if (capacity < 4) 4 else capacity;
            const slots = try backing.alloc(SlabSlot, cap);
            var free_list = std.ArrayList(usize).init(backing);

            for (0..cap) |i| {
                slots[i] = .{ .data = undefined, .in_use = false };
                try free_list.append(cap - 1 - i); // Push in reverse for LIFO
            }

            return .{
                .slots = slots,
                .free_list = free_list,
                .capacity = cap,
                .active = 0,
                .backing = backing,
                .stats = .{
                    .total_allocs = 0,
                    .total_frees = 0,
                    .high_watermark = 0,
                    .reuse_count = 0,
                },
            };
        }

        pub fn deinit(self: *Self) void {
            self.backing.free(self.slots);
            self.free_list.deinit();
        }

        pub fn acquire(self: *Self) !*T {
            if (self.free_list.items.len == 0) return error.OutOfMemory;

            const idx = self.free_list.pop();
            self.slots[idx].in_use = true;
            self.active += 1;
            self.stats.total_allocs += 1;

            if (self.active > self.stats.high_watermark) {
                self.stats.high_watermark = self.active;
            }

            return &self.slots[idx].data;
        }

        pub fn release(self: *Self, ptr: *T) void {
            // Find which slot this pointer belongs to
            const base = @intFromPtr(&self.slots[0]);
            const target = @intFromPtr(ptr) - @offsetOf(SlabSlot, "data");
            const idx = (target - base) / @sizeOf(SlabSlot);

            if (idx < self.capacity and self.slots[idx].in_use) {
                self.slots[idx].in_use = false;
                self.active -= 1;
                self.stats.total_frees += 1;
                self.stats.reuse_count += 1;
                self.free_list.append(idx) catch {};
            }
        }

        pub fn size(self: *const Self) usize {
            return self.active;
        }

        pub fn available(self: *const Self) usize {
            return self.capacity - self.active;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.active == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.active >= self.capacity;
        }

        pub fn usage_pct(self: *const Self) f64 {
            if (self.capacity == 0) return 0;
            return @as(f64, @floatFromInt(self.active)) /
                   @as(f64, @floatFromInt(self.capacity)) * 100.0;
        }

        pub fn getStats(self: *const Self) SlabStats {
            return self.stats;
        }

        pub fn reset(self: *Self) void {
            self.free_list.clearRetainingCapacity();
            for (0..self.capacity) |i| {
                self.slots[i].in_use = false;
                self.free_list.append(self.capacity - 1 - i) catch {};
            }
            self.active = 0;
        }
    };
}

// ============================================================================
// Ring Buffer — Fixed-size circular buffer
// ============================================================================

pub fn RingBuffer(comptime T: type) type {
    return struct {
        data: []T,
        head: usize,
        tail: usize,
        count: usize,
        capacity: usize,
        backing: Allocator,
        total_pushes: u64,
        total_pops: u64,
        overwrite_count: u64,

        const Self = @This();

        pub fn init(backing: Allocator, capacity: usize) !Self {
            const cap = if (capacity < 2) 2 else capacity;
            const data = try backing.alloc(T, cap);
            return .{
                .data = data,
                .head = 0,
                .tail = 0,
                .count = 0,
                .capacity = cap,
                .backing = backing,
                .total_pushes = 0,
                .total_pops = 0,
                .overwrite_count = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            self.backing.free(self.data);
        }

        pub fn push(self: *Self, item: T) void {
            self.data[self.head] = item;
            self.head = (self.head + 1) % self.capacity;
            self.total_pushes += 1;

            if (self.count == self.capacity) {
                // Overwrite oldest
                self.tail = (self.tail + 1) % self.capacity;
                self.overwrite_count += 1;
            } else {
                self.count += 1;
            }
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            const item = self.data[self.tail];
            self.tail = (self.tail + 1) % self.capacity;
            self.count -= 1;
            self.total_pops += 1;
            return item;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.data[self.tail];
        }

        pub fn peekLatest(self: *const Self) ?T {
            if (self.count == 0) return null;
            const idx = if (self.head == 0) self.capacity - 1 else self.head - 1;
            return self.data[idx];
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count == self.capacity;
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.count = 0;
        }

        pub fn usage_pct(self: *const Self) f64 {
            if (self.capacity == 0) return 0;
            return @as(f64, @floatFromInt(self.count)) /
                   @as(f64, @floatFromInt(self.capacity)) * 100.0;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "arena block alloc" {
    var block = try ArenaBlock.init(testing.allocator, 1024);
    defer block.deinit(testing.allocator);

    const a = block.alloc_bytes(100, 8);
    try testing.expect(a != null);
    try testing.expectEqual(@as(usize, 100), a.?.len);
    try testing.expect(block.used >= 100);
    try testing.expect(block.remaining() < 1024);
}

test "arena block reset" {
    var block = try ArenaBlock.init(testing.allocator, 512);
    defer block.deinit(testing.allocator);

    _ = block.alloc_bytes(200, 8);
    try testing.expect(block.used > 0);
    block.reset();
    try testing.expectEqual(@as(usize, 0), block.used);
}

test "arena multiple allocs" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const a = try arena.alloc_bytes(100);
    const b = try arena.alloc_bytes(200);
    const c = try arena.alloc_bytes(300);
    try testing.expectEqual(@as(usize, 100), a.len);
    try testing.expectEqual(@as(usize, 200), b.len);
    try testing.expectEqual(@as(usize, 300), c.len);
    try testing.expectEqual(@as(u64, 3), arena.allocation_count);
}

test "arena reset" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    _ = try arena.alloc_bytes(500);
    try testing.expect(arena.total_used > 0);
    arena.reset();
    try testing.expectEqual(@as(usize, 0), arena.total_used);
}

test "arena stats" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    _ = try arena.alloc_bytes(128);
    const s = arena.stats();
    try testing.expect(s.blocks > 0);
    try testing.expect(s.total_allocated > 0);
    try testing.expect(s.total_used > 0);
}

test "slab acquire and release" {
    const TestObj = struct { x: u32, y: u32 };
    var slab = try Slab(TestObj).init(testing.allocator, 8);
    defer slab.deinit();

    const a = try slab.acquire();
    a.* = .{ .x = 10, .y = 20 };
    try testing.expectEqual(@as(usize, 1), slab.size());
    try testing.expectEqual(@as(usize, 7), slab.available());

    slab.release(a);
    try testing.expectEqual(@as(usize, 0), slab.size());
    try testing.expect(slab.isEmpty());
}

test "slab full" {
    var slab = try Slab(u32).init(testing.allocator, 2);
    defer slab.deinit();

    _ = try slab.acquire();
    _ = try slab.acquire();
    try testing.expect(slab.isFull());

    const result = slab.acquire();
    try testing.expectError(error.OutOfMemory, result);
}

test "slab stats" {
    var slab = try Slab(u32).init(testing.allocator, 4);
    defer slab.deinit();

    const a = try slab.acquire();
    slab.release(a);
    _ = try slab.acquire(); // Reuse

    const stats = slab.getStats();
    try testing.expect(stats.total_allocs >= 2);
    try testing.expect(stats.total_frees >= 1);
}

test "ring buffer push pop" {
    var ring = try RingBuffer(u32).init(testing.allocator, 4);
    defer ring.deinit();

    ring.push(10);
    ring.push(20);
    ring.push(30);
    try testing.expectEqual(@as(usize, 3), ring.size());

    try testing.expectEqual(@as(?u32, 10), ring.pop());
    try testing.expectEqual(@as(?u32, 20), ring.pop());
    try testing.expectEqual(@as(usize, 1), ring.size());
}

test "ring buffer overflow" {
    var ring = try RingBuffer(u32).init(testing.allocator, 3);
    defer ring.deinit();

    ring.push(1);
    ring.push(2);
    ring.push(3);
    ring.push(4); // Overwrites oldest (1)

    try testing.expect(ring.isFull());
    try testing.expectEqual(@as(?u32, 2), ring.pop()); // 1 was overwritten
    try testing.expect(ring.overwrite_count == 1);
}

test "ring buffer peek" {
    var ring = try RingBuffer(u32).init(testing.allocator, 4);
    defer ring.deinit();

    ring.push(100);
    ring.push(200);
    try testing.expectEqual(@as(?u32, 100), ring.peek());
    try testing.expectEqual(@as(?u32, 200), ring.peekLatest());
}

test "ring buffer clear" {
    var ring = try RingBuffer(u32).init(testing.allocator, 4);
    defer ring.deinit();

    ring.push(1);
    ring.push(2);
    ring.clear();
    try testing.expect(ring.isEmpty());
    try testing.expectEqual(@as(?u32, null), ring.pop());
}
