// ============================================================================
// AXAR Zig Memory Region — Region-based memory management and object pooling
// From PRD.md: "Predictable memory lifetime for batch processing"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Memory Block
// ============================================================================

pub const MemBlock = struct {
    data: []u8,
    used: usize,

    pub fn remaining(self: *const MemBlock) usize {
        return self.data.len - self.used;
    }

    pub fn isFull(self: *const MemBlock) bool {
        return self.used >= self.data.len;
    }

    pub fn usage(self: *const MemBlock) f64 {
        if (self.data.len == 0) return 0;
        return @as(f64, @floatFromInt(self.used)) /
            @as(f64, @floatFromInt(self.data.len));
    }

    pub fn reset(self: *MemBlock) void {
        self.used = 0;
    }
};

// ============================================================================
// Region Allocator — Bump allocator with block chaining
// ============================================================================

pub const Region = struct {
    const DEFAULT_BLOCK_SIZE: usize = 4096;

    blocks: std.ArrayList(MemBlock),
    backing: std.mem.Allocator,
    block_size: usize,
    total_allocated: usize,
    total_used: usize,
    peak_used: usize,
    alloc_count: u64,
    reset_count: u64,

    pub fn init(backing: std.mem.Allocator) Region {
        return initSized(backing, DEFAULT_BLOCK_SIZE);
    }

    pub fn initSized(backing: std.mem.Allocator, block_size: usize) Region {
        return Region{
            .blocks = std.ArrayList(MemBlock).init(backing),
            .backing = backing,
            .block_size = block_size,
            .total_allocated = 0,
            .total_used = 0,
            .peak_used = 0,
            .alloc_count = 0,
            .reset_count = 0,
        };
    }

    pub fn deinit(self: *Region) void {
        for (self.blocks.items) |block| {
            self.backing.free(block.data);
        }
        self.blocks.deinit();
    }

    pub fn allocSlice(self: *Region, comptime T: type, n: usize) ![]T {
        const byte_count = n * @sizeOf(T);
        const alignment = @alignOf(T);
        const ptr = try self.allocRaw(byte_count, alignment);
        return @as([*]T, @ptrCast(@alignCast(ptr)))[0..n];
    }

    pub fn allocRaw(self: *Region, size: usize, alignment: usize) !*anyopaque {
        self.alloc_count += 1;

        // Try existing blocks
        for (self.blocks.items) |*block| {
            if (self.tryAllocIn(block, size, alignment)) |ptr| {
                self.total_used += size;
                if (self.total_used > self.peak_used) self.peak_used = self.total_used;
                return ptr;
            }
        }

        // Need new block
        const bs = @max(self.block_size, size + alignment);
        try self.newBlock(bs);
        const block = &self.blocks.items[self.blocks.items.len - 1];
        if (self.tryAllocIn(block, size, alignment)) |ptr| {
            self.total_used += size;
            if (self.total_used > self.peak_used) self.peak_used = self.total_used;
            return ptr;
        }
        return error.OutOfMemory;
    }

    fn tryAllocIn(self: *Region, block: *MemBlock, size: usize, alignment: usize) ?*anyopaque {
        _ = self;
        const addr = @intFromPtr(block.data.ptr) + block.used;
        const aligned = (addr + alignment - 1) & ~(alignment - 1);
        const padding = aligned - addr;
        const total = padding + size;
        if (block.used + total > block.data.len) return null;
        block.used += total;
        return @ptrFromInt(aligned);
    }

    fn newBlock(self: *Region, size: usize) !void {
        const data = try self.backing.alloc(u8, size);
        try self.blocks.append(MemBlock{ .data = data, .used = 0 });
        self.total_allocated += size;
    }

    pub fn resetAll(self: *Region) void {
        self.reset_count += 1;
        for (self.blocks.items) |*block| { block.reset(); }
        self.total_used = 0;
    }

    pub fn blockCount(self: *const Region) usize { return self.blocks.items.len; }
    pub fn bytesAllocated(self: *const Region) usize { return self.total_allocated; }
    pub fn bytesUsed(self: *const Region) usize { return self.total_used; }

    pub fn fragmentation(self: *const Region) f64 {
        if (self.total_allocated == 0) return 0;
        return 1.0 - @as(f64, @floatFromInt(self.total_used)) /
            @as(f64, @floatFromInt(self.total_allocated));
    }
};

// ============================================================================
// Object Pool — Fixed-size object recycling
// ============================================================================

pub fn ObjectPool(comptime T: type) type {
    return struct {
        const Self = @This();
        const BULK_SIZE = 32;

        free_list: std.ArrayList(*T),
        chunks: std.ArrayList([]T),
        backing: std.mem.Allocator,
        total_created: usize,
        active: usize,
        peak_active: usize,
        acquires: u64,
        releases: u64,

        pub fn init(allocator: std.mem.Allocator) Self {
            return Self{
                .free_list = std.ArrayList(*T).init(allocator),
                .chunks = std.ArrayList([]T).init(allocator),
                .backing = allocator,
                .total_created = 0,
                .active = 0,
                .peak_active = 0,
                .acquires = 0,
                .releases = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            for (self.chunks.items) |chunk| { self.backing.free(chunk); }
            self.chunks.deinit();
            self.free_list.deinit();
        }

        pub fn acquire(self: *Self) !*T {
            self.acquires += 1;
            if (self.free_list.items.len > 0) {
                const item = self.free_list.pop();
                self.active += 1;
                if (self.active > self.peak_active) self.peak_active = self.active;
                return item;
            }
            const chunk = try self.backing.alloc(T, BULK_SIZE);
            try self.chunks.append(chunk);
            var i: usize = 1;
            while (i < BULK_SIZE) : (i += 1) {
                try self.free_list.append(&chunk[i]);
            }
            self.total_created += BULK_SIZE;
            self.active += 1;
            if (self.active > self.peak_active) self.peak_active = self.active;
            return &chunk[0];
        }

        pub fn release(self: *Self, item: *T) !void {
            self.releases += 1;
            if (self.active > 0) self.active -= 1;
            try self.free_list.append(item);
        }

        pub fn activeCount(self: *const Self) usize { return self.active; }
        pub fn freeCount(self: *const Self) usize { return self.free_list.items.len; }
        pub fn totalCreated(self: *const Self) usize { return self.total_created; }

        pub fn utilization(self: *const Self) f64 {
            if (self.total_created == 0) return 0;
            return @as(f64, @floatFromInt(self.active)) /
                @as(f64, @floatFromInt(self.total_created));
        }
    };
}

// ============================================================================
// Scratch Buffer — Stack-based temporary allocations with save/restore
// ============================================================================

pub const ScratchBuffer = struct {
    data: []u8,
    pos: usize,
    saves: [16]usize,
    save_depth: usize,
    alloc_count: u64,

    pub fn init(buffer: []u8) ScratchBuffer {
        return ScratchBuffer{
            .data = buffer,
            .pos = 0,
            .saves = [_]usize{0} ** 16,
            .save_depth = 0,
            .alloc_count = 0,
        };
    }

    pub fn save(self: *ScratchBuffer) void {
        if (self.save_depth < 16) {
            self.saves[self.save_depth] = self.pos;
            self.save_depth += 1;
        }
    }

    pub fn restore(self: *ScratchBuffer) void {
        if (self.save_depth > 0) {
            self.save_depth -= 1;
            self.pos = self.saves[self.save_depth];
        }
    }

    pub fn allocBytes(self: *ScratchBuffer, n: usize) ?[]u8 {
        if (self.pos + n > self.data.len) return null;
        self.alloc_count += 1;
        const result = self.data[self.pos..self.pos + n];
        self.pos += n;
        return result;
    }

    pub fn allocTyped(self: *ScratchBuffer, comptime T: type, n: usize) ?[]T {
        const size = n * @sizeOf(T);
        const alignment = @alignOf(T);
        const aligned_pos = (self.pos + alignment - 1) & ~(alignment - 1);
        if (aligned_pos + size > self.data.len) return null;
        self.alloc_count += 1;
        const result = @as([*]T, @ptrCast(@alignCast(self.data.ptr + aligned_pos)))[0..n];
        self.pos = aligned_pos + size;
        return result;
    }

    pub fn remaining(self: *const ScratchBuffer) usize { return self.data.len - self.pos; }
    pub fn used(self: *const ScratchBuffer) usize { return self.pos; }

    pub fn reset(self: *ScratchBuffer) void {
        self.pos = 0;
        self.save_depth = 0;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "mem block" {
    var block = MemBlock{ .data = @constCast(&[_]u8{0} ** 100), .used = 50 };
    try testing.expectEqual(@as(usize, 50), block.remaining());
    try testing.expect(!block.isFull());
    try testing.expect(block.usage() > 0.49);
    block.reset();
    try testing.expectEqual(@as(usize, 0), block.used);
}

test "scratch buffer basic" {
    var buf: [1024]u8 = undefined;
    var scratch = ScratchBuffer.init(&buf);

    try testing.expectEqual(@as(usize, 1024), scratch.remaining());

    const slice = scratch.allocBytes(100);
    try testing.expect(slice != null);
    try testing.expectEqual(@as(usize, 100), scratch.used());
}

test "scratch save/restore" {
    var buf: [4096]u8 = undefined;
    var scratch = ScratchBuffer.init(&buf);

    scratch.save();
    _ = scratch.allocBytes(100);
    const pos1 = scratch.pos;

    scratch.save();
    _ = scratch.allocBytes(200);

    scratch.restore();
    try testing.expectEqual(pos1, scratch.pos);

    scratch.restore();
    try testing.expectEqual(@as(usize, 0), scratch.pos);
}

test "scratch overflow" {
    var buf: [32]u8 = undefined;
    var scratch = ScratchBuffer.init(&buf);
    const result = scratch.allocBytes(1000);
    try testing.expect(result == null);
}

test "scratch reset" {
    var buf: [256]u8 = undefined;
    var scratch = ScratchBuffer.init(&buf);
    _ = scratch.allocBytes(100);
    scratch.save();
    _ = scratch.allocBytes(50);
    scratch.reset();
    try testing.expectEqual(@as(usize, 0), scratch.pos);
    try testing.expectEqual(@as(usize, 0), scratch.save_depth);
}
