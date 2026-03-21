// ============================================================================
// AXAR Zig Serializer — Binary serialization/deserialization framework
// From PRD.md: "Fast binary data interchange for IPC and storage"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const mem = std.mem;
const math = std.math;
const testing = std.testing;

// ============================================================================
// Wire Types — Tag-length-value encoding
// ============================================================================

pub const WireType = enum(u3) {
    varint = 0,
    fixed64 = 1,
    length_delimited = 2,
    fixed32 = 5,
};

pub const SerialError = error{
    BufferOverflow,
    BufferUnderflow,
    InvalidWireType,
    InvalidVarint,
    InvalidUtf8,
    NestingTooDeep,
    FieldTooLarge,
    Overflow,
};

// ============================================================================
// Varint Encoding — LEB128 variable-length integers
// ============================================================================

pub const Varint = struct {
    /// Encode a u64 as a varint into the buffer, return bytes written
    pub fn encode(value: u64, buf: []u8) SerialError!usize {
        var v = value;
        var i: usize = 0;
        while (v >= 0x80) {
            if (i >= buf.len) return SerialError.BufferOverflow;
            buf[i] = @intCast((v & 0x7F) | 0x80);
            v >>= 7;
            i += 1;
        }
        if (i >= buf.len) return SerialError.BufferOverflow;
        buf[i] = @intCast(v & 0x7F);
        return i + 1;
    }

    /// Decode a varint from the buffer, return (value, bytes_read)
    pub fn decode(buf: []const u8) SerialError!struct { value: u64, consumed: usize } {
        var result: u64 = 0;
        var shift: u6 = 0;
        for (buf, 0..) |byte, i| {
            if (shift >= 64) return SerialError.InvalidVarint;
            result |= @as(u64, byte & 0x7F) << shift;
            if (byte & 0x80 == 0) {
                return .{ .value = result, .consumed = i + 1 };
            }
            shift +%= 7;
        }
        return SerialError.InvalidVarint;
    }

    /// Encode a signed i64 using ZigZag encoding
    pub fn encodeZigzag(value: i64, buf: []u8) SerialError!usize {
        const zigzag: u64 = @bitCast((value << 1) ^ (value >> 63));
        return encode(zigzag, buf);
    }

    /// Decode a ZigZag-encoded signed i64
    pub fn decodeZigzag(buf: []const u8) SerialError!struct { value: i64, consumed: usize } {
        const r = try decode(buf);
        const n = r.value;
        const decoded: i64 = @bitCast((n >> 1) ^ (~(n & 1) +% 1));
        return .{ .value = decoded, .consumed = r.consumed };
    }

    /// How many bytes a varint will use
    pub fn encodedSize(value: u64) usize {
        if (value == 0) return 1;
        var v = value;
        var size: usize = 0;
        while (v > 0) {
            size += 1;
            v >>= 7;
        }
        return size;
    }
};

// ============================================================================
// Write Buffer — Accumulate serialized bytes
// ============================================================================

pub const WriteBuffer = struct {
    data: []u8,
    pos: usize,
    capacity: usize,

    pub fn init(buffer: []u8) WriteBuffer {
        return .{
            .data = buffer,
            .pos = 0,
            .capacity = buffer.len,
        };
    }

    pub fn remaining(self: *const WriteBuffer) usize {
        return self.capacity - self.pos;
    }

    pub fn written(self: *const WriteBuffer) []const u8 {
        return self.data[0..self.pos];
    }

    pub fn writeByte(self: *WriteBuffer, byte: u8) SerialError!void {
        if (self.pos >= self.capacity) return SerialError.BufferOverflow;
        self.data[self.pos] = byte;
        self.pos += 1;
    }

    pub fn writeBytes(self: *WriteBuffer, bytes: []const u8) SerialError!void {
        if (self.pos + bytes.len > self.capacity) return SerialError.BufferOverflow;
        @memcpy(self.data[self.pos..][0..bytes.len], bytes);
        self.pos += bytes.len;
    }

    pub fn writeVarint(self: *WriteBuffer, value: u64) SerialError!void {
        const n = try Varint.encode(value, self.data[self.pos..]);
        self.pos += n;
    }

    pub fn writeZigzag(self: *WriteBuffer, value: i64) SerialError!void {
        const n = try Varint.encodeZigzag(value, self.data[self.pos..]);
        self.pos += n;
    }

    pub fn writeFixed32(self: *WriteBuffer, value: u32) SerialError!void {
        if (self.pos + 4 > self.capacity) return SerialError.BufferOverflow;
        mem.writeInt(u32, self.data[self.pos..][0..4], value, .little);
        self.pos += 4;
    }

    pub fn writeFixed64(self: *WriteBuffer, value: u64) SerialError!void {
        if (self.pos + 8 > self.capacity) return SerialError.BufferOverflow;
        mem.writeInt(u64, self.data[self.pos..][0..8], value, .little);
        self.pos += 8;
    }

    pub fn writeString(self: *WriteBuffer, s: []const u8) SerialError!void {
        try self.writeVarint(@intCast(s.len));
        try self.writeBytes(s);
    }

    pub fn writeFloat32(self: *WriteBuffer, value: f32) SerialError!void {
        try self.writeFixed32(@bitCast(value));
    }

    pub fn writeFloat64(self: *WriteBuffer, value: f64) SerialError!void {
        try self.writeFixed64(@bitCast(value));
    }

    pub fn writeTag(self: *WriteBuffer, field_number: u32, wire_type: WireType) SerialError!void {
        const tag: u64 = (@as(u64, field_number) << 3) | @intFromEnum(wire_type);
        try self.writeVarint(tag);
    }

    pub fn reset(self: *WriteBuffer) void {
        self.pos = 0;
    }
};

// ============================================================================
// Read Buffer — Consume serialized bytes
// ============================================================================

pub const ReadBuffer = struct {
    data: []const u8,
    pos: usize,
    limit: usize,

    pub fn init(data: []const u8) ReadBuffer {
        return .{
            .data = data,
            .pos = 0,
            .limit = data.len,
        };
    }

    pub fn remaining(self: *const ReadBuffer) usize {
        return self.limit - self.pos;
    }

    pub fn isFinished(self: *const ReadBuffer) bool {
        return self.pos >= self.limit;
    }

    pub fn readByte(self: *ReadBuffer) SerialError!u8 {
        if (self.pos >= self.limit) return SerialError.BufferUnderflow;
        const byte = self.data[self.pos];
        self.pos += 1;
        return byte;
    }

    pub fn readBytes(self: *ReadBuffer, n: usize) SerialError![]const u8 {
        if (self.pos + n > self.limit) return SerialError.BufferUnderflow;
        const slice = self.data[self.pos..][0..n];
        self.pos += n;
        return slice;
    }

    pub fn readVarint(self: *ReadBuffer) SerialError!u64 {
        const r = try Varint.decode(self.data[self.pos..]);
        self.pos += r.consumed;
        return r.value;
    }

    pub fn readZigzag(self: *ReadBuffer) SerialError!i64 {
        const r = try Varint.decodeZigzag(self.data[self.pos..]);
        self.pos += r.consumed;
        return r.value;
    }

    pub fn readFixed32(self: *ReadBuffer) SerialError!u32 {
        const bytes = try self.readBytes(4);
        return mem.readInt(u32, bytes[0..4], .little);
    }

    pub fn readFixed64(self: *ReadBuffer) SerialError!u64 {
        const bytes = try self.readBytes(8);
        return mem.readInt(u64, bytes[0..8], .little);
    }

    pub fn readString(self: *ReadBuffer) SerialError![]const u8 {
        const len = try self.readVarint();
        return self.readBytes(@intCast(len));
    }

    pub fn readFloat32(self: *ReadBuffer) SerialError!f32 {
        const bits = try self.readFixed32();
        return @bitCast(bits);
    }

    pub fn readFloat64(self: *ReadBuffer) SerialError!f64 {
        const bits = try self.readFixed64();
        return @bitCast(bits);
    }

    pub fn readTag(self: *ReadBuffer) SerialError!struct { field: u32, wire: WireType } {
        const tag = try self.readVarint();
        const wire_val: u3 = @intCast(tag & 0x07);
        return .{
            .field = @intCast(tag >> 3),
            .wire = @enumFromInt(wire_val),
        };
    }

    pub fn skip(self: *ReadBuffer, wire_type: WireType) SerialError!void {
        switch (wire_type) {
            .varint => { _ = try self.readVarint(); },
            .fixed32 => { _ = try self.readBytes(4); },
            .fixed64 => { _ = try self.readBytes(8); },
            .length_delimited => {
                const len = try self.readVarint();
                _ = try self.readBytes(@intCast(len));
            },
        }
    }

    pub fn reset(self: *ReadBuffer) void {
        self.pos = 0;
    }
};

// ============================================================================
// Checksum — CRC32 for data integrity
// ============================================================================

pub const Checksum = struct {
    const crc_table = blk: {
        var table: [256]u32 = undefined;
        for (0..256) |i| {
            var crc: u32 = @intCast(i);
            for (0..8) |_| {
                if (crc & 1 != 0) {
                    crc = (crc >> 1) ^ 0xEDB88320;
                } else {
                    crc >>= 1;
                }
            }
            table[i] = crc;
        }
        break :blk table;
    };

    pub fn crc32(data: []const u8) u32 {
        var crc: u32 = 0xFFFFFFFF;
        for (data) |byte| {
            const index: u8 = @truncate(crc ^ byte);
            crc = (crc >> 8) ^ crc_table[index];
        }
        return crc ^ 0xFFFFFFFF;
    }

    pub fn verify(data: []const u8, expected: u32) bool {
        return crc32(data) == expected;
    }
};

// ============================================================================
// Framed Message — Length-prefixed message with checksum
// ============================================================================

pub const FrameHeader = struct {
    magic: u16 = 0xABAC,
    version: u8 = 1,
    flags: u8 = 0,
    length: u32 = 0,
    checksum: u32 = 0,

    pub const HEADER_SIZE: usize = 12;

    pub fn write(self: *const FrameHeader, buf: *WriteBuffer) SerialError!void {
        try buf.writeFixed32(@as(u32, self.magic) | (@as(u32, self.version) << 16) | (@as(u32, self.flags) << 24));
        try buf.writeFixed32(self.length);
        try buf.writeFixed32(self.checksum);
    }

    pub fn read(buf: *ReadBuffer) SerialError!FrameHeader {
        const combo = try buf.readFixed32();
        const length = try buf.readFixed32();
        const checksum = try buf.readFixed32();
        return FrameHeader{
            .magic = @truncate(combo & 0xFFFF),
            .version = @truncate((combo >> 16) & 0xFF),
            .flags = @truncate((combo >> 24) & 0xFF),
            .length = length,
            .checksum = checksum,
        };
    }
};

pub fn writeFrame(buf: *WriteBuffer, payload: []const u8) SerialError!void {
    const checksum = Checksum.crc32(payload);
    const header = FrameHeader{
        .length = @intCast(payload.len),
        .checksum = checksum,
    };
    try header.write(buf);
    try buf.writeBytes(payload);
}

pub fn readFrame(buf: *ReadBuffer) SerialError![]const u8 {
    const header = try FrameHeader.read(buf);
    if (header.magic != 0xABAC) return SerialError.InvalidWireType;
    const payload = try buf.readBytes(header.length);
    if (!Checksum.verify(payload, header.checksum)) return SerialError.InvalidUtf8;
    return payload;
}

// ============================================================================
// Tests
// ============================================================================

test "varint encode/decode small" {
    var buf: [10]u8 = undefined;
    const n = try Varint.encode(150, &buf);
    try testing.expectEqual(@as(usize, 2), n);

    const r = try Varint.decode(buf[0..n]);
    try testing.expectEqual(@as(u64, 150), r.value);
    try testing.expectEqual(n, r.consumed);
}

test "varint encode/decode zero" {
    var buf: [10]u8 = undefined;
    const n = try Varint.encode(0, &buf);
    try testing.expectEqual(@as(usize, 1), n);

    const r = try Varint.decode(buf[0..n]);
    try testing.expectEqual(@as(u64, 0), r.value);
}

test "varint encode/decode large" {
    var buf: [10]u8 = undefined;
    const value: u64 = 0xFFFFFFFFFFFFFFFF;
    const n = try Varint.encode(value, &buf);

    const r = try Varint.decode(buf[0..n]);
    try testing.expectEqual(value, r.value);
}

test "zigzag encode/decode positive" {
    var buf: [10]u8 = undefined;
    const n = try Varint.encodeZigzag(42, &buf);

    const r = try Varint.decodeZigzag(buf[0..n]);
    try testing.expectEqual(@as(i64, 42), r.value);
}

test "zigzag encode/decode negative" {
    var buf: [10]u8 = undefined;
    const n = try Varint.encodeZigzag(-100, &buf);

    const r = try Varint.decodeZigzag(buf[0..n]);
    try testing.expectEqual(@as(i64, -100), r.value);
}

test "varint encoded size" {
    try testing.expectEqual(@as(usize, 1), Varint.encodedSize(0));
    try testing.expectEqual(@as(usize, 1), Varint.encodedSize(127));
    try testing.expectEqual(@as(usize, 2), Varint.encodedSize(128));
    try testing.expectEqual(@as(usize, 2), Varint.encodedSize(16383));
    try testing.expectEqual(@as(usize, 3), Varint.encodedSize(16384));
}

test "write buffer basic ops" {
    var backing: [64]u8 = undefined;
    var buf = WriteBuffer.init(&backing);

    try buf.writeByte(0xAB);
    try testing.expectEqual(@as(usize, 1), buf.pos);

    try buf.writeBytes("hello");
    try testing.expectEqual(@as(usize, 6), buf.pos);

    try testing.expectEqualSlices(u8, &[_]u8{ 0xAB, 'h', 'e', 'l', 'l', 'o' }, buf.written());
}

test "write buffer fixed integers" {
    var backing: [64]u8 = undefined;
    var buf = WriteBuffer.init(&backing);

    try buf.writeFixed32(0x12345678);
    try testing.expectEqual(@as(usize, 4), buf.pos);

    try buf.writeFixed64(0xAABBCCDDEEFF0011);
    try testing.expectEqual(@as(usize, 12), buf.pos);
}

test "write buffer string with length prefix" {
    var backing: [64]u8 = undefined;
    var buf = WriteBuffer.init(&backing);

    try buf.writeString("test");
    try testing.expectEqual(@as(usize, 5), buf.pos); // 1 varint + 4 bytes
}

test "read buffer basic ops" {
    const data = [_]u8{ 0xAB, 0xCD, 0xEF };
    var buf = ReadBuffer.init(&data);

    const b = try buf.readByte();
    try testing.expectEqual(@as(u8, 0xAB), b);

    const rest = try buf.readBytes(2);
    try testing.expectEqualSlices(u8, &[_]u8{ 0xCD, 0xEF }, rest);
    try testing.expect(buf.isFinished());
}

test "read buffer varint roundtrip" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeVarint(999999);
    try wbuf.writeVarint(0);
    try wbuf.writeVarint(1);

    var rbuf = ReadBuffer.init(wbuf.written());
    try testing.expectEqual(@as(u64, 999999), try rbuf.readVarint());
    try testing.expectEqual(@as(u64, 0), try rbuf.readVarint());
    try testing.expectEqual(@as(u64, 1), try rbuf.readVarint());
}

test "read buffer string roundtrip" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeString("hello world");

    var rbuf = ReadBuffer.init(wbuf.written());
    const s = try rbuf.readString();
    try testing.expectEqualSlices(u8, "hello world", s);
}

test "float32 roundtrip" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeFloat32(3.14);

    var rbuf = ReadBuffer.init(wbuf.written());
    const val = try rbuf.readFloat32();
    try testing.expectApproxEqAbs(@as(f32, 3.14), val, 0.001);
}

test "float64 roundtrip" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeFloat64(2.718281828);

    var rbuf = ReadBuffer.init(wbuf.written());
    const val = try rbuf.readFloat64();
    try testing.expectApproxEqAbs(@as(f64, 2.718281828), val, 0.0001);
}

test "tag encode/decode" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeTag(1, .varint);
    try wbuf.writeTag(15, .length_delimited);
    try wbuf.writeTag(100, .fixed64);

    var rbuf = ReadBuffer.init(wbuf.written());

    const t1 = try rbuf.readTag();
    try testing.expectEqual(@as(u32, 1), t1.field);
    try testing.expectEqual(WireType.varint, t1.wire);

    const t2 = try rbuf.readTag();
    try testing.expectEqual(@as(u32, 15), t2.field);
    try testing.expectEqual(WireType.length_delimited, t2.wire);

    const t3 = try rbuf.readTag();
    try testing.expectEqual(@as(u32, 100), t3.field);
    try testing.expectEqual(WireType.fixed64, t3.wire);
}

test "crc32 checksum" {
    const data = "Hello, World!";
    const crc = Checksum.crc32(data);
    try testing.expect(crc != 0);
    try testing.expect(Checksum.verify(data, crc));
    try testing.expect(!Checksum.verify("different", crc));
}

test "crc32 empty" {
    const crc = Checksum.crc32("");
    try testing.expectEqual(@as(u32, 0x00000000), crc);
}

test "frame write and read" {
    var backing: [256]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    const payload = "test payload data";
    try writeFrame(&wbuf, payload);

    var rbuf = ReadBuffer.init(wbuf.written());
    const recovered = try readFrame(&rbuf);
    try testing.expectEqualSlices(u8, payload, recovered);
}

test "frame header roundtrip" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    const header = FrameHeader{
        .version = 2,
        .flags = 0x0F,
        .length = 1024,
        .checksum = 0xDEADBEEF,
    };
    try header.write(&wbuf);

    var rbuf = ReadBuffer.init(wbuf.written());
    const decoded = try FrameHeader.read(&rbuf);
    try testing.expectEqual(header.magic, decoded.magic);
    try testing.expectEqual(header.version, decoded.version);
    try testing.expectEqual(header.flags, decoded.flags);
    try testing.expectEqual(header.length, decoded.length);
    try testing.expectEqual(header.checksum, decoded.checksum);
}

test "buffer overflow" {
    var tiny: [2]u8 = undefined;
    var wbuf = WriteBuffer.init(&tiny);

    try wbuf.writeByte(0x01);
    try wbuf.writeByte(0x02);
    try testing.expectError(SerialError.BufferOverflow, wbuf.writeByte(0x03));
}

test "buffer underflow" {
    const data = [_]u8{0x01};
    var rbuf = ReadBuffer.init(&data);

    _ = try rbuf.readByte();
    try testing.expectError(SerialError.BufferUnderflow, rbuf.readByte());
}

test "write buffer reset" {
    var backing: [64]u8 = undefined;
    var wbuf = WriteBuffer.init(&backing);

    try wbuf.writeBytes("data");
    try testing.expectEqual(@as(usize, 4), wbuf.pos);

    wbuf.reset();
    try testing.expectEqual(@as(usize, 0), wbuf.pos);
}

test "read buffer remaining" {
    const data = [_]u8{ 0x01, 0x02, 0x03 };
    var rbuf = ReadBuffer.init(&data);
    try testing.expectEqual(@as(usize, 3), rbuf.remaining());

    _ = try rbuf.readByte();
    try testing.expectEqual(@as(usize, 2), rbuf.remaining());
}
