// ============================================================================
// AXAR Zig Network Protocol — Binary protocol for IPC communication
// From CompleteStack.md: "Zero-copy message framing for inter-process comms"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

// ============================================================================
// Protocol Constants
// ============================================================================

pub const MAGIC: u32 = 0x41584152; // "AXAR"
pub const VERSION: u8 = 1;
pub const MAX_PAYLOAD: u32 = 16 * 1024 * 1024; // 16 MB
pub const HEADER_SIZE: usize = 20; // bytes

// ============================================================================
// Message Type
// ============================================================================

pub const MessageType = enum(u8) {
    ping = 0x01,
    pong = 0x02,
    request = 0x10,
    response = 0x11,
    error = 0x12,
    event = 0x20,
    subscribe = 0x21,
    unsubscribe = 0x22,
    heartbeat = 0x30,
    auth = 0x40,
    auth_ok = 0x41,
    auth_fail = 0x42,
    close = 0xFF,

    pub fn name(self: MessageType) []const u8 {
        return switch (self) {
            .ping => "PING",
            .pong => "PONG",
            .request => "REQUEST",
            .response => "RESPONSE",
            .error => "ERROR",
            .event => "EVENT",
            .subscribe => "SUBSCRIBE",
            .unsubscribe => "UNSUBSCRIBE",
            .heartbeat => "HEARTBEAT",
            .auth => "AUTH",
            .auth_ok => "AUTH_OK",
            .auth_fail => "AUTH_FAIL",
            .close => "CLOSE",
        };
    }

    pub fn isControl(self: MessageType) bool {
        return switch (self) {
            .ping, .pong, .heartbeat, .close => true,
            else => false,
        };
    }

    pub fn isAuth(self: MessageType) bool {
        return switch (self) {
            .auth, .auth_ok, .auth_fail => true,
            else => false,
        };
    }
};

// ============================================================================
// Status Code
// ============================================================================

pub const StatusCode = enum(u16) {
    ok = 200,
    created = 201,
    accepted = 202,
    bad_request = 400,
    unauthorized = 401,
    forbidden = 403,
    not_found = 404,
    conflict = 409,
    too_large = 413,
    rate_limited = 429,
    internal_error = 500,
    unavailable = 503,

    pub fn isSuccess(self: StatusCode) bool {
        return @intFromEnum(self) < 400;
    }

    pub fn isClientError(self: StatusCode) bool {
        const code = @intFromEnum(self);
        return code >= 400 and code < 500;
    }

    pub fn isServerError(self: StatusCode) bool {
        return @intFromEnum(self) >= 500;
    }
};

// ============================================================================
// Message Flags
// ============================================================================

pub const MessageFlags = packed struct {
    compressed: bool = false,
    encrypted: bool = false,
    urgent: bool = false,
    requires_ack: bool = false,
    is_fragment: bool = false,
    has_metadata: bool = false,
    _reserved1: bool = false,
    _reserved2: bool = false,
};

// ============================================================================
// Message Header
// ============================================================================

pub const MessageHeader = struct {
    magic: u32,
    version: u8,
    msg_type: MessageType,
    flags: MessageFlags,
    sequence: u32,
    payload_len: u32,
    checksum: u32,

    pub fn init(msg_type: MessageType, payload_len: u32) MessageHeader {
        return MessageHeader{
            .magic = MAGIC,
            .version = VERSION,
            .msg_type = msg_type,
            .flags = .{},
            .sequence = 0,
            .payload_len = payload_len,
            .checksum = 0,
        };
    }

    pub fn isValid(self: *const MessageHeader) bool {
        if (self.magic != MAGIC) return false;
        if (self.version != VERSION) return false;
        if (self.payload_len > MAX_PAYLOAD) return false;
        return true;
    }

    pub fn totalSize(self: *const MessageHeader) u32 {
        return HEADER_SIZE + self.payload_len;
    }
};

// ============================================================================
// Message — Complete protocol message
// ============================================================================

pub const Message = struct {
    header: MessageHeader,
    payload: []const u8,
    metadata: ?std.StringHashMap([]const u8),

    pub fn init(msg_type: MessageType, payload: []const u8) Message {
        return Message{
            .header = MessageHeader.init(msg_type, @intCast(payload.len)),
            .payload = payload,
            .metadata = null,
        };
    }

    pub fn ping() Message {
        return Message.init(.ping, "");
    }

    pub fn pong() Message {
        return Message.init(.pong, "");
    }

    pub fn heartbeat() Message {
        return Message.init(.heartbeat, "");
    }

    pub fn close() Message {
        return Message.init(.close, "");
    }

    pub fn request(payload: []const u8) Message {
        return Message.init(.request, payload);
    }

    pub fn response(payload: []const u8) Message {
        return Message.init(.response, payload);
    }

    pub fn event(payload: []const u8) Message {
        return Message.init(.event, payload);
    }

    pub fn withFlag(self: *Message, comptime field_name: []const u8) void {
        @field(self.header.flags, field_name) = true;
    }

    pub fn payloadLen(self: *const Message) usize {
        return self.payload.len;
    }

    pub fn isControl(self: *const Message) bool {
        return self.header.msg_type.isControl();
    }
};

// ============================================================================
// Protocol Statistics
// ============================================================================

pub const ProtocolStats = struct {
    messages_sent: u64,
    messages_received: u64,
    bytes_sent: u64,
    bytes_received: u64,
    errors: u64,
    pings_sent: u64,
    pongs_received: u64,
    avg_latency_ms: f64,

    pub fn init() ProtocolStats {
        return ProtocolStats{
            .messages_sent = 0,
            .messages_received = 0,
            .bytes_sent = 0,
            .bytes_received = 0,
            .errors = 0,
            .pings_sent = 0,
            .pongs_received = 0,
            .avg_latency_ms = 0,
        };
    }

    pub fn totalMessages(self: *const ProtocolStats) u64 {
        return self.messages_sent + self.messages_received;
    }

    pub fn totalBytes(self: *const ProtocolStats) u64 {
        return self.bytes_sent + self.bytes_received;
    }

    pub fn errorRate(self: *const ProtocolStats) f64 {
        const total = self.totalMessages();
        if (total == 0) return 0;
        return @as(f64, @floatFromInt(self.errors)) / @as(f64, @floatFromInt(total)) * 100.0;
    }
};

// ============================================================================
// Connection State
// ============================================================================

pub const ConnectionState = enum {
    disconnected,
    connecting,
    authenticating,
    connected,
    draining,
    closing,
    closed,
    error_state,

    pub fn isActive(self: ConnectionState) bool {
        return self == .connected or self == .authenticating;
    }

    pub fn canSend(self: ConnectionState) bool {
        return self == .connected;
    }

    pub fn name(self: ConnectionState) []const u8 {
        return switch (self) {
            .disconnected => "disconnected",
            .connecting => "connecting",
            .authenticating => "authenticating",
            .connected => "connected",
            .draining => "draining",
            .closing => "closing",
            .closed => "closed",
            .error_state => "error",
        };
    }
};

// ============================================================================
// Connection Info
// ============================================================================

pub const ConnectionInfo = struct {
    id: u64,
    state: ConnectionState,
    remote_addr: []const u8,
    local_addr: []const u8,
    connected_at: i64,
    last_activity: i64,
    stats: ProtocolStats,

    pub fn init(id: u64, remote: []const u8) ConnectionInfo {
        return ConnectionInfo{
            .id = id,
            .state = .disconnected,
            .remote_addr = remote,
            .local_addr = "",
            .connected_at = 0,
            .last_activity = 0,
            .stats = ProtocolStats.init(),
        };
    }

    pub fn uptime(self: *const ConnectionInfo) i64 {
        if (self.connected_at == 0) return 0;
        return std.time.milliTimestamp() - self.connected_at;
    }

    pub fn idleTime(self: *const ConnectionInfo) i64 {
        if (self.last_activity == 0) return 0;
        return std.time.milliTimestamp() - self.last_activity;
    }
};

// ============================================================================
// Checksum
// ============================================================================

pub fn computeChecksum(data: []const u8) u32 {
    var hash: u32 = 5381;
    for (data) |byte| {
        hash = ((hash << 5) +% hash) +% byte;
    }
    return hash;
}

// ============================================================================
// Tests
// ============================================================================

test "message type names" {
    try testing.expectEqualStrings("PING", MessageType.ping.name());
    try testing.expectEqualStrings("REQUEST", MessageType.request.name());
    try testing.expectEqualStrings("CLOSE", MessageType.close.name());
}

test "message type classification" {
    try testing.expect(MessageType.ping.isControl());
    try testing.expect(MessageType.pong.isControl());
    try testing.expect(MessageType.heartbeat.isControl());
    try testing.expect(!MessageType.request.isControl());
    try testing.expect(MessageType.auth.isAuth());
    try testing.expect(!MessageType.ping.isAuth());
}

test "status codes" {
    try testing.expect(StatusCode.ok.isSuccess());
    try testing.expect(StatusCode.created.isSuccess());
    try testing.expect(!StatusCode.bad_request.isSuccess());
    try testing.expect(StatusCode.bad_request.isClientError());
    try testing.expect(StatusCode.unauthorized.isClientError());
    try testing.expect(!StatusCode.internal_error.isClientError());
    try testing.expect(StatusCode.internal_error.isServerError());
}

test "message header" {
    const header = MessageHeader.init(.request, 100);
    try testing.expectEqual(MAGIC, header.magic);
    try testing.expectEqual(VERSION, header.version);
    try testing.expectEqual(MessageType.request, header.msg_type);
    try testing.expectEqual(@as(u32, 100), header.payload_len);
    try testing.expect(header.isValid());
    try testing.expectEqual(@as(u32, HEADER_SIZE + 100), header.totalSize());
}

test "message factories" {
    const ping = Message.ping();
    try testing.expectEqual(MessageType.ping, ping.header.msg_type);
    try testing.expect(ping.isControl());

    const pong = Message.pong();
    try testing.expectEqual(MessageType.pong, pong.header.msg_type);

    const hb = Message.heartbeat();
    try testing.expectEqual(MessageType.heartbeat, hb.header.msg_type);

    const cl = Message.close();
    try testing.expectEqual(MessageType.close, cl.header.msg_type);

    const req = Message.request("hello");
    try testing.expectEqual(MessageType.request, req.header.msg_type);
    try testing.expectEqual(@as(usize, 5), req.payloadLen());
    try testing.expect(!req.isControl());
}

test "protocol stats" {
    var stats = ProtocolStats.init();
    try testing.expectEqual(@as(u64, 0), stats.totalMessages());
    try testing.expectEqual(@as(u64, 0), stats.totalBytes());
    try testing.expect(stats.errorRate() == 0.0);

    stats.messages_sent = 100;
    stats.messages_received = 50;
    stats.errors = 5;
    try testing.expectEqual(@as(u64, 150), stats.totalMessages());
}

test "connection state" {
    try testing.expect(ConnectionState.connected.isActive());
    try testing.expect(ConnectionState.connected.canSend());
    try testing.expect(!ConnectionState.disconnected.isActive());
    try testing.expect(!ConnectionState.disconnected.canSend());
    try testing.expectEqualStrings("connected", ConnectionState.connected.name());
}

test "connection info" {
    const conn = ConnectionInfo.init(1, "127.0.0.1:8080");
    try testing.expectEqual(@as(u64, 1), conn.id);
    try testing.expectEqual(ConnectionState.disconnected, conn.state);
    try testing.expectEqualStrings("127.0.0.1:8080", conn.remote_addr);
}

test "checksum" {
    const c1 = computeChecksum("hello");
    const c2 = computeChecksum("world");
    try testing.expect(c1 != c2);

    const c3 = computeChecksum("hello");
    try testing.expect(c1 == c3); // Deterministic
}

test "message flags" {
    var msg = Message.request("test");
    try testing.expect(!msg.header.flags.compressed);
    msg.withFlag("compressed");
    try testing.expect(msg.header.flags.compressed);
}

test "header invalid magic" {
    var header = MessageHeader.init(.request, 0);
    header.magic = 0xDEAD;
    try testing.expect(!header.isValid());
}

test "header invalid payload" {
    var header = MessageHeader.init(.request, MAX_PAYLOAD + 1);
    try testing.expect(!header.isValid());
}
