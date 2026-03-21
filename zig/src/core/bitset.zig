// ============================================================================
// AXAR Zig Bitset — Compact set operations over unsigned integers
// From PRD.md: "Memory-efficient set operations for engine indexing"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Fixed Bitset
// ============================================================================

pub fn Bitset(comptime SIZE: usize) type {
    const WORD_BITS = 64;
    const WORD_COUNT = (SIZE + WORD_BITS - 1) / WORD_BITS;

    return struct {
        const Self = @This();

        words: [WORD_COUNT]u64,
        set_count: usize,

        pub fn init() Self {
            return Self{
                .words = [_]u64{0} ** WORD_COUNT,
                .set_count = 0,
            };
        }

        pub fn capacity() usize {
            return SIZE;
        }

        pub fn set(self: *Self, bit: usize) void {
            if (bit >= SIZE) return;
            const word = bit / WORD_BITS;
            const offset: u6 = @intCast(bit % WORD_BITS);
            if ((self.words[word] >> offset) & 1 == 0) {
                self.set_count += 1;
            }
            self.words[word] |= @as(u64, 1) << offset;
        }

        pub fn clear(self: *Self, bit: usize) void {
            if (bit >= SIZE) return;
            const word = bit / WORD_BITS;
            const offset: u6 = @intCast(bit % WORD_BITS);
            if ((self.words[word] >> offset) & 1 == 1) {
                self.set_count -= 1;
            }
            self.words[word] &= ~(@as(u64, 1) << offset);
        }

        pub fn get(self: *const Self, bit: usize) bool {
            if (bit >= SIZE) return false;
            const word = bit / WORD_BITS;
            const offset: u6 = @intCast(bit % WORD_BITS);
            return (self.words[word] >> offset) & 1 == 1;
        }

        pub fn toggle(self: *Self, bit: usize) void {
            if (bit >= SIZE) return;
            const word = bit / WORD_BITS;
            const offset: u6 = @intCast(bit % WORD_BITS);
            const was_set = (self.words[word] >> offset) & 1 == 1;
            self.words[word] ^= @as(u64, 1) << offset;
            if (was_set) {
                self.set_count -= 1;
            } else {
                self.set_count += 1;
            }
        }

        pub fn count(self: *const Self) usize {
            return self.set_count;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.set_count == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.set_count == SIZE;
        }

        pub fn clearAll(self: *Self) void {
            for (&self.words) |*w| {
                w.* = 0;
            }
            self.set_count = 0;
        }

        pub fn setAll(self: *Self) void {
            for (&self.words) |*w| {
                w.* = ~@as(u64, 0);
            }
            // Mask the last word
            const last_bits = SIZE % WORD_BITS;
            if (last_bits > 0) {
                const mask: u64 = (@as(u64, 1) << @intCast(last_bits)) - 1;
                self.words[WORD_COUNT - 1] = mask;
            }
            self.set_count = SIZE;
        }

        pub fn bitAnd(self: *const Self, other: *const Self) Self {
            var result = Self.init();
            for (self.words, 0..) |_, i| {
                result.words[i] = self.words[i] & other.words[i];
            }
            result.recount();
            return result;
        }

        pub fn bitOr(self: *const Self, other: *const Self) Self {
            var result = Self.init();
            for (self.words, 0..) |_, i| {
                result.words[i] = self.words[i] | other.words[i];
            }
            result.recount();
            return result;
        }

        pub fn bitXor(self: *const Self, other: *const Self) Self {
            var result = Self.init();
            for (self.words, 0..) |_, i| {
                result.words[i] = self.words[i] ^ other.words[i];
            }
            result.recount();
            return result;
        }

        pub fn bitNot(self: *const Self) Self {
            var result = Self.init();
            for (self.words, 0..) |_, i| {
                result.words[i] = ~self.words[i];
            }
            // Mask the last word
            const last_bits = SIZE % WORD_BITS;
            if (last_bits > 0) {
                const mask: u64 = (@as(u64, 1) << @intCast(last_bits)) - 1;
                result.words[WORD_COUNT - 1] &= mask;
            }
            result.recount();
            return result;
        }

        pub fn isSubsetOf(self: *const Self, other: *const Self) bool {
            for (self.words, 0..) |w, i| {
                if (w & ~other.words[i] != 0) return false;
            }
            return true;
        }

        pub fn intersects(self: *const Self, other: *const Self) bool {
            for (self.words, 0..) |w, i| {
                if (w & other.words[i] != 0) return true;
            }
            return false;
        }

        pub fn firstSet(self: *const Self) ?usize {
            for (self.words, 0..) |w, i| {
                if (w != 0) {
                    const bit = @ctz(w);
                    const pos = i * WORD_BITS + bit;
                    return if (pos < SIZE) pos else null;
                }
            }
            return null;
        }

        pub fn lastSet(self: *const Self) ?usize {
            var i: usize = WORD_COUNT;
            while (i > 0) {
                i -= 1;
                if (self.words[i] != 0) {
                    const bit = 63 - @clz(self.words[i]);
                    const pos = i * WORD_BITS + bit;
                    return if (pos < SIZE) pos else null;
                }
            }
            return null;
        }

        fn recount(self: *Self) void {
            self.set_count = 0;
            for (self.words) |w| {
                self.set_count += @popCount(w);
            }
        }

        pub fn density(self: *const Self) f64 {
            return @as(f64, @floatFromInt(self.set_count)) /
                @as(f64, @floatFromInt(SIZE));
        }
    };
}

// ============================================================================
// Tests
// ============================================================================

test "basic set/get/clear" {
    var bs = Bitset(128).init();
    bs.set(0);
    bs.set(42);
    bs.set(127);

    try testing.expect(bs.get(0));
    try testing.expect(bs.get(42));
    try testing.expect(bs.get(127));
    try testing.expect(!bs.get(1));
    try testing.expectEqual(@as(usize, 3), bs.count());

    bs.clear(42);
    try testing.expect(!bs.get(42));
    try testing.expectEqual(@as(usize, 2), bs.count());
}

test "toggle" {
    var bs = Bitset(64).init();
    bs.toggle(10);
    try testing.expect(bs.get(10));
    bs.toggle(10);
    try testing.expect(!bs.get(10));
}

test "set all / clear all" {
    var bs = Bitset(100).init();
    bs.setAll();
    try testing.expect(bs.isFull());
    try testing.expectEqual(@as(usize, 100), bs.count());

    bs.clearAll();
    try testing.expect(bs.isEmpty());
}

test "bitwise AND" {
    var a = Bitset(64).init();
    var b = Bitset(64).init();
    a.set(1); a.set(2); a.set(3);
    b.set(2); b.set(3); b.set(4);

    const result = a.bitAnd(&b);
    try testing.expect(!result.get(1));
    try testing.expect(result.get(2));
    try testing.expect(result.get(3));
    try testing.expect(!result.get(4));
}

test "bitwise OR" {
    var a = Bitset(64).init();
    var b = Bitset(64).init();
    a.set(1); a.set(2);
    b.set(3); b.set(4);

    const result = a.bitOr(&b);
    try testing.expectEqual(@as(usize, 4), result.count());
}

test "bitwise XOR" {
    var a = Bitset(64).init();
    var b = Bitset(64).init();
    a.set(1); a.set(2);
    b.set(2); b.set(3);

    const result = a.bitXor(&b);
    try testing.expect(result.get(1));
    try testing.expect(!result.get(2));
    try testing.expect(result.get(3));
}

test "bitwise NOT" {
    var bs = Bitset(8).init();
    bs.set(0); bs.set(2);
    const inv = bs.bitNot();
    try testing.expect(!inv.get(0));
    try testing.expect(inv.get(1));
    try testing.expect(!inv.get(2));
    try testing.expect(inv.get(3));
}

test "subset and intersects" {
    var a = Bitset(64).init();
    var b = Bitset(64).init();
    a.set(1); a.set(2);
    b.set(1); b.set(2); b.set(3);

    try testing.expect(a.isSubsetOf(&b));
    try testing.expect(!b.isSubsetOf(&a));
    try testing.expect(a.intersects(&b));
}

test "first and last set" {
    var bs = Bitset(128).init();
    bs.set(10); bs.set(50); bs.set(100);

    try testing.expectEqual(@as(?usize, 10), bs.firstSet());
    try testing.expectEqual(@as(?usize, 100), bs.lastSet());
}

test "density" {
    var bs = Bitset(100).init();
    try testing.expect(bs.density() < 0.01);
    bs.set(0); bs.set(1);
    try testing.expect(bs.density() > 0.01);
}

test "capacity" {
    try testing.expectEqual(@as(usize, 256), Bitset(256).capacity());
}

test "empty operations" {
    const bs = Bitset(64).init();
    try testing.expect(bs.isEmpty());
    try testing.expect(!bs.isFull());
    try testing.expect(bs.firstSet() == null);
    try testing.expect(bs.lastSet() == null);
}
