// ============================================================================
// AXAR Zig Memory Pool — Arena allocator and buffer management
// From Parallelengine.md: "Zig for zero-allocation hot paths"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const mem = std.mem;
const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

// ============================================================================
// Arena Allocator — Fast bump-pointer allocation
// ============================================================================

/// A simple arena allocator that allocates from fixed-size blocks.
/// All memory is freed at once when the arena is reset or destroyed.
pub const Arena = struct {
    const BLOCK_SIZE: usize = 64 * 1024; // 64 KB blocks

    blocks: std.ArrayList([]u8),
    current_block: ?[]u8,
    current_offset: usize,
    total_allocated: usize,
    total_blocks: usize,
    backing_allocator: Allocator,

    pub fn init(backing: Allocator) Arena {
        return Arena{
            .blocks = std.ArrayList([]u8).init(backing),
            .current_block = null,
            .current_offset = 0,
            .total_allocated = 0,
            .total_blocks = 0,
            .backing_allocator = backing,
        };
    }

    pub fn deinit(self: *Arena) void {
        for (self.blocks.items) |block| {
            self.backing_allocator.free(block);
        }
        self.blocks.deinit();
        if (self.current_block) |block| {
            self.backing_allocator.free(block);
        }
        self.* = undefined;
    }

    pub fn alloc(self: *Arena, comptime T: type, n: usize) ![]T {
        const byte_count = @sizeOf(T) * n;
        const aligned_size = alignUp(byte_count, @alignOf(T));

        // Try to allocate from current block
        if (self.current_block) |block| {
            if (self.current_offset + aligned_size <= block.len) {
                const ptr = block[self.current_offset..][0..byte_count];
                self.current_offset += aligned_size;
                self.total_allocated += byte_count;
                return @as([*]T, @ptrCast(@alignCast(ptr.ptr)))[0..n];
            }
        }

        // Need a new block
        const block_size = @max(BLOCK_SIZE, aligned_size);
        const new_block = try self.backing_allocator.alloc(u8, block_size);
        errdefer self.backing_allocator.free(new_block);

        // Save current block if it exists
        if (self.current_block) |old_block| {
            try self.blocks.append(old_block);
        }

        self.current_block = new_block;
        self.current_offset = aligned_size;
        self.total_blocks += 1;
        self.total_allocated += byte_count;

        const ptr = new_block[0..byte_count];
        return @as([*]T, @ptrCast(@alignCast(ptr.ptr)))[0..n];
    }

    pub fn allocOne(self: *Arena, comptime T: type) !*T {
        const slice = try self.alloc(T, 1);
        return &slice[0];
    }

    /// Reset the arena, freeing all blocks except the current one
    pub fn reset(self: *Arena) void {
        for (self.blocks.items) |block| {
            self.backing_allocator.free(block);
        }
        self.blocks.clearRetainingCapacity();
        self.current_offset = 0;
        self.total_allocated = 0;
    }

    pub fn bytesAllocated(self: *const Arena) usize {
        return self.total_allocated;
    }

    pub fn blockCount(self: *const Arena) usize {
        return self.total_blocks;
    }
};

fn alignUp(n: usize, alignment: usize) usize {
    if (alignment == 0) return n;
    return (n + alignment - 1) & ~(alignment - 1);
}

// ============================================================================
// Ring Buffer — Lock-free circular buffer for IPC
// ============================================================================

/// A fixed-size circular buffer for message passing
pub fn RingBuffer(comptime T: type) type {
    return struct {
        const Self = @This();
        const CAPACITY = 4096;

        buffer: [CAPACITY]T,
        read_pos: usize,
        write_pos: usize,
        count: usize,

        pub fn init() Self {
            return Self{
                .buffer = undefined,
                .read_pos = 0,
                .write_pos = 0,
                .count = 0,
            };
        }

        pub fn push(self: *Self, item: T) bool {
            if (self.count >= CAPACITY) return false;
            self.buffer[self.write_pos] = item;
            self.write_pos = (self.write_pos + 1) % CAPACITY;
            self.count += 1;
            return true;
        }

        pub fn pop(self: *Self) ?T {
            if (self.count == 0) return null;
            const item = self.buffer[self.read_pos];
            self.read_pos = (self.read_pos + 1) % CAPACITY;
            self.count -= 1;
            return item;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count == 0) return null;
            return self.buffer[self.read_pos];
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count >= CAPACITY;
        }

        pub fn len(self: *const Self) usize {
            return self.count;
        }

        pub fn capacity() usize {
            return CAPACITY;
        }

        pub fn clear(self: *Self) void {
            self.read_pos = 0;
            self.write_pos = 0;
            self.count = 0;
        }

        /// Drain up to `max` items into the provided slice
        pub fn drain(self: *Self, dest: []T) usize {
            var i: usize = 0;
            while (i < dest.len and self.count > 0) {
                dest[i] = self.buffer[self.read_pos];
                self.read_pos = (self.read_pos + 1) % CAPACITY;
                self.count -= 1;
                i += 1;
            }
            return i;
        }
    };
}

// ============================================================================
// Object Pool — Reusable object pool to avoid allocation
// ============================================================================

pub fn ObjectPool(comptime T: type) type {
    return struct {
        const Self = @This();
        const MAX_POOL_SIZE = 1024;

        free_list: [MAX_POOL_SIZE]*T,
        free_count: usize,
        total_created: usize,
        total_reused: usize,
        allocator: Allocator,

        pub fn init(allocator: Allocator) Self {
            return Self{
                .free_list = undefined,
                .free_count = 0,
                .total_created = 0,
                .total_reused = 0,
                .allocator = allocator,
            };
        }

        pub fn acquire(self: *Self) !*T {
            if (self.free_count > 0) {
                self.free_count -= 1;
                self.total_reused += 1;
                return self.free_list[self.free_count];
            }
            const ptr = try self.allocator.create(T);
            self.total_created += 1;
            return ptr;
        }

        pub fn release(self: *Self, ptr: *T) void {
            if (self.free_count < MAX_POOL_SIZE) {
                self.free_list[self.free_count] = ptr;
                self.free_count += 1;
            } else {
                self.allocator.destroy(ptr);
            }
        }

        pub fn hitRate(self: *const Self) f64 {
            const total = self.total_created + self.total_reused;
            if (total == 0) return 0.0;
            return @as(f64, @floatFromInt(self.total_reused)) / @as(f64, @floatFromInt(total));
        }

        pub fn stats(self: *const Self) PoolStats {
            return PoolStats{
                .free_count = self.free_count,
                .total_created = self.total_created,
                .total_reused = self.total_reused,
                .hit_rate = self.hitRate(),
            };
        }
    };
}

pub const PoolStats = struct {
    free_count: usize,
    total_created: usize,
    total_reused: usize,
    hit_rate: f64,
};

// ============================================================================
// Byte Buffer — Growable byte buffer for serialization
// ============================================================================

pub const ByteBuffer = struct {
    data: []u8,
    len: usize,
    cap: usize,
    allocator: Allocator,

    pub fn init(allocator: Allocator) ByteBuffer {
        return ByteBuffer{
            .data = &[_]u8{},
            .len = 0,
            .cap = 0,
            .allocator = allocator,
        };
    }

    pub fn initCapacity(allocator: Allocator, capacity: usize) !ByteBuffer {
        const data = try allocator.alloc(u8, capacity);
        return ByteBuffer{
            .data = data,
            .len = 0,
            .cap = capacity,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *ByteBuffer) void {
        if (self.cap > 0) {
            self.allocator.free(self.data[0..self.cap]);
        }
        self.* = undefined;
    }

    pub fn write(self: *ByteBuffer, bytes: []const u8) !void {
        try self.ensureCapacity(self.len + bytes.len);
        @memcpy(self.data[self.len..][0..bytes.len], bytes);
        self.len += bytes.len;
    }

    pub fn writeByte(self: *ByteBuffer, byte: u8) !void {
        try self.ensureCapacity(self.len + 1);
        self.data[self.len] = byte;
        self.len += 1;
    }

    pub fn writeU16LE(self: *ByteBuffer, val: u16) !void {
        try self.ensureCapacity(self.len + 2);
        self.data[self.len] = @intCast(val & 0xFF);
        self.data[self.len + 1] = @intCast((val >> 8) & 0xFF);
        self.len += 2;
    }

    pub fn writeU32LE(self: *ByteBuffer, val: u32) !void {
        try self.ensureCapacity(self.len + 4);
        self.data[self.len] = @intCast(val & 0xFF);
        self.data[self.len + 1] = @intCast((val >> 8) & 0xFF);
        self.data[self.len + 2] = @intCast((val >> 16) & 0xFF);
        self.data[self.len + 3] = @intCast((val >> 24) & 0xFF);
        self.len += 4;
    }

    pub fn writeU64LE(self: *ByteBuffer, val: u64) !void {
        try self.ensureCapacity(self.len + 8);
        var i: usize = 0;
        while (i < 8) : (i += 1) {
            self.data[self.len + i] = @intCast((val >> @intCast(i * 8)) & 0xFF);
        }
        self.len += 8;
    }

    pub fn toSlice(self: *const ByteBuffer) []const u8 {
        return self.data[0..self.len];
    }

    pub fn clear(self: *ByteBuffer) void {
        self.len = 0;
    }

    pub fn remaining(self: *const ByteBuffer) usize {
        return self.cap - self.len;
    }

    fn ensureCapacity(self: *ByteBuffer, min_cap: usize) !void {
        if (min_cap <= self.cap) return;
        var new_cap = if (self.cap == 0) 64 else self.cap;
        while (new_cap < min_cap) {
            new_cap *= 2;
        }
        const new_data = try self.allocator.alloc(u8, new_cap);
        if (self.len > 0) {
            @memcpy(new_data[0..self.len], self.data[0..self.len]);
        }
        if (self.cap > 0) {
            self.allocator.free(self.data[0..self.cap]);
        }
        self.data = new_data;
        self.cap = new_cap;
    }
};

// ============================================================================
// Slab Allocator — Fixed-size slab allocation
// ============================================================================

pub fn SlabAllocator(comptime T: type) type {
    return struct {
        const Self = @This();
        const SLAB_SIZE = 64; // Objects per slab

        const Slab = struct {
            objects: [SLAB_SIZE]T,
            used: [SLAB_SIZE]bool,
            used_count: usize,
        };

        slabs: std.ArrayList(*Slab),
        allocator: Allocator,
        total_allocated: usize,
        total_freed: usize,

        pub fn init(allocator: Allocator) Self {
            return Self{
                .slabs = std.ArrayList(*Slab).init(allocator),
                .allocator = allocator,
                .total_allocated = 0,
                .total_freed = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            for (self.slabs.items) |slab| {
                self.allocator.destroy(slab);
            }
            self.slabs.deinit();
        }

        pub fn alloc(self: *Self) !*T {
            // Search existing slabs for free slot
            for (self.slabs.items) |slab| {
                if (slab.used_count < SLAB_SIZE) {
                    for (0..SLAB_SIZE) |i| {
                        if (!slab.used[i]) {
                            slab.used[i] = true;
                            slab.used_count += 1;
                            self.total_allocated += 1;
                            return &slab.objects[i];
                        }
                    }
                }
            }

            // Allocate new slab
            const new_slab = try self.allocator.create(Slab);
            new_slab.used = [_]bool{false} ** SLAB_SIZE;
            new_slab.used_count = 1;
            new_slab.used[0] = true;
            try self.slabs.append(new_slab);
            self.total_allocated += 1;
            return &new_slab.objects[0];
        }

        pub fn free(self: *Self, ptr: *T) void {
            for (self.slabs.items) |slab| {
                const slab_start = @intFromPtr(&slab.objects[0]);
                const slab_end = @intFromPtr(&slab.objects[SLAB_SIZE - 1]) + @sizeOf(T);
                const ptr_addr = @intFromPtr(ptr);

                if (ptr_addr >= slab_start and ptr_addr < slab_end) {
                    const idx = (ptr_addr - slab_start) / @sizeOf(T);
                    if (slab.used[idx]) {
                        slab.used[idx] = false;
                        slab.used_count -= 1;
                        self.total_freed += 1;
                    }
                    return;
                }
            }
        }

        pub fn utilization(self: *const Self) f64 {
            if (self.slabs.items.len == 0) return 0.0;
            var total_used: usize = 0;
            for (self.slabs.items) |slab| {
                total_used += slab.used_count;
            }
            const total_slots = self.slabs.items.len * SLAB_SIZE;
            return @as(f64, @floatFromInt(total_used)) / @as(f64, @floatFromInt(total_slots));
        }
    };
}

// ============================================================================
// String Interner — Deduplicate strings
// ============================================================================

pub const StringInterner = struct {
    const StringId = u32;

    strings: std.ArrayList([]const u8),
    lookup: std.StringHashMap(StringId),
    allocator: Allocator,

    pub fn init(allocator: Allocator) StringInterner {
        return StringInterner{
            .strings = std.ArrayList([]const u8).init(allocator),
            .lookup = std.StringHashMap(StringId).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *StringInterner) void {
        for (self.strings.items) |str| {
            self.allocator.free(str);
        }
        self.strings.deinit();
        self.lookup.deinit();
    }

    pub fn intern(self: *StringInterner, str: []const u8) !StringId {
        if (self.lookup.get(str)) |id| {
            return id;
        }

        // Copy the string
        const owned = try self.allocator.alloc(u8, str.len);
        @memcpy(owned, str);

        const id: StringId = @intCast(self.strings.items.len);
        try self.strings.append(owned);
        try self.lookup.put(owned, id);
        return id;
    }

    pub fn resolve(self: *const StringInterner, id: StringId) ?[]const u8 {
        if (id >= self.strings.items.len) return null;
        return self.strings.items[id];
    }

    pub fn count(self: *const StringInterner) usize {
        return self.strings.items.len;
    }

    pub fn totalBytes(self: *const StringInterner) usize {
        var total: usize = 0;
        for (self.strings.items) |str| {
            total += str.len;
        }
        return total;
    }
};

// ============================================================================
// Checksum — Fast checksums for data integrity
// ============================================================================

/// CRC32 implementation for data integrity checks (used in backup verification)
pub const Crc32 = struct {
    const TABLE = blk: {
        var table: [256]u32 = undefined;
        for (0..256) |i| {
            var crc: u32 = @intCast(i);
            for (0..8) |_| {
                if (crc & 1 == 1) {
                    crc = (crc >> 1) ^ 0xEDB88320;
                } else {
                    crc >>= 1;
                }
            }
            table[i] = crc;
        }
        break :blk table;
    };

    state: u32,

    pub fn init() Crc32 {
        return Crc32{ .state = 0xFFFFFFFF };
    }

    pub fn update(self: *Crc32, data: []const u8) void {
        for (data) |byte| {
            const idx = (self.state ^ byte) & 0xFF;
            self.state = (self.state >> 8) ^ TABLE[idx];
        }
    }

    pub fn finalize(self: *const Crc32) u32 {
        return self.state ^ 0xFFFFFFFF;
    }

    pub fn hash(data: []const u8) u32 {
        var crc = Crc32.init();
        crc.update(data);
        return crc.finalize();
    }
};

// ============================================================================
// Tests
// ============================================================================

test "ring buffer basic operations" {
    var rb = RingBuffer(i32).init();
    try std.testing.expect(rb.isEmpty());
    try std.testing.expect(rb.push(42));
    try std.testing.expect(!rb.isEmpty());
    try std.testing.expectEqual(@as(usize, 1), rb.len());

    const val = rb.pop();
    try std.testing.expect(val != null);
    try std.testing.expectEqual(@as(i32, 42), val.?);
    try std.testing.expect(rb.isEmpty());
}

test "ring buffer wrap-around" {
    var rb = RingBuffer(u8).init();
    // Push and pop to advance positions
    var i: u8 = 0;
    while (i < 100) : (i += 1) {
        try std.testing.expect(rb.push(i));
        _ = rb.pop();
    }
    // Now push more
    try std.testing.expect(rb.push(200));
    try std.testing.expectEqual(@as(u8, 200), rb.pop().?);
}

test "ring buffer drain" {
    var rb = RingBuffer(i32).init();
    _ = rb.push(1);
    _ = rb.push(2);
    _ = rb.push(3);

    var dest: [10]i32 = undefined;
    const count = rb.drain(&dest);
    try std.testing.expectEqual(@as(usize, 3), count);
    try std.testing.expectEqual(@as(i32, 1), dest[0]);
    try std.testing.expectEqual(@as(i32, 3), dest[2]);
}

test "byte buffer write operations" {
    var bb = ByteBuffer.init(std.testing.allocator);
    defer bb.deinit();

    try bb.write("hello");
    try std.testing.expectEqual(@as(usize, 5), bb.len);
    try std.testing.expectEqualSlices(u8, "hello", bb.toSlice());

    try bb.writeByte('!');
    try std.testing.expectEqual(@as(usize, 6), bb.len);

    bb.clear();
    try std.testing.expectEqual(@as(usize, 0), bb.len);
}

test "byte buffer integer writes" {
    var bb = ByteBuffer.init(std.testing.allocator);
    defer bb.deinit();

    try bb.writeU32LE(0x04030201);
    try std.testing.expectEqual(@as(usize, 4), bb.len);
    try std.testing.expectEqual(@as(u8, 0x01), bb.data[0]);
    try std.testing.expectEqual(@as(u8, 0x04), bb.data[3]);
}

test "crc32 known values" {
    const hash1 = Crc32.hash("hello");
    const hash2 = Crc32.hash("world");
    try std.testing.expect(hash1 != hash2);

    // Same input = same hash
    const hash3 = Crc32.hash("hello");
    try std.testing.expectEqual(hash1, hash3);

    // Empty string
    const hash_empty = Crc32.hash("");
    try std.testing.expectEqual(@as(u32, 0), hash_empty);
}

test "crc32 incremental update" {
    var crc = Crc32.init();
    crc.update("hello ");
    crc.update("world");
    const incremental = crc.finalize();

    const full = Crc32.hash("hello world");
    try std.testing.expectEqual(full, incremental);
}

test "align up" {
    try std.testing.expectEqual(@as(usize, 8), alignUp(5, 8));
    try std.testing.expectEqual(@as(usize, 8), alignUp(8, 8));
    try std.testing.expectEqual(@as(usize, 16), alignUp(9, 8));
    try std.testing.expectEqual(@as(usize, 0), alignUp(0, 8));
}
