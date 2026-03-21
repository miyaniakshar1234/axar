// ============================================================================
// AXAR Zig Hash Table — Open-addressing hash map with linear probing
// From PRD.md: "High-performance data structures for engine core"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

pub const HashError = error{
    TableFull,
    KeyNotFound,
    InvalidCapacity,
};

pub const EntryState = enum(u8) {
    empty,
    occupied,
    deleted,
};

pub fn HashMap(comptime K: type, comptime V: type) type {
    return struct {
        const Self = @This();
        const INITIAL_CAP: usize = 16;
        const MAX_LOAD: f64 = 0.75;
        const GROWTH: usize = 2;

        pub const Entry = struct {
            key: K,
            value: V,
            state: EntryState,
            hash: u64,
        };

        entries: []Entry,
        count: usize,
        capacity: usize,
        deleted: usize,
        alloc: std.mem.Allocator,
        put_count: u64,
        get_count: u64,
        collision_count: u64,
        resize_count: u64,

        pub fn init(allocator: std.mem.Allocator) !Self {
            return initWithCapacity(allocator, INITIAL_CAP);
        }

        pub fn initWithCapacity(allocator: std.mem.Allocator, cap: usize) !Self {
            const actual = nextPowerOf2(cap);
            const entries = try allocator.alloc(Entry, actual);
            for (entries) |*e| {
                e.state = .empty;
                e.hash = 0;
            }
            return Self{
                .entries = entries,
                .count = 0,
                .capacity = actual,
                .deleted = 0,
                .alloc = allocator,
                .put_count = 0,
                .get_count = 0,
                .collision_count = 0,
                .resize_count = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            self.alloc.free(self.entries);
            self.count = 0;
            self.capacity = 0;
        }

        fn hashKey(key: K) u64 {
            if (K == []const u8) {
                return fnvHash(key);
            }
            var hasher = std.hash.Wyhash.init(0);
            const bytes = std.mem.asBytes(&key);
            hasher.update(bytes);
            return hasher.final();
        }

        fn fnvHash(data: []const u8) u64 {
            var h: u64 = 14695981039346656037;
            for (data) |b| {
                h ^= @as(u64, b);
                h *%= 1099511628211;
            }
            return h;
        }

        fn findSlot(self: *const Self, key: K, hash: u64) struct { index: usize, found: bool } {
            const mask = self.capacity - 1;
            var idx = @as(usize, @intCast(hash & @as(u64, @intCast(mask))));
            var first_deleted: ?usize = null;
            var probes: usize = 0;

            while (probes < self.capacity) : (probes += 1) {
                const entry = &self.entries[idx];
                switch (entry.state) {
                    .empty => {
                        if (first_deleted) |d| {
                            return .{ .index = d, .found = false };
                        }
                        return .{ .index = idx, .found = false };
                    },
                    .occupied => {
                        if (entry.hash == hash and keysEqual(entry.key, key)) {
                            return .{ .index = idx, .found = true };
                        }
                    },
                    .deleted => {
                        if (first_deleted == null) first_deleted = idx;
                    },
                }
                idx = (idx + 1) & mask;
            }

            if (first_deleted) |d| {
                return .{ .index = d, .found = false };
            }
            return .{ .index = 0, .found = false };
        }

        fn keysEqual(a: K, b: K) bool {
            if (K == []const u8) {
                return std.mem.eql(u8, a, b);
            }
            return a == b;
        }

        pub fn put(self: *Self, key: K, value: V) !void {
            self.put_count += 1;

            if (self.needsResize()) {
                try self.resize(self.capacity * GROWTH);
            }

            const hash = hashKey(key);
            const slot = self.findSlot(key, hash);

            if (slot.found) {
                self.entries[slot.index].value = value;
            } else {
                if (self.entries[slot.index].state == .deleted) {
                    self.deleted -= 1;
                }
                self.entries[slot.index] = Entry{
                    .key = key,
                    .value = value,
                    .state = .occupied,
                    .hash = hash,
                };
                self.count += 1;
            }
        }

        pub fn get(self: *Self, key: K) ?V {
            self.get_count += 1;
            const hash = hashKey(key);
            const slot = self.findSlot(key, hash);
            if (slot.found) {
                return self.entries[slot.index].value;
            }
            return null;
        }

        pub fn contains(self: *const Self, key: K) bool {
            const hash = hashKey(key);
            const slot = self.findSlot(key, hash);
            return slot.found;
        }

        pub fn remove(self: *Self, key: K) bool {
            const hash = hashKey(key);
            const slot = self.findSlot(key, hash);
            if (slot.found) {
                self.entries[slot.index].state = .deleted;
                self.count -= 1;
                self.deleted += 1;
                return true;
            }
            return false;
        }

        pub fn size(self: *const Self) usize {
            return self.count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn clear(self: *Self) void {
            for (self.entries) |*e| {
                e.state = .empty;
            }
            self.count = 0;
            self.deleted = 0;
        }

        pub fn loadFactor(self: *const Self) f64 {
            return @as(f64, @floatFromInt(self.count + self.deleted)) /
                @as(f64, @floatFromInt(self.capacity));
        }

        fn needsResize(self: *const Self) bool {
            return self.loadFactor() >= MAX_LOAD;
        }

        fn resize(self: *Self, new_cap: usize) !void {
            self.resize_count += 1;
            const old_entries = self.entries;
            const old_cap = self.capacity;

            self.entries = try self.alloc.alloc(Entry, new_cap);
            self.capacity = new_cap;
            self.count = 0;
            self.deleted = 0;

            for (self.entries) |*e| {
                e.state = .empty;
            }

            for (old_entries[0..old_cap]) |e| {
                if (e.state == .occupied) {
                    try self.put(e.key, e.value);
                }
            }

            self.alloc.free(old_entries);
        }

        fn nextPowerOf2(n: usize) usize {
            var v = n;
            v -= 1;
            v |= v >> 1;
            v |= v >> 2;
            v |= v >> 4;
            v |= v >> 8;
            v |= v >> 16;
            v += 1;
            return if (v < 16) 16 else v;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "basic put and get" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try map.put(1, 100);
    try map.put(2, 200);

    try testing.expectEqual(@as(?u32, 100), map.get(1));
    try testing.expectEqual(@as(?u32, 200), map.get(2));
    try testing.expectEqual(@as(?u32, null), map.get(3));
}

test "overwrite value" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try map.put(1, 100);
    try map.put(1, 999);
    try testing.expectEqual(@as(?u32, 999), map.get(1));
    try testing.expectEqual(@as(usize, 1), map.size());
}

test "remove" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try map.put(1, 100);
    try testing.expect(map.remove(1));
    try testing.expect(!map.contains(1));
    try testing.expectEqual(@as(usize, 0), map.size());
}

test "contains" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try map.put(42, 100);
    try testing.expect(map.contains(42));
    try testing.expect(!map.contains(99));
}

test "clear" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try map.put(1, 1);
    try map.put(2, 2);
    map.clear();
    try testing.expect(map.isEmpty());
}

test "auto resize" {
    var map = try HashMap(u32, u32).initWithCapacity(testing.allocator, 4);
    defer map.deinit();

    var i: u32 = 0;
    while (i < 20) : (i += 1) {
        try map.put(i, i * 10);
    }
    try testing.expectEqual(@as(usize, 20), map.size());

    i = 0;
    while (i < 20) : (i += 1) {
        try testing.expectEqual(@as(?u32, i * 10), map.get(i));
    }
}

test "empty map" {
    var map = try HashMap(u32, u32).init(testing.allocator);
    defer map.deinit();

    try testing.expect(map.isEmpty());
    try testing.expectEqual(@as(usize, 0), map.size());
}

test "load factor" {
    var map = try HashMap(u32, u32).initWithCapacity(testing.allocator, 16);
    defer map.deinit();

    try testing.expect(map.loadFactor() < 0.01);
    try map.put(1, 1);
    try testing.expect(map.loadFactor() > 0.0);
}
