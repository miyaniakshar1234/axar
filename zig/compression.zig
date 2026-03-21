// ============================================================================
// AXAR Zig Compression Engine — LZ77-style and RLE compression
// From PRD.md: "Efficient data compression for storage and IPC"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const mem = std.mem;
const testing = std.testing;

// ============================================================================
// Compression Algorithm Selection
// ============================================================================

pub const Algorithm = enum {
    rle,
    lz_simple,
    delta,
    none,

    pub fn name(self: Algorithm) []const u8 {
        return switch (self) {
            .rle => "RLE",
            .lz_simple => "LZ-Simple",
            .delta => "Delta",
            .none => "None",
        };
    }
};

// ============================================================================
// Compression Result
// ============================================================================

pub const CompressionResult = struct {
    output: []const u8,
    original_size: usize,
    compressed_size: usize,
    algorithm: Algorithm,

    pub fn ratio(self: *const CompressionResult) f64 {
        if (self.original_size == 0) return 0;
        return @as(f64, @floatFromInt(self.compressed_size)) /
               @as(f64, @floatFromInt(self.original_size));
    }

    pub fn savings_pct(self: *const CompressionResult) f64 {
        return (1.0 - self.ratio()) * 100.0;
    }
};

// ============================================================================
// RLE — Run-Length Encoding
// ============================================================================

pub const RLE = struct {
    /// Encode data using RLE: runs of identical bytes become (count, byte)
    pub fn encode(input: []const u8, output: []u8) !usize {
        if (input.len == 0) return 0;

        var out_pos: usize = 0;
        var i: usize = 0;

        while (i < input.len) {
            const current = input[i];
            var run_len: usize = 1;

            // Count consecutive identical bytes
            while (i + run_len < input.len and input[i + run_len] == current and run_len < 255) {
                run_len += 1;
            }

            if (run_len >= 3 or current == 0xFF) {
                // Encode as RLE: marker(0xFF) + count + byte
                if (out_pos + 3 > output.len) return error.BufferOverflow;
                output[out_pos] = 0xFF;
                output[out_pos + 1] = @intCast(run_len);
                output[out_pos + 2] = current;
                out_pos += 3;
            } else {
                // Literal bytes
                for (0..run_len) |_| {
                    if (out_pos >= output.len) return error.BufferOverflow;
                    output[out_pos] = current;
                    out_pos += 1;
                }
            }
            i += run_len;
        }
        return out_pos;
    }

    /// Decode RLE-encoded data
    pub fn decode(input: []const u8, output: []u8) !usize {
        var out_pos: usize = 0;
        var i: usize = 0;

        while (i < input.len) {
            if (input[i] == 0xFF) {
                // RLE sequence
                if (i + 2 >= input.len) return error.InvalidData;
                const count: usize = input[i + 1];
                const byte = input[i + 2];
                if (out_pos + count > output.len) return error.BufferOverflow;
                for (0..count) |j| {
                    output[out_pos + j] = byte;
                }
                out_pos += count;
                i += 3;
            } else {
                // Literal byte
                if (out_pos >= output.len) return error.BufferOverflow;
                output[out_pos] = input[i];
                out_pos += 1;
                i += 1;
            }
        }
        return out_pos;
    }
};

// ============================================================================
// Delta — Delta encoding for sequential data
// ============================================================================

pub const Delta = struct {
    /// Encode data as deltas from previous byte
    pub fn encode(input: []const u8, output: []u8) !usize {
        if (input.len == 0) return 0;
        if (output.len < input.len) return error.BufferOverflow;

        output[0] = input[0]; // First byte stored raw
        for (1..input.len) |i| {
            output[i] = input[i] -% input[i - 1]; // Wrapping subtraction
        }
        return input.len;
    }

    /// Decode delta-encoded data
    pub fn decode(input: []const u8, output: []u8) !usize {
        if (input.len == 0) return 0;
        if (output.len < input.len) return error.BufferOverflow;

        output[0] = input[0]; // First byte
        for (1..input.len) |i| {
            output[i] = input[i] +% output[i - 1]; // Wrapping addition
        }
        return input.len;
    }
};

// ============================================================================
// LZ Simple — Simplified LZ77 with fixed-size sliding window
// ============================================================================

pub const LZSimple = struct {
    const WINDOW_SIZE: usize = 256;
    const MIN_MATCH: usize = 3;
    const MAX_MATCH: usize = 18;

    /// Find longest match in the window
    fn findMatch(data: []const u8, pos: usize) struct { offset: usize, length: usize } {
        var best_offset: usize = 0;
        var best_length: usize = 0;

        const window_start = if (pos > WINDOW_SIZE) pos - WINDOW_SIZE else 0;
        var search: usize = window_start;

        while (search < pos) : (search += 1) {
            var match_len: usize = 0;
            while (match_len < MAX_MATCH and
                   pos + match_len < data.len and
                   data[search + match_len] == data[pos + match_len])
            {
                match_len += 1;
            }
            if (match_len >= MIN_MATCH and match_len > best_length) {
                best_offset = pos - search;
                best_length = match_len;
            }
        }
        return .{ .offset = best_offset, .length = best_length };
    }

    /// Encode using simplified LZ77
    /// Format: 0x00 + literal OR 0x01 + offset(u8) + length(u8)
    pub fn encode(input: []const u8, output: []u8) !usize {
        if (input.len == 0) return 0;

        var i: usize = 0;
        var out_pos: usize = 0;

        while (i < input.len) {
            const m = findMatch(input, i);
            if (m.length >= MIN_MATCH) {
                // Back-reference
                if (out_pos + 3 > output.len) return error.BufferOverflow;
                output[out_pos] = 0x01; // Match marker
                output[out_pos + 1] = @intCast(m.offset);
                output[out_pos + 2] = @intCast(m.length);
                out_pos += 3;
                i += m.length;
            } else {
                // Literal
                if (out_pos + 2 > output.len) return error.BufferOverflow;
                output[out_pos] = 0x00; // Literal marker
                output[out_pos + 1] = input[i];
                out_pos += 2;
                i += 1;
            }
        }
        return out_pos;
    }

    /// Decode LZ-encoded data
    pub fn decode(input: []const u8, output: []u8) !usize {
        var i: usize = 0;
        var out_pos: usize = 0;

        while (i < input.len) {
            if (input[i] == 0x01) {
                // Back-reference
                if (i + 2 >= input.len) return error.InvalidData;
                const offset: usize = input[i + 1];
                const length: usize = input[i + 2];
                if (out_pos < offset) return error.InvalidData;
                const start = out_pos - offset;
                if (out_pos + length > output.len) return error.BufferOverflow;
                for (0..length) |j| {
                    output[out_pos + j] = output[start + j];
                }
                out_pos += length;
                i += 3;
            } else {
                // Literal
                if (i + 1 >= input.len) return error.InvalidData;
                if (out_pos >= output.len) return error.BufferOverflow;
                output[out_pos] = input[i + 1];
                out_pos += 1;
                i += 2;
            }
        }
        return out_pos;
    }
};

// ============================================================================
// Compressor — High-level compression API
// ============================================================================

pub const Compressor = struct {
    algorithm: Algorithm,
    stats: CompressionStats,

    pub const CompressionStats = struct {
        total_input: usize,
        total_output: usize,
        operations: usize,

        pub fn avgRatio(self: *const CompressionStats) f64 {
            if (self.total_input == 0) return 0;
            return @as(f64, @floatFromInt(self.total_output)) /
                   @as(f64, @floatFromInt(self.total_input));
        }

        pub fn totalSaved(self: *const CompressionStats) usize {
            return self.total_input -| self.total_output;
        }
    };

    pub fn init(algo: Algorithm) Compressor {
        return .{
            .algorithm = algo,
            .stats = .{ .total_input = 0, .total_output = 0, .operations = 0 },
        };
    }

    pub fn compress(self: *Compressor, input: []const u8, output: []u8) !usize {
        const n = switch (self.algorithm) {
            .rle => try RLE.encode(input, output),
            .lz_simple => try LZSimple.encode(input, output),
            .delta => try Delta.encode(input, output),
            .none => blk: {
                if (output.len < input.len) return error.BufferOverflow;
                @memcpy(output[0..input.len], input);
                break :blk input.len;
            },
        };
        self.stats.total_input += input.len;
        self.stats.total_output += n;
        self.stats.operations += 1;
        return n;
    }

    pub fn decompress(self: *Compressor, input: []const u8, output: []u8) !usize {
        return switch (self.algorithm) {
            .rle => try RLE.decode(input, output),
            .lz_simple => try LZSimple.decode(input, output),
            .delta => try Delta.decode(input, output),
            .none => blk: {
                if (output.len < input.len) return error.BufferOverflow;
                @memcpy(output[0..input.len], input);
                break :blk input.len;
            },
        };
    }

    pub fn getStats(self: *const Compressor) CompressionStats {
        return self.stats;
    }

    pub fn resetStats(self: *Compressor) void {
        self.stats = .{ .total_input = 0, .total_output = 0, .operations = 0 };
    }
};

// ============================================================================
// Best-fit selection
// ============================================================================

pub fn selectBestAlgorithm(data: []const u8) Algorithm {
    if (data.len < 8) return .none;
    // Count runs
    var runs: usize = 0;
    var i: usize = 0;
    while (i < data.len) {
        var run_len: usize = 1;
        while (i + run_len < data.len and data[i + run_len] == data[i]) {
            run_len += 1;
        }
        if (run_len >= 3) runs += 1;
        i += run_len;
    }
    const run_ratio = @as(f64, @floatFromInt(runs)) /
                     @as(f64, @floatFromInt(data.len));

    if (run_ratio > 0.1) return .rle;

    // Check if sequential (delta-friendly)
    var sequential: usize = 0;
    for (1..data.len) |j| {
        const diff = if (data[j] >= data[j - 1]) data[j] - data[j - 1] else data[j - 1] - data[j];
        if (diff <= 2) sequential += 1;
    }
    const seq_ratio = @as(f64, @floatFromInt(sequential)) /
                     @as(f64, @floatFromInt(data.len));
    if (seq_ratio > 0.7) return .delta;

    return .lz_simple;
}

// ============================================================================
// Tests
// ============================================================================

test "rle encode/decode basic" {
    const input = [_]u8{ 'A', 'A', 'A', 'A', 'A', 'B', 'B', 'C' };
    var compressed: [64]u8 = undefined;
    const comp_len = try RLE.encode(&input, &compressed);

    var decompressed: [64]u8 = undefined;
    const decomp_len = try RLE.decode(compressed[0..comp_len], &decompressed);

    try testing.expectEqual(input.len, decomp_len);
    try testing.expectEqualSlices(u8, &input, decompressed[0..decomp_len]);
}

test "rle all same bytes" {
    const input = [_]u8{0x42} ** 100;
    var comp: [128]u8 = undefined;
    const cl = try RLE.encode(&input, &comp);

    try testing.expect(cl < input.len); // Should compress well

    var decomp: [128]u8 = undefined;
    const dl = try RLE.decode(comp[0..cl], &decomp);
    try testing.expectEqualSlices(u8, &input, decomp[0..dl]);
}

test "rle no runs" {
    const input = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var comp: [64]u8 = undefined;
    const cl = try RLE.encode(&input, &comp);

    var decomp: [64]u8 = undefined;
    const dl = try RLE.decode(comp[0..cl], &decomp);
    try testing.expectEqualSlices(u8, &input, decomp[0..dl]);
}

test "delta encode/decode" {
    const input = [_]u8{ 10, 12, 15, 13, 20, 25 };
    var encoded: [64]u8 = undefined;
    const el = try Delta.encode(&input, &encoded);
    try testing.expectEqual(input.len, el);

    var decoded: [64]u8 = undefined;
    const dl = try Delta.decode(encoded[0..el], &decoded);
    try testing.expectEqualSlices(u8, &input, decoded[0..dl]);
}

test "delta sequential data compresses well" {
    // Sequential data should have small deltas
    var input: [100]u8 = undefined;
    for (0..100) |i| {
        input[i] = @intCast(i);
    }
    var encoded: [100]u8 = undefined;
    const el = try Delta.encode(&input, &encoded);
    try testing.expectEqual(@as(usize, 100), el);

    // All deltas after first should be 1
    for (1..el) |i| {
        try testing.expectEqual(@as(u8, 1), encoded[i]);
    }
}

test "lz simple encode/decode" {
    const input = "ABCABCABCABC";
    var comp: [256]u8 = undefined;
    const cl = try LZSimple.encode(input, &comp);

    var decomp: [256]u8 = undefined;
    const dl = try LZSimple.decode(comp[0..cl], &decomp);
    try testing.expectEqualSlices(u8, input, decomp[0..dl]);
}

test "lz simple no repeats" {
    const input = "ABCDEFGH";
    var comp: [256]u8 = undefined;
    const cl = try LZSimple.encode(input, &comp);

    var decomp: [256]u8 = undefined;
    const dl = try LZSimple.decode(comp[0..cl], &decomp);
    try testing.expectEqualSlices(u8, input, decomp[0..dl]);
}

test "compressor rle" {
    var comp = Compressor.init(.rle);
    const input = [_]u8{0xAA} ** 50;
    var output: [128]u8 = undefined;
    const n = try comp.compress(&input, &output);
    try testing.expect(n < input.len);

    const stats = comp.getStats();
    try testing.expectEqual(@as(usize, 1), stats.operations);
    try testing.expectEqual(@as(usize, 50), stats.total_input);
}

test "compressor none passthrough" {
    var comp = Compressor.init(.none);
    const input = "hello";
    var output: [64]u8 = undefined;
    const n = try comp.compress(input, &output);
    try testing.expectEqual(input.len, n);
    try testing.expectEqualSlices(u8, input, output[0..n]);
}

test "algorithm selection" {
    // Repetitive data should select RLE
    const rle_data = [_]u8{0x55} ** 100;
    try testing.expectEqual(Algorithm.rle, selectBestAlgorithm(&rle_data));

    // Sequential data should select delta
    var seq_data: [100]u8 = undefined;
    for (0..100) |i| {
        seq_data[i] = @intCast(i % 256);
    }
    try testing.expectEqual(Algorithm.delta, selectBestAlgorithm(&seq_data));
}

test "algorithm names" {
    try testing.expectEqualSlices(u8, "RLE", Algorithm.rle.name());
    try testing.expectEqualSlices(u8, "LZ-Simple", Algorithm.lz_simple.name());
    try testing.expectEqualSlices(u8, "Delta", Algorithm.delta.name());
    try testing.expectEqualSlices(u8, "None", Algorithm.none.name());
}

test "empty input" {
    var output: [64]u8 = undefined;
    try testing.expectEqual(@as(usize, 0), try RLE.encode("", &output));
    try testing.expectEqual(@as(usize, 0), try Delta.encode("", &output));
    try testing.expectEqual(@as(usize, 0), try LZSimple.encode("", &output));
}

test "compressor stats reset" {
    var comp = Compressor.init(.rle);
    const input = [_]u8{0xBB} ** 20;
    var output: [64]u8 = undefined;
    _ = try comp.compress(&input, &output);

    try testing.expect(comp.getStats().operations > 0);
    comp.resetStats();
    try testing.expectEqual(@as(usize, 0), comp.getStats().operations);
}
