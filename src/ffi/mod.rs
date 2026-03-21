#[repr(C)]
pub struct FsEntry {
    pub path_ptr: *const u8,
    pub path_len: usize,
    pub size_bytes: u64,
    pub modified_timestamp: i64,
    pub node_type: u8, // 0 = File, 1 = Dir, 2 = Symlink
}

#[repr(C)]
pub struct DriveMetrics {
    pub total_space: u64,
    pub free_space: u64,
    pub is_nvme: bool,
}

#[repr(C)]
pub struct ScanCommand {
    pub root_ptr: *const u8,
    pub root_len: usize,
    pub depth_limit: u32,
}

extern "C" {
    pub fn titan_crawl(start_path: *const u8, start_path_len: usize, callback: extern "C" fn(FsEntry));
    pub fn free_zig_arena();
}
