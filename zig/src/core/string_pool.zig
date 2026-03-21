// ============================================================================
// AXAR Zig String Interning Pool — Compact string deduplication
// From PRD.md: "Memory-efficient string storage for scanner identifiers"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Interned String Handle
// ============================================================================

pub const StringHandle = struct {
    index: u32,
    hash: u64,

    pub fn isValid(self: StringHandle) bool {
        return self.index != std.math.maxInt(u32);
    }

    pub fn invalid() StringHandle {
        return StringHandle{ .index = std.math.maxInt(u32), .hash = 0 };
    }
};

// ============================================================================
// String Entry
// ============================================================================

const StringEntry = struct {
    data: []const u8,
    ref_count: u32,
    created_order: u32,
};

// ============================================================================
// String Pool
// ============================================================================

pub const StringPool = struct {
    entries: std.ArrayList(StringEntry),
    lookup: std.StringHashMap(u32), // string -> index
    allocator: std.mem.Allocator,
    total_bytes: usize,
    dedup_count: u64,
    intern_count: u64,
    lookup_count: u64,

    pub fn init(allocator: std.mem.Allocator) StringPool {
        return StringPool{
            .entries = std.ArrayList(StringEntry).init(allocator),
            .lookup = std.StringHashMap(u32).init(allocator),
            .allocator = allocator,
            .total_bytes = 0,
            .dedup_count = 0,
            .intern_count = 0,
            .lookup_count = 0,
        };
    }

    pub fn deinit(self: *StringPool) void {
        for (self.entries.items) |entry| {
            self.allocator.free(@constCast(entry.data));
        }
        self.entries.deinit();
        self.lookup.deinit();
    }

    pub fn intern(self: *StringPool, str: []const u8) !StringHandle {
        self.intern_count += 1;

        // Check if already interned
        if (self.lookup.get(str)) |idx| {
            self.entries.items[idx].ref_count += 1;
            self.dedup_count += 1;
            return StringHandle{
                .index = idx,
                .hash = std.hash.Wyhash.hash(0, str),
            };
        }

        // Copy and store
        const owned = try self.allocator.alloc(u8, str.len);
        @memcpy(owned, str);

        const idx: u32 = @intCast(self.entries.items.len);
        try self.entries.append(StringEntry{
            .data = owned,
            .ref_count = 1,
            .created_order = idx,
        });
        try self.lookup.put(owned, idx);
        self.total_bytes += str.len;

        return StringHandle{
            .index = idx,
            .hash = std.hash.Wyhash.hash(0, str),
        };
    }

    pub fn resolve(self: *const StringPool, handle: StringHandle) ?[]const u8 {
        if (!handle.isValid()) return null;
        if (handle.index >= self.entries.items.len) return null;
        return self.entries.items[handle.index].data;
    }

    pub fn find(self: *StringPool, str: []const u8) ?StringHandle {
        self.lookup_count += 1;
        if (self.lookup.get(str)) |idx| {
            return StringHandle{
                .index = idx,
                .hash = std.hash.Wyhash.hash(0, str),
            };
        }
        return null;
    }

    pub fn refCount(self: *const StringPool, handle: StringHandle) u32 {
        if (!handle.isValid() or handle.index >= self.entries.items.len) return 0;
        return self.entries.items[handle.index].ref_count;
    }

    pub fn count(self: *const StringPool) usize {
        return self.entries.items.len;
    }

    pub fn byteCount(self: *const StringPool) usize {
        return self.total_bytes;
    }

    pub fn dedupRate(self: *const StringPool) f64 {
        if (self.intern_count == 0) return 0;
        return @as(f64, @floatFromInt(self.dedup_count)) /
            @as(f64, @floatFromInt(self.intern_count));
    }
};

// ============================================================================
// Expression Parser — Simple arithmetic expression evaluator
// ============================================================================

pub const ExprError = error{
    InvalidToken,
    UnexpectedEnd,
    DivisionByZero,
    ParenMismatch,
    InvalidExpression,
};

pub const ExprValue = union(enum) {
    integer: i64,
    float: f64,

    pub fn toFloat(self: ExprValue) f64 {
        return switch (self) {
            .integer => |v| @as(f64, @floatFromInt(v)),
            .float => |v| v,
        };
    }

    pub fn toInt(self: ExprValue) i64 {
        return switch (self) {
            .integer => |v| v,
            .float => |v| @as(i64, @intFromFloat(v)),
        };
    }
};

pub const ExprToken = struct {
    kind: TokenKind,
    value: []const u8,
};

pub const TokenKind = enum {
    number,
    plus,
    minus,
    star,
    slash,
    percent,
    lparen,
    rparen,
    eof,
};

pub fn tokenizeExpr(input: []const u8, out: []ExprToken) usize {
    var count: usize = 0;
    var i: usize = 0;

    while (i < input.len and count < out.len - 1) {
        // Skip whitespace
        while (i < input.len and input[i] == ' ') : (i += 1) {}
        if (i >= input.len) break;

        const c = input[i];
        if (c >= '0' and c <= '9' or c == '.') {
            const start = i;
            while (i < input.len and (input[i] >= '0' and input[i] <= '9' or input[i] == '.')) : (i += 1) {}
            out[count] = ExprToken{ .kind = .number, .value = input[start..i] };
            count += 1;
        } else {
            const kind: TokenKind = switch (c) {
                '+' => .plus,
                '-' => .minus,
                '*' => .star,
                '/' => .slash,
                '%' => .percent,
                '(' => .lparen,
                ')' => .rparen,
                else => .eof,
            };
            out[count] = ExprToken{ .kind = kind, .value = input[i..i+1] };
            count += 1;
            i += 1;
        }
    }

    out[count] = ExprToken{ .kind = .eof, .value = "" };
    count += 1;
    return count;
}

pub fn evalSimple(input: []const u8) !f64 {
    var tokens: [64]ExprToken = undefined;
    const n = tokenizeExpr(input, &tokens);
    if (n <= 1) return ExprError.UnexpectedEnd;

    var pos: usize = 0;
    return parseAddSub(&tokens, &pos);
}

fn parseAddSub(tokens: []const ExprToken, pos: *usize) !f64 {
    var result = try parseMulDiv(tokens, pos);

    while (pos.* < tokens.len) {
        const tok = tokens[pos.*];
        if (tok.kind == .plus) {
            pos.* += 1;
            result += try parseMulDiv(tokens, pos);
        } else if (tok.kind == .minus) {
            pos.* += 1;
            result -= try parseMulDiv(tokens, pos);
        } else {
            break;
        }
    }
    return result;
}

fn parseMulDiv(tokens: []const ExprToken, pos: *usize) !f64 {
    var result = try parsePrimary(tokens, pos);

    while (pos.* < tokens.len) {
        const tok = tokens[pos.*];
        if (tok.kind == .star) {
            pos.* += 1;
            result *= try parsePrimary(tokens, pos);
        } else if (tok.kind == .slash) {
            pos.* += 1;
            const divisor = try parsePrimary(tokens, pos);
            if (divisor == 0) return ExprError.DivisionByZero;
            result /= divisor;
        } else if (tok.kind == .percent) {
            pos.* += 1;
            const divisor = try parsePrimary(tokens, pos);
            if (divisor == 0) return ExprError.DivisionByZero;
            result = @mod(result, divisor);
        } else {
            break;
        }
    }
    return result;
}

fn parsePrimary(tokens: []const ExprToken, pos: *usize) !f64 {
    if (pos.* >= tokens.len) return ExprError.UnexpectedEnd;

    const tok = tokens[pos.*];

    if (tok.kind == .number) {
        pos.* += 1;
        return std.fmt.parseFloat(f64, tok.value) catch ExprError.InvalidToken;
    }

    if (tok.kind == .minus) {
        pos.* += 1;
        return -(try parsePrimary(tokens, pos));
    }

    if (tok.kind == .lparen) {
        pos.* += 1;
        const result = try parseAddSub(tokens, pos);
        if (pos.* >= tokens.len or tokens[pos.*].kind != .rparen) {
            return ExprError.ParenMismatch;
        }
        pos.* += 1;
        return result;
    }

    return ExprError.InvalidExpression;
}

// ============================================================================
// Tests
// ============================================================================

test "string pool intern and resolve" {
    var pool = StringPool.init(testing.allocator);
    defer pool.deinit();

    const h1 = try pool.intern("hello");
    const h2 = try pool.intern("world");
    const h3 = try pool.intern("hello"); // duplicate

    try testing.expect(h1.index != h2.index);
    try testing.expect(h1.index == h3.index); // deduplicated

    try testing.expectEqualStrings("hello", pool.resolve(h1).?);
    try testing.expectEqualStrings("world", pool.resolve(h2).?);
}

test "string pool dedup" {
    var pool = StringPool.init(testing.allocator);
    defer pool.deinit();

    _ = try pool.intern("test");
    _ = try pool.intern("test");
    _ = try pool.intern("test");

    try testing.expectEqual(@as(usize, 1), pool.count());
    try testing.expectEqual(@as(u32, 3), pool.refCount((try pool.intern("test"))));
    try testing.expect(pool.dedupRate() > 0.5);
}

test "string pool find" {
    var pool = StringPool.init(testing.allocator);
    defer pool.deinit();

    _ = try pool.intern("exists");
    try testing.expect(pool.find("exists") != null);
    try testing.expect(pool.find("missing") == null);
}

test "string pool invalid handle" {
    const pool = StringPool.init(testing.allocator);
    const h = StringHandle.invalid();
    try testing.expect(!h.isValid());
    try testing.expect(pool.resolve(h) == null);
}

test "expression eval basic" {
    try testing.expect(try evalSimple("2 + 3") == 5.0);
    try testing.expect(try evalSimple("10 - 4") == 6.0);
    try testing.expect(try evalSimple("3 * 4") == 12.0);
    try testing.expect(try evalSimple("10 / 2") == 5.0);
}

test "expression eval precedence" {
    try testing.expect(try evalSimple("2 + 3 * 4") == 14.0);
    try testing.expect(try evalSimple("(2 + 3) * 4") == 20.0);
}

test "expression eval negation" {
    try testing.expect(try evalSimple("-5") == -5.0);
    try testing.expect(try evalSimple("10 + -3") == 7.0);
}

test "expression division by zero" {
    const result = evalSimple("5 / 0");
    try testing.expectError(ExprError.DivisionByZero, result);
}
