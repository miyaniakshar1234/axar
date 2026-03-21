// ============================================================================
// AXAR Zig Matrix — Dense matrix operations for numerical computation
// From PRD.md: "Numerical processing for scanner analysis pipelines"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Dense Matrix
// ============================================================================

pub fn Matrix(comptime T: type) type {
    return struct {
        const Self = @This();

        data: []T,
        rows: usize,
        cols: usize,
        allocator: std.mem.Allocator,

        pub fn init(allocator: std.mem.Allocator, rows: usize, cols: usize) !Self {
            const data = try allocator.alloc(T, rows * cols);
            @memset(data, 0);
            return Self{
                .data = data,
                .rows = rows,
                .cols = cols,
                .allocator = allocator,
            };
        }

        pub fn deinit(self: *Self) void {
            self.allocator.free(self.data);
        }

        pub fn get(self: *const Self, row: usize, col: usize) T {
            return self.data[row * self.cols + col];
        }

        pub fn set(self: *Self, row: usize, col: usize, value: T) void {
            self.data[row * self.cols + col] = value;
        }

        pub fn fill(self: *Self, value: T) void {
            @memset(self.data, value);
        }

        pub fn identity(allocator: std.mem.Allocator, n: usize) !Self {
            var m = try Self.init(allocator, n, n);
            var i: usize = 0;
            while (i < n) : (i += 1) {
                m.set(i, i, 1);
            }
            return m;
        }

        pub fn add(self: *const Self, other: *const Self, out: *Self) void {
            for (self.data, other.data, out.data) |a, b, *o| {
                o.* = a + b;
            }
        }

        pub fn sub(self: *const Self, other: *const Self, out: *Self) void {
            for (self.data, other.data, out.data) |a, b, *o| {
                o.* = a - b;
            }
        }

        pub fn scalarMul(self: *const Self, scalar: T, out: *Self) void {
            for (self.data, out.data) |a, *o| {
                o.* = a * scalar;
            }
        }

        pub fn multiply(self: *const Self, other: *const Self, out: *Self) void {
            var i: usize = 0;
            while (i < self.rows) : (i += 1) {
                var j: usize = 0;
                while (j < other.cols) : (j += 1) {
                    var sum: T = 0;
                    var k: usize = 0;
                    while (k < self.cols) : (k += 1) {
                        sum += self.get(i, k) * other.get(k, j);
                    }
                    out.set(i, j, sum);
                }
            }
        }

        pub fn transpose(self: *const Self, out: *Self) void {
            var i: usize = 0;
            while (i < self.rows) : (i += 1) {
                var j: usize = 0;
                while (j < self.cols) : (j += 1) {
                    out.set(j, i, self.get(i, j));
                }
            }
        }

        pub fn trace(self: *const Self) T {
            var sum: T = 0;
            const n = @min(self.rows, self.cols);
            var i: usize = 0;
            while (i < n) : (i += 1) {
                sum += self.get(i, i);
            }
            return sum;
        }

        pub fn sum(self: *const Self) T {
            var total: T = 0;
            for (self.data) |v| total += v;
            return total;
        }

        pub fn max(self: *const Self) T {
            var m = self.data[0];
            for (self.data[1..]) |v| {
                if (v > m) m = v;
            }
            return m;
        }

        pub fn min(self: *const Self) T {
            var m = self.data[0];
            for (self.data[1..]) |v| {
                if (v < m) m = v;
            }
            return m;
        }

        pub fn equals(self: *const Self, other: *const Self) bool {
            if (self.rows != other.rows or self.cols != other.cols) return false;
            return std.mem.eql(T, self.data, other.data);
        }

        pub fn isSquare(self: *const Self) bool {
            return self.rows == self.cols;
        }

        pub fn elementCount(self: *const Self) usize {
            return self.rows * self.cols;
        }

        pub fn getRow(self: *const Self, row: usize, out: []T) void {
            const start = row * self.cols;
            @memcpy(out, self.data[start..start + self.cols]);
        }

        pub fn setRow(self: *Self, row: usize, values: []const T) void {
            const start = row * self.cols;
            @memcpy(self.data[start..start + self.cols], values);
        }

        pub fn dotProduct(a: []const T, b: []const T) T {
            var s: T = 0;
            for (a, b) |x, y| s += x * y;
            return s;
        }
    };
}

// ============================================================================
// Vector Operations
// ============================================================================

pub fn Vector(comptime T: type) type {
    return struct {
        const Self = @This();

        data: []T,
        len: usize,
        allocator: std.mem.Allocator,

        pub fn init(allocator: std.mem.Allocator, n: usize) !Self {
            const data = try allocator.alloc(T, n);
            @memset(data, 0);
            return Self{ .data = data, .len = n, .allocator = allocator };
        }

        pub fn deinit(self: *Self) void {
            self.allocator.free(self.data);
        }

        pub fn get(self: *const Self, i: usize) T { return self.data[i]; }
        pub fn set(self: *Self, i: usize, v: T) void { self.data[i] = v; }

        pub fn dot(self: *const Self, other: *const Self) T {
            var s: T = 0;
            for (self.data, other.data) |a, b| s += a * b;
            return s;
        }

        pub fn norm(self: *const Self) f64 {
            var s: f64 = 0;
            for (self.data) |v| {
                const fv: f64 = @floatFromInt(v);
                s += fv * fv;
            }
            return @sqrt(s);
        }

        pub fn add(self: *const Self, other: *const Self, out: *Self) void {
            for (self.data, other.data, out.data) |a, b, *o| o.* = a + b;
        }

        pub fn scale(self: *const Self, scalar: T, out: *Self) void {
            for (self.data, out.data) |a, *o| o.* = a * scalar;
        }

        pub fn sum(self: *const Self) T {
            var s: T = 0;
            for (self.data) |v| s += v;
            return s;
        }

        pub fn max(self: *const Self) T {
            var m = self.data[0];
            for (self.data[1..]) |v| { if (v > m) m = v; }
            return m;
        }

        pub fn min(self: *const Self) T {
            var m = self.data[0];
            for (self.data[1..]) |v| { if (v < m) m = v; }
            return m;
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "matrix init and set/get" {
    var m = try Matrix(i32).init(testing.allocator, 3, 3);
    defer m.deinit();
    m.set(0, 0, 1);
    m.set(1, 1, 2);
    m.set(2, 2, 3);
    try testing.expectEqual(@as(i32, 1), m.get(0, 0));
    try testing.expectEqual(@as(i32, 2), m.get(1, 1));
}

test "matrix identity" {
    var id = try Matrix(i32).identity(testing.allocator, 3);
    defer id.deinit();
    try testing.expectEqual(@as(i32, 1), id.get(0, 0));
    try testing.expectEqual(@as(i32, 0), id.get(0, 1));
    try testing.expectEqual(@as(i32, 3), id.trace());
}

test "matrix add" {
    var a = try Matrix(i32).init(testing.allocator, 2, 2);
    defer a.deinit();
    var b = try Matrix(i32).init(testing.allocator, 2, 2);
    defer b.deinit();
    var c = try Matrix(i32).init(testing.allocator, 2, 2);
    defer c.deinit();

    a.fill(1);
    b.fill(2);
    a.add(&b, &c);
    try testing.expectEqual(@as(i32, 3), c.get(0, 0));
}

test "matrix scalar mul" {
    var a = try Matrix(i32).init(testing.allocator, 2, 2);
    defer a.deinit();
    var b = try Matrix(i32).init(testing.allocator, 2, 2);
    defer b.deinit();

    a.fill(3);
    a.scalarMul(5, &b);
    try testing.expectEqual(@as(i32, 15), b.get(0, 0));
}

test "matrix multiply" {
    var a = try Matrix(i32).init(testing.allocator, 2, 2);
    defer a.deinit();
    a.set(0, 0, 1); a.set(0, 1, 2);
    a.set(1, 0, 3); a.set(1, 1, 4);

    var id = try Matrix(i32).identity(testing.allocator, 2);
    defer id.deinit();
    var c = try Matrix(i32).init(testing.allocator, 2, 2);
    defer c.deinit();

    a.multiply(&id, &c);
    try testing.expectEqual(@as(i32, 1), c.get(0, 0));
    try testing.expectEqual(@as(i32, 4), c.get(1, 1));
}

test "matrix transpose" {
    var a = try Matrix(i32).init(testing.allocator, 2, 3);
    defer a.deinit();
    a.set(0, 0, 1); a.set(0, 1, 2); a.set(0, 2, 3);
    a.set(1, 0, 4); a.set(1, 1, 5); a.set(1, 2, 6);

    var t = try Matrix(i32).init(testing.allocator, 3, 2);
    defer t.deinit();
    a.transpose(&t);
    try testing.expectEqual(@as(i32, 1), t.get(0, 0));
    try testing.expectEqual(@as(i32, 4), t.get(0, 1));
    try testing.expectEqual(@as(i32, 3), t.get(2, 0));
}

test "matrix sum/max/min" {
    var a = try Matrix(i32).init(testing.allocator, 2, 2);
    defer a.deinit();
    a.set(0, 0, 1); a.set(0, 1, 2);
    a.set(1, 0, 3); a.set(1, 1, 4);
    try testing.expectEqual(@as(i32, 10), a.sum());
    try testing.expectEqual(@as(i32, 4), a.max());
    try testing.expectEqual(@as(i32, 1), a.min());
}

test "vector dot product" {
    var a = try Vector(i32).init(testing.allocator, 3);
    defer a.deinit();
    var b = try Vector(i32).init(testing.allocator, 3);
    defer b.deinit();

    a.set(0, 1); a.set(1, 2); a.set(2, 3);
    b.set(0, 4); b.set(1, 5); b.set(2, 6);
    try testing.expectEqual(@as(i32, 32), a.dot(&b));
}

test "vector sum/max/min" {
    var v = try Vector(i32).init(testing.allocator, 4);
    defer v.deinit();
    v.set(0, 10); v.set(1, 20); v.set(2, 5); v.set(3, 15);
    try testing.expectEqual(@as(i32, 50), v.sum());
    try testing.expectEqual(@as(i32, 20), v.max());
    try testing.expectEqual(@as(i32, 5), v.min());
}

test "vector scale" {
    var a = try Vector(i32).init(testing.allocator, 2);
    defer a.deinit();
    var b = try Vector(i32).init(testing.allocator, 2);
    defer b.deinit();
    a.set(0, 3); a.set(1, 4);
    a.scale(2, &b);
    try testing.expectEqual(@as(i32, 6), b.get(0));
    try testing.expectEqual(@as(i32, 8), b.get(1));
}
