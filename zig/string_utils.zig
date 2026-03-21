// ============================================================================
// AXAR Zig String Utilities — High-performance string processing
// From CompleteStack.md: "Zero-allocation string operations"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

// ============================================================================
// String View — Non-owning immutable view into a string
// ============================================================================

pub const StringView = struct {
    data: []const u8,

    pub fn init(s: []const u8) StringView {
        return .{ .data = s };
    }

    pub fn empty() StringView {
        return .{ .data = "" };
    }

    pub fn len(self: StringView) usize {
        return self.data.len;
    }

    pub fn isEmpty(self: StringView) bool {
        return self.data.len == 0;
    }

    pub fn charAt(self: StringView, idx: usize) ?u8 {
        if (idx >= self.data.len) return null;
        return self.data[idx];
    }

    pub fn startsWith(self: StringView, prefix: []const u8) bool {
        if (prefix.len > self.data.len) return false;
        return std.mem.eql(u8, self.data[0..prefix.len], prefix);
    }

    pub fn endsWith(self: StringView, suffix: []const u8) bool {
        if (suffix.len > self.data.len) return false;
        return std.mem.eql(u8, self.data[self.data.len - suffix.len ..], suffix);
    }

    pub fn contains(self: StringView, needle: []const u8) bool {
        return self.indexOf(needle) != null;
    }

    pub fn indexOf(self: StringView, needle: []const u8) ?usize {
        if (needle.len == 0) return 0;
        if (needle.len > self.data.len) return null;
        var i: usize = 0;
        while (i <= self.data.len - needle.len) : (i += 1) {
            if (std.mem.eql(u8, self.data[i .. i + needle.len], needle)) {
                return i;
            }
        }
        return null;
    }

    pub fn lastIndexOf(self: StringView, needle: []const u8) ?usize {
        if (needle.len == 0) return self.data.len;
        if (needle.len > self.data.len) return null;
        var i: usize = self.data.len - needle.len;
        while (true) {
            if (std.mem.eql(u8, self.data[i .. i + needle.len], needle)) {
                return i;
            }
            if (i == 0) break;
            i -= 1;
        }
        return null;
    }

    pub fn substr(self: StringView, start: usize, end_pos: usize) StringView {
        const s = @min(start, self.data.len);
        const e = @min(end_pos, self.data.len);
        return StringView.init(self.data[s..e]);
    }

    pub fn trim(self: StringView) StringView {
        return self.trimLeft().trimRight();
    }

    pub fn trimLeft(self: StringView) StringView {
        var start: usize = 0;
        while (start < self.data.len and isWhitespace(self.data[start])) {
            start += 1;
        }
        return StringView.init(self.data[start..]);
    }

    pub fn trimRight(self: StringView) StringView {
        var end: usize = self.data.len;
        while (end > 0 and isWhitespace(self.data[end - 1])) {
            end -= 1;
        }
        return StringView.init(self.data[0..end]);
    }

    pub fn eql(self: StringView, other: StringView) bool {
        return std.mem.eql(u8, self.data, other.data);
    }

    pub fn count(self: StringView, needle: []const u8) usize {
        if (needle.len == 0) return 0;
        var cnt: usize = 0;
        var i: usize = 0;
        while (i <= self.data.len - needle.len) : (i += 1) {
            if (std.mem.eql(u8, self.data[i .. i + needle.len], needle)) {
                cnt += 1;
                i += needle.len - 1;
            }
        }
        return cnt;
    }
};

fn isWhitespace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

// ============================================================================
// String Builder — Growable string buffer
// ============================================================================

pub const StringBuilder = struct {
    buffer: std.ArrayList(u8),
    allocator: Allocator,

    pub fn init(allocator: Allocator) StringBuilder {
        return .{
            .buffer = std.ArrayList(u8).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn initCapacity(allocator: Allocator, capacity: usize) !StringBuilder {
        var sb = StringBuilder{
            .buffer = std.ArrayList(u8).init(allocator),
            .allocator = allocator,
        };
        try sb.buffer.ensureTotalCapacity(capacity);
        return sb;
    }

    pub fn deinit(self: *StringBuilder) void {
        self.buffer.deinit();
    }

    pub fn append(self: *StringBuilder, str: []const u8) !void {
        try self.buffer.appendSlice(str);
    }

    pub fn appendChar(self: *StringBuilder, c: u8) !void {
        try self.buffer.append(c);
    }

    pub fn appendFmt(self: *StringBuilder, comptime fmt: []const u8, args: anytype) !void {
        var writer = self.buffer.writer();
        try std.fmt.format(writer, fmt, args);
    }

    pub fn appendRepeat(self: *StringBuilder, c: u8, count: usize) !void {
        for (0..count) |_| {
            try self.buffer.append(c);
        }
    }

    pub fn appendLine(self: *StringBuilder, str: []const u8) !void {
        try self.buffer.appendSlice(str);
        try self.buffer.append('\n');
    }

    pub fn clear(self: *StringBuilder) void {
        self.buffer.clearRetainingCapacity();
    }

    pub fn len(self: *const StringBuilder) usize {
        return self.buffer.items.len;
    }

    pub fn toSlice(self: *const StringBuilder) []const u8 {
        return self.buffer.items;
    }

    pub fn toOwnedSlice(self: *StringBuilder) ![]u8 {
        return self.buffer.toOwnedSlice();
    }

    pub fn capacity(self: *const StringBuilder) usize {
        return self.buffer.capacity;
    }
};

// ============================================================================
// String Metrics — Distance and similarity
// ============================================================================

pub const StringMetrics = struct {
    /// Levenshtein edit distance between two strings
    pub fn editDistance(allocator: Allocator, a: []const u8, b: []const u8) !usize {
        if (a.len == 0) return b.len;
        if (b.len == 0) return a.len;

        const rows = a.len + 1;
        const cols = b.len + 1;
        var matrix = try allocator.alloc(usize, rows * cols);
        defer allocator.free(matrix);

        // Initialize first column
        for (0..rows) |i| {
            matrix[i * cols] = i;
        }
        // Initialize first row
        for (0..cols) |j| {
            matrix[j] = j;
        }

        // Fill matrix
        for (1..rows) |i| {
            for (1..cols) |j| {
                const cost: usize = if (a[i - 1] == b[j - 1]) 0 else 1;
                const del = matrix[(i - 1) * cols + j] + 1;
                const ins = matrix[i * cols + (j - 1)] + 1;
                const sub = matrix[(i - 1) * cols + (j - 1)] + cost;
                matrix[i * cols + j] = @min(del, @min(ins, sub));
            }
        }

        return matrix[(rows - 1) * cols + (cols - 1)];
    }

    /// Jaccard similarity (0.0 to 1.0)
    pub fn jaccardSimilarity(a: []const u8, b: []const u8) f64 {
        if (a.len == 0 and b.len == 0) return 1.0;
        if (a.len == 0 or b.len == 0) return 0.0;

        var set_a = [_]bool{false} ** 256;
        var set_b = [_]bool{false} ** 256;
        var union_count: usize = 0;
        var intersect_count: usize = 0;

        for (a) |c| set_a[c] = true;
        for (b) |c| set_b[c] = true;

        for (0..256) |i| {
            if (set_a[i] or set_b[i]) {
                union_count += 1;
                if (set_a[i] and set_b[i]) intersect_count += 1;
            }
        }

        if (union_count == 0) return 0.0;
        return @as(f64, @floatFromInt(intersect_count)) / @as(f64, @floatFromInt(union_count));
    }

    /// Hamming distance (strings must be same length)
    pub fn hammingDistance(a: []const u8, b: []const u8) ?usize {
        if (a.len != b.len) return null;
        var dist: usize = 0;
        for (a, b) |ca, cb| {
            if (ca != cb) dist += 1;
        }
        return dist;
    }

    /// Common prefix length
    pub fn commonPrefixLen(a: []const u8, b: []const u8) usize {
        const max_len = @min(a.len, b.len);
        var i: usize = 0;
        while (i < max_len and a[i] == b[i]) : (i += 1) {}
        return i;
    }

    /// Common suffix length
    pub fn commonSuffixLen(a: []const u8, b: []const u8) usize {
        const max_len = @min(a.len, b.len);
        var i: usize = 0;
        while (i < max_len and a[a.len - 1 - i] == b[b.len - 1 - i]) : (i += 1) {}
        return i;
    }
};

// ============================================================================
// Case Conversion
// ============================================================================

pub const CaseConverter = struct {
    /// Convert to lowercase (ASCII only)
    pub fn toLower(allocator: Allocator, s: []const u8) ![]u8 {
        var result = try allocator.alloc(u8, s.len);
        for (s, 0..) |c, i| {
            result[i] = if (c >= 'A' and c <= 'Z') c + 32 else c;
        }
        return result;
    }

    /// Convert to uppercase (ASCII only)
    pub fn toUpper(allocator: Allocator, s: []const u8) ![]u8 {
        var result = try allocator.alloc(u8, s.len);
        for (s, 0..) |c, i| {
            result[i] = if (c >= 'a' and c <= 'z') c - 32 else c;
        }
        return result;
    }

    /// Convert snake_case to camelCase
    pub fn snakeToCamel(allocator: Allocator, s: []const u8) ![]u8 {
        var result = std.ArrayList(u8).init(allocator);
        defer result.deinit();

        var capitalize_next = false;
        for (s) |c| {
            if (c == '_') {
                capitalize_next = true;
            } else if (capitalize_next) {
                try result.append(if (c >= 'a' and c <= 'z') c - 32 else c);
                capitalize_next = false;
            } else {
                try result.append(c);
            }
        }

        return try result.toOwnedSlice();
    }

    /// Convert camelCase to snake_case
    pub fn camelToSnake(allocator: Allocator, s: []const u8) ![]u8 {
        var result = std.ArrayList(u8).init(allocator);
        defer result.deinit();

        for (s, 0..) |c, i| {
            if (c >= 'A' and c <= 'Z') {
                if (i > 0) try result.append('_');
                try result.append(c + 32);
            } else {
                try result.append(c);
            }
        }

        return try result.toOwnedSlice();
    }

    /// Check if string is all lowercase
    pub fn isLower(s: []const u8) bool {
        for (s) |c| {
            if (c >= 'A' and c <= 'Z') return false;
        }
        return true;
    }

    /// Check if string is all uppercase
    pub fn isUpper(s: []const u8) bool {
        for (s) |c| {
            if (c >= 'a' and c <= 'z') return false;
        }
        return true;
    }
};

// ============================================================================
// Hash Functions
// ============================================================================

pub const StringHash = struct {
    /// FNV-1a hash
    pub fn fnv1a(data: []const u8) u64 {
        var hash: u64 = 14695981039346656037;
        for (data) |byte| {
            hash ^= @as(u64, byte);
            hash *%= 1099511628211;
        }
        return hash;
    }

    /// DJB2 hash
    pub fn djb2(data: []const u8) u64 {
        var hash: u64 = 5381;
        for (data) |byte| {
            hash = ((hash << 5) +% hash) +% @as(u64, byte);
        }
        return hash;
    }

    /// Simple CRC32
    pub fn crc32(data: []const u8) u32 {
        var crc: u32 = 0xFFFFFFFF;
        for (data) |byte| {
            crc ^= @as(u32, byte);
            for (0..8) |_| {
                if (crc & 1 == 1) {
                    crc = (crc >> 1) ^ 0xEDB88320;
                } else {
                    crc >>= 1;
                }
            }
        }
        return crc ^ 0xFFFFFFFF;
    }
};

// ============================================================================
// Base64 Encoding/Decoding
// ============================================================================

pub const Base64 = struct {
    const CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    pub fn encode(allocator: Allocator, data: []const u8) ![]u8 {
        const out_len = ((data.len + 2) / 3) * 4;
        var result = try allocator.alloc(u8, out_len);
        var out_idx: usize = 0;
        var i: usize = 0;

        while (i < data.len) {
            const b0: u32 = data[i];
            const b1: u32 = if (i + 1 < data.len) data[i + 1] else 0;
            const b2: u32 = if (i + 2 < data.len) data[i + 2] else 0;
            const triple: u32 = (b0 << 16) | (b1 << 8) | b2;

            result[out_idx] = CHARS[@as(usize, @intCast((triple >> 18) & 0x3F))];
            result[out_idx + 1] = CHARS[@as(usize, @intCast((triple >> 12) & 0x3F))];
            result[out_idx + 2] = if (i + 1 < data.len)
                CHARS[@as(usize, @intCast((triple >> 6) & 0x3F))]
            else
                '=';
            result[out_idx + 3] = if (i + 2 < data.len)
                CHARS[@as(usize, @intCast(triple & 0x3F))]
            else
                '=';

            out_idx += 4;
            i += 3;
        }

        return result;
    }

    pub fn decodeChar(c: u8) u8 {
        if (c >= 'A' and c <= 'Z') return c - 'A';
        if (c >= 'a' and c <= 'z') return c - 'a' + 26;
        if (c >= '0' and c <= '9') return c - '0' + 52;
        if (c == '+') return 62;
        if (c == '/') return 63;
        return 0;
    }

    pub fn decode(allocator: Allocator, data: []const u8) ![]u8 {
        if (data.len == 0) return try allocator.alloc(u8, 0);

        var pad: usize = 0;
        if (data[data.len - 1] == '=') pad += 1;
        if (data.len > 1 and data[data.len - 2] == '=') pad += 1;

        const out_len = (data.len / 4) * 3 - pad;
        var result = try allocator.alloc(u8, out_len);
        var out_idx: usize = 0;
        var i: usize = 0;

        while (i + 3 < data.len) {
            const a: u32 = decodeChar(data[i]);
            const b: u32 = decodeChar(data[i + 1]);
            const c: u32 = decodeChar(data[i + 2]);
            const d: u32 = decodeChar(data[i + 3]);
            const triple: u32 = (a << 18) | (b << 12) | (c << 6) | d;

            if (out_idx < out_len) {
                result[out_idx] = @intCast((triple >> 16) & 0xFF);
                out_idx += 1;
            }
            if (out_idx < out_len) {
                result[out_idx] = @intCast((triple >> 8) & 0xFF);
                out_idx += 1;
            }
            if (out_idx < out_len) {
                result[out_idx] = @intCast(triple & 0xFF);
                out_idx += 1;
            }
            i += 4;
        }

        return result;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "string view basic" {
    const sv = StringView.init("Hello, World!");
    try testing.expectEqual(@as(usize, 13), sv.len());
    try testing.expect(!sv.isEmpty());
    try testing.expectEqual(@as(?u8, 'H'), sv.charAt(0));
    try testing.expectEqual(@as(?u8, null), sv.charAt(100));
}

test "string view starts/ends with" {
    const sv = StringView.init("Hello, World!");
    try testing.expect(sv.startsWith("Hello"));
    try testing.expect(sv.endsWith("World!"));
    try testing.expect(!sv.startsWith("World"));
}

test "string view indexOf" {
    const sv = StringView.init("Hello, World!");
    try testing.expectEqual(@as(?usize, 7), sv.indexOf("World"));
    try testing.expectEqual(@as(?usize, null), sv.indexOf("xyz"));
    try testing.expectEqual(@as(?usize, 0), sv.indexOf("Hello"));
}

test "string view lastIndexOf" {
    const sv = StringView.init("abcabc");
    try testing.expectEqual(@as(?usize, 3), sv.lastIndexOf("abc"));
}

test "string view trim" {
    const sv = StringView.init("  hello  ");
    const trimmed = sv.trim();
    try testing.expectEqualStrings("hello", trimmed.data);
}

test "string view count" {
    const sv = StringView.init("abcabcabc");
    try testing.expectEqual(@as(usize, 3), sv.count("abc"));
}

test "string view substr" {
    const sv = StringView.init("Hello, World!");
    const sub = sv.substr(7, 12);
    try testing.expectEqualStrings("World", sub.data);
}

test "string view contains" {
    const sv = StringView.init("foobar");
    try testing.expect(sv.contains("bar"));
    try testing.expect(!sv.contains("baz"));
}

test "string view empty" {
    const sv = StringView.empty();
    try testing.expect(sv.isEmpty());
    try testing.expectEqual(@as(usize, 0), sv.len());
}

test "string builder" {
    var sb = StringBuilder.init(testing.allocator);
    defer sb.deinit();

    try sb.append("Hello");
    try sb.appendChar(' ');
    try sb.append("World");
    try testing.expectEqualStrings("Hello World", sb.toSlice());
    try testing.expectEqual(@as(usize, 11), sb.len());
}

test "string builder clear" {
    var sb = StringBuilder.init(testing.allocator);
    defer sb.deinit();

    try sb.append("test");
    sb.clear();
    try testing.expectEqual(@as(usize, 0), sb.len());
}

test "string builder appendLine" {
    var sb = StringBuilder.init(testing.allocator);
    defer sb.deinit();
    try sb.appendLine("hello");
    try testing.expectEqualStrings("hello\n", sb.toSlice());
}

test "string builder appendRepeat" {
    var sb = StringBuilder.init(testing.allocator);
    defer sb.deinit();
    try sb.appendRepeat('=', 5);
    try testing.expectEqualStrings("=====", sb.toSlice());
}

test "edit distance" {
    const dist = try StringMetrics.editDistance(testing.allocator, "kitten", "sitting");
    try testing.expectEqual(@as(usize, 3), dist);

    const zero = try StringMetrics.editDistance(testing.allocator, "hello", "hello");
    try testing.expectEqual(@as(usize, 0), zero);

    const edge = try StringMetrics.editDistance(testing.allocator, "", "abc");
    try testing.expectEqual(@as(usize, 3), edge);
}

test "hamming distance" {
    try testing.expectEqual(@as(?usize, 3), StringMetrics.hammingDistance("karolin", "kathrin"));
    try testing.expectEqual(@as(?usize, null), StringMetrics.hammingDistance("ab", "abc"));
    try testing.expectEqual(@as(?usize, 0), StringMetrics.hammingDistance("hello", "hello"));
}

test "common prefix suffix" {
    try testing.expectEqual(@as(usize, 4), StringMetrics.commonPrefixLen("foobar", "foobaz"));
    try testing.expectEqual(@as(usize, 2), StringMetrics.commonSuffixLen("hello", "bello"));
}

test "case converter lower upper" {
    const lower = try CaseConverter.toLower(testing.allocator, "HELLO");
    defer testing.allocator.free(lower);
    try testing.expectEqualStrings("hello", lower);

    const upper = try CaseConverter.toUpper(testing.allocator, "hello");
    defer testing.allocator.free(upper);
    try testing.expectEqualStrings("HELLO", upper);
}

test "case converter snake to camel" {
    const camel = try CaseConverter.snakeToCamel(testing.allocator, "hello_world_test");
    defer testing.allocator.free(camel);
    try testing.expectEqualStrings("helloWorldTest", camel);
}

test "case converter camel to snake" {
    const snake = try CaseConverter.camelToSnake(testing.allocator, "helloWorldTest");
    defer testing.allocator.free(snake);
    try testing.expectEqualStrings("hello_world_test", snake);
}

test "case checker" {
    try testing.expect(CaseConverter.isLower("hello"));
    try testing.expect(!CaseConverter.isLower("Hello"));
    try testing.expect(CaseConverter.isUpper("HELLO"));
    try testing.expect(!CaseConverter.isUpper("Hello"));
}

test "hash functions" {
    const h1 = StringHash.fnv1a("hello");
    const h2 = StringHash.fnv1a("world");
    try testing.expect(h1 != h2);
    try testing.expect(h1 == StringHash.fnv1a("hello")); // Deterministic

    const d1 = StringHash.djb2("hello");
    const d2 = StringHash.djb2("world");
    try testing.expect(d1 != d2);

    const c1 = StringHash.crc32("hello");
    const c2 = StringHash.crc32("world");
    try testing.expect(c1 != c2);
}

test "base64 encode" {
    const encoded = try Base64.encode(testing.allocator, "Hello");
    defer testing.allocator.free(encoded);
    try testing.expectEqualStrings("SGVsbG8=", encoded);
}

test "base64 decode" {
    const decoded = try Base64.decode(testing.allocator, "SGVsbG8=");
    defer testing.allocator.free(decoded);
    try testing.expectEqualStrings("Hello", decoded);
}

test "base64 roundtrip" {
    const original = "AXAR Engine v1.0 - the character of your code";
    const encoded = try Base64.encode(testing.allocator, original);
    defer testing.allocator.free(encoded);
    const decoded = try Base64.decode(testing.allocator, encoded);
    defer testing.allocator.free(decoded);
    try testing.expectEqualStrings(original, decoded);
}
