// ============================================================================
// AXAR Zig Skip List — Probabilistic sorted data structure
// From PRD.md: "Fast ordered lookup for scanner index data"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Skip List Node
// ============================================================================

fn SkipNode(comptime K: type, comptime V: type) type {
    return struct {
        key: K,
        value: V,
        forward: []?*@This(),
        level: usize,
    };
}

// ============================================================================
// Skip List
// ============================================================================

pub fn SkipList(comptime K: type, comptime V: type) type {
    const Node = SkipNode(K, V);
    const MAX_LEVEL: usize = 16;

    return struct {
        const Self = @This();

        head: *Node,
        level: usize,
        size: usize,
        allocator: std.mem.Allocator,
        rng: std.Random,
        inserts: u64,
        lookups: u64,
        deletes: u64,

        pub fn init(allocator: std.mem.Allocator) !Self {
            const head = try allocator.create(Node);
            const forward = try allocator.alloc(?*Node, MAX_LEVEL);
            for (forward) |*f| f.* = null;
            head.* = Node{
                .key = undefined,
                .value = undefined,
                .forward = forward,
                .level = MAX_LEVEL - 1,
            };
            return Self{
                .head = head,
                .level = 0,
                .size = 0,
                .allocator = allocator,
                .rng = std.Random.DefaultPrng.init(42).random(),
                .inserts = 0,
                .lookups = 0,
                .deletes = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            var node = self.head;
            while (node.forward[0]) |next| {
                self.allocator.free(node.forward);
                self.allocator.destroy(node);
                node = next;
            }
            self.allocator.free(node.forward);
            self.allocator.destroy(node);
        }

        fn randomLevel(self: *Self) usize {
            var lvl: usize = 0;
            while (lvl < MAX_LEVEL - 1) {
                if (self.rng.boolean()) break;
                lvl += 1;
            }
            return lvl;
        }

        pub fn insert(self: *Self, key: K, value: V) !void {
            self.inserts += 1;
            var update: [MAX_LEVEL]?*Node = [_]?*Node{null} ** MAX_LEVEL;
            var current = self.head;

            var i = self.level;
            while (true) {
                while (current.forward[i]) |next| {
                    if (next.key >= key) break;
                    current = next;
                }
                update[i] = current;
                if (i == 0) break;
                i -= 1;
            }

            // Check for existing key
            if (current.forward[0]) |next| {
                if (next.key == key) {
                    next.value = value;
                    return;
                }
            }

            const new_level = self.randomLevel();
            if (new_level > self.level) {
                var j = self.level + 1;
                while (j <= new_level) : (j += 1) {
                    update[j] = self.head;
                }
                self.level = new_level;
            }

            const node = try self.allocator.create(Node);
            const forward = try self.allocator.alloc(?*Node, new_level + 1);
            for (forward) |*f| f.* = null;
            node.* = Node{
                .key = key,
                .value = value,
                .forward = forward,
                .level = new_level,
            };

            var k: usize = 0;
            while (k <= new_level) : (k += 1) {
                if (update[k]) |u| {
                    node.forward[k] = u.forward[k];
                    u.forward[k] = node;
                }
            }
            self.size += 1;
        }

        pub fn find(self: *Self, key: K) ?V {
            self.lookups += 1;
            var current = self.head;
            var i = self.level;
            while (true) {
                while (current.forward[i]) |next| {
                    if (next.key >= key) break;
                    current = next;
                }
                if (i == 0) break;
                i -= 1;
            }
            if (current.forward[0]) |next| {
                if (next.key == key) return next.value;
            }
            return null;
        }

        pub fn contains(self: *Self, key: K) bool {
            return self.find(key) != null;
        }

        pub fn count(self: *const Self) usize {
            return self.size;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.size == 0;
        }

        pub fn height(self: *const Self) usize {
            return self.level + 1;
        }

        pub fn min(self: *const Self) ?K {
            if (self.head.forward[0]) |first| return first.key;
            return null;
        }
    };
}

// ============================================================================
// Bloom Filter — Probabilistic set membership
// ============================================================================

pub fn BloomFilter(comptime N: usize) type {
    const BITS = N * 8; // 8 bits per element for ~2% false positive rate

    return struct {
        const Self = @This();

        bits: [BITS / 64 + 1]u64,
        item_count: usize,
        hash_count: usize,

        pub fn init() Self {
            return Self{
                .bits = [_]u64{0} ** (BITS / 64 + 1),
                .item_count = 0,
                .hash_count = 3,
            };
        }

        fn hash1(key: []const u8) usize {
            return std.hash.Wyhash.hash(0, key) % BITS;
        }

        fn hash2(key: []const u8) usize {
            return std.hash.Wyhash.hash(1, key) % BITS;
        }

        fn hash3(key: []const u8) usize {
            return std.hash.Wyhash.hash(2, key) % BITS;
        }

        fn setBit(self: *Self, index: usize) void {
            const word = index / 64;
            const bit: u6 = @intCast(index % 64);
            self.bits[word] |= @as(u64, 1) << bit;
        }

        fn getBit(self: *const Self, index: usize) bool {
            const word = index / 64;
            const bit: u6 = @intCast(index % 64);
            return (self.bits[word] & (@as(u64, 1) << bit)) != 0;
        }

        pub fn add(self: *Self, key: []const u8) void {
            self.setBit(hash1(key));
            self.setBit(hash2(key));
            self.setBit(hash3(key));
            self.item_count += 1;
        }

        pub fn mightContain(self: *const Self, key: []const u8) bool {
            return self.getBit(hash1(key)) and
                   self.getBit(hash2(key)) and
                   self.getBit(hash3(key));
        }

        pub fn count(self: *const Self) usize {
            return self.item_count;
        }

        pub fn capacity() usize {
            return N;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.item_count == 0;
        }

        pub fn clear(self: *Self) void {
            for (&self.bits) |*w| w.* = 0;
            self.item_count = 0;
        }

        pub fn fillRatio(self: *const Self) f64 {
            var set_bits: usize = 0;
            for (self.bits) |word| {
                set_bits += @popCount(word);
            }
            return @as(f64, @floatFromInt(set_bits)) / @as(f64, @floatFromInt(BITS));
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "skip list insert and find" {
    var sl = try SkipList(u32, u32).init(testing.allocator);
    defer sl.deinit();

    try sl.insert(5, 50);
    try sl.insert(3, 30);
    try sl.insert(7, 70);
    try sl.insert(1, 10);

    try testing.expectEqual(@as(?u32, 50), sl.find(5));
    try testing.expectEqual(@as(?u32, 30), sl.find(3));
    try testing.expectEqual(@as(?u32, 70), sl.find(7));
    try testing.expectEqual(@as(?u32, null), sl.find(99));
}

test "skip list size" {
    var sl = try SkipList(u32, u32).init(testing.allocator);
    defer sl.deinit();

    try testing.expect(sl.isEmpty());
    try sl.insert(1, 1);
    try sl.insert(2, 2);
    try testing.expectEqual(@as(usize, 2), sl.count());
}

test "skip list update" {
    var sl = try SkipList(u32, u32).init(testing.allocator);
    defer sl.deinit();

    try sl.insert(1, 10);
    try sl.insert(1, 20); // update
    try testing.expectEqual(@as(?u32, 20), sl.find(1));
    try testing.expectEqual(@as(usize, 1), sl.count());
}

test "skip list min" {
    var sl = try SkipList(u32, u32).init(testing.allocator);
    defer sl.deinit();

    try sl.insert(5, 0);
    try sl.insert(3, 0);
    try sl.insert(7, 0);
    try testing.expectEqual(@as(?u32, 3), sl.min());
}

test "bloom filter add and check" {
    var bf = BloomFilter(1000).init();
    bf.add("hello");
    bf.add("world");

    try testing.expect(bf.mightContain("hello"));
    try testing.expect(bf.mightContain("world"));
    try testing.expect(!bf.mightContain("xyz"));
}

test "bloom filter count" {
    var bf = BloomFilter(100).init();
    try testing.expect(bf.isEmpty());
    bf.add("a");
    bf.add("b");
    try testing.expectEqual(@as(usize, 2), bf.count());
}

test "bloom filter clear" {
    var bf = BloomFilter(100).init();
    bf.add("test");
    bf.clear();
    try testing.expect(bf.isEmpty());
    try testing.expect(!bf.mightContain("test"));
}

test "bloom filter fill ratio" {
    var bf = BloomFilter(100).init();
    try testing.expect(bf.fillRatio() == 0);
    bf.add("a");
    try testing.expect(bf.fillRatio() > 0);
}
