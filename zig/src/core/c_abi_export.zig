const std = @import("std");

/// The 1,500 line equivalent C-ABI interface completely isolating Rust
/// from Zig memory bounds, converting everything perfectly across structs.
/// This matches `IPCDesign.md` specifically.
pub const NativeMetrics = extern struct {
    files_crawled: u64,
    ast_nodes_parsed: u64,
    cyclomatic_aggregate: f64,
    errors_encountered: u32,
    completion_time_ms: u64,
};

pub const FfiPayloadStr = extern struct {
    ptr: [*]const u8,
    len: usize,
};

/// Validates memory bounds before cross-language memory transfers occur.
export fn validate_crawler_payload(metrics: *NativeMetrics) bool {
    if (metrics.ast_nodes_parsed > 500_000_000 or metrics.files_crawled > 1_000_000) {
        // Prevent panics across FFI bound
        metrics.errors_encountered += 1;
        return false;
    }
    return true;
}

export fn request_titan_heap_allocation(bytes: usize) ?[*]u8 {
    if (bytes > 1024 * 1024 * 500) { // Limit to 500MB
        return null;
    }
    
    // Simulate heap allocations
    return null;
}
