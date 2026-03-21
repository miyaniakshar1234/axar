// ============================================================================
// AXAR Zig HTTP Parser — Request/response parsing for web protocols
// From PRD.md: "HTTP protocol handling for API and web integrations"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const testing = std.testing;

// ============================================================================
// HTTP Method
// ============================================================================

pub const HttpMethod = enum {
    GET,
    POST,
    PUT,
    DELETE,
    PATCH,
    HEAD,
    OPTIONS,
    TRACE,
    CONNECT,

    pub fn fromString(s: []const u8) ?HttpMethod {
        if (std.mem.eql(u8, s, "GET")) return .GET;
        if (std.mem.eql(u8, s, "POST")) return .POST;
        if (std.mem.eql(u8, s, "PUT")) return .PUT;
        if (std.mem.eql(u8, s, "DELETE")) return .DELETE;
        if (std.mem.eql(u8, s, "PATCH")) return .PATCH;
        if (std.mem.eql(u8, s, "HEAD")) return .HEAD;
        if (std.mem.eql(u8, s, "OPTIONS")) return .OPTIONS;
        if (std.mem.eql(u8, s, "TRACE")) return .TRACE;
        if (std.mem.eql(u8, s, "CONNECT")) return .CONNECT;
        return null;
    }

    pub fn toString(self: HttpMethod) []const u8 {
        return switch (self) {
            .GET => "GET",
            .POST => "POST",
            .PUT => "PUT",
            .DELETE => "DELETE",
            .PATCH => "PATCH",
            .HEAD => "HEAD",
            .OPTIONS => "OPTIONS",
            .TRACE => "TRACE",
            .CONNECT => "CONNECT",
        };
    }

    pub fn hasBody(self: HttpMethod) bool {
        return switch (self) {
            .POST, .PUT, .PATCH => true,
            else => false,
        };
    }

    pub fn isSafe(self: HttpMethod) bool {
        return switch (self) {
            .GET, .HEAD, .OPTIONS, .TRACE => true,
            else => false,
        };
    }

    pub fn isIdempotent(self: HttpMethod) bool {
        return switch (self) {
            .GET, .HEAD, .PUT, .DELETE, .OPTIONS, .TRACE => true,
            else => false,
        };
    }
};

// ============================================================================
// HTTP Status
// ============================================================================

pub const HttpStatus = struct {
    code: u16,

    pub fn reasonPhrase(self: HttpStatus) []const u8 {
        return switch (self.code) {
            200 => "OK",
            201 => "Created",
            204 => "No Content",
            301 => "Moved Permanently",
            302 => "Found",
            304 => "Not Modified",
            400 => "Bad Request",
            401 => "Unauthorized",
            403 => "Forbidden",
            404 => "Not Found",
            405 => "Method Not Allowed",
            409 => "Conflict",
            429 => "Too Many Requests",
            500 => "Internal Server Error",
            502 => "Bad Gateway",
            503 => "Service Unavailable",
            504 => "Gateway Timeout",
            else => "Unknown",
        };
    }

    pub fn isSuccess(self: HttpStatus) bool {
        return self.code >= 200 and self.code < 300;
    }

    pub fn isRedirect(self: HttpStatus) bool {
        return self.code >= 300 and self.code < 400;
    }

    pub fn isClientError(self: HttpStatus) bool {
        return self.code >= 400 and self.code < 500;
    }

    pub fn isServerError(self: HttpStatus) bool {
        return self.code >= 500 and self.code < 600;
    }

    pub fn isError(self: HttpStatus) bool {
        return self.code >= 400;
    }

    pub fn category(self: HttpStatus) []const u8 {
        if (self.code < 200) return "Informational";
        if (self.code < 300) return "Success";
        if (self.code < 400) return "Redirection";
        if (self.code < 500) return "Client Error";
        return "Server Error";
    }
};

// ============================================================================
// HTTP Header
// ============================================================================

pub const HttpHeader = struct {
    name: []const u8,
    value: []const u8,
};

pub const HeaderSet = struct {
    headers: [64]HttpHeader,
    count: usize,

    pub fn init() HeaderSet {
        return HeaderSet{
            .headers = undefined,
            .count = 0,
        };
    }

    pub fn add(self: *HeaderSet, name: []const u8, value: []const u8) bool {
        if (self.count >= 64) return false;
        self.headers[self.count] = HttpHeader{ .name = name, .value = value };
        self.count += 1;
        return true;
    }

    pub fn get(self: *const HeaderSet, name: []const u8) ?[]const u8 {
        for (self.headers[0..self.count]) |h| {
            if (caseInsensitiveEq(h.name, name)) return h.value;
        }
        return null;
    }

    pub fn has(self: *const HeaderSet, name: []const u8) bool {
        return self.get(name) != null;
    }

    fn caseInsensitiveEq(a: []const u8, b: []const u8) bool {
        if (a.len != b.len) return false;
        for (a, b) |ca, cb| {
            const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
            const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
            if (la != lb) return false;
        }
        return true;
    }

    pub fn contentLength(self: *const HeaderSet) ?usize {
        const val = self.get("Content-Length") orelse self.get("content-length") orelse return null;
        var result: usize = 0;
        for (val) |c| {
            if (c >= '0' and c <= '9') {
                result = result * 10 + (c - '0');
            }
        }
        return result;
    }

    pub fn contentType(self: *const HeaderSet) ?[]const u8 {
        return self.get("Content-Type") orelse self.get("content-type");
    }
};

// ============================================================================
// HTTP Version
// ============================================================================

pub const HttpVersion = enum {
    http10,
    http11,
    http20,

    pub fn toString(self: HttpVersion) []const u8 {
        return switch (self) {
            .http10 => "HTTP/1.0",
            .http11 => "HTTP/1.1",
            .http20 => "HTTP/2.0",
        };
    }

    pub fn fromString(s: []const u8) ?HttpVersion {
        if (std.mem.eql(u8, s, "HTTP/1.0")) return .http10;
        if (std.mem.eql(u8, s, "HTTP/1.1")) return .http11;
        if (std.mem.eql(u8, s, "HTTP/2.0") or std.mem.eql(u8, s, "HTTP/2")) return .http20;
        return null;
    }
};

// ============================================================================
// HTTP Request (parsed)
// ============================================================================

pub const HttpRequest = struct {
    method: HttpMethod,
    path: []const u8,
    query: ?[]const u8,
    fragment: ?[]const u8,
    version: HttpVersion,
    headers: HeaderSet,
    body: ?[]const u8,

    pub fn host(self: *const HttpRequest) ?[]const u8 {
        return self.headers.get("Host") orelse self.headers.get("host");
    }

    pub fn contentLength(self: *const HttpRequest) ?usize {
        return self.headers.contentLength();
    }

    pub fn contentType(self: *const HttpRequest) ?[]const u8 {
        return self.headers.contentType();
    }

    pub fn isKeepAlive(self: *const HttpRequest) bool {
        if (self.headers.get("Connection")) |conn| {
            return std.mem.eql(u8, conn, "keep-alive");
        }
        return self.version == .http11;
    }
};

// ============================================================================
// HTTP Response (parsed)
// ============================================================================

pub const HttpResponse = struct {
    version: HttpVersion,
    status: HttpStatus,
    headers: HeaderSet,
    body: ?[]const u8,

    pub fn isSuccess(self: *const HttpResponse) bool {
        return self.status.isSuccess();
    }

    pub fn contentLength(self: *const HttpResponse) ?usize {
        return self.headers.contentLength();
    }

    pub fn contentType(self: *const HttpResponse) ?[]const u8 {
        return self.headers.contentType();
    }
};

// ============================================================================
// URL Parser
// ============================================================================

pub const ParsedURL = struct {
    scheme: ?[]const u8,
    host: ?[]const u8,
    port: ?u16,
    path: []const u8,
    query: ?[]const u8,
    fragment: ?[]const u8,
};

pub fn parseURL(url: []const u8) ParsedURL {
    var result = ParsedURL{
        .scheme = null,
        .host = null,
        .port = null,
        .path = url,
        .query = null,
        .fragment = null,
    };

    var rest = url;

    // Scheme
    if (std.mem.indexOf(u8, rest, "://")) |idx| {
        result.scheme = rest[0..idx];
        rest = rest[idx + 3..];
    }

    // Fragment
    if (std.mem.indexOf(u8, rest, "#")) |idx| {
        result.fragment = rest[idx + 1..];
        rest = rest[0..idx];
    }

    // Query
    if (std.mem.indexOf(u8, rest, "?")) |idx| {
        result.query = rest[idx + 1..];
        rest = rest[0..idx];
    }

    // Host and path
    if (result.scheme != null) {
        if (std.mem.indexOf(u8, rest, "/")) |idx| {
            result.host = rest[0..idx];
            result.path = rest[idx..];
        } else {
            result.host = rest;
            result.path = "/";
        }

        // Port
        if (result.host) |h| {
            if (std.mem.indexOf(u8, h, ":")) |ci| {
                const port_str = h[ci + 1..];
                var port: u16 = 0;
                for (port_str) |c| {
                    if (c >= '0' and c <= '9') {
                        port = port * 10 + @as(u16, c - '0');
                    }
                }
                if (port > 0) result.port = port;
                result.host = h[0..ci];
            }
        }
    }

    return result;
}

// ============================================================================
// MIME Type Lookup
// ============================================================================

pub fn mimeType(ext: []const u8) []const u8 {
    if (std.mem.eql(u8, ext, ".html") or std.mem.eql(u8, ext, ".htm")) return "text/html";
    if (std.mem.eql(u8, ext, ".css")) return "text/css";
    if (std.mem.eql(u8, ext, ".js")) return "application/javascript";
    if (std.mem.eql(u8, ext, ".json")) return "application/json";
    if (std.mem.eql(u8, ext, ".xml")) return "application/xml";
    if (std.mem.eql(u8, ext, ".txt")) return "text/plain";
    if (std.mem.eql(u8, ext, ".png")) return "image/png";
    if (std.mem.eql(u8, ext, ".jpg") or std.mem.eql(u8, ext, ".jpeg")) return "image/jpeg";
    if (std.mem.eql(u8, ext, ".gif")) return "image/gif";
    if (std.mem.eql(u8, ext, ".svg")) return "image/svg+xml";
    if (std.mem.eql(u8, ext, ".pdf")) return "application/pdf";
    if (std.mem.eql(u8, ext, ".zip")) return "application/zip";
    if (std.mem.eql(u8, ext, ".wasm")) return "application/wasm";
    return "application/octet-stream";
}

// ============================================================================
// Tests
// ============================================================================

test "http method from string" {
    try testing.expectEqual(HttpMethod.GET, HttpMethod.fromString("GET").?);
    try testing.expectEqual(HttpMethod.POST, HttpMethod.fromString("POST").?);
    try testing.expect(HttpMethod.fromString("INVALID") == null);
}

test "http method properties" {
    try testing.expect(HttpMethod.GET.isSafe());
    try testing.expect(!HttpMethod.POST.isSafe());
    try testing.expect(HttpMethod.POST.hasBody());
    try testing.expect(!HttpMethod.GET.hasBody());
    try testing.expect(HttpMethod.PUT.isIdempotent());
    try testing.expect(!HttpMethod.POST.isIdempotent());
}

test "http status" {
    const ok = HttpStatus{ .code = 200 };
    try testing.expect(ok.isSuccess());
    try testing.expect(!ok.isError());
    try testing.expect(std.mem.eql(u8, ok.reasonPhrase(), "OK"));

    const notFound = HttpStatus{ .code = 404 };
    try testing.expect(notFound.isClientError());
    try testing.expect(notFound.isError());

    const serverErr = HttpStatus{ .code = 500 };
    try testing.expect(serverErr.isServerError());

    const redirect = HttpStatus{ .code = 301 };
    try testing.expect(redirect.isRedirect());
}

test "header set" {
    var hs = HeaderSet.init();
    try testing.expect(hs.add("Content-Type", "application/json"));
    try testing.expect(hs.add("Content-Length", "42"));
    try testing.expect(hs.has("Content-Type"));
    try testing.expect(std.mem.eql(u8, hs.get("Content-Type").?, "application/json"));
    try testing.expectEqual(@as(usize, 42), hs.contentLength().?);
}

test "header case insensitive" {
    var hs = HeaderSet.init();
    _ = hs.add("content-type", "text/html");
    try testing.expect(hs.has("Content-Type"));
}

test "http version" {
    try testing.expectEqual(HttpVersion.http11, HttpVersion.fromString("HTTP/1.1").?);
    try testing.expect(std.mem.eql(u8, HttpVersion.http11.toString(), "HTTP/1.1"));
}

test "parse url simple" {
    const result = parseURL("/api/users?page=1#top");
    try testing.expect(std.mem.eql(u8, result.path, "/api/users"));
    try testing.expect(std.mem.eql(u8, result.query.?, "page=1"));
    try testing.expect(std.mem.eql(u8, result.fragment.?, "top"));
}

test "parse url full" {
    const result = parseURL("https://example.com:8080/api/v1?key=val");
    try testing.expect(std.mem.eql(u8, result.scheme.?, "https"));
    try testing.expect(std.mem.eql(u8, result.host.?, "example.com"));
    try testing.expectEqual(@as(u16, 8080), result.port.?);
    try testing.expect(std.mem.eql(u8, result.path, "/api/v1"));
    try testing.expect(std.mem.eql(u8, result.query.?, "key=val"));
}

test "mime types" {
    try testing.expect(std.mem.eql(u8, mimeType(".html"), "text/html"));
    try testing.expect(std.mem.eql(u8, mimeType(".json"), "application/json"));
    try testing.expect(std.mem.eql(u8, mimeType(".png"), "image/png"));
    try testing.expect(std.mem.eql(u8, mimeType(".xyz"), "application/octet-stream"));
}
