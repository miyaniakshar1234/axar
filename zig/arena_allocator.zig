// ============================================================================
// AXAR Zig Arena Allocator — Region-based memory management
// From CompleteStack.md: "Zero-cost memory management with arenas"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

// ============================================================================
// Arena Configuration
// ============================================================================

pub const ArenaConfig = struct {
    initial_block_size: usize = 4096,
    max_block_size: usize = 1024 * 1024, // 1MB
    growth_factor: usize = 2,
    alignment: usize = 16,
};

// ============================================================================
// Memory Block — Linked list of memory regions
// ============================================================================

pub const Block = struct {
    data: []u8,
    used: usize,
    capacity: usize,
    next: ?*Block,
    id: usize,

    pub fn init(data: []u8, id: usize) Block {
        return Block{
            .data = data,
            .used = 0,
            .capacity = data.len,
            .next = null,
            .id = id,
        };
    }

    pub fn available(self: *const Block) usize {
        return self.capacity - self.used;
    }

    pub fn usagePercent(self: *const Block) f64 {
        if (self.capacity == 0) return 0;
        return @as(f64, @floatFromInt(self.used)) / @as(f64, @floatFromInt(self.capacity)) * 100;
    }

    pub fn alignedUsed(self: *const Block, alignment: usize) usize {
        return (self.used + alignment - 1) & ~(alignment - 1);
    }

    pub fn tryAlloc(self: *Block, size: usize, alignment: usize) ?[]u8 {
        const aligned = self.alignedUsed(alignment);
        if (aligned + size > self.capacity) return null;
        self.used = aligned + size;
        return self.data[aligned .. aligned + size];
    }
};

// ============================================================================
// Arena Statistics
// ============================================================================

pub const ArenaStats = struct {
    total_allocated: usize,
    total_used: usize,
    block_count: usize,
    allocation_count: usize,
    largest_allocation: usize,
    peak_usage: usize,
    reset_count: usize,
    wasted_bytes: usize,

    pub fn init() ArenaStats {
        return ArenaStats{
            .total_allocated = 0,
            .total_used = 0,
            .block_count = 0,
            .allocation_count = 0,
            .largest_allocation = 0,
            .peak_usage = 0,
            .reset_count = 0,
            .wasted_bytes = 0,
        };
    }

    pub fn efficiencyPercent(self: *const ArenaStats) f64 {
        if (self.total_allocated == 0) return 100;
        return @as(f64, @floatFromInt(self.total_used)) / @as(f64, @floatFromInt(self.total_allocated)) * 100;
    }

    pub fn avgAllocationSize(self: *const ArenaStats) f64 {
        if (self.allocation_count == 0) return 0;
        return @as(f64, @floatFromInt(self.total_used)) / @as(f64, @floatFromInt(self.allocation_count));
    }
};

// ============================================================================
// Arena Allocator — Main Structure
// ============================================================================

pub const Arena = struct {
    backing: Allocator,
    config: ArenaConfig,
    head: ?*Block,
    current: ?*Block,
    stats: ArenaStats,
    next_block_size: usize,
    block_counter: usize,

    /// Create a new arena backed by the given allocator
    pub fn init(backing: Allocator) Arena {
        return Arena.initWithConfig(backing, ArenaConfig{});
    }

    pub fn initWithConfig(backing: Allocator, config: ArenaConfig) Arena {
        return Arena{
            .backing = backing,
            .config = config,
            .head = null,
            .current = null,
            .stats = ArenaStats.init(),
            .next_block_size = config.initial_block_size,
            .block_counter = 0,
        };
    }

    /// Allocate memory from the arena
    pub fn alloc(self: *Arena, comptime T: type, count: usize) ![]T {
        const byte_count = @sizeOf(T) * count;
        const alignment = @alignOf(T);

        const bytes = try self.allocBytes(byte_count, alignment);
        const ptr: [*]T = @ptrCast(@alignCast(bytes.ptr));
        return ptr[0..count];
    }

    /// Allocate a single item
    pub fn create(self: *Arena, comptime T: type) !*T {
        const items = try self.alloc(T, 1);
        return &items[0];
    }

    /// Allocate raw bytes
    pub fn allocBytes(self: *Arena, size: usize, alignment: usize) ![]u8 {
        if (size == 0) return &[_]u8{};

        // Track stats
        self.stats.allocation_count += 1;
        if (size > self.stats.largest_allocation) {
            self.stats.largest_allocation = size;
        }

        // Try current block first
        if (self.current) |block| {
            if (block.tryAlloc(size, alignment)) |result| {
                self.stats.total_used += size;
                self.updatePeak();
                return result;
            }
        }

        // Need a new block
        try self.addBlock(size);
        if (self.current) |block| {
            if (block.tryAlloc(size, alignment)) |result| {
                self.stats.total_used += size;
                self.updatePeak();
                return result;
            }
        }

        return error.OutOfMemory;
    }

    /// Duplicate a string in the arena
    pub fn dupe(self: *Arena, s: []const u8) ![]u8 {
        const copy = try self.allocBytes(s.len, 1);
        @memcpy(copy, s);
        return copy;
    }

    /// Create a formatted string in the arena
    pub fn print(self: *Arena, comptime fmt: []const u8, args: anytype) ![]u8 {
        // Estimate size (generous)
        var buf: [4096]u8 = undefined;
        const result = std.fmt.bufPrint(&buf, fmt, args) catch return error.OutOfMemory;
        return self.dupe(result);
    }

    /// Reset the arena, keeping allocated blocks for reuse
    pub fn reset(self: *Arena) void {
        var block = self.head;
        while (block) |b| {
            self.stats.wasted_bytes += b.available();
            b.used = 0;
            block = b.next;
        }
        self.current = self.head;
        self.stats.total_used = 0;
        self.stats.allocation_count = 0;
        self.stats.reset_count += 1;
    }

    /// Free all memory back to backing allocator
    pub fn deinit(self: *Arena) void {
        var block = self.head;
        while (block) |b| {
            const next = b.next;
            self.backing.free(b.data);
            self.backing.destroy(b);
            block = next;
        }
        self.head = null;
        self.current = null;
    }

    /// Get current stats
    pub fn getStats(self: *const Arena) ArenaStats {
        return self.stats;
    }

    /// Get total capacity across all blocks
    pub fn totalCapacity(self: *const Arena) usize {
        var total: usize = 0;
        var block = self.head;
        while (block) |b| {
            total += b.capacity;
            block = b.next;
        }
        return total;
    }

    /// Get total used across all blocks
    pub fn totalUsed(self: *const Arena) usize {
        var total: usize = 0;
        var block = self.head;
        while (block) |b| {
            total += b.used;
            block = b.next;
        }
        return total;
    }

    // Internal: add a new block
    fn addBlock(self: *Arena, min_size: usize) !void {
        const block_size = @max(self.next_block_size, min_size + self.config.alignment);
        const data = try self.backing.alloc(u8, block_size);

        const block = try self.backing.create(Block);
        self.block_counter += 1;
        block.* = Block.init(data, self.block_counter);

        // Link into list
        if (self.head == null) {
            self.head = block;
        } else {
            // Append to end
            var last = self.head.?;
            while (last.next) |next| {
                last = next;
            }
            last.next = block;
        }
        self.current = block;

        // Update stats
        self.stats.total_allocated += block_size;
        self.stats.block_count += 1;

        // Grow next block size
        self.next_block_size = @min(
            self.next_block_size * self.config.growth_factor,
            self.config.max_block_size,
        );
    }

    fn updatePeak(self: *Arena) void {
        if (self.stats.total_used > self.stats.peak_usage) {
            self.stats.peak_usage = self.stats.total_used;
        }
    }
};

// ============================================================================
// Scratch Arena — Temporary arena with automatic cleanup
// ============================================================================

pub const ScratchArena = struct {
    arena: Arena,

    pub fn init(backing: Allocator) ScratchArena {
        return ScratchArena{
            .arena = Arena.init(backing),
        };
    }

    pub fn deinit(self: *ScratchArena) void {
        self.arena.deinit();
    }

    pub fn allocator(self: *ScratchArena) *Arena {
        return &self.arena;
    }

    pub fn begin(self: *ScratchArena) ScratchScope {
        return ScratchScope{
            .arena = &self.arena,
            .saved_used = self.arena.totalUsed(),
        };
    }
};

pub const ScratchScope = struct {
    arena: *Arena,
    saved_used: usize,

    pub fn end(self: *ScratchScope) void {
        self.arena.reset();
    }

    pub fn alloc(self: *ScratchScope, comptime T: type, count: usize) ![]T {
        return self.arena.alloc(T, count);
    }
};

// ============================================================================
// Pool Allocator — Fixed-size object pool
// ============================================================================

pub fn Pool(comptime T: type) type {
    return struct {
        const Self = @This();
        const SLOT_SIZE = @max(@sizeOf(T), @sizeOf(?*T));

        arena: Arena,
        free_list: ?*FreeNode,
        alive_count: usize,
        total_created: usize,

        const FreeNode = struct {
            next: ?*FreeNode,
        };

        pub fn init(backing: Allocator) Self {
            return Self{
                .arena = Arena.init(backing),
                .free_list = null,
                .alive_count = 0,
                .total_created = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            self.arena.deinit();
        }

        pub fn acquire(self: *Self) !*T {
            if (self.free_list) |node| {
                self.free_list = node.next;
                const ptr: *T = @ptrCast(@alignCast(node));
                ptr.* = std.mem.zeroes(T);
                self.alive_count += 1;
                return ptr;
            }

            const item = try self.arena.create(T);
            item.* = std.mem.zeroes(T);
            self.alive_count += 1;
            self.total_created += 1;
            return item;
        }

        pub fn release(self: *Self, ptr: *T) void {
            const node: *FreeNode = @ptrCast(@alignCast(ptr));
            node.next = self.free_list;
            self.free_list = node;
            self.alive_count -= 1;
        }

        pub fn aliveCount(self: *const Self) usize {
            return self.alive_count;
        }

        pub fn freeCount(self: *const Self) usize {
            var count: usize = 0;
            var node = self.free_list;
            while (node) |n| {
                count += 1;
                node = n.next;
            }
            return count;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "arena basic allocation" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const data = try arena.allocBytes(100, 8);
    try testing.expectEqual(@as(usize, 100), data.len);
    try testing.expect(arena.stats.allocation_count == 1);
    try testing.expect(arena.stats.total_used == 100);
}

test "arena typed allocation" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const ints = try arena.alloc(u32, 10);
    try testing.expectEqual(@as(usize, 10), ints.len);

    for (ints, 0..) |*val, i| {
        val.* = @intCast(i);
    }

    try testing.expectEqual(@as(u32, 5), ints[5]);
}

test "arena create single" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const Point = struct { x: f32, y: f32 };
    const pt = try arena.create(Point);
    pt.x = 1.0;
    pt.y = 2.0;
    try testing.expectEqual(@as(f32, 1.0), pt.x);
}

test "arena dupe string" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const original = "hello, arena!";
    const copy = try arena.dupe(original);
    try testing.expectEqualStrings(original, copy);
}

test "arena multiple blocks" {
    var arena = Arena.initWithConfig(testing.allocator, .{ .initial_block_size = 64 });
    defer arena.deinit();

    // Allocate more than one block
    _ = try arena.allocBytes(50, 1);
    _ = try arena.allocBytes(50, 1);
    _ = try arena.allocBytes(50, 1);

    try testing.expect(arena.stats.block_count >= 2);
    try testing.expectEqual(@as(usize, 3), arena.stats.allocation_count);
}

test "arena reset" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    _ = try arena.allocBytes(100, 1);
    _ = try arena.allocBytes(200, 1);

    const blocks_before = arena.stats.block_count;
    arena.reset();

    try testing.expectEqual(@as(usize, blocks_before), arena.stats.block_count);
    try testing.expectEqual(@as(usize, 0), arena.stats.allocation_count);
    try testing.expectEqual(@as(usize, 1), arena.stats.reset_count);

    // Can allocate again after reset
    _ = try arena.allocBytes(50, 1);
    try testing.expectEqual(@as(usize, 1), arena.stats.allocation_count);
}

test "arena stats" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    _ = try arena.allocBytes(100, 1);
    _ = try arena.allocBytes(200, 1);
    _ = try arena.allocBytes(300, 1);

    const stats = arena.getStats();
    try testing.expectEqual(@as(usize, 3), stats.allocation_count);
    try testing.expectEqual(@as(usize, 600), stats.total_used);
    try testing.expectEqual(@as(usize, 300), stats.largest_allocation);
    try testing.expect(stats.peak_usage >= 600);
    try testing.expect(stats.efficiencyPercent() > 0);
}

test "block operations" {
    var data: [256]u8 = undefined;
    var block = Block.init(&data, 1);

    try testing.expectEqual(@as(usize, 256), block.available());
    try testing.expectEqual(@as(f64, 0), block.usagePercent());

    const result = block.tryAlloc(100, 8);
    try testing.expect(result != null);
    try testing.expectEqual(@as(usize, 100), result.?.len);
    try testing.expect(block.available() < 256);
}

test "pool allocator" {
    const Item = struct { value: u32, active: bool };
    var pool = Pool(Item).init(testing.allocator);
    defer pool.deinit();

    const a = try pool.acquire();
    a.value = 42;
    a.active = true;
    try testing.expectEqual(@as(usize, 1), pool.aliveCount());

    const b = try pool.acquire();
    b.value = 99;
    try testing.expectEqual(@as(usize, 2), pool.aliveCount());

    pool.release(a);
    try testing.expectEqual(@as(usize, 1), pool.aliveCount());
    try testing.expectEqual(@as(usize, 1), pool.freeCount());

    // Acquire reuses freed slot
    const c = try pool.acquire();
    try testing.expectEqual(@as(usize, 2), pool.aliveCount());
    try testing.expectEqual(@as(usize, 0), pool.freeCount());
    _ = c;
}

test "scratch arena" {
    var scratch = ScratchArena.init(testing.allocator);
    defer scratch.deinit();

    var scope = scratch.begin();
    const data = try scope.alloc(u8, 100);
    try testing.expectEqual(@as(usize, 100), data.len);
    scope.end();
}

test "arena config" {
    const config = ArenaConfig{
        .initial_block_size = 1024,
        .max_block_size = 64 * 1024,
        .growth_factor = 4,
        .alignment = 32,
    };
    var arena = Arena.initWithConfig(testing.allocator, config);
    defer arena.deinit();

    _ = try arena.allocBytes(500, 32);
    try testing.expect(arena.stats.total_allocated >= 1024);
}

test "arena zero size" {
    var arena = Arena.init(testing.allocator);
    defer arena.deinit();

    const data = try arena.allocBytes(0, 1);
    try testing.expectEqual(@as(usize, 0), data.len);
}
