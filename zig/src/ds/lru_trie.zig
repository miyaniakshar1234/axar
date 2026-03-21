// ============================================================================
// AXAR Zig LRU Cache — Least Recently Used eviction cache
// From PRD.md: "High-performance caching for frequently accessed scan data"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Doubly Linked List Node for LRU ordering
// ============================================================================

fn DLNode(comptime K: type, comptime V: type) type {
    return struct {
        key: K,
        value: V,
        prev: ?*@This(),
        next: ?*@This(),
        access_count: u32,
        created_tick: u64,
    };
}

// ============================================================================
// LRU Cache
// ============================================================================

pub fn LRUCache(comptime K: type, comptime V: type) type {
    const Node = DLNode(K, V);

    return struct {
        const Self = @This();

        map: std.AutoHashMap(K, *Node),
        head: ?*Node,
        tail: ?*Node,
        capacity: usize,
        size: usize,
        allocator: std.mem.Allocator,
        hits: u64,
        misses: u64,
        evictions: u64,
        inserts: u64,
        tick: u64,

        pub fn init(allocator: std.mem.Allocator, capacity: usize) Self {
            return Self{
                .map = std.AutoHashMap(K, *Node).init(allocator),
                .head = null,
                .tail = null,
                .capacity = capacity,
                .size = 0,
                .allocator = allocator,
                .hits = 0,
                .misses = 0,
                .evictions = 0,
                .inserts = 0,
                .tick = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            var node = self.head;
            while (node) |n| {
                const next = n.next;
                self.allocator.destroy(n);
                node = next;
            }
            self.map.deinit();
        }

        pub fn get(self: *Self, key: K) ?V {
            if (self.map.get(key)) |node| {
                self.hits += 1;
                node.access_count += 1;
                self.moveToFront(node);
                return node.value;
            }
            self.misses += 1;
            return null;
        }

        pub fn put(self: *Self, key: K, value: V) !void {
            self.tick += 1;
            self.inserts += 1;

            // Update existing
            if (self.map.get(key)) |node| {
                node.value = value;
                node.access_count += 1;
                self.moveToFront(node);
                return;
            }

            // Evict if at capacity
            if (self.size >= self.capacity) {
                self.evictLRU();
            }

            // Create new node
            const node = try self.allocator.create(Node);
            node.* = Node{
                .key = key,
                .value = value,
                .prev = null,
                .next = null,
                .access_count = 1,
                .created_tick = self.tick,
            };
            try self.map.put(key, node);
            self.addToFront(node);
            self.size += 1;
        }

        pub fn remove(self: *Self, key: K) bool {
            if (self.map.fetchRemove(key)) |kv| {
                self.detach(kv.value);
                self.allocator.destroy(kv.value);
                self.size -= 1;
                return true;
            }
            return false;
        }

        pub fn contains(self: *Self, key: K) bool {
            return self.map.contains(key);
        }

        pub fn peek(self: *Self, key: K) ?V {
            if (self.map.get(key)) |node| return node.value;
            return null;
        }

        pub fn clear(self: *Self) void {
            var node = self.head;
            while (node) |n| {
                const next = n.next;
                self.allocator.destroy(n);
                node = next;
            }
            self.map.clearAndFree();
            self.head = null;
            self.tail = null;
            self.size = 0;
        }

        pub fn count(self: *const Self) usize {
            return self.size;
        }

        pub fn hitRate(self: *const Self) f64 {
            const total = self.hits + self.misses;
            if (total == 0) return 0;
            return @as(f64, @floatFromInt(self.hits)) /
                @as(f64, @floatFromInt(total));
        }

        fn moveToFront(self: *Self, node: *Node) void {
            if (self.head == node) return;
            self.detach(node);
            self.addToFront(node);
        }

        fn addToFront(self: *Self, node: *Node) void {
            node.next = self.head;
            node.prev = null;
            if (self.head) |h| h.prev = node;
            self.head = node;
            if (self.tail == null) self.tail = node;
        }

        fn detach(self: *Self, node: *Node) void {
            if (node.prev) |p| p.next = node.next else self.head = node.next;
            if (node.next) |n| n.prev = node.prev else self.tail = node.prev;
            node.prev = null;
            node.next = null;
        }

        fn evictLRU(self: *Self) void {
            const victim = self.tail orelse return;
            _ = self.map.fetchRemove(victim.key);
            self.detach(victim);
            self.allocator.destroy(victim);
            self.size -= 1;
            self.evictions += 1;
        }

        // Get most recently used key
        pub fn mruKey(self: *const Self) ?K {
            if (self.head) |h| return h.key;
            return null;
        }

        // Get least recently used key
        pub fn lruKey(self: *const Self) ?K {
            if (self.tail) |t| return t.key;
            return null;
        }
    };
}

// ============================================================================
// Trie (Prefix Tree) for string lookup
// ============================================================================

pub fn Trie(comptime V: type) type {
    return struct {
        const Self = @This();
        const ALPHA = 128; // ASCII range

        const TrieNode = struct {
            children: [ALPHA]?*TrieNode,
            value: ?V,
            is_end: bool,
            depth: u32,
        };

        root: *TrieNode,
        allocator: std.mem.Allocator,
        word_count: usize,
        node_count: usize,

        pub fn init(allocator: std.mem.Allocator) !Self {
            const root = try allocator.create(TrieNode);
            root.* = TrieNode{
                .children = [_]?*TrieNode{null} ** ALPHA,
                .value = null,
                .is_end = false,
                .depth = 0,
            };
            return Self{
                .root = root,
                .allocator = allocator,
                .word_count = 0,
                .node_count = 1,
            };
        }

        pub fn deinit(self: *Self) void {
            self.freeNode(self.root);
        }

        fn freeNode(self: *Self, node: *TrieNode) void {
            for (node.children) |child| {
                if (child) |c| self.freeNode(c);
            }
            self.allocator.destroy(node);
        }

        pub fn insert(self: *Self, key: []const u8, value: V) !void {
            var current = self.root;
            for (key, 0..) |c, i| {
                if (current.children[c] == null) {
                    const node = try self.allocator.create(TrieNode);
                    node.* = TrieNode{
                        .children = [_]?*TrieNode{null} ** ALPHA,
                        .value = null,
                        .is_end = false,
                        .depth = @intCast(i + 1),
                    };
                    current.children[c] = node;
                    self.node_count += 1;
                }
                current = current.children[c].?;
            }
            if (!current.is_end) self.word_count += 1;
            current.is_end = true;
            current.value = value;
        }

        pub fn get(self: *const Self, key: []const u8) ?V {
            var current = self.root;
            for (key) |c| {
                current = current.children[c] orelse return null;
            }
            if (current.is_end) return current.value;
            return null;
        }

        pub fn hasKey(self: *const Self, key: []const u8) bool {
            return self.get(key) != null;
        }

        pub fn hasPrefix(self: *const Self, prefix: []const u8) bool {
            var current = self.root;
            for (prefix) |c| {
                current = current.children[c] orelse return false;
            }
            return true;
        }

        pub fn size(self: *const Self) usize {
            return self.word_count;
        }

        pub fn nodes(self: *const Self) usize {
            return self.node_count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.word_count == 0;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "lru cache put/get" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 3);
    defer cache.deinit();

    try cache.put(1, 100);
    try cache.put(2, 200);
    try cache.put(3, 300);

    try testing.expectEqual(@as(?u32, 100), cache.get(1));
    try testing.expectEqual(@as(?u32, 200), cache.get(2));
    try testing.expectEqual(@as(?u32, 300), cache.get(3));
    try testing.expectEqual(@as(?u32, null), cache.get(4));
}

test "lru cache eviction" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 2);
    defer cache.deinit();

    try cache.put(1, 10);
    try cache.put(2, 20);
    try cache.put(3, 30); // evicts 1

    try testing.expectEqual(@as(?u32, null), cache.get(1));
    try testing.expectEqual(@as(?u32, 20), cache.get(2));
    try testing.expectEqual(@as(?u32, 30), cache.get(3));
    try testing.expectEqual(@as(u64, 1), cache.evictions);
}

test "lru cache LRU order" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 3);
    defer cache.deinit();

    try cache.put(1, 10);
    try cache.put(2, 20);
    try cache.put(3, 30);
    _ = cache.get(1); // makes 1 most recent
    try cache.put(4, 40); // evicts 2 (LRU)

    try testing.expectEqual(@as(?u32, 10), cache.get(1));
    try testing.expectEqual(@as(?u32, null), cache.get(2)); // evicted
    try testing.expectEqual(@as(?u32, 30), cache.get(3));
}

test "lru cache remove" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 5);
    defer cache.deinit();

    try cache.put(1, 10);
    try testing.expect(cache.remove(1));
    try testing.expectEqual(@as(?u32, null), cache.get(1));
    try testing.expectEqual(@as(usize, 0), cache.count());
}

test "lru cache hit rate" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 5);
    defer cache.deinit();

    try cache.put(1, 10);
    _ = cache.get(1); // hit
    _ = cache.get(2); // miss
    try testing.expect(cache.hitRate() == 0.5);
}

test "lru cache mru/lru" {
    var cache = LRUCache(u32, u32).init(testing.allocator, 5);
    defer cache.deinit();

    try cache.put(10, 0);
    try cache.put(20, 0);
    try cache.put(30, 0);

    try testing.expectEqual(@as(?u32, 30), cache.mruKey());
    try testing.expectEqual(@as(?u32, 10), cache.lruKey());
}

test "trie insert and get" {
    var trie = try Trie(u32).init(testing.allocator);
    defer trie.deinit();

    try trie.insert("hello", 1);
    try trie.insert("world", 2);
    try trie.insert("help", 3);

    try testing.expectEqual(@as(?u32, 1), trie.get("hello"));
    try testing.expectEqual(@as(?u32, 2), trie.get("world"));
    try testing.expectEqual(@as(?u32, 3), trie.get("help"));
    try testing.expectEqual(@as(?u32, null), trie.get("hell"));
}

test "trie prefix" {
    var trie = try Trie(u32).init(testing.allocator);
    defer trie.deinit();

    try trie.insert("hello", 1);
    try testing.expect(trie.hasPrefix("hel"));
    try testing.expect(trie.hasPrefix("hello"));
    try testing.expect(!trie.hasPrefix("xyz"));
}

test "trie size" {
    var trie = try Trie(u32).init(testing.allocator);
    defer trie.deinit();

    try testing.expect(trie.isEmpty());
    try trie.insert("a", 1);
    try trie.insert("ab", 2);
    try testing.expectEqual(@as(usize, 2), trie.size());
    try testing.expect(trie.nodes() > 1);
}
