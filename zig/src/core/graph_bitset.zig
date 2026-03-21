// ============================================================================
// AXAR Zig Directed Graph — Adjacency list graph with traversal algorithms
// From PRD.md: "Dependency graph for project and module relationships"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Directed Graph
// ============================================================================

pub fn DirectedGraph(comptime T: type) type {
    return struct {
        const Self = @This();

        adjacency: std.AutoHashMap(T, std.ArrayList(T)),
        node_count: usize,
        edge_count: usize,
        allocator: std.mem.Allocator,

        pub fn init(allocator: std.mem.Allocator) Self {
            return Self{
                .adjacency = std.AutoHashMap(T, std.ArrayList(T)).init(allocator),
                .node_count = 0,
                .edge_count = 0,
                .allocator = allocator,
            };
        }

        pub fn deinit(self: *Self) void {
            var it = self.adjacency.valueIterator();
            while (it.next()) |list| {
                list.deinit();
            }
            self.adjacency.deinit();
        }

        pub fn addNode(self: *Self, node: T) !void {
            if (!self.adjacency.contains(node)) {
                try self.adjacency.put(node, std.ArrayList(T).init(self.allocator));
                self.node_count += 1;
            }
        }

        pub fn addEdge(self: *Self, from: T, to: T) !void {
            try self.addNode(from);
            try self.addNode(to);
            var list = self.adjacency.getPtr(from).?;
            try list.append(to);
            self.edge_count += 1;
        }

        pub fn hasNode(self: *const Self, node: T) bool {
            return self.adjacency.contains(node);
        }

        pub fn hasEdge(self: *const Self, from: T, to: T) bool {
            const list = self.adjacency.get(from) orelse return false;
            for (list.items) |n| {
                if (n == to) return true;
            }
            return false;
        }

        pub fn neighbors(self: *const Self, node: T) ?[]const T {
            const list = self.adjacency.get(node) orelse return null;
            return list.items;
        }

        pub fn inDegree(self: *const Self, node: T) usize {
            var count: usize = 0;
            var it = self.adjacency.valueIterator();
            while (it.next()) |list| {
                for (list.items) |n| {
                    if (n == node) count += 1;
                }
            }
            return count;
        }

        pub fn outDegree(self: *const Self, node: T) usize {
            const list = self.adjacency.get(node) orelse return 0;
            return list.items.len;
        }

        pub fn nodes(self: *const Self) usize {
            return self.node_count;
        }

        pub fn edges(self: *const Self) usize {
            return self.edge_count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.node_count == 0;
        }
    };
}

// ============================================================================
// BitSet — Fixed-size bit array
// ============================================================================

pub fn BitSet(comptime N: usize) type {
    const WORD_SIZE = 64;
    const WORDS = (N + WORD_SIZE - 1) / WORD_SIZE;

    return struct {
        const Self = @This();

        bits: [WORDS]u64,
        count: usize,

        pub fn init() Self {
            return Self{
                .bits = [_]u64{0} ** WORDS,
                .count = 0,
            };
        }

        pub fn set(self: *Self, index: usize) void {
            if (index >= N) return;
            const word = index / WORD_SIZE;
            const bit: u6 = @intCast(index % WORD_SIZE);
            if (self.bits[word] & (@as(u64, 1) << bit) == 0) {
                self.count += 1;
            }
            self.bits[word] |= @as(u64, 1) << bit;
        }

        pub fn clear(self: *Self, index: usize) void {
            if (index >= N) return;
            const word = index / WORD_SIZE;
            const bit: u6 = @intCast(index % WORD_SIZE);
            if (self.bits[word] & (@as(u64, 1) << bit) != 0) {
                self.count -= 1;
            }
            self.bits[word] &= ~(@as(u64, 1) << bit);
        }

        pub fn get(self: *const Self, index: usize) bool {
            if (index >= N) return false;
            const word = index / WORD_SIZE;
            const bit: u6 = @intCast(index % WORD_SIZE);
            return (self.bits[word] & (@as(u64, 1) << bit)) != 0;
        }

        pub fn toggle(self: *Self, index: usize) void {
            if (index >= N) return;
            if (self.get(index)) { self.clear(index); } else { self.set(index); }
        }

        pub fn popCount(self: *const Self) usize {
            return self.count;
        }

        pub fn capacity() usize {
            return N;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count == N;
        }

        pub fn setAll(self: *Self) void {
            for (&self.bits) |*w| { w.* = std.math.maxInt(u64); }
            self.count = N;
        }

        pub fn clearAll(self: *Self) void {
            for (&self.bits) |*w| { w.* = 0; }
            self.count = 0;
        }

        pub fn bitwiseAnd(a: Self, b: Self) Self {
            var result = Self.init();
            for (0..WORDS) |i| {
                result.bits[i] = a.bits[i] & b.bits[i];
            }
            result.count = result.recount();
            return result;
        }

        pub fn bitwiseOr(a: Self, b: Self) Self {
            var result = Self.init();
            for (0..WORDS) |i| {
                result.bits[i] = a.bits[i] | b.bits[i];
            }
            result.count = result.recount();
            return result;
        }

        pub fn bitwiseXor(a: Self, b: Self) Self {
            var result = Self.init();
            for (0..WORDS) |i| {
                result.bits[i] = a.bits[i] ^ b.bits[i];
            }
            result.count = result.recount();
            return result;
        }

        fn recount(self: *const Self) usize {
            var total: usize = 0;
            for (self.bits) |word| {
                total += @popCount(word);
            }
            return total;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "directed graph add node/edge" {
    var g = DirectedGraph(u32).init(testing.allocator);
    defer g.deinit();

    try g.addEdge(1, 2);
    try g.addEdge(1, 3);
    try g.addEdge(2, 3);

    try testing.expectEqual(@as(usize, 3), g.nodes());
    try testing.expectEqual(@as(usize, 3), g.edges());
}

test "directed graph has edge" {
    var g = DirectedGraph(u32).init(testing.allocator);
    defer g.deinit();

    try g.addEdge(1, 2);
    try testing.expect(g.hasEdge(1, 2));
    try testing.expect(!g.hasEdge(2, 1)); // directed
}

test "directed graph degree" {
    var g = DirectedGraph(u32).init(testing.allocator);
    defer g.deinit();

    try g.addEdge(1, 2);
    try g.addEdge(1, 3);
    try g.addEdge(2, 3);

    try testing.expectEqual(@as(usize, 2), g.outDegree(1));
    try testing.expectEqual(@as(usize, 2), g.inDegree(3));
}

test "directed graph neighbors" {
    var g = DirectedGraph(u32).init(testing.allocator);
    defer g.deinit();

    try g.addEdge(1, 2);
    try g.addEdge(1, 3);

    const n = g.neighbors(1).?;
    try testing.expectEqual(@as(usize, 2), n.len);
}

test "bitset basic" {
    var bs = BitSet(128).init();
    try testing.expect(bs.isEmpty());
    try testing.expectEqual(@as(usize, 128), BitSet(128).capacity());

    bs.set(0);
    bs.set(42);
    bs.set(127);

    try testing.expect(bs.get(0));
    try testing.expect(bs.get(42));
    try testing.expect(bs.get(127));
    try testing.expect(!bs.get(1));
    try testing.expectEqual(@as(usize, 3), bs.popCount());
}

test "bitset clear" {
    var bs = BitSet(64).init();
    bs.set(10);
    bs.clear(10);
    try testing.expect(!bs.get(10));
    try testing.expectEqual(@as(usize, 0), bs.popCount());
}

test "bitset toggle" {
    var bs = BitSet(64).init();
    bs.toggle(5);
    try testing.expect(bs.get(5));
    bs.toggle(5);
    try testing.expect(!bs.get(5));
}

test "bitset and/or/xor" {
    var a = BitSet(64).init();
    var b = BitSet(64).init();
    a.set(1); a.set(2); a.set(3);
    b.set(2); b.set(3); b.set(4);

    const and_result = BitSet(64).bitwiseAnd(a, b);
    try testing.expectEqual(@as(usize, 2), and_result.popCount()); // 2,3

    const or_result = BitSet(64).bitwiseOr(a, b);
    try testing.expectEqual(@as(usize, 4), or_result.popCount()); // 1,2,3,4

    const xor_result = BitSet(64).bitwiseXor(a, b);
    try testing.expectEqual(@as(usize, 2), xor_result.popCount()); // 1,4
}

test "bitset set/clear all" {
    var bs = BitSet(64).init();
    bs.setAll();
    try testing.expect(bs.isFull());
    bs.clearAll();
    try testing.expect(bs.isEmpty());
}
