// ============================================================================
// AXAR Zig Ordered Tree — Self-balancing B-tree for indexed lookups
// From PRD.md: "Efficient ordered index for scanner metadata"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// B-Tree with configurable branching factor
// ============================================================================

pub fn OrderedTree(comptime K: type, comptime V: type, comptime ORDER: usize) type {
    const MAX_KEYS = ORDER - 1;
    const MIN_KEYS = (ORDER + 1) / 2 - 1;
    const MAX_CHILDREN = ORDER;

    return struct {
        const Self = @This();

        const TreeNode = struct {
            keys: [MAX_KEYS]K,
            vals: [MAX_KEYS]V,
            children: [MAX_CHILDREN]?*TreeNode,
            num_keys: usize,
            leaf: bool,
        };

        root: ?*TreeNode,
        allocator: std.mem.Allocator,
        count: usize,
        depth: usize,
        inserts: u64,
        searches: u64,
        splits: u64,

        pub fn init(alloc: std.mem.Allocator) Self {
            return Self{
                .root = null, .allocator = alloc,
                .count = 0, .depth = 0,
                .inserts = 0, .searches = 0, .splits = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            if (self.root) |r| self.freeTree(r);
        }

        fn freeTree(self: *Self, node: *TreeNode) void {
            if (!node.leaf) {
                var i: usize = 0;
                while (i <= node.num_keys) : (i += 1) {
                    if (node.children[i]) |c| self.freeTree(c);
                }
            }
            self.allocator.destroy(node);
        }

        fn makeNode(self: *Self, leaf: bool) !*TreeNode {
            const n = try self.allocator.create(TreeNode);
            n.num_keys = 0;
            n.leaf = leaf;
            var i: usize = 0;
            while (i < MAX_CHILDREN) : (i += 1) n.children[i] = null;
            return n;
        }

        pub fn get(self: *Self, key: K) ?V {
            self.searches += 1;
            return self.findIn(self.root, key);
        }

        fn findIn(self: *Self, maybe: ?*TreeNode, key: K) ?V {
            _ = self;
            const node = maybe orelse return null;
            var i: usize = 0;
            while (i < node.num_keys and key > node.keys[i]) : (i += 1) {}
            if (i < node.num_keys and key == node.keys[i]) return node.vals[i];
            if (node.leaf) return null;
            return self.findIn(node.children[i], key);
        }

        pub fn put(self: *Self, key: K, value: V) !void {
            self.inserts += 1;
            if (self.root == null) {
                self.root = try self.makeNode(true);
                self.root.?.keys[0] = key;
                self.root.?.vals[0] = value;
                self.root.?.num_keys = 1;
                self.count = 1;
                self.depth = 1;
                return;
            }
            const r = self.root.?;
            if (r.num_keys == MAX_KEYS) {
                const s = try self.makeNode(false);
                s.children[0] = r;
                try self.split(s, 0, r);
                self.root = s;
                self.depth += 1;
                var idx: usize = 0;
                if (s.keys[0] < key) idx = 1;
                try self.insertNonFull(s.children[idx].?, key, value);
            } else {
                try self.insertNonFull(r, key, value);
            }
            self.count += 1;
        }

        fn insertNonFull(self: *Self, node: *TreeNode, key: K, value: V) !void {
            var i: usize = node.num_keys;
            if (node.leaf) {
                while (i > 0 and node.keys[i - 1] > key) {
                    node.keys[i] = node.keys[i - 1];
                    node.vals[i] = node.vals[i - 1];
                    i -= 1;
                }
                node.keys[i] = key;
                node.vals[i] = value;
                node.num_keys += 1;
            } else {
                while (i > 0 and node.keys[i - 1] > key) i -= 1;
                if (node.children[i].?.num_keys == MAX_KEYS) {
                    try self.split(node, i, node.children[i].?);
                    if (node.keys[i] < key) i += 1;
                }
                try self.insertNonFull(node.children[i].?, key, value);
            }
        }

        fn split(self: *Self, parent: *TreeNode, idx: usize, child: *TreeNode) !void {
            self.splits += 1;
            const sibling = try self.makeNode(child.leaf);
            sibling.num_keys = MIN_KEYS;
            var j: usize = 0;
            while (j < MIN_KEYS) : (j += 1) {
                sibling.keys[j] = child.keys[j + MIN_KEYS + 1];
                sibling.vals[j] = child.vals[j + MIN_KEYS + 1];
            }
            if (!child.leaf) {
                j = 0;
                while (j <= MIN_KEYS) : (j += 1) {
                    sibling.children[j] = child.children[j + MIN_KEYS + 1];
                }
            }
            child.num_keys = MIN_KEYS;
            var k: usize = parent.num_keys;
            while (k > idx) { parent.children[k + 1] = parent.children[k]; k -= 1; }
            parent.children[idx + 1] = sibling;
            k = parent.num_keys;
            while (k > idx) { parent.keys[k] = parent.keys[k - 1]; parent.vals[k] = parent.vals[k - 1]; k -= 1; }
            parent.keys[idx] = child.keys[MIN_KEYS];
            parent.vals[idx] = child.vals[MIN_KEYS];
            parent.num_keys += 1;
        }

        pub fn has(self: *Self, key: K) bool {
            return self.get(key) != null;
        }

        pub fn size(self: *const Self) usize { return self.count; }
        pub fn height(self: *const Self) usize { return self.depth; }
        pub fn empty(self: *const Self) bool { return self.count == 0; }

        pub fn minimum(self: *const Self) ?K {
            var node = self.root orelse return null;
            while (!node.leaf) { node = node.children[0] orelse return null; }
            if (node.num_keys == 0) return null;
            return node.keys[0];
        }

        pub fn maximum(self: *const Self) ?K {
            var node = self.root orelse return null;
            while (!node.leaf) { node = node.children[node.num_keys] orelse return null; }
            if (node.num_keys == 0) return null;
            return node.keys[node.num_keys - 1];
        }

        pub fn inOrder(self: *const Self, out: []K) usize {
            var i: usize = 0;
            self.traverse(self.root, out, &i);
            return i;
        }

        fn traverse(self: *const Self, maybe: ?*TreeNode, out: []K, i: *usize) void {
            _ = self;
            const node = maybe orelse return;
            var j: usize = 0;
            while (j < node.num_keys) : (j += 1) {
                if (!node.leaf) self.traverse(node.children[j], out, i);
                if (i.* < out.len) { out[i.*] = node.keys[j]; i.* += 1; }
            }
            if (!node.leaf) self.traverse(node.children[node.num_keys], out, i);
        }

        pub fn rangeQuery(self: *const Self, lo: K, hi: K, out: []K) usize {
            var i: usize = 0;
            self.rangeWalk(self.root, lo, hi, out, &i);
            return i;
        }

        fn rangeWalk(self: *const Self, maybe: ?*TreeNode, lo: K, hi: K, out: []K, i: *usize) void {
            _ = self;
            const node = maybe orelse return;
            var j: usize = 0;
            while (j < node.num_keys) : (j += 1) {
                if (!node.leaf and node.keys[j] >= lo) self.rangeWalk(node.children[j], lo, hi, out, i);
                if (node.keys[j] >= lo and node.keys[j] <= hi and i.* < out.len) {
                    out[i.*] = node.keys[j]; i.* += 1;
                }
            }
            if (!node.leaf) self.rangeWalk(node.children[node.num_keys], lo, hi, out, i);
        }

        pub fn nodeCount(self: *const Self) usize {
            return self.countAll(self.root);
        }

        fn countAll(self: *const Self, maybe: ?*TreeNode) usize {
            _ = self;
            const node = maybe orelse return 0;
            var c: usize = 1;
            if (!node.leaf) {
                var i: usize = 0;
                while (i <= node.num_keys) : (i += 1) {
                    c += self.countAll(node.children[i]);
                }
            }
            return c;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "ordered tree put/get" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();

    try tree.put(10, 100);
    try tree.put(20, 200);
    try tree.put(5, 50);
    try tree.put(15, 150);
    try tree.put(25, 250);

    try testing.expectEqual(@as(?u32, 100), tree.get(10));
    try testing.expectEqual(@as(?u32, 200), tree.get(20));
    try testing.expectEqual(@as(?u32, 50), tree.get(5));
    try testing.expectEqual(@as(?u32, null), tree.get(99));
}

test "ordered tree size" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    try testing.expect(tree.empty());
    try tree.put(1, 10);
    try testing.expectEqual(@as(usize, 1), tree.size());
}

test "ordered tree has" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    try tree.put(42, 420);
    try testing.expect(tree.has(42));
    try testing.expect(!tree.has(99));
}

test "ordered tree min/max" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    try tree.put(30, 0); try tree.put(10, 0);
    try tree.put(50, 0); try tree.put(20, 0);
    try testing.expectEqual(@as(?u32, 10), tree.minimum());
    try testing.expectEqual(@as(?u32, 50), tree.maximum());
}

test "ordered tree ordering" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    try tree.put(50, 0); try tree.put(30, 0); try tree.put(70, 0);
    try tree.put(10, 0); try tree.put(40, 0); try tree.put(60, 0);
    var keys: [10]u32 = undefined;
    const n = tree.inOrder(&keys);
    try testing.expectEqual(@as(usize, 6), n);
    var i: usize = 1;
    while (i < n) : (i += 1) try testing.expect(keys[i] > keys[i - 1]);
}

test "ordered tree range" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    var i: u32 = 0;
    while (i < 20) : (i += 1) try tree.put(i * 5, i);
    var buf: [100]u32 = undefined;
    const n = tree.rangeQuery(20, 50, &buf);
    try testing.expect(n > 0);
    var j: usize = 0;
    while (j < n) : (j += 1) {
        try testing.expect(buf[j] >= 20); try testing.expect(buf[j] <= 50);
    }
}

test "ordered tree stress" {
    var tree = OrderedTree(u32, u32, 8).init(testing.allocator);
    defer tree.deinit();
    var i: u32 = 0;
    while (i < 200) : (i += 1) try tree.put(i, i * 10);
    try testing.expectEqual(@as(usize, 200), tree.size());
    try testing.expect(tree.height() > 1);
    i = 0;
    while (i < 200) : (i += 1) try testing.expectEqual(@as(?u32, i * 10), tree.get(i));
}

test "ordered tree node count" {
    var tree = OrderedTree(u32, u32, 4).init(testing.allocator);
    defer tree.deinit();
    var i: u32 = 0;
    while (i < 20) : (i += 1) try tree.put(i, 0);
    try testing.expect(tree.nodeCount() > 1);
}
