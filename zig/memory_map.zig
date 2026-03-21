const std = @import("std");

/// High-Performance memory-mapped IPC buffers to bypass domain sockets for massive AST payloads.
/// This matches the Parallelengine.md mandate for zero-copy Python ingestion.

pub const MmapBuffer = struct {
    file: std.fs.File,
    memory: []align(std.mem.page_size) u8,
    size: usize,

    pub fn init(path: []const u8, size: usize) !MmapBuffer {
        const file = try std.fs.cwd().createFile(path, .{
            .read = true,
            .truncate = true,
            .exclusive = false,
        });
        
        try file.setEndPos(size);
        
        const memory = try std.posix.mmap(
            null,
            size,
            std.posix.PROT.READ | std.posix.PROT.WRITE,
            std.posix.MAP.SHARED,
            file.handle,
            0,
        );

        return MmapBuffer{
            .file = file,
            .memory = memory,
            .size = size,
        };
    }

    pub fn write_payload(self: *MmapBuffer, data: []const u8) !void {
        if (data.len > self.size) return error.PayloadTooLarge;
        @memcpy(self.memory[0..data.len], data);
    }

    pub fn deinit(self: *MmapBuffer) void {
        std.posix.munmap(self.memory);
        self.file.close();
    }
};

export fn z_mmap_init(path_ptr: [*c]const u8, path_len: usize, size: usize) ?*MmapBuffer {
    const allocator = std.heap.page_allocator;
    const path = path_ptr[0..path_len];
    
    const buffer = allocator.create(MmapBuffer) catch return null;
    buffer.* = MmapBuffer.init(path, size) catch {
        allocator.destroy(buffer);
        return null;
    };
    return buffer;
}

export fn z_mmap_write(buffer: ?*MmapBuffer, data_ptr: [*c]const u8, data_len: usize) bool {
    if (buffer) |buf| {
        buf.write_payload(data_ptr[0..data_len]) catch return false;
        return true;
    }
    return false;
}

export fn z_mmap_deinit(buffer: ?*MmapBuffer) void {
    if (buffer) |buf| {
        buf.deinit();
        std.heap.page_allocator.destroy(buf);
    }
}
