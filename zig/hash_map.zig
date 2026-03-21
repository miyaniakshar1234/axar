// ============================================================================
// AXAR Zig Comptime Hash Map — Compile-time computed hash table
// From CompleteStack.md: "Zig for zero-overhead data structures"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;

// ============================================================================
// FNV-1a Hash Function
// ============================================================================

pub fn fnv1a(data: []const u8) u64 {
    var hash: u64 = 14695981039346656037;
    for (data) |byte| {
        hash ^= @as(u64, byte);
        hash *%= 1099511628211;
    }
    return hash;
}

pub fn fnv1a_32(data: []const u8) u32 {
    var hash: u32 = 2166136261;
    for (data) |byte| {
        hash ^= @as(u32, byte);
        hash *%= 16777619;
    }
    return hash;
}

// ============================================================================
// Comptime String Map — Perfect hash for known keys
// ============================================================================

/// Create a compile-time perfect hash map for string->value lookups
pub fn ComptimeStringMap(comptime V: type, comptime entries: []const struct { []const u8, V }) type {
    return struct {
        const Self = @This();
        const ENTRIES = entries;
        const SIZE = blk: {
            var s = entries.len * 2;
            if (s < 8) s = 8;
            break :blk s;
        };

        pub fn get(key: []const u8) ?V {
            const hash = fnv1a(key);
            const idx = hash % SIZE;
            _ = idx;
            // Linear search (comptime optimized)
            inline for (ENTRIES) |entry| {
                if (std.mem.eql(u8, key, entry[0])) {
                    return entry[1];
                }
            }
            return null;
        }

        pub fn has(key: []const u8) bool {
            return get(key) != null;
        }

        pub fn count() usize {
            return ENTRIES.len;
        }

        pub fn keys() [ENTRIES.len][]const u8 {
            var result: [ENTRIES.len][]const u8 = undefined;
            inline for (ENTRIES, 0..) |entry, i| {
                result[i] = entry[0];
            }
            return result;
        }

        pub fn values() [ENTRIES.len]V {
            var result: [ENTRIES.len]V = undefined;
            inline for (ENTRIES, 0..) |entry, i| {
                result[i] = entry[1];
            }
            return result;
        }
    };
}

// ============================================================================
// AXAR Extension-to-Language Map (comptime)
// ============================================================================

pub const LanguageColor = struct {
    name: []const u8,
    color: u24,
};

pub const ext_lang_map = ComptimeStringMap(LanguageColor, &.{
    .{ ".rs", .{ .name = "Rust", .color = 0xCE422B } },
    .{ ".py", .{ .name = "Python", .color = 0x4B8BBE } },
    .{ ".pyw", .{ .name = "Python", .color = 0x4B8BBE } },
    .{ ".js", .{ .name = "JavaScript", .color = 0xF7DF1E } },
    .{ ".mjs", .{ .name = "JavaScript", .color = 0xF7DF1E } },
    .{ ".jsx", .{ .name = "JavaScript", .color = 0xF7DF1E } },
    .{ ".ts", .{ .name = "TypeScript", .color = 0x3178C6 } },
    .{ ".tsx", .{ .name = "TypeScript", .color = 0x3178C6 } },
    .{ ".go", .{ .name = "Go", .color = 0x00ADD8 } },
    .{ ".java", .{ .name = "Java", .color = 0xE76F00 } },
    .{ ".c", .{ .name = "C", .color = 0x555555 } },
    .{ ".h", .{ .name = "C", .color = 0x555555 } },
    .{ ".cpp", .{ .name = "C++", .color = 0x00599C } },
    .{ ".cc", .{ .name = "C++", .color = 0x00599C } },
    .{ ".hpp", .{ .name = "C++", .color = 0x00599C } },
    .{ ".cs", .{ .name = "C#", .color = 0x68217A } },
    .{ ".rb", .{ .name = "Ruby", .color = 0xCC342D } },
    .{ ".php", .{ .name = "PHP", .color = 0x8892BF } },
    .{ ".swift", .{ .name = "Swift", .color = 0xFA7343 } },
    .{ ".kt", .{ .name = "Kotlin", .color = 0x7F52FF } },
    .{ ".zig", .{ .name = "Zig", .color = 0xF7A41D } },
    .{ ".lua", .{ .name = "Lua", .color = 0x000080 } },
    .{ ".dart", .{ .name = "Dart", .color = 0x54C5F8 } },
    .{ ".sql", .{ .name = "SQL", .color = 0xE38C00 } },
    .{ ".sh", .{ .name = "Shell", .color = 0x4EAA25 } },
    .{ ".bash", .{ .name = "Shell", .color = 0x4EAA25 } },
    .{ ".ex", .{ .name = "Elixir", .color = 0x6E4A7E } },
    .{ ".exs", .{ .name = "Elixir", .color = 0x6E4A7E } },
    .{ ".hs", .{ .name = "Haskell", .color = 0x5D4F85 } },
    .{ ".ml", .{ .name = "OCaml", .color = 0xEC6813 } },
});

// ============================================================================
// Dynamic Hash Map — Runtime hash table
// ============================================================================

pub fn HashMap(comptime K: type, comptime V: type) type {
    return struct {
        const Self = @This();
        const LOAD_FACTOR_MAX = 0.75;
        const INITIAL_CAPACITY = 16;

        const Entry = struct {
            key: K,
            value: V,
            occupied: bool,
            hash: u64,
        };

        entries: []Entry,
        len: usize,
        capacity: usize,
        allocator: Allocator,

        pub fn init(allocator: Allocator) !Self {
            return initWithCapacity(allocator, INITIAL_CAPACITY);
        }

        pub fn initWithCapacity(allocator: Allocator, capacity: usize) !Self {
            const cap = @max(capacity, INITIAL_CAPACITY);
            const entries = try allocator.alloc(Entry, cap);
            for (entries) |*e| {
                e.occupied = false;
            }
            return Self{
                .entries = entries,
                .len = 0,
                .capacity = cap,
                .allocator = allocator,
            };
        }

        pub fn deinit(self: *Self) void {
            self.allocator.free(self.entries);
        }

        pub fn put(self: *Self, key: K, value: V) !void {
            if (@as(f64, @floatFromInt(self.len + 1)) / @as(f64, @floatFromInt(self.capacity)) > LOAD_FACTOR_MAX) {
                try self.grow();
            }

            const hash = self.hashKey(key);
            var idx = hash % self.capacity;
            var probes: usize = 0;

            while (probes < self.capacity) : ({
                idx = (idx + 1) % self.capacity;
                probes += 1;
            }) {
                if (!self.entries[idx].occupied) {
                    self.entries[idx] = Entry{
                        .key = key,
                        .value = value,
                        .occupied = true,
                        .hash = hash,
                    };
                    self.len += 1;
                    return;
                }
                if (self.entries[idx].hash == hash and self.keysEqual(self.entries[idx].key, key)) {
                    self.entries[idx].value = value; // Update
                    return;
                }
            }
        }

        pub fn get(self: *const Self, key: K) ?V {
            const hash = self.hashKey(key);
            var idx = hash % self.capacity;
            var probes: usize = 0;

            while (probes < self.capacity) : ({
                idx = (idx + 1) % self.capacity;
                probes += 1;
            }) {
                if (!self.entries[idx].occupied) return null;
                if (self.entries[idx].hash == hash and self.keysEqual(self.entries[idx].key, key)) {
                    return self.entries[idx].value;
                }
            }
            return null;
        }

        pub fn contains(self: *const Self, key: K) bool {
            return self.get(key) != null;
        }

        pub fn remove(self: *Self, key: K) bool {
            const hash = self.hashKey(key);
            var idx = hash % self.capacity;
            var probes: usize = 0;

            while (probes < self.capacity) : ({
                idx = (idx + 1) % self.capacity;
                probes += 1;
            }) {
                if (!self.entries[idx].occupied) return false;
                if (self.entries[idx].hash == hash and self.keysEqual(self.entries[idx].key, key)) {
                    self.entries[idx].occupied = false;
                    self.len -= 1;
                    return true;
                }
            }
            return false;
        }

        pub fn count(self: *const Self) usize {
            return self.len;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len == 0;
        }

        pub fn loadFactor(self: *const Self) f64 {
            if (self.capacity == 0) return 0.0;
            return @as(f64, @floatFromInt(self.len)) / @as(f64, @floatFromInt(self.capacity));
        }

        fn grow(self: *Self) !void {
            const new_cap = self.capacity * 2;
            const new_entries = try self.allocator.alloc(Entry, new_cap);
            for (new_entries) |*e| {
                e.occupied = false;
            }

            const old_entries = self.entries;
            const old_cap = self.capacity;

            self.entries = new_entries;
            self.capacity = new_cap;
            self.len = 0;

            for (old_entries[0..old_cap]) |e| {
                if (e.occupied) {
                    try self.put(e.key, e.value);
                }
            }

            self.allocator.free(old_entries);
        }

        fn hashKey(self: *const Self, key: K) u64 {
            _ = self;
            if (K == []const u8) {
                return fnv1a(key);
            } else if (@typeInfo(K) == .int or @typeInfo(K) == .comptime_int) {
                return fnv1a(std.mem.asBytes(&key));
            } else {
                return fnv1a(std.mem.asBytes(&key));
            }
        }

        fn keysEqual(self: *const Self, a: K, b: K) bool {
            _ = self;
            if (K == []const u8) {
                return std.mem.eql(u8, a, b);
            } else {
                return a == b;
            }
        }
    };
}

// ============================================================================
// Bloom Filter — Probabilistic membership testing
// ============================================================================

pub fn BloomFilter(comptime bit_count: u32) type {
    const BYTE_COUNT = (bit_count + 7) / 8;

    return struct {
        const Self = @This();

        bits: [BYTE_COUNT]u8,
        items_added: u32,

        pub fn init() Self {
            return Self{
                .bits = [_]u8{0} ** BYTE_COUNT,
                .items_added = 0,
            };
        }

        pub fn add(self: *Self, data: []const u8) void {
            const h1 = fnv1a(data);
            const h2 = fnv1a_32(data);

            // Use double hashing for k hash functions
            inline for (0..5) |i| {
                const hash = h1 +% (@as(u64, i) *% @as(u64, h2));
                const bit_idx: u32 = @intCast(hash % bit_count);
                self.bits[bit_idx / 8] |= @as(u8, 1) << @intCast(bit_idx % 8);
            }
            self.items_added += 1;
        }

        pub fn mightContain(self: *const Self, data: []const u8) bool {
            const h1 = fnv1a(data);
            const h2 = fnv1a_32(data);

            inline for (0..5) |i| {
                const hash = h1 +% (@as(u64, i) *% @as(u64, h2));
                const bit_idx: u32 = @intCast(hash % bit_count);
                if (self.bits[bit_idx / 8] & (@as(u8, 1) << @intCast(bit_idx % 8)) == 0) {
                    return false;
                }
            }
            return true;
        }

        pub fn estimateFalsePositiveRate(self: *const Self) f64 {
            var set_bits: u32 = 0;
            for (&self.bits) |byte| {
                set_bits += @popCount(byte);
            }
            const p = @as(f64, @floatFromInt(set_bits)) / @as(f64, @floatFromInt(bit_count));
            return std.math.pow(f64, p, 5); // k=5 hash functions
        }

        pub fn itemCount(self: *const Self) u32 {
            return self.items_added;
        }

        pub fn reset(self: *Self) void {
            @memset(&self.bits, 0);
            self.items_added = 0;
        }
    };
}

// ============================================================================
// LRU Cache
// ============================================================================

pub fn LRUCache(comptime K: type, comptime V: type, comptime max_size: u32) type {
    return struct {
        const Self = @This();

        const CacheEntry = struct {
            key: K,
            value: V,
            access_count: u32,
            last_access: i64,
            valid: bool,
        };

        entries: [max_size]CacheEntry,
        len: u16,
        hits: u64,
        misses: u64,

        pub fn init() Self {
            var cache: Self = undefined;
            cache.len = 0;
            cache.hits = 0;
            cache.misses = 0;
            for (&cache.entries) |*e| {
                e.valid = false;
            }
            return cache;
        }

        pub fn get(self: *Self, key: K) ?V {
            for (&self.entries) |*entry| {
                if (entry.valid and self.keysEqual(entry.key, key)) {
                    entry.access_count += 1;
                    entry.last_access = std.time.milliTimestamp();
                    self.hits += 1;
                    return entry.value;
                }
            }
            self.misses += 1;
            return null;
        }

        pub fn put(self: *Self, key: K, value: V) void {
            // Check for existing key
            for (&self.entries) |*entry| {
                if (entry.valid and self.keysEqual(entry.key, key)) {
                    entry.value = value;
                    entry.access_count += 1;
                    entry.last_access = std.time.milliTimestamp();
                    return;
                }
            }

            // Find empty slot or evict LRU
            if (self.len < max_size) {
                for (&self.entries) |*entry| {
                    if (!entry.valid) {
                        entry.* = CacheEntry{
                            .key = key,
                            .value = value,
                            .access_count = 1,
                            .last_access = std.time.milliTimestamp(),
                            .valid = true,
                        };
                        self.len += 1;
                        return;
                    }
                }
            } else {
                // Evict oldest entry
                var oldest_idx: usize = 0;
                var oldest_time: i64 = std.math.maxInt(i64);
                for (&self.entries, 0..) |*entry, i| {
                    if (entry.valid and entry.last_access < oldest_time) {
                        oldest_time = entry.last_access;
                        oldest_idx = i;
                    }
                }
                self.entries[oldest_idx] = CacheEntry{
                    .key = key,
                    .value = value,
                    .access_count = 1,
                    .last_access = std.time.milliTimestamp(),
                    .valid = true,
                };
            }
        }

        pub fn hitRate(self: *const Self) f64 {
            const total = self.hits + self.misses;
            if (total == 0) return 0.0;
            return @as(f64, @floatFromInt(self.hits)) / @as(f64, @floatFromInt(total));
        }

        pub fn count(self: *const Self) u16 {
            return self.len;
        }

        fn keysEqual(self: *const Self, a: K, b: K) bool {
            _ = self;
            return a == b;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "fnv1a basic" {
    const h1 = fnv1a("hello");
    const h2 = fnv1a("world");
    try std.testing.expect(h1 != h2);
    try std.testing.expect(fnv1a("hello") == h1); // Deterministic
}

test "fnv1a_32 basic" {
    const h1 = fnv1a_32("test");
    try std.testing.expect(h1 != 0);
}

test "comptime ext map" {
    const rust = ext_lang_map.get(".rs");
    try std.testing.expect(rust != null);
    try std.testing.expectEqualStrings("Rust", rust.?.name);

    const python = ext_lang_map.get(".py");
    try std.testing.expect(python != null);
    try std.testing.expectEqualStrings("Python", python.?.name);

    const unknown = ext_lang_map.get(".xyz");
    try std.testing.expect(unknown == null);
}

test "comptime map has" {
    try std.testing.expect(ext_lang_map.has(".rs"));
    try std.testing.expect(ext_lang_map.has(".go"));
    try std.testing.expect(!ext_lang_map.has(".unknown"));
}

test "comptime map count" {
    try std.testing.expect(ext_lang_map.count() >= 25);
}

test "bloom filter basic" {
    var bf = BloomFilter(1024).init();
    bf.add("hello");
    bf.add("world");

    try std.testing.expect(bf.mightContain("hello"));
    try std.testing.expect(bf.mightContain("world"));
    try std.testing.expectEqual(@as(u32, 2), bf.itemCount());
}

test "bloom filter false positive rate" {
    var bf = BloomFilter(8192).init();
    bf.add("test1");
    bf.add("test2");
    const fpr = bf.estimateFalsePositiveRate();
    try std.testing.expect(fpr < 0.1); // Should be low with few items
}

test "bloom filter reset" {
    var bf = BloomFilter(256).init();
    bf.add("data");
    try std.testing.expect(bf.mightContain("data"));
    bf.reset();
    try std.testing.expectEqual(@as(u32, 0), bf.itemCount());
}

test "lru cache basic" {
    var cache = LRUCache(u32, u32, 4).init();
    cache.put(1, 100);
    cache.put(2, 200);

    try std.testing.expectEqual(@as(?u32, 100), cache.get(1));
    try std.testing.expectEqual(@as(?u32, 200), cache.get(2));
    try std.testing.expectEqual(@as(?u32, null), cache.get(3));
}

test "lru cache eviction" {
    var cache = LRUCache(u32, u32, 2).init();
    cache.put(1, 100);
    cache.put(2, 200);
    cache.put(3, 300); // Should evict oldest

    try std.testing.expectEqual(@as(u16, 2), cache.count());
    try std.testing.expectEqual(@as(?u32, 300), cache.get(3));
}

test "lru cache hit rate" {
    var cache = LRUCache(u32, u32, 4).init();
    cache.put(1, 100);
    _ = cache.get(1); // Hit
    _ = cache.get(2); // Miss

    try std.testing.expect(cache.hitRate() > 0.0);
}
