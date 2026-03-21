// ============================================================================
// AXAR Zig Network Protocol Stack — Binary protocol for IPC communication
// From Parallelengine.md: "Zig for zero-overhead IPC protocol framing"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;

// ============================================================================
// Wire Protocol Constants
// ============================================================================

pub const PROTOCOL_VERSION: u8 = 1;
pub const MAGIC_BYTES = [4]u8{ 0xAX, 0xAR, 0x01, 0x00 };
pub const MAX_FRAME_SIZE: u32 = 16 * 1024 * 1024; // 16 MB
pub const HEADER_SIZE: usize = 24; // Fixed header size

// ============================================================================
// Message Types
// ============================================================================

pub const MessageType = enum(u8) {
    // Control
    handshake = 0x01,
    handshake_ack = 0x02,
    heartbeat = 0x03,
    heartbeat_ack = 0x04,
    disconnect = 0x05,

    // Data
    scan_request = 0x10,
    scan_progress = 0x11,
    scan_result = 0x12,
    scan_complete = 0x13,

    // Backup
    backup_request = 0x20,
    backup_progress = 0x21,
    backup_complete = 0x22,
    backup_error = 0x23,

    // Telemetry
    telemetry_ping = 0x30,
    telemetry_metrics = 0x31,
    telemetry_heartmap = 0x32,

    // ML
    ml_analyze_request = 0x40,
    ml_analyze_result = 0x41,
    ml_predict_request = 0x42,
    ml_predict_result = 0x43,

    // Health
    health_check = 0x50,
    health_report = 0x51,

    // Config
    config_get = 0x60,
    config_set = 0x61,
    config_value = 0x62,

    // Error
    error_response = 0xFF,

    pub fn toStr(self: MessageType) []const u8 {
        return switch (self) {
            .handshake => "HANDSHAKE",
            .handshake_ack => "HANDSHAKE_ACK",
            .heartbeat => "HEARTBEAT",
            .heartbeat_ack => "HEARTBEAT_ACK",
            .disconnect => "DISCONNECT",
            .scan_request => "SCAN_REQUEST",
            .scan_progress => "SCAN_PROGRESS",
            .scan_result => "SCAN_RESULT",
            .scan_complete => "SCAN_COMPLETE",
            .backup_request => "BACKUP_REQUEST",
            .backup_progress => "BACKUP_PROGRESS",
            .backup_complete => "BACKUP_COMPLETE",
            .backup_error => "BACKUP_ERROR",
            .telemetry_ping => "TELEMETRY_PING",
            .telemetry_metrics => "TELEMETRY_METRICS",
            .telemetry_heartmap => "TELEMETRY_HEARTMAP",
            .ml_analyze_request => "ML_ANALYZE_REQUEST",
            .ml_analyze_result => "ML_ANALYZE_RESULT",
            .ml_predict_request => "ML_PREDICT_REQUEST",
            .ml_predict_result => "ML_PREDICT_RESULT",
            .health_check => "HEALTH_CHECK",
            .health_report => "HEALTH_REPORT",
            .config_get => "CONFIG_GET",
            .config_set => "CONFIG_SET",
            .config_value => "CONFIG_VALUE",
            .error_response => "ERROR_RESPONSE",
        };
    }

    pub fn isControl(self: MessageType) bool {
        return @intFromEnum(self) <= 0x05;
    }

    pub fn isData(self: MessageType) bool {
        return @intFromEnum(self) >= 0x10 and @intFromEnum(self) <= 0x13;
    }
};

// ============================================================================
// Compression
// ============================================================================

pub const Compression = enum(u8) {
    none = 0x00,
    lz4 = 0x01,
    zstd = 0x02,
    snappy = 0x03,

    pub fn toStr(self: Compression) []const u8 {
        return switch (self) {
            .none => "NONE",
            .lz4 => "LZ4",
            .zstd => "ZSTD",
            .snappy => "SNAPPY",
        };
    }
};

// ============================================================================
// Frame Header (24 bytes, packed)
// ============================================================================

pub const FrameHeader = extern struct {
    magic: [4]u8,
    version: u8,
    msg_type: MessageType,
    compression: Compression,
    flags: u8,
    sequence: u32,
    payload_size: u32,
    checksum: u32,
    timestamp: u32,

    pub fn init(msg_type: MessageType, payload_size: u32, seq: u32) FrameHeader {
        return FrameHeader{
            .magic = MAGIC_BYTES,
            .version = PROTOCOL_VERSION,
            .msg_type = msg_type,
            .compression = .none,
            .flags = 0,
            .sequence = seq,
            .payload_size = payload_size,
            .checksum = 0,
            .timestamp = @intCast(@as(u64, @bitCast(std.time.milliTimestamp())) & 0xFFFFFFFF),
        };
    }

    pub fn withCompression(self: FrameHeader, comp: Compression) FrameHeader {
        var h = self;
        h.compression = comp;
        return h;
    }

    pub fn withFlags(self: FrameHeader, flags: u8) FrameHeader {
        var h = self;
        h.flags = flags;
        return h;
    }

    pub fn setChecksum(self: *FrameHeader, payload: []const u8) void {
        self.checksum = crc32(payload);
    }

    pub fn validateMagic(self: *const FrameHeader) bool {
        return std.mem.eql(u8, &self.magic, &MAGIC_BYTES);
    }

    pub fn validateChecksum(self: *const FrameHeader, payload: []const u8) bool {
        return self.checksum == crc32(payload);
    }

    pub fn toBytes(self: *const FrameHeader) [HEADER_SIZE]u8 {
        return @bitCast(self.*);
    }

    pub fn fromBytes(bytes: [HEADER_SIZE]u8) FrameHeader {
        return @bitCast(bytes);
    }
};

// ============================================================================
// Frame — Complete message unit
// ============================================================================

pub const Frame = struct {
    header: FrameHeader,
    payload: []const u8,

    pub fn init(msg_type: MessageType, payload: []const u8, seq: u32) Frame {
        var header = FrameHeader.init(msg_type, @intCast(payload.len), seq);
        header.setChecksum(payload);
        return Frame{
            .header = header,
            .payload = payload,
        };
    }

    pub fn totalSize(self: *const Frame) usize {
        return HEADER_SIZE + self.payload.len;
    }

    pub fn isValid(self: *const Frame) bool {
        if (!self.header.validateMagic()) return false;
        if (self.header.version != PROTOCOL_VERSION) return false;
        if (self.header.payload_size > MAX_FRAME_SIZE) return false;
        if (self.payload.len != self.header.payload_size) return false;
        return self.header.validateChecksum(self.payload);
    }

    pub fn serialize(self: *const Frame, allocator: Allocator) ![]u8 {
        var buf = try allocator.alloc(u8, self.totalSize());
        const header_bytes = self.header.toBytes();
        @memcpy(buf[0..HEADER_SIZE], &header_bytes);
        @memcpy(buf[HEADER_SIZE..], self.payload);
        return buf;
    }

    pub fn deserialize(allocator: Allocator, data: []const u8) !Frame {
        if (data.len < HEADER_SIZE) return error.FrameTooShort;

        const header = FrameHeader.fromBytes(data[0..HEADER_SIZE].*);
        if (!header.validateMagic()) return error.InvalidMagic;
        if (header.payload_size > MAX_FRAME_SIZE) return error.FrameTooLarge;

        const total = HEADER_SIZE + header.payload_size;
        if (data.len < total) return error.IncompleteFrame;

        const payload = try allocator.dupe(u8, data[HEADER_SIZE..total]);

        return Frame{
            .header = header,
            .payload = payload,
        };
    }
};

// ============================================================================
// CRC32 Checksum
// ============================================================================

const crc32_table = blk: {
    var table: [256]u32 = undefined;
    for (0..256) |i| {
        var crc: u32 = @intCast(i);
        for (0..8) |_| {
            if (crc & 1 != 0) {
                crc = (crc >> 1) ^ 0xEDB88320;
            } else {
                crc = crc >> 1;
            }
        }
        table[i] = crc;
    }
    break :blk table;
};

pub fn crc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFFFFFF;
    for (data) |byte| {
        const idx = (crc ^ @as(u32, byte)) & 0xFF;
        crc = (crc >> 8) ^ crc32_table[idx];
    }
    return crc ^ 0xFFFFFFFF;
}

// ============================================================================
// Sequence Generator — Thread-safe sequence numbers
// ============================================================================

pub const SequenceGen = struct {
    counter: std.atomic.Value(u32),

    pub fn init() SequenceGen {
        return SequenceGen{
            .counter = std.atomic.Value(u32).init(0),
        };
    }

    pub fn next(self: *SequenceGen) u32 {
        return self.counter.fetchAdd(1, .monotonic);
    }

    pub fn current(self: *const SequenceGen) u32 {
        return self.counter.load(.acquire);
    }

    pub fn reset(self: *SequenceGen) void {
        self.counter.store(0, .release);
    }
};

// ============================================================================
// Frame Builder — Fluent API for constructing frames
// ============================================================================

pub const FrameBuilder = struct {
    msg_type: MessageType,
    payload: []const u8,
    compression: Compression,
    flags: u8,
    sequence: u32,

    pub fn init(msg_type: MessageType) FrameBuilder {
        return FrameBuilder{
            .msg_type = msg_type,
            .payload = &[_]u8{},
            .compression = .none,
            .flags = 0,
            .sequence = 0,
        };
    }

    pub fn withPayload(self: FrameBuilder, data: []const u8) FrameBuilder {
        var b = self;
        b.payload = data;
        return b;
    }

    pub fn withCompression(self: FrameBuilder, comp: Compression) FrameBuilder {
        var b = self;
        b.compression = comp;
        return b;
    }

    pub fn withFlags(self: FrameBuilder, flags: u8) FrameBuilder {
        var b = self;
        b.flags = flags;
        return b;
    }

    pub fn withSequence(self: FrameBuilder, seq: u32) FrameBuilder {
        var b = self;
        b.sequence = seq;
        return b;
    }

    pub fn build(self: *const FrameBuilder) Frame {
        var header = FrameHeader.init(self.msg_type, @intCast(self.payload.len), self.sequence);
        header.compression = self.compression;
        header.flags = self.flags;
        header.setChecksum(self.payload);
        return Frame{
            .header = header,
            .payload = self.payload,
        };
    }
};

// ============================================================================
// Protocol Statistics
// ============================================================================

pub const ProtocolStats = struct {
    frames_sent: std.atomic.Value(u64),
    frames_received: std.atomic.Value(u64),
    bytes_sent: std.atomic.Value(u64),
    bytes_received: std.atomic.Value(u64),
    errors: std.atomic.Value(u64),
    checksum_failures: std.atomic.Value(u64),
    last_activity: std.atomic.Value(i64),

    pub fn init() ProtocolStats {
        return ProtocolStats{
            .frames_sent = std.atomic.Value(u64).init(0),
            .frames_received = std.atomic.Value(u64).init(0),
            .bytes_sent = std.atomic.Value(u64).init(0),
            .bytes_received = std.atomic.Value(u64).init(0),
            .errors = std.atomic.Value(u64).init(0),
            .checksum_failures = std.atomic.Value(u64).init(0),
            .last_activity = std.atomic.Value(i64).init(0),
        };
    }

    pub fn recordSend(self: *ProtocolStats, size: u64) void {
        _ = self.frames_sent.fetchAdd(1, .release);
        _ = self.bytes_sent.fetchAdd(size, .release);
        self.last_activity.store(std.time.milliTimestamp(), .release);
    }

    pub fn recordReceive(self: *ProtocolStats, size: u64) void {
        _ = self.frames_received.fetchAdd(1, .release);
        _ = self.bytes_received.fetchAdd(size, .release);
        self.last_activity.store(std.time.milliTimestamp(), .release);
    }

    pub fn recordError(self: *ProtocolStats) void {
        _ = self.errors.fetchAdd(1, .release);
    }

    pub fn totalFrames(self: *const ProtocolStats) u64 {
        return self.frames_sent.load(.acquire) + self.frames_received.load(.acquire);
    }

    pub fn totalBytes(self: *const ProtocolStats) u64 {
        return self.bytes_sent.load(.acquire) + self.bytes_received.load(.acquire);
    }

    pub fn errorRate(self: *const ProtocolStats) f64 {
        const total = self.totalFrames();
        if (total == 0) return 0.0;
        return @as(f64, @floatFromInt(self.errors.load(.acquire))) /
               @as(f64, @floatFromInt(total));
    }
};

// ============================================================================
// Handshake Protocol
// ============================================================================

pub const HandshakePayload = struct {
    client_name: [32]u8,
    client_version: [8]u8,
    capabilities: u32,
    max_frame_size: u32,

    pub fn init(name: []const u8, version: []const u8) HandshakePayload {
        var hs: HandshakePayload = undefined;
        @memset(&hs.client_name, 0);
        @memset(&hs.client_version, 0);
        const name_len = @min(name.len, 32);
        @memcpy(hs.client_name[0..name_len], name[0..name_len]);
        const ver_len = @min(version.len, 8);
        @memcpy(hs.client_version[0..ver_len], version[0..ver_len]);
        hs.capabilities = 0;
        hs.max_frame_size = MAX_FRAME_SIZE;
        return hs;
    }

    pub fn withCapability(self: HandshakePayload, cap: Capability) HandshakePayload {
        var hs = self;
        hs.capabilities |= @intFromEnum(cap);
        return hs;
    }

    pub fn hasCapability(self: *const HandshakePayload, cap: Capability) bool {
        return (self.capabilities & @intFromEnum(cap)) != 0;
    }

    pub fn getName(self: *const HandshakePayload) []const u8 {
        var end: usize = 0;
        while (end < 32 and self.client_name[end] != 0) : (end += 1) {}
        return self.client_name[0..end];
    }
};

pub const Capability = enum(u32) {
    compression = 0x01,
    encryption = 0x02,
    streaming = 0x04,
    batching = 0x08,
    binary_payload = 0x10,
    json_payload = 0x20,
    msgpack_payload = 0x40,
};

// ============================================================================
// Error Protocol
// ============================================================================

pub const ErrorCode = enum(u16) {
    unknown = 0,
    invalid_frame = 1,
    checksum_mismatch = 2,
    frame_too_large = 3,
    unsupported_version = 4,
    unsupported_compression = 5,
    auth_failed = 6,
    rate_limited = 7,
    service_unavailable = 8,
    timeout = 9,
    internal = 10,

    pub fn toStr(self: ErrorCode) []const u8 {
        return switch (self) {
            .unknown => "UNKNOWN",
            .invalid_frame => "INVALID_FRAME",
            .checksum_mismatch => "CHECKSUM_MISMATCH",
            .frame_too_large => "FRAME_TOO_LARGE",
            .unsupported_version => "UNSUPPORTED_VERSION",
            .unsupported_compression => "UNSUPPORTED_COMPRESSION",
            .auth_failed => "AUTH_FAILED",
            .rate_limited => "RATE_LIMITED",
            .service_unavailable => "SERVICE_UNAVAILABLE",
            .timeout => "TIMEOUT",
            .internal => "INTERNAL",
        };
    }
};

pub const ErrorPayload = struct {
    code: ErrorCode,
    message: [128]u8,

    pub fn init(code: ErrorCode, msg: []const u8) ErrorPayload {
        var ep: ErrorPayload = undefined;
        ep.code = code;
        @memset(&ep.message, 0);
        const len = @min(msg.len, 128);
        @memcpy(ep.message[0..len], msg[0..len]);
        return ep;
    }

    pub fn getMessage(self: *const ErrorPayload) []const u8 {
        var end: usize = 0;
        while (end < 128 and self.message[end] != 0) : (end += 1) {}
        return self.message[0..end];
    }
};

// ============================================================================
// Protocol Flags
// ============================================================================

pub const Flags = struct {
    pub const COMPRESSED: u8 = 0x01;
    pub const ENCRYPTED: u8 = 0x02;
    pub const FRAGMENTED: u8 = 0x04;
    pub const LAST_FRAGMENT: u8 = 0x08;
    pub const REQUIRES_ACK: u8 = 0x10;
    pub const IS_ACK: u8 = 0x20;
    pub const PRIORITY_HIGH: u8 = 0x40;
    pub const PRIORITY_LOW: u8 = 0x80;
};

// ============================================================================
// Tests
// ============================================================================

test "crc32 known values" {
    const crc1 = crc32("hello");
    try std.testing.expect(crc1 != 0);
    const crc2 = crc32("world");
    try std.testing.expect(crc1 != crc2);
    // Same input = same output
    try std.testing.expectEqual(crc1, crc32("hello"));
}

test "frame header init" {
    const header = FrameHeader.init(.handshake, 100, 1);
    try std.testing.expect(header.validateMagic());
    try std.testing.expectEqual(PROTOCOL_VERSION, header.version);
    try std.testing.expectEqual(MessageType.handshake, header.msg_type);
    try std.testing.expectEqual(@as(u32, 100), header.payload_size);
    try std.testing.expectEqual(@as(u32, 1), header.sequence);
}

test "frame header bytes roundtrip" {
    const original = FrameHeader.init(.scan_request, 256, 42);
    const bytes = original.toBytes();
    const restored = FrameHeader.fromBytes(bytes);
    try std.testing.expectEqual(original.msg_type, restored.msg_type);
    try std.testing.expectEqual(original.sequence, restored.sequence);
    try std.testing.expectEqual(original.payload_size, restored.payload_size);
}

test "frame create and validate" {
    const payload = "test payload data";
    const frame = Frame.init(.telemetry_ping, payload, 1);

    try std.testing.expect(frame.isValid());
    try std.testing.expectEqual(@as(usize, HEADER_SIZE + payload.len), frame.totalSize());
}

test "frame serialize deserialize" {
    const allocator = std.testing.allocator;
    const payload = "serialization test";
    const frame = Frame.init(.health_check, payload, 5);

    const bytes = try frame.serialize(allocator);
    defer allocator.free(bytes);

    const restored = try Frame.deserialize(allocator, bytes);
    defer allocator.free(restored.payload);

    try std.testing.expectEqual(frame.header.msg_type, restored.header.msg_type);
    try std.testing.expectEqual(frame.header.sequence, restored.header.sequence);
    try std.testing.expectEqualStrings(payload, restored.payload);
}

test "frame builder fluent api" {
    const data = "builder test";
    const frame = FrameBuilder.init(.backup_request)
        .withPayload(data)
        .withCompression(.lz4)
        .withFlags(Flags.COMPRESSED | Flags.REQUIRES_ACK)
        .withSequence(99)
        .build();

    try std.testing.expectEqual(MessageType.backup_request, frame.header.msg_type);
    try std.testing.expectEqual(Compression.lz4, frame.header.compression);
    try std.testing.expectEqual(@as(u32, 99), frame.header.sequence);
    try std.testing.expect(frame.header.flags & Flags.COMPRESSED != 0);
    try std.testing.expect(frame.header.flags & Flags.REQUIRES_ACK != 0);
}

test "sequence generator" {
    var gen = SequenceGen.init();
    try std.testing.expectEqual(@as(u32, 0), gen.next());
    try std.testing.expectEqual(@as(u32, 1), gen.next());
    try std.testing.expectEqual(@as(u32, 2), gen.next());
    try std.testing.expectEqual(@as(u32, 3), gen.current());

    gen.reset();
    try std.testing.expectEqual(@as(u32, 0), gen.current());
}

test "protocol stats" {
    var stats = ProtocolStats.init();
    stats.recordSend(100);
    stats.recordSend(200);
    stats.recordReceive(150);

    try std.testing.expectEqual(@as(u64, 2), stats.frames_sent.load(.acquire));
    try std.testing.expectEqual(@as(u64, 1), stats.frames_received.load(.acquire));
    try std.testing.expectEqual(@as(u64, 300), stats.bytes_sent.load(.acquire));
    try std.testing.expectEqual(@as(u64, 3), stats.totalFrames());
    try std.testing.expectEqual(@as(u64, 450), stats.totalBytes());
}

test "handshake payload" {
    const hs = HandshakePayload.init("axar-rust", "1.0.0")
        .withCapability(.compression)
        .withCapability(.json_payload);

    try std.testing.expectEqualStrings("axar-rust", hs.getName());
    try std.testing.expect(hs.hasCapability(.compression));
    try std.testing.expect(hs.hasCapability(.json_payload));
    try std.testing.expect(!hs.hasCapability(.encryption));
}

test "error payload" {
    const ep = ErrorPayload.init(.checksum_mismatch, "CRC32 failed");
    try std.testing.expectEqual(ErrorCode.checksum_mismatch, ep.code);
    try std.testing.expectEqualStrings("CRC32 failed", ep.getMessage());
}

test "message type classification" {
    try std.testing.expect(MessageType.handshake.isControl());
    try std.testing.expect(!MessageType.scan_request.isControl());
    try std.testing.expect(MessageType.scan_request.isData());
    try std.testing.expect(!MessageType.heartbeat.isData());
}

test "error code strings" {
    try std.testing.expectEqualStrings("TIMEOUT", ErrorCode.timeout.toStr());
    try std.testing.expectEqualStrings("RATE_LIMITED", ErrorCode.rate_limited.toStr());
}
