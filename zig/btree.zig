// ============================================================================
// AXAR Zig B-Tree — High-performance ordered key-value storage
// From CompleteStack.md: "Zero-cost data structures for indexing"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

// ============================================================================
// B-Tree Order Configuration
// ============================================================================

pub const DEFAULT_ORDER: usize = 6; // B-tree order (max children per node)
pub const MIN_KEYS: usize = DEFAULT_ORDER / 2 - 1;
pub const MAX_KEYS: usize = DEFAULT_ORDER - 1;

// ============================================================================
// B-Tree Node
// ============================================================================

pub fn BTreeNode(comptime K: type, comptime V: type) type {
    return struct {
        const Self = @This();
        const MAX = MAX_KEYS;
        const MIN = MIN_KEYS;

        keys: [MAX]K,
        values: [MAX]V,
        children: [MAX + 1]?*Self,
        count: usize,
        is_leaf: bool,

        pub fn init(is_leaf: bool) Self {
            var node: Self = undefined;
            node.count = 0;
            node.is_leaf = is_leaf;
            for (&node.children) |*c| {
                c.* = null;
            }
            return node;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count >= MAX;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count == 0;
        }

        // Find position where key should be inserted
        pub fn findPos(self: *const Self, key: K) usize {
            var i: usize = 0;
            while (i < self.count) : (i += 1) {
                if (compare(K, key, self.keys[i]) != .gt) break;
            }
            return i;
        }

        // Search for a key in this node
        pub fn search(self: *const Self, key: K) ?V {
            const pos = self.findPos(key);
            if (pos < self.count and compare(K, key, self.keys[pos]) == .eq) {
                return self.values[pos];
            }
            if (self.is_leaf) return null;
            if (self.children[pos]) |child| {
                return child.search(key);
            }
            return null;
        }

        // Insert key-value at position, shifting existing entries
        pub fn insertAt(self: *Self, pos: usize, key: K, value: V, right_child: ?*Self) void {
            // Shift keys, values, children right
            var i: usize = self.count;
            while (i > pos) : (i -= 1) {
                self.keys[i] = self.keys[i - 1];
                self.values[i] = self.values[i - 1];
                self.children[i + 1] = self.children[i];
            }
            self.keys[pos] = key;
            self.values[pos] = value;
            self.children[pos + 1] = right_child;
            self.count += 1;
        }

        // Remove key-value at position
        pub fn removeAt(self: *Self, pos: usize) void {
            var i: usize = pos;
            while (i < self.count - 1) : (i += 1) {
                self.keys[i] = self.keys[i + 1];
                self.values[i] = self.values[i + 1];
                self.children[i + 1] = self.children[i + 2];
            }
            self.count -= 1;
        }

        // Get the minimum key in this subtree
        pub fn minKey(self: *const Self) K {
            if (self.is_leaf) return self.keys[0];
            if (self.children[0]) |child| {
                return child.minKey();
            }
            return self.keys[0];
        }

        // Get the maximum key in this subtree
        pub fn maxKey(self: *const Self) K {
            if (self.is_leaf) return self.keys[self.count - 1];
            if (self.children[self.count]) |child| {
                return child.maxKey();
            }
            return self.keys[self.count - 1];
        }

        // Count total entries in subtree
        pub fn totalEntries(self: *const Self) usize {
            var total: usize = self.count;
            if (!self.is_leaf) {
                for (0..self.count + 1) |i| {
                    if (self.children[i]) |child| {
                        total += child.totalEntries();
                    }
                }
            }
            return total;
        }

        // Height of subtree
        pub fn height(self: *const Self) usize {
            if (self.is_leaf) return 1;
            if (self.children[0]) |child| {
                return 1 + child.height();
            }
            return 1;
        }
    };
}

// ============================================================================
// Comparison Helper
// ============================================================================

fn compare(comptime T: type, a: T, b: T) std.math.Order {
    if (a < b) return .lt;
    if (a > b) return .gt;
    return .eq;
}

// ============================================================================
// B-Tree — Main Structure
// ============================================================================

pub fn BTree(comptime K: type, comptime V: type) type {
    const Node = BTreeNode(K, V);

    return struct {
        const Self = @This();

        root: ?*Node,
        allocator: Allocator,
        size: usize,

        pub fn init(allocator: Allocator) Self {
            return Self{
                .root = null,
                .allocator = allocator,
                .size = 0,
            };
        }

        pub fn deinit(self: *Self) void {
            if (self.root) |root| {
                self.freeNode(root);
            }
            self.root = null;
            self.size = 0;
        }

        fn freeNode(self: *Self, node: *Node) void {
            if (!node.is_leaf) {
                for (0..node.count + 1) |i| {
                    if (node.children[i]) |child| {
                        self.freeNode(child);
                    }
                }
            }
            self.allocator.destroy(node);
        }

        fn createNode(self: *Self, is_leaf: bool) !*Node {
            const node = try self.allocator.create(Node);
            node.* = Node.init(is_leaf);
            return node;
        }

        // ================================================================
        // Search
        // ================================================================

        pub fn get(self: *const Self, key: K) ?V {
            if (self.root) |root| {
                return root.search(key);
            }
            return null;
        }

        pub fn contains(self: *const Self, key: K) bool {
            return self.get(key) != null;
        }

        // ================================================================
        // Insert
        // ================================================================

        pub fn insert(self: *Self, key: K, value: V) !void {
            if (self.root == null) {
                self.root = try self.createNode(true);
                self.root.?.keys[0] = key;
                self.root.?.values[0] = value;
                self.root.?.count = 1;
                self.size = 1;
                return;
            }

            var root = self.root.?;

            // If root is full, split it
            if (root.isFull()) {
                var new_root = try self.createNode(false);
                new_root.children[0] = root;
                try self.splitChild(new_root, 0, root);
                self.root = new_root;
                root = new_root;
            }

            try self.insertNonFull(root, key, value);
            self.size += 1;
        }

        fn insertNonFull(self: *Self, node: *Node, key: K, value: V) !void {
            const pos = node.findPos(key);

            // Update existing key
            if (pos < node.count and compare(K, key, node.keys[pos]) == .eq) {
                node.values[pos] = value;
                self.size -= 1; // Compensate for increment in insert()
                return;
            }

            if (node.is_leaf) {
                node.insertAt(pos, key, value, null);
                return;
            }

            var child = node.children[pos] orelse return;
            if (child.isFull()) {
                try self.splitChild(node, pos, child);
                if (compare(K, key, node.keys[pos]) == .gt) {
                    child = node.children[pos + 1] orelse return;
                }
            }

            try self.insertNonFull(child, key, value);
        }

        fn splitChild(self: *Self, parent: *Node, pos: usize, child: *Node) !void {
            const mid = Node.MAX / 2;
            var new_node = try self.createNode(child.is_leaf);

            // Copy upper half to new node
            new_node.count = Node.MAX - mid - 1;
            for (0..new_node.count) |i| {
                new_node.keys[i] = child.keys[mid + 1 + i];
                new_node.values[i] = child.values[mid + 1 + i];
            }

            if (!child.is_leaf) {
                for (0..new_node.count + 1) |i| {
                    new_node.children[i] = child.children[mid + 1 + i];
                }
            }

            // Promote middle key to parent
            parent.insertAt(pos, child.keys[mid], child.values[mid], new_node);
            child.count = mid;
        }

        // ================================================================
        // Delete
        // ================================================================

        pub fn remove(self: *Self, key: K) bool {
            if (self.root == null) return false;

            const removed = self.removeFromNode(self.root.?, key);
            if (removed) {
                self.size -= 1;
                // If root is empty and has a child, promote child
                if (self.root) |root| {
                    if (root.count == 0 and !root.is_leaf) {
                        self.root = root.children[0];
                        self.allocator.destroy(root);
                    }
                }
            }
            return removed;
        }

        fn removeFromNode(self: *Self, node: *Node, key: K) bool {
            const pos = node.findPos(key);

            if (pos < node.count and compare(K, key, node.keys[pos]) == .eq) {
                if (node.is_leaf) {
                    node.removeAt(pos);
                    return true;
                }

                // Internal node: replace with predecessor
                if (node.children[pos]) |pred_child| {
                    const pred_key = pred_child.maxKey();
                    if (pred_child.search(pred_key)) |pred_val| {
                        node.keys[pos] = pred_key;
                        node.values[pos] = pred_val;
                        return self.removeFromNode(pred_child, pred_key);
                    }
                }
                return false;
            }

            if (node.is_leaf) return false;

            if (node.children[pos]) |child| {
                return self.removeFromNode(child, key);
            }
            return false;
        }

        // ================================================================
        // Iteration — In-order traversal
        // ================================================================

        pub fn forEach(self: *const Self, callback: *const fn (K, V) void) void {
            if (self.root) |root| {
                self.inOrder(root, callback);
            }
        }

        fn inOrder(self: *const Self, node: *const Node, callback: *const fn (K, V) void) void {
            for (0..node.count) |i| {
                if (!node.is_leaf) {
                    if (node.children[i]) |child| {
                        self.inOrder(child, callback);
                    }
                }
                callback(node.keys[i], node.values[i]);
            }
            if (!node.is_leaf) {
                if (node.children[node.count]) |child| {
                    self.inOrder(child, callback);
                }
            }
        }

        // ================================================================
        // Range Query
        // ================================================================

        pub fn range(self: *const Self, low: K, high: K, buffer: []K, val_buffer: []V) usize {
            if (self.root == null) return 0;
            var count: usize = 0;
            self.rangeHelper(self.root.?, low, high, buffer, val_buffer, &count);
            return count;
        }

        fn rangeHelper(
            self: *const Self,
            node: *const Node,
            low: K,
            high: K,
            buf: []K,
            vbuf: []V,
            count: *usize,
        ) void {
            for (0..node.count) |i| {
                if (!node.is_leaf) {
                    if (node.children[i]) |child| {
                        self.rangeHelper(child, low, high, buf, vbuf, count);
                    }
                }
                if (compare(K, node.keys[i], low) != .lt and
                    compare(K, node.keys[i], high) != .gt)
                {
                    if (count.* < buf.len) {
                        buf[count.*] = node.keys[i];
                        vbuf[count.*] = node.values[i];
                        count.* += 1;
                    }
                }
            }
            if (!node.is_leaf) {
                if (node.children[node.count]) |child| {
                    self.rangeHelper(child, low, high, buf, vbuf, count);
                }
            }
        }

        // ================================================================
        // Statistics
        // ================================================================

        pub fn len(self: *const Self) usize {
            return self.size;
        }

        pub fn heightVal(self: *const Self) usize {
            if (self.root) |root| return root.height();
            return 0;
        }

        pub fn min(self: *const Self) ?K {
            if (self.root) |root| return root.minKey();
            return null;
        }

        pub fn max(self: *const Self) ?K {
            if (self.root) |root| return root.maxKey();
            return null;
        }
    };
}

// ============================================================================
// Sorted Set — B-Tree based ordered set
// ============================================================================

pub fn SortedSet(comptime K: type) type {
    return struct {
        const Self = @This();
        tree: BTree(K, void),

        pub fn init(allocator: Allocator) Self {
            return Self{ .tree = BTree(K, void).init(allocator) };
        }

        pub fn deinit(self: *Self) void {
            self.tree.deinit();
        }

        pub fn add(self: *Self, key: K) !void {
            try self.tree.insert(key, {});
        }

        pub fn has(self: *const Self, key: K) bool {
            return self.tree.contains(key);
        }

        pub fn remove(self: *Self, key: K) bool {
            return self.tree.remove(key);
        }

        pub fn len(self: *const Self) usize {
            return self.tree.len();
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "btree insert and search" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(10, 100);
    try tree.insert(20, 200);
    try tree.insert(5, 50);
    try tree.insert(15, 150);
    try tree.insert(25, 250);

    try testing.expectEqual(@as(?u32, 100), tree.get(10));
    try testing.expectEqual(@as(?u32, 200), tree.get(20));
    try testing.expectEqual(@as(?u32, 50), tree.get(5));
    try testing.expectEqual(@as(?u32, 150), tree.get(15));
    try testing.expectEqual(@as(?u32, 250), tree.get(25));
    try testing.expectEqual(@as(?u32, null), tree.get(99));
}

test "btree contains" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(42, 0);
    try testing.expect(tree.contains(42));
    try testing.expect(!tree.contains(99));
}

test "btree update existing key" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(1, 10);
    try tree.insert(1, 20); // Update
    try testing.expectEqual(@as(?u32, 20), tree.get(1));
    try testing.expectEqual(@as(usize, 1), tree.len());
}

test "btree many inserts" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    for (0..100) |i| {
        try tree.insert(@intCast(i), @intCast(i * 10));
    }
    try testing.expectEqual(@as(usize, 100), tree.len());

    for (0..100) |i| {
        const val = tree.get(@intCast(i));
        try testing.expect(val != null);
        try testing.expectEqual(@as(u32, @intCast(i * 10)), val.?);
    }
}

test "btree remove" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(10, 100);
    try tree.insert(20, 200);
    try tree.insert(30, 300);

    try testing.expect(tree.remove(20));
    try testing.expectEqual(@as(?u32, null), tree.get(20));
    try testing.expectEqual(@as(usize, 2), tree.len());

    try testing.expect(!tree.remove(99)); // non-existent
}

test "btree min max" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(30, 0);
    try tree.insert(10, 0);
    try tree.insert(50, 0);
    try tree.insert(20, 0);
    try tree.insert(40, 0);

    try testing.expectEqual(@as(?u32, 10), tree.min());
    try testing.expectEqual(@as(?u32, 50), tree.max());
}

test "btree height" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try tree.insert(1, 0);
    try testing.expect(tree.heightVal() >= 1);

    for (2..50) |i| {
        try tree.insert(@intCast(i), 0);
    }
    try testing.expect(tree.heightVal() >= 2);
}

test "btree range query" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    for (0..20) |i| {
        try tree.insert(@intCast(i * 5), @intCast(i));
    }

    var keys: [10]u32 = undefined;
    var vals: [10]u32 = undefined;
    const count = tree.range(10, 30, &keys, &vals);
    try testing.expect(count > 0);
    try testing.expect(count <= 10);
}

test "sorted set" {
    var set = SortedSet(u32).init(testing.allocator);
    defer set.deinit();

    try set.add(10);
    try set.add(20);
    try set.add(30);

    try testing.expect(set.has(10));
    try testing.expect(set.has(20));
    try testing.expect(!set.has(99));
    try testing.expectEqual(@as(usize, 3), set.len());

    try testing.expect(set.remove(20));
    try testing.expect(!set.has(20));
    try testing.expectEqual(@as(usize, 2), set.len());
}

test "btree empty operations" {
    var tree = BTree(u32, u32).init(testing.allocator);
    defer tree.deinit();

    try testing.expectEqual(@as(?u32, null), tree.get(1));
    try testing.expect(!tree.contains(1));
    try testing.expect(!tree.remove(1));
    try testing.expectEqual(@as(?u32, null), tree.min());
    try testing.expectEqual(@as(?u32, null), tree.max());
    try testing.expectEqual(@as(usize, 0), tree.len());
    try testing.expectEqual(@as(usize, 0), tree.heightVal());
}
