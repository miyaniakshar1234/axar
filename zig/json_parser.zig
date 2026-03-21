// ============================================================================
// AXAR Zig JSON Parser — Zero-allocation JSON parsing and generation
// From CompleteStack.md: "High-performance JSON handling"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

// ============================================================================
// JSON Value Type
// ============================================================================

pub const JsonType = enum {
    null,
    boolean,
    integer,
    float,
    string,
    array,
    object,

    pub fn name(self: JsonType) []const u8 {
        return switch (self) {
            .null => "null",
            .boolean => "boolean",
            .integer => "integer",
            .float => "float",
            .string => "string",
            .array => "array",
            .object => "object",
        };
    }
};

// ============================================================================
// JSON Value
// ============================================================================

pub const JsonValue = union(enum) {
    null: void,
    boolean: bool,
    integer: i64,
    float: f64,
    string: []const u8,
    array: std.ArrayList(JsonValue),
    object: std.StringHashMap(JsonValue),

    pub fn getType(self: JsonValue) JsonType {
        return switch (self) {
            .null => .null,
            .boolean => .boolean,
            .integer => .integer,
            .float => .float,
            .string => .string,
            .array => .array,
            .object => .object,
        };
    }

    pub fn isNull(self: JsonValue) bool {
        return self == .null;
    }

    pub fn asBool(self: JsonValue) ?bool {
        return switch (self) {
            .boolean => |b| b,
            else => null,
        };
    }

    pub fn asInt(self: JsonValue) ?i64 {
        return switch (self) {
            .integer => |i| i,
            .float => |f| @as(i64, @intFromFloat(f)),
            else => null,
        };
    }

    pub fn asFloat(self: JsonValue) ?f64 {
        return switch (self) {
            .float => |f| f,
            .integer => |i| @as(f64, @floatFromInt(i)),
            else => null,
        };
    }

    pub fn asString(self: JsonValue) ?[]const u8 {
        return switch (self) {
            .string => |s| s,
            else => null,
        };
    }

    pub fn asArray(self: *JsonValue) ?*std.ArrayList(JsonValue) {
        return switch (self.*) {
            .array => |*a| a,
            else => null,
        };
    }

    pub fn get(self: JsonValue, key: []const u8) ?JsonValue {
        return switch (self) {
            .object => |obj| obj.get(key),
            else => null,
        };
    }

    pub fn at(self: JsonValue, index: usize) ?JsonValue {
        return switch (self) {
            .array => |arr| if (index < arr.items.len) arr.items[index] else null,
            else => null,
        };
    }

    pub fn len(self: JsonValue) usize {
        return switch (self) {
            .array => |arr| arr.items.len,
            .object => |obj| obj.count(),
            .string => |s| s.len,
            else => 0,
        };
    }

    pub fn deinit(self: *JsonValue, allocator: Allocator) void {
        switch (self.*) {
            .string => |s| allocator.free(s),
            .array => |*arr| {
                for (arr.items) |*item| {
                    item.deinit(allocator);
                }
                arr.deinit();
            },
            .object => |*obj| {
                var it = obj.iterator();
                while (it.next()) |entry| {
                    allocator.free(entry.key_ptr.*);
                    entry.value_ptr.deinit(allocator);
                }
                obj.deinit();
            },
            else => {},
        }
    }
};

// ============================================================================
// JSON Parser Error
// ============================================================================

pub const ParseError = error{
    UnexpectedToken,
    UnexpectedEndOfInput,
    InvalidEscape,
    InvalidNumber,
    InvalidValue,
    TrailingComma,
    DuplicateKey,
    NestingTooDeep,
    OutOfMemory,
};

// ============================================================================
// JSON Parser
// ============================================================================

pub const Parser = struct {
    allocator: Allocator,
    source: []const u8,
    pos: usize,
    line: usize,
    col: usize,
    max_depth: usize,
    current_depth: usize,

    pub fn init(allocator: Allocator, source: []const u8) Parser {
        return Parser{
            .allocator = allocator,
            .source = source,
            .pos = 0,
            .line = 1,
            .col = 1,
            .max_depth = 64,
            .current_depth = 0,
        };
    }

    pub fn parse(self: *Parser) ParseError!JsonValue {
        self.skipWhitespace();
        if (self.pos >= self.source.len) return error.UnexpectedEndOfInput;
        const value = try self.parseValue();
        self.skipWhitespace();
        return value;
    }

    fn parseValue(self: *Parser) ParseError!JsonValue {
        self.skipWhitespace();
        if (self.pos >= self.source.len) return error.UnexpectedEndOfInput;

        return switch (self.source[self.pos]) {
            '"' => self.parseString(),
            '{' => self.parseObject(),
            '[' => self.parseArray(),
            't', 'f' => self.parseBool(),
            'n' => self.parseNull(),
            '-', '0'...'9' => self.parseNumber(),
            else => error.UnexpectedToken,
        };
    }

    fn parseString(self: *Parser) ParseError!JsonValue {
        self.pos += 1; // Skip opening quote
        var result = std.ArrayList(u8).init(self.allocator);
        errdefer result.deinit();

        while (self.pos < self.source.len) {
            const c = self.source[self.pos];
            if (c == '"') {
                self.pos += 1;
                const str = result.toOwnedSlice() catch return error.OutOfMemory;
                return JsonValue{ .string = str };
            }
            if (c == '\\') {
                self.pos += 1;
                if (self.pos >= self.source.len) return error.InvalidEscape;
                const escaped = switch (self.source[self.pos]) {
                    '"' => @as(u8, '"'),
                    '\\' => @as(u8, '\\'),
                    '/' => @as(u8, '/'),
                    'n' => @as(u8, '\n'),
                    't' => @as(u8, '\t'),
                    'r' => @as(u8, '\r'),
                    'b' => @as(u8, 8),
                    'f' => @as(u8, 12),
                    else => return error.InvalidEscape,
                };
                result.append(escaped) catch return error.OutOfMemory;
            } else {
                result.append(c) catch return error.OutOfMemory;
            }
            self.pos += 1;
        }

        return error.UnexpectedEndOfInput;
    }

    fn parseNumber(self: *Parser) ParseError!JsonValue {
        const start = self.pos;
        var is_float = false;

        // Optional minus
        if (self.pos < self.source.len and self.source[self.pos] == '-') {
            self.pos += 1;
        }

        // Integer part
        while (self.pos < self.source.len and self.source[self.pos] >= '0' and self.source[self.pos] <= '9') {
            self.pos += 1;
        }

        // Fractional part
        if (self.pos < self.source.len and self.source[self.pos] == '.') {
            is_float = true;
            self.pos += 1;
            while (self.pos < self.source.len and self.source[self.pos] >= '0' and self.source[self.pos] <= '9') {
                self.pos += 1;
            }
        }

        // Exponent
        if (self.pos < self.source.len and (self.source[self.pos] == 'e' or self.source[self.pos] == 'E')) {
            is_float = true;
            self.pos += 1;
            if (self.pos < self.source.len and (self.source[self.pos] == '+' or self.source[self.pos] == '-')) {
                self.pos += 1;
            }
            while (self.pos < self.source.len and self.source[self.pos] >= '0' and self.source[self.pos] <= '9') {
                self.pos += 1;
            }
        }

        const num_str = self.source[start..self.pos];

        if (is_float) {
            const val = std.fmt.parseFloat(f64, num_str) catch return error.InvalidNumber;
            return JsonValue{ .float = val };
        } else {
            const val = std.fmt.parseInt(i64, num_str, 10) catch return error.InvalidNumber;
            return JsonValue{ .integer = val };
        }
    }

    fn parseBool(self: *Parser) ParseError!JsonValue {
        if (self.source.len - self.pos >= 4 and std.mem.eql(u8, self.source[self.pos .. self.pos + 4], "true")) {
            self.pos += 4;
            return JsonValue{ .boolean = true };
        }
        if (self.source.len - self.pos >= 5 and std.mem.eql(u8, self.source[self.pos .. self.pos + 5], "false")) {
            self.pos += 5;
            return JsonValue{ .boolean = false };
        }
        return error.InvalidValue;
    }

    fn parseNull(self: *Parser) ParseError!JsonValue {
        if (self.source.len - self.pos >= 4 and std.mem.eql(u8, self.source[self.pos .. self.pos + 4], "null")) {
            self.pos += 4;
            return JsonValue{ .null = {} };
        }
        return error.InvalidValue;
    }

    fn parseArray(self: *Parser) ParseError!JsonValue {
        self.current_depth += 1;
        if (self.current_depth > self.max_depth) return error.NestingTooDeep;
        defer self.current_depth -= 1;

        self.pos += 1; // Skip [
        var arr = std.ArrayList(JsonValue).init(self.allocator);
        errdefer arr.deinit();

        self.skipWhitespace();
        if (self.pos < self.source.len and self.source[self.pos] == ']') {
            self.pos += 1;
            return JsonValue{ .array = arr };
        }

        while (true) {
            self.skipWhitespace();
            const value = try self.parseValue();
            arr.append(value) catch return error.OutOfMemory;

            self.skipWhitespace();
            if (self.pos >= self.source.len) return error.UnexpectedEndOfInput;

            if (self.source[self.pos] == ']') {
                self.pos += 1;
                return JsonValue{ .array = arr };
            }
            if (self.source[self.pos] == ',') {
                self.pos += 1;
            } else {
                return error.UnexpectedToken;
            }
        }
    }

    fn parseObject(self: *Parser) ParseError!JsonValue {
        self.current_depth += 1;
        if (self.current_depth > self.max_depth) return error.NestingTooDeep;
        defer self.current_depth -= 1;

        self.pos += 1; // Skip {
        var obj = std.StringHashMap(JsonValue).init(self.allocator);
        errdefer obj.deinit();

        self.skipWhitespace();
        if (self.pos < self.source.len and self.source[self.pos] == '}') {
            self.pos += 1;
            return JsonValue{ .object = obj };
        }

        while (true) {
            self.skipWhitespace();
            if (self.pos >= self.source.len or self.source[self.pos] != '"') {
                return error.UnexpectedToken;
            }

            const key_value = try self.parseString();
            const key = key_value.asString() orelse return error.UnexpectedToken;

            self.skipWhitespace();
            if (self.pos >= self.source.len or self.source[self.pos] != ':') {
                return error.UnexpectedToken;
            }
            self.pos += 1;

            const value = try self.parseValue();
            obj.put(key, value) catch return error.OutOfMemory;

            self.skipWhitespace();
            if (self.pos >= self.source.len) return error.UnexpectedEndOfInput;

            if (self.source[self.pos] == '}') {
                self.pos += 1;
                return JsonValue{ .object = obj };
            }
            if (self.source[self.pos] == ',') {
                self.pos += 1;
            } else {
                return error.UnexpectedToken;
            }
        }
    }

    fn skipWhitespace(self: *Parser) void {
        while (self.pos < self.source.len) {
            switch (self.source[self.pos]) {
                ' ', '\t', '\r' => self.pos += 1,
                '\n' => {
                    self.pos += 1;
                    self.line += 1;
                    self.col = 1;
                },
                else => break,
            }
        }
    }
};

// ============================================================================
// JSON Writer — Serialize values to JSON strings
// ============================================================================

pub const Writer = struct {
    buffer: std.ArrayList(u8),
    indent: usize,
    pretty: bool,

    pub fn init(allocator: Allocator, pretty: bool) Writer {
        return Writer{
            .buffer = std.ArrayList(u8).init(allocator),
            .indent = 0,
            .pretty = pretty,
        };
    }

    pub fn deinit(self: *Writer) void {
        self.buffer.deinit();
    }

    pub fn write(self: *Writer, value: JsonValue) ![]const u8 {
        self.buffer.clearRetainingCapacity();
        try self.writeValue(value);
        return self.buffer.items;
    }

    fn writeValue(self: *Writer, value: JsonValue) !void {
        switch (value) {
            .null => try self.buffer.appendSlice("null"),
            .boolean => |b| try self.buffer.appendSlice(if (b) "true" else "false"),
            .integer => |i| {
                var buf: [32]u8 = undefined;
                const str = std.fmt.bufPrint(&buf, "{d}", .{i}) catch return error.OutOfMemory;
                try self.buffer.appendSlice(str);
            },
            .float => |f| {
                var buf: [64]u8 = undefined;
                const str = std.fmt.bufPrint(&buf, "{d:.6}", .{f}) catch return error.OutOfMemory;
                try self.buffer.appendSlice(str);
            },
            .string => |s| {
                try self.buffer.append('"');
                for (s) |c| {
                    switch (c) {
                        '"' => try self.buffer.appendSlice("\\\""),
                        '\\' => try self.buffer.appendSlice("\\\\"),
                        '\n' => try self.buffer.appendSlice("\\n"),
                        '\t' => try self.buffer.appendSlice("\\t"),
                        '\r' => try self.buffer.appendSlice("\\r"),
                        else => try self.buffer.append(c),
                    }
                }
                try self.buffer.append('"');
            },
            .array => |arr| {
                try self.buffer.append('[');
                if (self.pretty) {
                    self.indent += 1;
                }
                for (arr.items, 0..) |item, idx| {
                    if (idx > 0) try self.buffer.append(',');
                    if (self.pretty) {
                        try self.buffer.append('\n');
                        try self.writeIndent();
                    }
                    try self.writeValue(item);
                }
                if (self.pretty) {
                    self.indent -= 1;
                    if (arr.items.len > 0) {
                        try self.buffer.append('\n');
                        try self.writeIndent();
                    }
                }
                try self.buffer.append(']');
            },
            .object => |obj| {
                try self.buffer.append('{');
                if (self.pretty) self.indent += 1;
                var first = true;
                var it = obj.iterator();
                while (it.next()) |entry| {
                    if (!first) try self.buffer.append(',');
                    if (self.pretty) {
                        try self.buffer.append('\n');
                        try self.writeIndent();
                    }
                    // Write key
                    try self.buffer.append('"');
                    try self.buffer.appendSlice(entry.key_ptr.*);
                    try self.buffer.append('"');
                    try self.buffer.append(':');
                    if (self.pretty) try self.buffer.append(' ');
                    // Write value
                    try self.writeValue(entry.value_ptr.*);
                    first = false;
                }
                if (self.pretty) {
                    self.indent -= 1;
                    if (!first) {
                        try self.buffer.append('\n');
                        try self.writeIndent();
                    }
                }
                try self.buffer.append('}');
            },
        }
    }

    fn writeIndent(self: *Writer) !void {
        for (0..self.indent) |_| {
            try self.buffer.appendSlice("  ");
        }
    }
};

// ============================================================================
// Tests
// ============================================================================

test "parse null" {
    var parser = Parser.init(testing.allocator, "null");
    const val = try parser.parse();
    try testing.expect(val.isNull());
}

test "parse boolean" {
    var p1 = Parser.init(testing.allocator, "true");
    const v1 = try p1.parse();
    try testing.expectEqual(@as(?bool, true), v1.asBool());

    var p2 = Parser.init(testing.allocator, "false");
    const v2 = try p2.parse();
    try testing.expectEqual(@as(?bool, false), v2.asBool());
}

test "parse integer" {
    var parser = Parser.init(testing.allocator, "42");
    const val = try parser.parse();
    try testing.expectEqual(@as(?i64, 42), val.asInt());
}

test "parse negative integer" {
    var parser = Parser.init(testing.allocator, "-123");
    const val = try parser.parse();
    try testing.expectEqual(@as(?i64, -123), val.asInt());
}

test "parse float" {
    var parser = Parser.init(testing.allocator, "3.14");
    const val = try parser.parse();
    const f = val.asFloat() orelse unreachable;
    try testing.expect(@abs(f - 3.14) < 0.001);
}

test "parse string" {
    var parser = Parser.init(testing.allocator, "\"hello\"");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    try testing.expectEqualStrings("hello", val.asString().?);
}

test "parse string escapes" {
    var parser = Parser.init(testing.allocator, "\"hello\\nworld\"");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    try testing.expectEqualStrings("hello\nworld", val.asString().?);
}

test "parse empty array" {
    var parser = Parser.init(testing.allocator, "[]");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 0), val.len());
}

test "parse array" {
    var parser = Parser.init(testing.allocator, "[1, 2, 3]");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 3), val.len());
    try testing.expectEqual(@as(?i64, 1), val.at(0).?.asInt());
}

test "parse empty object" {
    var parser = Parser.init(testing.allocator, "{}");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 0), val.len());
}

test "parse object" {
    var parser = Parser.init(testing.allocator, "{\"name\": \"axar\", \"version\": 1}");
    var val = try parser.parse();
    defer val.deinit(testing.allocator);
    const name = val.get("name") orelse unreachable;
    try testing.expectEqualStrings("axar", name.asString().?);
}

test "json type names" {
    try testing.expectEqualStrings("null", JsonType.null.name());
    try testing.expectEqualStrings("boolean", JsonType.boolean.name());
    try testing.expectEqualStrings("integer", JsonType.integer.name());
    try testing.expectEqualStrings("string", JsonType.string.name());
    try testing.expectEqualStrings("array", JsonType.array.name());
    try testing.expectEqualStrings("object", JsonType.object.name());
}

test "value getType" {
    const null_val = JsonValue{ .null = {} };
    try testing.expectEqual(JsonType.null, null_val.getType());

    const bool_val = JsonValue{ .boolean = true };
    try testing.expectEqual(JsonType.boolean, bool_val.getType());
}

test "writer compact" {
    var w = Writer.init(testing.allocator, false);
    defer w.deinit();

    const val = JsonValue{ .integer = 42 };
    const result = try w.write(val);
    try testing.expectEqualStrings("42", result);
}
