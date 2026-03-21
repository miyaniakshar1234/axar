// ============================================================================
// AXAR Zig Filesystem Crawler — High-performance directory traversal
// From Parallelengine.md: "Zig for maximum throughput"
// the character of your code. the character of you.
// ============================================================================

const std = @import("std");
const fs = std.fs;
const mem = std.mem;

// ============================================================================
// Filesystem Node Representation
// ============================================================================

/// Represents a single filesystem entry with all metadata
pub const FsNode = struct {
    /// File or directory name
    name: [256]u8,
    name_len: u16,
    /// Full path
    path: [4096]u8,
    path_len: u16,
    /// Node type
    kind: NodeKind,
    /// File size in bytes
    size_bytes: u64,
    /// Depth from scan root
    depth: u16,
    /// Last modification time (unix timestamp)
    mtime: i64,
    /// File extension hash for fast language detection
    ext_hash: u32,
    /// Language detected from extension
    language: Language,
    /// Whether this is a project root indicator
    is_project_marker: bool,
    /// Whether this node should be excluded from backup
    is_backup_excluded: bool,
    /// Permission bits (on Unix)
    permissions: u32,

    pub fn get_name(self: *const FsNode) []const u8 {
        return self.name[0..self.name_len];
    }

    pub fn get_path(self: *const FsNode) []const u8 {
        return self.path[0..self.path_len];
    }
};

pub const NodeKind = enum(u8) {
    file = 0,
    directory = 1,
    symlink = 2,
    special = 3,
    unknown = 255,
};

/// Programming language detection from file extension
pub const Language = enum(u8) {
    unknown = 0,
    rust = 1,
    python = 2,
    javascript = 3,
    typescript = 4,
    go_lang = 5,
    java = 6,
    csharp = 7,
    cpp = 8,
    c = 9,
    ruby = 10,
    php = 11,
    swift = 12,
    kotlin = 13,
    zig_lang = 14,
    lua_lang = 15,
    dart = 16,
    elixir = 17,
    haskell = 18,
    ocaml = 19,
    sql = 20,
    shell = 21,
    html = 22,
    css = 23,
    yaml = 24,
    toml = 25,
    json = 26,
    markdown = 27,
    protobuf = 28,
    dockerfile = 29,

    pub fn display_name(self: Language) []const u8 {
        return switch (self) {
            .unknown => "Unknown",
            .rust => "Rust",
            .python => "Python",
            .javascript => "JavaScript",
            .typescript => "TypeScript",
            .go_lang => "Go",
            .java => "Java",
            .csharp => "C#",
            .cpp => "C++",
            .c => "C",
            .ruby => "Ruby",
            .php => "PHP",
            .swift => "Swift",
            .kotlin => "Kotlin",
            .zig_lang => "Zig",
            .lua_lang => "Lua",
            .dart => "Dart",
            .elixir => "Elixir",
            .haskell => "Haskell",
            .ocaml => "OCaml",
            .sql => "SQL",
            .shell => "Shell",
            .html => "HTML",
            .css => "CSS",
            .yaml => "YAML",
            .toml => "TOML",
            .json => "JSON",
            .markdown => "Markdown",
            .protobuf => "Protobuf",
            .dockerfile => "Docker",
        };
    }

    /// Check if this language is a "code" language (not markup/config)
    pub fn is_code(self: Language) bool {
        return switch (self) {
            .rust, .python, .javascript, .typescript, .go_lang,
            .java, .csharp, .cpp, .c, .ruby, .php, .swift,
            .kotlin, .zig_lang, .lua_lang, .dart, .elixir,
            .haskell, .ocaml, .sql, .shell => true,
            else => false,
        };
    }

    /// Get GitHub linguist color for this language (RGB packed)
    pub fn color_rgb(self: Language) u32 {
        return switch (self) {
            .rust => 0xCE422B,
            .python => 0x4B8BBE,
            .javascript => 0xF7DF1E,
            .typescript => 0x3178C6,
            .go_lang => 0x00ADD8,
            .java => 0xE76F00,
            .csharp => 0x68217A,
            .cpp => 0x659AD2,
            .c => 0x555555,
            .ruby => 0xCC342D,
            .php => 0x8892BF,
            .swift => 0xFA7343,
            .kotlin => 0x7F52FF,
            .zig_lang => 0xF7A41D,
            .lua_lang => 0x000080,
            .dart => 0x54C5F8,
            .elixir => 0x6E4A7E,
            .haskell => 0x5D4F85,
            .ocaml => 0x3BE133,
            .sql => 0xE38C00,
            .shell => 0x4EAA25,
            else => 0x808080,
        };
    }
};

/// Detect language from file extension using comptime hash table
pub fn detect_language_from_ext(ext: []const u8) Language {
    const map = comptime blk: {
        const entries = [_]struct { ext: []const u8, lang: Language }{
            .{ .ext = "rs", .lang = .rust },
            .{ .ext = "py", .lang = .python },
            .{ .ext = "pyw", .lang = .python },
            .{ .ext = "pyi", .lang = .python },
            .{ .ext = "js", .lang = .javascript },
            .{ .ext = "mjs", .lang = .javascript },
            .{ .ext = "cjs", .lang = .javascript },
            .{ .ext = "jsx", .lang = .javascript },
            .{ .ext = "ts", .lang = .typescript },
            .{ .ext = "tsx", .lang = .typescript },
            .{ .ext = "mts", .lang = .typescript },
            .{ .ext = "go", .lang = .go_lang },
            .{ .ext = "java", .lang = .java },
            .{ .ext = "cs", .lang = .csharp },
            .{ .ext = "cpp", .lang = .cpp },
            .{ .ext = "cc", .lang = .cpp },
            .{ .ext = "cxx", .lang = .cpp },
            .{ .ext = "c", .lang = .c },
            .{ .ext = "h", .lang = .c },
            .{ .ext = "hpp", .lang = .cpp },
            .{ .ext = "rb", .lang = .ruby },
            .{ .ext = "php", .lang = .php },
            .{ .ext = "swift", .lang = .swift },
            .{ .ext = "kt", .lang = .kotlin },
            .{ .ext = "kts", .lang = .kotlin },
            .{ .ext = "zig", .lang = .zig_lang },
            .{ .ext = "lua", .lang = .lua_lang },
            .{ .ext = "dart", .lang = .dart },
            .{ .ext = "ex", .lang = .elixir },
            .{ .ext = "exs", .lang = .elixir },
            .{ .ext = "hs", .lang = .haskell },
            .{ .ext = "ml", .lang = .ocaml },
            .{ .ext = "sql", .lang = .sql },
            .{ .ext = "sh", .lang = .shell },
            .{ .ext = "bash", .lang = .shell },
            .{ .ext = "zsh", .lang = .shell },
            .{ .ext = "html", .lang = .html },
            .{ .ext = "htm", .lang = .html },
            .{ .ext = "css", .lang = .css },
            .{ .ext = "scss", .lang = .css },
            .{ .ext = "yaml", .lang = .yaml },
            .{ .ext = "yml", .lang = .yaml },
            .{ .ext = "toml", .lang = .toml },
            .{ .ext = "json", .lang = .json },
            .{ .ext = "md", .lang = .markdown },
            .{ .ext = "proto", .lang = .protobuf },
        };
        break :blk entries;
    };

    for (map) |entry| {
        if (mem.eql(u8, ext, entry.ext)) {
            return entry.lang;
        }
    }
    return .unknown;
}

// ============================================================================
// Project Detection Markers
// ============================================================================

/// Project marker files and their associated language/framework
pub const ProjectMarker = struct {
    filename: []const u8,
    language: Language,
    framework: ?[]const u8,
    project_type: ProjectType,
    confidence: f32,
};

pub const ProjectType = enum(u8) {
    application = 0,
    library = 1,
    api = 2,
    website = 3,
    cli_tool = 4,
    plugin = 5,
    script = 6,
    unknown = 255,
};

/// Comptime-initialized project detection markers
pub const project_markers = [_]ProjectMarker{
    .{ .filename = "Cargo.toml", .language = .rust, .framework = null, .project_type = .application, .confidence = 0.95 },
    .{ .filename = "package.json", .language = .javascript, .framework = null, .project_type = .application, .confidence = 0.90 },
    .{ .filename = "tsconfig.json", .language = .typescript, .framework = null, .project_type = .application, .confidence = 0.85 },
    .{ .filename = "go.mod", .language = .go_lang, .framework = null, .project_type = .application, .confidence = 0.95 },
    .{ .filename = "pyproject.toml", .language = .python, .framework = null, .project_type = .library, .confidence = 0.90 },
    .{ .filename = "setup.py", .language = .python, .framework = null, .project_type = .library, .confidence = 0.85 },
    .{ .filename = "requirements.txt", .language = .python, .framework = null, .project_type = .application, .confidence = 0.70 },
    .{ .filename = "build.zig", .language = .zig_lang, .framework = null, .project_type = .application, .confidence = 0.95 },
    .{ .filename = "pom.xml", .language = .java, .framework = "Maven", .project_type = .application, .confidence = 0.90 },
    .{ .filename = "build.gradle", .language = .java, .framework = "Gradle", .project_type = .application, .confidence = 0.90 },
    .{ .filename = "Gemfile", .language = .ruby, .framework = null, .project_type = .application, .confidence = 0.85 },
    .{ .filename = "composer.json", .language = .php, .framework = null, .project_type = .application, .confidence = 0.85 },
    .{ .filename = "CMakeLists.txt", .language = .cpp, .framework = "CMake", .project_type = .application, .confidence = 0.85 },
    .{ .filename = "Makefile", .language = .c, .framework = null, .project_type = .application, .confidence = 0.60 },
    .{ .filename = "mix.exs", .language = .elixir, .framework = null, .project_type = .application, .confidence = 0.95 },
    .{ .filename = "Package.swift", .language = .swift, .framework = null, .project_type = .application, .confidence = 0.95 },
    .{ .filename = "pubspec.yaml", .language = .dart, .framework = "Flutter", .project_type = .application, .confidence = 0.90 },
    .{ .filename = "stack.yaml", .language = .haskell, .framework = "Stack", .project_type = .application, .confidence = 0.95 },
    .{ .filename = "next.config.js", .language = .typescript, .framework = "Next.js", .project_type = .website, .confidence = 0.95 },
    .{ .filename = "angular.json", .language = .typescript, .framework = "Angular", .project_type = .website, .confidence = 0.95 },
    .{ .filename = "nuxt.config.ts", .language = .typescript, .framework = "Nuxt", .project_type = .website, .confidence = 0.95 },
    .{ .filename = "svelte.config.js", .language = .javascript, .framework = "Svelte", .project_type = .website, .confidence = 0.95 },
    .{ .filename = "manage.py", .language = .python, .framework = "Django", .project_type = .website, .confidence = 0.95 },
};

/// Space item directories that can be cleaned up
pub const SpaceItemRule = struct {
    dir_name: []const u8,
    can_restore: bool,
    restore_command: ?[]const u8,
    typical_size_mb: u32,
};

pub const space_item_rules = [_]SpaceItemRule{
    .{ .dir_name = "node_modules", .can_restore = true, .restore_command = "npm install", .typical_size_mb = 200 },
    .{ .dir_name = ".venv", .can_restore = true, .restore_command = "python -m venv .venv", .typical_size_mb = 50 },
    .{ .dir_name = "venv", .can_restore = true, .restore_command = "python -m venv venv", .typical_size_mb = 50 },
    .{ .dir_name = "target", .can_restore = true, .restore_command = "cargo build", .typical_size_mb = 500 },
    .{ .dir_name = "__pycache__", .can_restore = false, .restore_command = null, .typical_size_mb = 5 },
    .{ .dir_name = ".tox", .can_restore = false, .restore_command = null, .typical_size_mb = 100 },
    .{ .dir_name = "dist", .can_restore = true, .restore_command = "npm run build", .typical_size_mb = 20 },
    .{ .dir_name = "build", .can_restore = true, .restore_command = null, .typical_size_mb = 50 },
    .{ .dir_name = ".next", .can_restore = true, .restore_command = "npm run build", .typical_size_mb = 100 },
    .{ .dir_name = ".nuxt", .can_restore = true, .restore_command = "npm run build", .typical_size_mb = 50 },
    .{ .dir_name = "Pods", .can_restore = true, .restore_command = "pod install", .typical_size_mb = 100 },
    .{ .dir_name = ".gradle", .can_restore = false, .restore_command = null, .typical_size_mb = 200 },
    .{ .dir_name = "obj", .can_restore = true, .restore_command = "dotnet restore", .typical_size_mb = 20 },
    .{ .dir_name = ".DS_Store", .can_restore = false, .restore_command = null, .typical_size_mb = 0 },
    .{ .dir_name = "Thumbs.db", .can_restore = false, .restore_command = null, .typical_size_mb = 0 },
};

// ============================================================================
// Scan Statistics
// ============================================================================

/// Accumulated statistics during a filesystem scan
pub const ScanStats = struct {
    dirs_scanned: u64,
    files_scanned: u64,
    total_bytes: u64,
    symlinks_skipped: u32,
    errors: u32,
    projects_found: u32,
    space_items_found: u32,
    max_depth_reached: u16,

    /// Language line count tallies
    lines_by_language: [30]u64,
    files_by_language: [30]u32,
    bytes_by_language: [30]u64,

    pub fn init() ScanStats {
        return ScanStats{
            .dirs_scanned = 0,
            .files_scanned = 0,
            .total_bytes = 0,
            .symlinks_skipped = 0,
            .errors = 0,
            .projects_found = 0,
            .space_items_found = 0,
            .max_depth_reached = 0,
            .lines_by_language = [_]u64{0} ** 30,
            .files_by_language = [_]u32{0} ** 30,
            .bytes_by_language = [_]u64{0} ** 30,
        };
    }

    pub fn record_file(self: *ScanStats, lang: Language, size: u64) void {
        const idx = @intFromEnum(lang);
        if (idx < 30) {
            self.files_by_language[idx] += 1;
            self.bytes_by_language[idx] += size;
        }
        self.files_scanned += 1;
        self.total_bytes += size;
    }

    pub fn record_dir(self: *ScanStats, depth: u16) void {
        self.dirs_scanned += 1;
        if (depth > self.max_depth_reached) {
            self.max_depth_reached = depth;
        }
    }

    pub fn total_code_files(self: *const ScanStats) u32 {
        var total: u32 = 0;
        for (0..30) |i| {
            const lang: Language = @enumFromInt(i);
            if (lang.is_code()) {
                total += self.files_by_language[i];
            }
        }
        return total;
    }

    pub fn total_code_bytes(self: *const ScanStats) u64 {
        var total: u64 = 0;
        for (0..30) |i| {
            const lang: Language = @enumFromInt(i);
            if (lang.is_code()) {
                total += self.bytes_by_language[i];
            }
        }
        return total;
    }

    /// Get dominant language (most files)
    pub fn dominant_language(self: *const ScanStats) Language {
        var max_idx: usize = 0;
        var max_files: u32 = 0;
        for (0..30) |i| {
            if (self.files_by_language[i] > max_files) {
                max_files = self.files_by_language[i];
                max_idx = i;
            }
        }
        return @enumFromInt(max_idx);
    }
};

// ============================================================================
// Drive Information
// ============================================================================

/// Information about a storage drive/volume
pub const DriveInfo = struct {
    mount_point: [256]u8,
    mount_len: u16,
    label: [128]u8,
    label_len: u16,
    filesystem_type: FsType,
    total_bytes: u64,
    free_bytes: u64,
    is_removable: bool,
    is_network: bool,
    is_ssd: bool,

    pub fn used_bytes(self: *const DriveInfo) u64 {
        return self.total_bytes -| self.free_bytes;
    }

    pub fn used_percentage(self: *const DriveInfo) f64 {
        if (self.total_bytes == 0) return 0.0;
        return @as(f64, @floatFromInt(self.used_bytes())) / @as(f64, @floatFromInt(self.total_bytes)) * 100.0;
    }

    pub fn get_mount(self: *const DriveInfo) []const u8 {
        return self.mount_point[0..self.mount_len];
    }

    pub fn get_label(self: *const DriveInfo) []const u8 {
        return self.label[0..self.label_len];
    }
};

pub const FsType = enum(u8) {
    ntfs = 0,
    fat32 = 1,
    exfat = 2,
    ext4 = 3,
    btrfs = 4,
    xfs = 5,
    zfs = 6,
    apfs = 7,
    hfs_plus = 8,
    unknown = 255,

    pub fn display_name(self: FsType) []const u8 {
        return switch (self) {
            .ntfs => "NTFS",
            .fat32 => "FAT32",
            .exfat => "exFAT",
            .ext4 => "ext4",
            .btrfs => "Btrfs",
            .xfs => "XFS",
            .zfs => "ZFS",
            .apfs => "APFS",
            .hfs_plus => "HFS+",
            .unknown => "Unknown",
        };
    }

    pub fn max_file_size(self: FsType) u64 {
        return switch (self) {
            .fat32 => 4 * 1024 * 1024 * 1024 - 1, // 4GB - 1
            .ntfs => 16 * 1024 * 1024 * 1024 * 1024, // 16TB
            .ext4 => 16 * 1024 * 1024 * 1024 * 1024, // 16TB
            else => std.math.maxInt(u64),
        };
    }
};

// ============================================================================
// File Content Analysis — Fast line counting (SIMD-ready)
// ============================================================================

/// Count lines in a byte buffer using fast newline scanning
pub fn count_lines(buffer: []const u8) u64 {
    var count: u64 = 0;
    for (buffer) |byte| {
        if (byte == '\n') count += 1;
    }
    // If buffer not empty and doesn't end with newline, count last line
    if (buffer.len > 0 and buffer[buffer.len - 1] != '\n') {
        count += 1;
    }
    return count;
}

/// Count lines, blank lines, and comment lines for a language
pub const LineCount = struct {
    total: u64,
    code: u64,
    blank: u64,
    comment: u64,
};

pub fn count_lines_detailed(buffer: []const u8, lang: Language) LineCount {
    var result = LineCount{ .total = 0, .code = 0, .blank = 0, .comment = 0 };
    var in_block_comment = false;
    var line_start: usize = 0;

    const comment_prefix: ?[]const u8 = switch (lang) {
        .rust, .go_lang, .java, .csharp, .cpp, .c, .javascript,
        .typescript, .swift, .kotlin, .dart, .protobuf => "//",
        .python, .ruby, .shell => "#",
        .lua_lang => "--",
        .sql => "--",
        .haskell => "--",
        .html, .css => null,
        else => null,
    };

    for (buffer, 0..) |byte, i| {
        if (byte == '\n' or i == buffer.len - 1) {
            const line_end = if (byte == '\n') i else i + 1;
            const line = buffer[line_start..line_end];
            result.total += 1;

            // Check if line is blank
            var is_blank = true;
            for (line) |ch| {
                if (ch != ' ' and ch != '\t' and ch != '\r' and ch != '\n') {
                    is_blank = false;
                    break;
                }
            }

            if (is_blank) {
                result.blank += 1;
            } else if (in_block_comment) {
                result.comment += 1;
                // Check for end of block comment
                if (mem.indexOf(u8, line, "*/")) |_| {
                    in_block_comment = false;
                }
            } else if (comment_prefix) |prefix| {
                // Check single-line comment
                const trimmed = mem.trimLeft(u8, line, " \t");
                if (mem.startsWith(u8, trimmed, prefix)) {
                    result.comment += 1;
                } else {
                    result.code += 1;
                    // Check for start of block comment
                    if (mem.indexOf(u8, line, "/*")) |_| {
                        if (mem.indexOf(u8, line, "*/") == null) {
                            in_block_comment = true;
                        }
                    }
                }
            } else {
                result.code += 1;
            }

            line_start = i + 1;
        }
    }

    return result;
}

// ============================================================================
// Utility Functions
// ============================================================================

/// Format bytes into human-readable string using static buffer
pub fn format_bytes(bytes: u64) [16]u8 {
    var buf: [16]u8 = [_]u8{0} ** 16;
    const units = [_][]const u8{ "B", "KB", "MB", "GB", "TB" };
    var value: f64 = @floatFromInt(bytes);
    var unit_idx: usize = 0;

    while (value >= 1024.0 and unit_idx < units.len - 1) {
        value /= 1024.0;
        unit_idx += 1;
    }

    // Simple decimal formatting into the static buffer
    const int_part: u64 = @intFromFloat(value);
    const frac_part: u64 = @intFromFloat((value - @as(f64, @floatFromInt(int_part))) * 10.0);

    var pos: usize = 0;
    // Write integer part
    if (int_part == 0) {
        buf[pos] = '0';
        pos += 1;
    } else {
        var temp: [20]u8 = undefined;
        var temp_len: usize = 0;
        var n = int_part;
        while (n > 0) {
            temp[temp_len] = @intCast(n % 10 + '0');
            temp_len += 1;
            n /= 10;
        }
        var j = temp_len;
        while (j > 0) {
            j -= 1;
            buf[pos] = temp[j];
            pos += 1;
        }
    }

    // Write decimal
    if (unit_idx > 0) {
        buf[pos] = '.';
        pos += 1;
        buf[pos] = @intCast(frac_part + '0');
        pos += 1;
    }

    // Write space
    buf[pos] = ' ';
    pos += 1;

    // Write unit
    for (units[unit_idx]) |ch| {
        buf[pos] = ch;
        pos += 1;
    }

    return buf;
}

/// FNV-1a hash for fast string comparison (comptime-able)
pub fn fnv1a_hash(data: []const u8) u32 {
    var hash: u32 = 2166136261;
    for (data) |byte| {
        hash ^= byte;
        hash *%= 16777619;
    }
    return hash;
}

/// Check if a filename matches any of the known exclusion patterns
pub fn is_excluded_dir(name: []const u8) bool {
    const exclusions = [_][]const u8{
        "node_modules", ".git", ".svn", ".hg", "__pycache__",
        ".tox", ".venv", "venv", ".env", "target",
        "System Volume Information", "$RECYCLE.BIN",
        ".Trash-1000", "lost+found",
    };
    for (exclusions) |exc| {
        if (mem.eql(u8, name, exc)) return true;
    }
    return false;
}

/// Check if a file should be excluded from analysis
pub fn is_excluded_file(name: []const u8) bool {
    const exclusions = [_][]const u8{
        ".DS_Store", "Thumbs.db", "desktop.ini",
        ".gitkeep", ".npmrc", ".yarnrc",
    };
    for (exclusions) |exc| {
        if (mem.eql(u8, name, exc)) return true;
    }
    return false;
}

/// Get file extension from a filename
pub fn get_extension(name: []const u8) ?[]const u8 {
    var i = name.len;
    while (i > 0) {
        i -= 1;
        if (name[i] == '.') {
            if (i + 1 < name.len) {
                return name[i + 1 ..];
            }
            return null;
        }
        if (name[i] == '/' or name[i] == '\\') return null;
    }
    return null;
}

// ============================================================================
// Tests
// ============================================================================

test "detect language from extension" {
    const lang_rs = detect_language_from_ext("rs");
    try std.testing.expectEqual(Language.rust, lang_rs);

    const lang_py = detect_language_from_ext("py");
    try std.testing.expectEqual(Language.python, lang_py);

    const lang_unknown = detect_language_from_ext("xyz");
    try std.testing.expectEqual(Language.unknown, lang_unknown);
}

test "language is_code" {
    try std.testing.expect(Language.rust.is_code());
    try std.testing.expect(Language.python.is_code());
    try std.testing.expect(!Language.html.is_code());
    try std.testing.expect(!Language.json.is_code());
}

test "scan stats init" {
    var stats = ScanStats.init();
    try std.testing.expectEqual(@as(u64, 0), stats.dirs_scanned);
    try std.testing.expectEqual(@as(u64, 0), stats.files_scanned);
}

test "scan stats record" {
    var stats = ScanStats.init();
    stats.record_file(.rust, 1024);
    stats.record_file(.python, 512);
    stats.record_dir(3);
    try std.testing.expectEqual(@as(u64, 2), stats.files_scanned);
    try std.testing.expectEqual(@as(u64, 1536), stats.total_bytes);
    try std.testing.expectEqual(@as(u16, 3), stats.max_depth_reached);
}

test "count lines" {
    const data = "line1\nline2\nline3\n";
    try std.testing.expectEqual(@as(u64, 3), count_lines(data));

    const no_trailing = "line1\nline2";
    try std.testing.expectEqual(@as(u64, 2), count_lines(no_trailing));
}

test "fnv1a hash" {
    const hash1 = fnv1a_hash("hello");
    const hash2 = fnv1a_hash("world");
    try std.testing.expect(hash1 != hash2);

    // Same input = same hash
    const hash3 = fnv1a_hash("hello");
    try std.testing.expectEqual(hash1, hash3);
}

test "get extension" {
    const ext1 = get_extension("file.rs");
    try std.testing.expect(ext1 != null);
    try std.testing.expect(mem.eql(u8, ext1.?, "rs"));

    const ext2 = get_extension("noext");
    try std.testing.expect(ext2 == null);
}

test "is excluded dir" {
    try std.testing.expect(is_excluded_dir("node_modules"));
    try std.testing.expect(is_excluded_dir(".git"));
    try std.testing.expect(!is_excluded_dir("src"));
}

test "drive info used percentage" {
    var drive = DriveInfo{
        .mount_point = [_]u8{0} ** 256,
        .mount_len = 1,
        .label = [_]u8{0} ** 128,
        .label_len = 0,
        .filesystem_type = .ntfs,
        .total_bytes = 1000,
        .free_bytes = 400,
        .is_removable = false,
        .is_network = false,
        .is_ssd = true,
    };
    const pct = drive.used_percentage();
    try std.testing.expect(pct > 59.0 and pct < 61.0);
}
