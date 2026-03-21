const std = @import("std");
const fs = std.fs;

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    if (args.len < 2) {
        std.debug.print("Usage: titan-crawler <path>\n", .{});
        return;
    }

    const start_path = args[1];
    var dir = try fs.openIterableDirAbsolute(start_path, .{});
    defer dir.close();

    try walk(allocator, dir, start_path);
}

fn walk(allocator: std.mem.Allocator, dir: fs.IterableDir, path: []const u8) !void {
    var iter = dir.iterate();
    while (try iter.next()) |entry| {
        const full_path = try fs.path.join(allocator, &[_][]const u8{ path, entry.name });
        defer allocator.free(full_path);

        if (entry.kind == .directory) {
            var sub_dir = dir.dir.openIterableDir(entry.name, .{}) catch continue;
            defer sub_dir.close();
            try walk(allocator, sub_dir, full_path);
        } else {
            // Output found path for Rust orchestrator
            std.debug.print("{s}\n", .{full_path});
        }
    }
}
