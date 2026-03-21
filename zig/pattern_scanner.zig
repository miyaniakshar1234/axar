// ============================================================================
// AXAR Zig Pattern Scanner — Pattern matching for code analysis
// From PRD.md: "Pattern matching for code scanning and analysis rules"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// Match Kind
// ============================================================================

pub const MatchKind = enum {
    literal,
    wildcard_single,  // ?
    wildcard_multi,   // *
    char_range,       // [a-z]
    digit,            // \d
    word_char,        // \w
    whitespace_char,  // \s
    any_char,         // .
    start_anchor,     // ^
    end_anchor,       // $
    alternation,      // |
    group_start,      // (
    group_end,        // )
    quantifier_star,  // *
    quantifier_plus,  // +
    quantifier_opt,   // ?
};

// ============================================================================
// Pattern Token
// ============================================================================

pub const PatternToken = struct {
    kind: MatchKind,
    char_val: u8,
    range_start: u8,
    range_end: u8,

    pub fn literal(c: u8) PatternToken {
        return PatternToken{
            .kind = .literal,
            .char_val = c,
            .range_start = 0,
            .range_end = 0,
        };
    }

    pub fn wildcard() PatternToken {
        return PatternToken{
            .kind = .any_char,
            .char_val = 0,
            .range_start = 0,
            .range_end = 0,
        };
    }

    pub fn charRange(start: u8, end: u8) PatternToken {
        return PatternToken{
            .kind = .char_range,
            .char_val = 0,
            .range_start = start,
            .range_end = end,
        };
    }

    pub fn matchesChar(self: *const PatternToken, c: u8) bool {
        return switch (self.kind) {
            .literal => self.char_val == c,
            .any_char, .wildcard_single => c != '\n',
            .wildcard_multi => true,
            .char_range => c >= self.range_start and c <= self.range_end,
            .digit => c >= '0' and c <= '9',
            .word_char => (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_',
            .whitespace_char => c == ' ' or c == '\t' or c == '\n' or c == '\r',
            else => false,
        };
    }
};

// ============================================================================
// Pattern Matcher
// ============================================================================

pub const ScanPattern = struct {
    pattern: []const u8,
    case_sensitive: bool,
    total_matches: u64,
    total_attempts: u64,

    pub fn init(pattern: []const u8, case_sensitive: bool) ScanPattern {
        return ScanPattern{
            .pattern = pattern,
            .case_sensitive = case_sensitive,
            .total_matches = 0,
            .total_attempts = 0,
        };
    }

    fn lower(c: u8) u8 {
        if (c >= 'A' and c <= 'Z') return c + 32;
        return c;
    }

    fn eq(self: *const ScanPattern, a: u8, b: u8) bool {
        if (!self.case_sensitive) return lower(a) == lower(b);
        return a == b;
    }

    fn matchAt(self: *const ScanPattern, pat: []const u8, text: []const u8) bool {
        if (pat.len == 0) return true;

        if (pat.len == 1 and pat[0] == '$') {
            return text.len == 0;
        }

        if (pat.len >= 2 and pat[1] == '*') {
            return self.matchRepeat(pat[0], pat[2..], text, 0);
        }

        if (pat.len >= 2 and pat[1] == '+') {
            return self.matchRepeat(pat[0], pat[2..], text, 1);
        }

        if (pat.len >= 2 and pat[1] == '?') {
            // Zero occurrences
            if (self.matchAt(pat[2..], text)) return true;
            // One occurrence
            if (text.len > 0 and (pat[0] == '.' or self.eq(pat[0], text[0]))) {
                return self.matchAt(pat[2..], text[1..]);
            }
            return false;
        }

        if (pat[0] == '.' and text.len > 0) {
            return self.matchAt(pat[1..], text[1..]);
        }

        if (text.len > 0 and self.eq(pat[0], text[0])) {
            return self.matchAt(pat[1..], text[1..]);
        }

        return false;
    }

    fn matchRepeat(self: *const ScanPattern, c: u8, rest: []const u8, text: []const u8, min_count: usize) bool {
        var t = text;
        var count: usize = 0;

        while (true) {
            if (count >= min_count and self.matchAt(rest, t)) return true;
            if (t.len == 0) break;
            if (c != '.' and !self.eq(c, t[0])) break;
            t = t[1..];
            count += 1;
        }
        return count >= min_count and self.matchAt(rest, t);
    }

    pub fn scan(self: *ScanPattern, text: []const u8) bool {
        self.total_attempts += 1;

        if (self.pattern.len > 0 and self.pattern[0] == '^') {
            const found = self.matchAt(self.pattern[1..], text);
            if (found) self.total_matches += 1;
            return found;
        }

        var i: usize = 0;
        while (i <= text.len) : (i += 1) {
            if (self.matchAt(self.pattern, text[i..])) {
                self.total_matches += 1;
                return true;
            }
        }
        return false;
    }

    pub fn scanAll(self: *ScanPattern, text: []const u8) usize {
        var count: usize = 0;
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            if (self.matchAt(self.pattern, text[i..])) {
                count += 1;
            }
        }
        self.total_matches += count;
        return count;
    }

    pub fn stats(self: *const ScanPattern) struct { matches: u64, attempts: u64 } {
        return .{ .matches = self.total_matches, .attempts = self.total_attempts };
    }
};

// ============================================================================
// Glob Scanner (file path matching)
// ============================================================================

pub const GlobScanner = struct {
    pattern: []const u8,

    pub fn init(pattern: []const u8) GlobScanner {
        return GlobScanner{ .pattern = pattern };
    }

    pub fn scan(self: *const GlobScanner, text: []const u8) bool {
        return doGlob(self.pattern, text);
    }

    fn doGlob(pat: []const u8, text: []const u8) bool {
        var pi: usize = 0;
        var ti: usize = 0;
        var star_pi: ?usize = null;
        var star_ti: usize = 0;

        while (ti < text.len) {
            if (pi < pat.len and (pat[pi] == text[ti] or pat[pi] == '?')) {
                pi += 1;
                ti += 1;
            } else if (pi < pat.len and pat[pi] == '*') {
                star_pi = pi;
                star_ti = ti;
                pi += 1;
            } else if (star_pi) |sp| {
                pi = sp + 1;
                star_ti += 1;
                ti = star_ti;
            } else {
                return false;
            }
        }

        while (pi < pat.len and pat[pi] == '*') pi += 1;
        return pi == pat.len;
    }
};

// ============================================================================
// ASCII CharBitmap — 256-bit set for ASCII chars
// ============================================================================

pub const CharBitmap = struct {
    words: [4]u64,

    pub fn empty() CharBitmap {
        return CharBitmap{ .words = [_]u64{0} ** 4 };
    }

    pub fn set(self: *CharBitmap, c: u8) void {
        const idx = c / 64;
        const bit: u6 = @intCast(c % 64);
        self.words[idx] |= @as(u64, 1) << bit;
    }

    pub fn isSet(self: *const CharBitmap, c: u8) bool {
        const idx = c / 64;
        const bit: u6 = @intCast(c % 64);
        return (self.words[idx] & (@as(u64, 1) << bit)) != 0;
    }

    pub fn setRange(self: *CharBitmap, from: u8, to: u8) void {
        var c = from;
        while (c <= to) : (c += 1) {
            self.set(c);
            if (c == 255) break;
        }
    }

    pub fn setDigits(self: *CharBitmap) void { self.setRange('0', '9'); }
    pub fn setLowers(self: *CharBitmap) void { self.setRange('a', 'z'); }
    pub fn setUppers(self: *CharBitmap) void { self.setRange('A', 'Z'); }
    pub fn setLetters(self: *CharBitmap) void { self.setLowers(); self.setUppers(); }
    pub fn setAlphaNum(self: *CharBitmap) void { self.setLetters(); self.setDigits(); }
    pub fn setWordChars(self: *CharBitmap) void { self.setAlphaNum(); self.set('_'); }

    pub fn popCount(self: *const CharBitmap) usize {
        var n: usize = 0;
        for (self.words) |w| n += @popCount(w);
        return n;
    }

    pub fn bitwiseOr(self: *const CharBitmap, other: *const CharBitmap) CharBitmap {
        var result = CharBitmap.empty();
        for (&result.words, self.words, other.words) |*r, a, b| r.* = a | b;
        return result;
    }

    pub fn bitwiseAnd(self: *const CharBitmap, other: *const CharBitmap) CharBitmap {
        var result = CharBitmap.empty();
        for (&result.words, self.words, other.words) |*r, a, b| r.* = a & b;
        return result;
    }
};

// ============================================================================
// Tests
// ============================================================================

test "scan literal" {
    var m = ScanPattern.init("hello", true);
    try testing.expect(m.scan("hello world"));
    try testing.expect(m.scan("say hello"));
    try testing.expect(!m.scan("goodbye"));
}

test "scan dot" {
    var m = ScanPattern.init("h.llo", true);
    try testing.expect(m.scan("hello"));
    try testing.expect(m.scan("hallo"));
    try testing.expect(!m.scan("hllo"));
}

test "scan star" {
    var m = ScanPattern.init("ab*c", true);
    try testing.expect(m.scan("ac"));
    try testing.expect(m.scan("abc"));
    try testing.expect(m.scan("abbc"));
}

test "scan plus" {
    var m = ScanPattern.init("ab+c", true);
    try testing.expect(!m.scan("ac"));
    try testing.expect(m.scan("abc"));
    try testing.expect(m.scan("abbc"));
}

test "scan question" {
    var m = ScanPattern.init("colou?r", true);
    try testing.expect(m.scan("color"));
    try testing.expect(m.scan("colour"));
}

test "scan anchor start" {
    var m = ScanPattern.init("^hello", true);
    try testing.expect(m.scan("hello world"));
    try testing.expect(!m.scan("say hello"));
}

test "scan anchor end" {
    var m = ScanPattern.init("world$", true);
    try testing.expect(m.scan("hello world"));
    try testing.expect(!m.scan("world!"));
}

test "scan case insensitive" {
    var m = ScanPattern.init("hello", false);
    try testing.expect(m.scan("Hello"));
    try testing.expect(m.scan("HELLO"));
}

test "scan all" {
    var m = ScanPattern.init("ab", true);
    const n = m.scanAll("ababab");
    try testing.expectEqual(@as(usize, 3), n);
}

test "glob exact" {
    const g = GlobScanner.init("hello.txt");
    try testing.expect(g.scan("hello.txt"));
    try testing.expect(!g.scan("hello.rs"));
}

test "glob star" {
    const g = GlobScanner.init("*.txt");
    try testing.expect(g.scan("hello.txt"));
    try testing.expect(!g.scan("hello.rs"));
}

test "glob question" {
    const g = GlobScanner.init("h?llo");
    try testing.expect(g.scan("hello"));
    try testing.expect(g.scan("hallo"));
    try testing.expect(!g.scan("hllo"));
}

test "char bitmap digits" {
    var bm = CharBitmap.empty();
    bm.setDigits();
    try testing.expect(bm.isSet('0'));
    try testing.expect(bm.isSet('9'));
    try testing.expect(!bm.isSet('a'));
    try testing.expectEqual(@as(usize, 10), bm.popCount());
}

test "char bitmap word" {
    var bm = CharBitmap.empty();
    bm.setWordChars();
    try testing.expect(bm.isSet('a'));
    try testing.expect(bm.isSet('Z'));
    try testing.expect(bm.isSet('_'));
    try testing.expect(!bm.isSet(' '));
}

test "char bitmap or" {
    var a = CharBitmap.empty();
    a.setDigits();
    var b = CharBitmap.empty();
    b.setLowers();
    const c = a.bitwiseOr(&b);
    try testing.expect(c.isSet('5'));
    try testing.expect(c.isSet('a'));
}

test "pattern token literal" {
    const tok = PatternToken.literal('a');
    try testing.expect(tok.matchesChar('a'));
    try testing.expect(!tok.matchesChar('b'));
}

test "pattern token range" {
    const tok = PatternToken.charRange('a', 'z');
    try testing.expect(tok.matchesChar('m'));
    try testing.expect(!tok.matchesChar('A'));
}

test "scan stats" {
    var m = ScanPattern.init("x", true);
    _ = m.scan("xyz");
    _ = m.scan("abc");
    const s = m.stats();
    try testing.expectEqual(@as(u64, 2), s.attempts);
    try testing.expectEqual(@as(u64, 1), s.matches);
}
