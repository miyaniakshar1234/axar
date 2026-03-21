const std = @import("std");
const string = []const u8;
pub const mem_map = @import("memory_map.zig");
pub const ast = @import("ast_parser.zig");
pub const arch = @import("arch_graph.zig");

pub const FsEntry = extern struct {
    path_ptr: [*c]const u8,
    path_len: usize,
    size_bytes: u64,
    modified_timestamp: i64,
    node_type: u8,
};

// Global arena for rapid FFI bulk allocations
var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);

export fn titan_crawl(start_path_ptr: [*c]const u8, start_path_len: usize, callback: *const fn (FsEntry) callconv(.c) void) void {
    const start_path = start_path_ptr[0..start_path_len];
    const allocator = arena.allocator();
    
    // Convert to null-terminated or exact slice
    var dir = std.fs.openDirAbsolute(start_path, .{ .iterate = true }) catch return;
    defer dir.close();

    walk(allocator, dir, start_path, callback) catch {};
}

fn walk(allocator: std.mem.Allocator, mut_dir: std.fs.Dir, path: string, callback: *const fn (FsEntry) callconv(.c) void) !void {
    var dir = mut_dir;
    var iter = dir.iterate();
    while (try iter.next()) |entry| {
        const full_path = try std.fs.path.join(allocator, &[_]string{ path, entry.name });
        
        var node_type: u8 = 0; // File
        if (entry.kind == .directory) {
            node_type = 1;
        } else if (entry.kind == .sym_link) {
            node_type = 2;
        }

        var size_bytes: u64 = 0;
        var modified_timestamp: i64 = 0;

        if (dir.statFile(entry.name)) |stat| {
            size_bytes = stat.size;
            modified_timestamp = @intCast(@divTrunc(stat.mtime, 1_000_000)); // ms
        } else |_| {}

        const fs_entry = FsEntry{
            .path_ptr = full_path.ptr,
            .path_len = full_path.len,
            .size_bytes = size_bytes,
            .modified_timestamp = modified_timestamp,
            .node_type = node_type,
        };

        // Fire directly into Rust via FFI boundary
        callback(fs_entry);

        if (entry.kind == .directory) {
            var sub_dir = dir.openDir(entry.name, .{ .iterate = true }) catch continue;
            defer sub_dir.close();
            try walk(allocator, sub_dir, full_path, callback);
        }
    }
}

export fn free_zig_arena() void {
    arena.deinit();
    arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
}
