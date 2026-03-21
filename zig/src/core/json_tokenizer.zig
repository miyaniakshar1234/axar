// ============================================================================
// AXAR Zig JSON Tokenizer — Stream-based JSON lexer with validation
// From PRD.md: "Efficient JSON parsing for configuration and data exchange"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// JSON Token Types
// ============================================================================

pub const JsonTokenKind = enum {
    object_begin,    // {
    object_end,      // }
    array_begin,     // [
    array_end,       // ]
    string,          // "..."
    number_int,      // 123
    number_float,    // 1.23
    true_literal,    // true
    false_literal,   // false
    null_literal,    // null
    colon,           // :
    comma,           // ,
    eof,
    err,

    pub fn isValue(self: JsonTokenKind) bool {
        return self == .string or self == .number_int or self == .number_float
            or self == .true_literal or self == .false_literal or self == .null_literal;
    }

    pub fn isStructural(self: JsonTokenKind) bool {
        return self == .object_begin or self == .object_end
            or self == .array_begin or self == .array_end
            or self == .colon or self == .comma;
    }
};

// ============================================================================
// JSON Token
// ============================================================================

pub const JsonToken = struct {
    kind: JsonTokenKind,
    value: []const u8,
    line: u32,
    column: u32,
    offset: usize,
};

// ============================================================================
// JSON Tokenizer
// ============================================================================

pub const JsonTokenizer = struct {
    input: []const u8,
    pos: usize,
    line: u32,
    column: u32,
    tokens_emitted: u64,
    errors: u32,

    pub fn init(input: []const u8) JsonTokenizer {
        return JsonTokenizer{
            .input = input,
            .pos = 0,
            .line = 1,
            .column = 1,
            .tokens_emitted = 0,
            .errors = 0,
        };
    }

    pub fn next(self: *JsonTokenizer) JsonToken {
        self.skipWhitespace();

        if (self.pos >= self.input.len) {
            return self.makeToken(.eof, "");
        }

        const c = self.input[self.pos];
        const start_line = self.line;
        const start_col = self.column;
        const start_pos = self.pos;

        const tok = switch (c) {
            '{' => blk: { self.advance(); break :blk self.makeTokenAt(.object_begin, "{", start_line, start_col, start_pos); },
            '}' => blk: { self.advance(); break :blk self.makeTokenAt(.object_end, "}", start_line, start_col, start_pos); },
            '[' => blk: { self.advance(); break :blk self.makeTokenAt(.array_begin, "[", start_line, start_col, start_pos); },
            ']' => blk: { self.advance(); break :blk self.makeTokenAt(.array_end, "]", start_line, start_col, start_pos); },
            ':' => blk: { self.advance(); break :blk self.makeTokenAt(.colon, ":", start_line, start_col, start_pos); },
            ',' => blk: { self.advance(); break :blk self.makeTokenAt(.comma, ",", start_line, start_col, start_pos); },
            '"' => self.readString(),
            't' => self.readLiteral("true", .true_literal),
            'f' => self.readLiteral("false", .false_literal),
            'n' => self.readLiteral("null", .null_literal),
            '-', '0'...'9' => self.readNumber(),
            else => blk: {
                self.errors += 1;
                self.advance();
                break :blk self.makeTokenAt(.err, self.input[start_pos..self.pos], start_line, start_col, start_pos);
            },
        };

        self.tokens_emitted += 1;
        return tok;
    }

    fn readString(self: *JsonTokenizer) JsonToken {
        const start_line = self.line;
        const start_col = self.column;
        const start = self.pos;
        self.advance(); // skip opening "

        while (self.pos < self.input.len) {
            const c = self.input[self.pos];
            if (c == '\\') {
                self.advance(); // skip backslash
                if (self.pos < self.input.len) self.advance(); // skip escaped char
                continue;
            }
            if (c == '"') {
                self.advance(); // skip closing "
                return self.makeTokenAt(.string, self.input[start + 1 .. self.pos - 1], start_line, start_col, start);
            }
            self.advance();
        }

        self.errors += 1;
        return self.makeTokenAt(.err, self.input[start..self.pos], start_line, start_col, start);
    }

    fn readNumber(self: *JsonTokenizer) JsonToken {
        const start_line = self.line;
        const start_col = self.column;
        const start = self.pos;
        var is_float = false;

        if (self.pos < self.input.len and self.input[self.pos] == '-') self.advance();

        while (self.pos < self.input.len and self.input[self.pos] >= '0' and self.input[self.pos] <= '9') {
            self.advance();
        }

        if (self.pos < self.input.len and self.input[self.pos] == '.') {
            is_float = true;
            self.advance();
            while (self.pos < self.input.len and self.input[self.pos] >= '0' and self.input[self.pos] <= '9') {
                self.advance();
            }
        }

        // Exponent
        if (self.pos < self.input.len and (self.input[self.pos] == 'e' or self.input[self.pos] == 'E')) {
            is_float = true;
            self.advance();
            if (self.pos < self.input.len and (self.input[self.pos] == '+' or self.input[self.pos] == '-')) self.advance();
            while (self.pos < self.input.len and self.input[self.pos] >= '0' and self.input[self.pos] <= '9') {
                self.advance();
            }
        }

        const kind: JsonTokenKind = if (is_float) .number_float else .number_int;
        return self.makeTokenAt(kind, self.input[start..self.pos], start_line, start_col, start);
    }

    fn readLiteral(self: *JsonTokenizer, expected: []const u8, kind: JsonTokenKind) JsonToken {
        const start_line = self.line;
        const start_col = self.column;
        const start = self.pos;

        if (self.pos + expected.len <= self.input.len and
            std.mem.eql(u8, self.input[self.pos..self.pos + expected.len], expected))
        {
            var i: usize = 0;
            while (i < expected.len) : (i += 1) self.advance();
            return self.makeTokenAt(kind, expected, start_line, start_col, start);
        }

        self.errors += 1;
        self.advance();
        return self.makeTokenAt(.err, self.input[start..self.pos], start_line, start_col, start);
    }

    fn skipWhitespace(self: *JsonTokenizer) void {
        while (self.pos < self.input.len) {
            const c = self.input[self.pos];
            if (c == ' ' or c == '\t' or c == '\r') {
                self.advance();
            } else if (c == '\n') {
                self.pos += 1;
                self.line += 1;
                self.column = 1;
            } else {
                break;
            }
        }
    }

    fn advance(self: *JsonTokenizer) void {
        self.pos += 1;
        self.column += 1;
    }

    fn makeToken(self: *const JsonTokenizer, kind: JsonTokenKind, value: []const u8) JsonToken {
        return JsonToken{
            .kind = kind,
            .value = value,
            .line = self.line,
            .column = self.column,
            .offset = self.pos,
        };
    }

    fn makeTokenAt(self: *const JsonTokenizer, kind: JsonTokenKind, value: []const u8, line: u32, col: u32, offset: usize) JsonToken {
        _ = self;
        return JsonToken{
            .kind = kind,
            .value = value,
            .line = line,
            .column = col,
            .offset = offset,
        };
    }

    pub fn tokenize(self: *JsonTokenizer, out: []JsonToken) usize {
        var count: usize = 0;
        while (count < out.len) {
            const tok = self.next();
            out[count] = tok;
            count += 1;
            if (tok.kind == .eof or tok.kind == .err) break;
        }
        return count;
    }

    pub fn isValid(self: *JsonTokenizer) bool {
        self.pos = 0;
        self.line = 1;
        self.column = 1;
        self.errors = 0;

        var depth: i32 = 0;

        while (true) {
            const tok = self.next();
            if (tok.kind == .eof) break;
            if (tok.kind == .err) return false;

            if (tok.kind == .object_begin or tok.kind == .array_begin) depth += 1;
            if (tok.kind == .object_end or tok.kind == .array_end) {
                depth -= 1;
                if (depth < 0) return false;
            }
        }

        return depth == 0 and self.errors == 0;
    }
};

// ============================================================================
// Utility functions
// ============================================================================

pub fn countTokens(input: []const u8) usize {
    var tokenizer = JsonTokenizer.init(input);
    var count: usize = 0;
    while (true) {
        const tok = tokenizer.next();
        if (tok.kind == .eof) break;
        count += 1;
    }
    return count;
}

pub fn validateJson(input: []const u8) bool {
    var tokenizer = JsonTokenizer.init(input);
    return tokenizer.isValid();
}

// ============================================================================
// Tests
// ============================================================================

test "tokenize simple object" {
    const input = "{\"name\":\"test\"}";
    var tokenizer = JsonTokenizer.init(input);
    var tokens: [20]JsonToken = undefined;
    const n = tokenizer.tokenize(&tokens);
    try testing.expect(n >= 5);
    try testing.expectEqual(JsonTokenKind.object_begin, tokens[0].kind);
    try testing.expectEqual(JsonTokenKind.string, tokens[1].kind);
    try testing.expectEqualStrings("name", tokens[1].value);
}

test "tokenize numbers" {
    var t1 = JsonTokenizer.init("42");
    try testing.expectEqual(JsonTokenKind.number_int, t1.next().kind);

    var t2 = JsonTokenizer.init("3.14");
    try testing.expectEqual(JsonTokenKind.number_float, t2.next().kind);

    var t3 = JsonTokenizer.init("-100");
    const tok = t3.next();
    try testing.expectEqual(JsonTokenKind.number_int, tok.kind);
    try testing.expectEqualStrings("-100", tok.value);
}

test "tokenize literals" {
    var t1 = JsonTokenizer.init("true");
    try testing.expectEqual(JsonTokenKind.true_literal, t1.next().kind);

    var t2 = JsonTokenizer.init("false");
    try testing.expectEqual(JsonTokenKind.false_literal, t2.next().kind);

    var t3 = JsonTokenizer.init("null");
    try testing.expectEqual(JsonTokenKind.null_literal, t3.next().kind);
}

test "tokenize array" {
    const input = "[1, 2, 3]";
    var tokenizer = JsonTokenizer.init(input);
    var tokens: [20]JsonToken = undefined;
    const n = tokenizer.tokenize(&tokens);
    try testing.expect(n >= 7);
    try testing.expectEqual(JsonTokenKind.array_begin, tokens[0].kind);
    try testing.expectEqual(JsonTokenKind.number_int, tokens[1].kind);
}

test "validate json" {
    try testing.expect(validateJson("{\"a\":1}"));
    try testing.expect(validateJson("[1,2,3]"));
    try testing.expect(!validateJson("{"));
    try testing.expect(!validateJson("}"));
}

test "token count" {
    try testing.expectEqual(@as(usize, 5), countTokens("{\"a\":1}"));
}

test "string escapes" {
    const input = "\"hello\\nworld\"";
    var tokenizer = JsonTokenizer.init(input);
    const tok = tokenizer.next();
    try testing.expectEqual(JsonTokenKind.string, tok.kind);
}

test "nested json" {
    const input = "{\"a\":{\"b\":[1,true,null]}}";
    var tokenizer = JsonTokenizer.init(input);
    try testing.expect(tokenizer.isValid());
}

test "exponent number" {
    var t = JsonTokenizer.init("1.5e10");
    const tok = t.next();
    try testing.expectEqual(JsonTokenKind.number_float, tok.kind);
    try testing.expectEqualStrings("1.5e10", tok.value);
}

test "whitespace handling" {
    const input = "  { \n  \"key\" : \"value\" \n}  ";
    var tokenizer = JsonTokenizer.init(input);
    try testing.expect(tokenizer.isValid());
}
