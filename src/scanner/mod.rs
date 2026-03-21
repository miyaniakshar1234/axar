// ============================================================================
// AXAR Rust Scan Engine — High-performance file system scanner
// From PRD.md: "Ultra-fast recursive directory scanning with parallel I/O"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};

// ============================================================================
// Scan Status
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum ScanStatus {
    Pending,
    Running,
    Completed,
    Failed(String),
    Cancelled,
}

impl fmt::Display for ScanStatus {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ScanStatus::Pending => write!(f, "⏳ Pending"),
            ScanStatus::Running => write!(f, "🔄 Running"),
            ScanStatus::Completed => write!(f, "✅ Completed"),
            ScanStatus::Failed(e) => write!(f, "❌ Failed: {}", e),
            ScanStatus::Cancelled => write!(f, "🚫 Cancelled"),
        }
    }
}

// ============================================================================
// File Classification
// ============================================================================

#[derive(Debug, Clone, PartialEq)]
pub enum FileClass {
    Source,
    Test,
    Config,
    Documentation,
    Asset,
    Build,
    Generated,
    Binary,
    Dependency,
    Unknown,
}

impl FileClass {
    pub fn emoji(&self) -> &str {
        match self {
            FileClass::Source => "📄",
            FileClass::Test => "🧪",
            FileClass::Config => "⚙️",
            FileClass::Documentation => "📖",
            FileClass::Asset => "🖼️",
            FileClass::Build => "🏗️",
            FileClass::Generated => "🤖",
            FileClass::Binary => "📦",
            FileClass::Dependency => "📚",
            FileClass::Unknown => "❓",
        }
    }

    pub fn from_path(path: &Path) -> Self {
        let name = path.file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("")
            .to_lowercase();

        if name.contains("test") || name.contains("spec") { return FileClass::Test; }
        if name.ends_with(".md") || name.ends_with(".txt") || name.ends_with(".rst") { return FileClass::Documentation; }
        if name.ends_with(".toml") || name.ends_with(".yml") || name.ends_with(".yaml")
            || name.ends_with(".json") || name.ends_with(".ini") || name.ends_with(".cfg") { return FileClass::Config; }
        if name.ends_with(".png") || name.ends_with(".jpg") || name.ends_with(".svg")
            || name.ends_with(".gif") || name.ends_with(".ico") { return FileClass::Asset; }
        if name.ends_with(".exe") || name.ends_with(".dll") || name.ends_with(".so")
            || name.ends_with(".dylib") || name.ends_with(".o") { return FileClass::Binary; }

        let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("");
        match ext {
            "rs" | "go" | "py" | "js" | "ts" | "zig" | "lua" | "c" | "cpp" |
            "java" | "rb" | "swift" | "kt" | "cs" | "sql" => FileClass::Source,
            _ => FileClass::Unknown,
        }
    }
}

// ============================================================================
// Scan Entry — Individual file/directory record
// ============================================================================

#[derive(Debug, Clone)]
pub struct ScanEntry {
    pub path: PathBuf,
    pub name: String,
    pub extension: String,
    pub size_bytes: u64,
    pub line_count: u32,
    pub is_directory: bool,
    pub file_class: FileClass,
    pub language: String,
    pub modified: Option<SystemTime>,
    pub hash: String,
    pub depth: u32,
}

impl ScanEntry {
    pub fn new(path: PathBuf) -> Self {
        let name = path.file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("")
            .to_string();
        let extension = path.extension()
            .and_then(|e| e.to_str())
            .unwrap_or("")
            .to_string();
        let file_class = FileClass::from_path(&path);
        let language = detect_language(&extension);

        ScanEntry {
            path,
            name,
            extension,
            size_bytes: 0,
            line_count: 0,
            is_directory: false,
            file_class,
            language,
            modified: None,
            hash: String::new(),
            depth: 0,
        }
    }

    pub fn human_size(&self) -> String {
        format_bytes(self.size_bytes)
    }
}

// ============================================================================
// Scan Configuration
// ============================================================================

#[derive(Debug, Clone)]
pub struct ScanConfig {
    pub max_depth: u32,
    pub max_file_size_mb: f64,
    pub max_files: usize,
    pub skip_dirs: Vec<String>,
    pub skip_extensions: Vec<String>,
    pub include_hidden: bool,
    pub follow_symlinks: bool,
    pub count_lines: bool,
    pub compute_hashes: bool,
    pub parallel: bool,
    pub workers: usize,
}

impl Default for ScanConfig {
    fn default() -> Self {
        ScanConfig {
            max_depth: 15,
            max_file_size_mb: 50.0,
            max_files: 100_000,
            skip_dirs: vec![
                "node_modules", ".git", "target", "build", "dist",
                "__pycache__", ".venv", "venv", ".next", "vendor",
                "zig-cache", ".idea", ".vscode", "coverage", ".cache",
                "out", ".nuxt", ".tox", ".eggs", ".mypy_cache",
            ].into_iter().map(String::from).collect(),
            skip_extensions: vec![
                "exe", "dll", "so", "dylib", "o", "a",
                "zip", "tar", "gz", "7z", "rar",
            ].into_iter().map(String::from).collect(),
            include_hidden: false,
            follow_symlinks: false,
            count_lines: true,
            compute_hashes: false,
            parallel: true,
            workers: 4,
        }
    }
}

// ============================================================================
// Scan Results
// ============================================================================

#[derive(Debug, Clone)]
pub struct ScanResults {
    pub root_path: PathBuf,
    pub entries: Vec<ScanEntry>,
    pub status: ScanStatus,
    pub total_files: usize,
    pub total_dirs: usize,
    pub total_size_bytes: u64,
    pub total_lines: u64,
    pub language_stats: HashMap<String, LanguageStats>,
    pub class_stats: HashMap<String, usize>,
    pub duration: Duration,
    pub errors: Vec<String>,
    pub max_depth_reached: u32,
}

#[derive(Debug, Clone, Default)]
pub struct LanguageStats {
    pub files: usize,
    pub lines: u64,
    pub size_bytes: u64,
    pub test_files: usize,
}

impl ScanResults {
    pub fn new(root: PathBuf) -> Self {
        ScanResults {
            root_path: root,
            entries: Vec::new(),
            status: ScanStatus::Pending,
            total_files: 0,
            total_dirs: 0,
            total_size_bytes: 0,
            total_lines: 0,
            language_stats: HashMap::new(),
            class_stats: HashMap::new(),
            duration: Duration::ZERO,
            errors: Vec::new(),
            max_depth_reached: 0,
        }
    }

    pub fn add_entry(&mut self, entry: ScanEntry) {
        if entry.is_directory {
            self.total_dirs += 1;
        } else {
            self.total_files += 1;
            self.total_size_bytes += entry.size_bytes;
            self.total_lines += entry.line_count as u64;

            if !entry.language.is_empty() {
                let stats = self.language_stats.entry(entry.language.clone()).or_default();
                stats.files += 1;
                stats.lines += entry.line_count as u64;
                stats.size_bytes += entry.size_bytes;
                if entry.file_class == FileClass::Test {
                    stats.test_files += 1;
                }
            }

            let class_name = format!("{:?}", entry.file_class);
            *self.class_stats.entry(class_name).or_insert(0) += 1;
        }

        if entry.depth > self.max_depth_reached {
            self.max_depth_reached = entry.depth;
        }

        self.entries.push(entry);
    }

    pub fn files_per_second(&self) -> f64 {
        let secs = self.duration.as_secs_f64();
        if secs == 0.0 { return 0.0; }
        self.total_files as f64 / secs
    }

    pub fn human_size(&self) -> String {
        format_bytes(self.total_size_bytes)
    }

    pub fn top_languages(&self, n: usize) -> Vec<(&String, &LanguageStats)> {
        let mut langs: Vec<_> = self.language_stats.iter().collect();
        langs.sort_by(|a, b| b.1.lines.cmp(&a.1.lines));
        langs.truncate(n);
        langs
    }

    pub fn largest_files(&self, n: usize) -> Vec<&ScanEntry> {
        let mut files: Vec<_> = self.entries.iter()
            .filter(|e| !e.is_directory)
            .collect();
        files.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));
        files.truncate(n);
        files
    }
}

// ============================================================================
// Scanner Engine
// ============================================================================

pub struct Scanner {
    pub config: ScanConfig,
}

impl Scanner {
    pub fn new() -> Self {
        Scanner { config: ScanConfig::default() }
    }

    pub fn with_config(config: ScanConfig) -> Self {
        Scanner { config }
    }

    pub fn should_skip_dir(&self, name: &str) -> bool {
        if !self.config.include_hidden && name.starts_with('.') {
            return true;
        }
        self.config.skip_dirs.iter().any(|d| d == name)
    }

    pub fn should_skip_file(&self, entry: &ScanEntry) -> bool {
        if self.config.skip_extensions.contains(&entry.extension) {
            return true;
        }
        if entry.size_bytes > (self.config.max_file_size_mb * 1_048_576.0) as u64 {
            return true;
        }
        false
    }
}

impl Default for Scanner {
    fn default() -> Self { Self::new() }
}

// ============================================================================
// Report Formatting
// ============================================================================

pub fn format_scan_report(results: &ScanResults) -> String {
    let mut lines = Vec::new();

    lines.push("═".repeat(55));
    lines.push("          AXAR SCAN ENGINE REPORT".to_string());
    lines.push("═".repeat(55));
    lines.push(String::new());

    lines.push(format!("  Root:     {}", results.root_path.display()));
    lines.push(format!("  Status:   {}", results.status));
    lines.push(format!("  Duration: {:.2}s", results.duration.as_secs_f64()));
    lines.push(format!("  Speed:    {:.0} files/s", results.files_per_second()));
    lines.push(String::new());

    lines.push("  ── Summary ───────────────────────────────".to_string());
    lines.push(format!("  Files:      {}", results.total_files));
    lines.push(format!("  Dirs:       {}", results.total_dirs));
    lines.push(format!("  Size:       {}", results.human_size()));
    lines.push(format!("  Lines:      {}", results.total_lines));
    lines.push(format!("  Max Depth:  {}", results.max_depth_reached));
    lines.push(String::new());

    // Language breakdown
    let top_langs = results.top_languages(10);
    if !top_langs.is_empty() {
        lines.push("  ── Languages ─────────────────────────────".to_string());
        let total = results.total_lines.max(1) as f64;
        for (lang, stats) in &top_langs {
            let pct = stats.lines as f64 / total * 100.0;
            let bar_len = (pct / 3.0) as usize;
            let bar = format!("{}{}", "█".repeat(bar_len), "░".repeat(33_usize.saturating_sub(bar_len)));
            lines.push(format!("  {:<12} {} {:>6} ({:.0}%)", lang, bar, stats.lines, pct));
        }
        lines.push(String::new());
    }

    // File classification
    if !results.class_stats.is_empty() {
        lines.push("  ── Classification ────────────────────────".to_string());
        let mut classes: Vec<_> = results.class_stats.iter().collect();
        classes.sort_by(|a, b| b.1.cmp(a.1));
        for (class, count) in &classes {
            lines.push(format!("  {:<20} {}", class, count));
        }
        lines.push(String::new());
    }

    if !results.errors.is_empty() {
        lines.push(format!("  ⚠️ Errors: {}", results.errors.len()));
    }

    lines.push("═".repeat(55));
    lines.join("\n")
}

// ============================================================================
// Helpers
// ============================================================================

fn detect_language(ext: &str) -> String {
    match ext {
        "rs" => "Rust",
        "go" => "Go",
        "py" => "Python",
        "js" | "jsx" => "JavaScript",
        "ts" | "tsx" => "TypeScript",
        "zig" => "Zig",
        "lua" => "Lua",
        "sql" => "SQL",
        "c" | "h" => "C",
        "cpp" | "cc" | "cxx" | "hpp" => "C++",
        "java" => "Java",
        "cs" => "C#",
        "rb" => "Ruby",
        "php" => "PHP",
        "swift" => "Swift",
        "kt" => "Kotlin",
        "dart" => "Dart",
        "ex" | "exs" => "Elixir",
        _ => "",
    }.to_string()
}

fn format_bytes(bytes: u64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"];
    let mut size = bytes as f64;
    for unit in &units {
        if size < 1024.0 {
            return format!("{:.1} {}", size, unit);
        }
        size /= 1024.0;
    }
    format!("{:.1} PB", size)
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_scan_status_display() {
        assert!(format!("{}", ScanStatus::Completed).contains("Completed"));
        assert!(format!("{}", ScanStatus::Failed("err".into())).contains("err"));
    }

    #[test]
    fn test_file_class_from_path() {
        assert_eq!(FileClass::from_path(Path::new("main.rs")), FileClass::Source);
        assert_eq!(FileClass::from_path(Path::new("test_main.rs")), FileClass::Test);
        assert_eq!(FileClass::from_path(Path::new("README.md")), FileClass::Documentation);
        assert_eq!(FileClass::from_path(Path::new("config.toml")), FileClass::Config);
        assert_eq!(FileClass::from_path(Path::new("icon.png")), FileClass::Asset);
        assert_eq!(FileClass::from_path(Path::new("app.exe")), FileClass::Binary);
    }

    #[test]
    fn test_scan_entry() {
        let entry = ScanEntry::new(PathBuf::from("src/main.rs"));
        assert_eq!(entry.name, "main.rs");
        assert_eq!(entry.extension, "rs");
        assert_eq!(entry.language, "Rust");
        assert_eq!(entry.file_class, FileClass::Source);
    }

    #[test]
    fn test_scan_config_defaults() {
        let config = ScanConfig::default();
        assert_eq!(config.max_depth, 15);
        assert!(config.skip_dirs.contains(&"node_modules".to_string()));
        assert!(config.count_lines);
    }

    #[test]
    fn test_scan_results() {
        let mut results = ScanResults::new(PathBuf::from("/test"));
        let mut entry = ScanEntry::new(PathBuf::from("main.rs"));
        entry.size_bytes = 1024;
        entry.line_count = 100;
        results.add_entry(entry);

        assert_eq!(results.total_files, 1);
        assert_eq!(results.total_size_bytes, 1024);
        assert_eq!(results.total_lines, 100);
        assert!(results.language_stats.contains_key("Rust"));
    }

    #[test]
    fn test_top_languages() {
        let mut results = ScanResults::new(PathBuf::from("/test"));

        for i in 0..5 {
            let mut entry = ScanEntry::new(PathBuf::from(format!("file{}.rs", i)));
            entry.line_count = 100;
            results.add_entry(entry);
        }

        let top = results.top_languages(3);
        assert!(!top.is_empty());
        assert_eq!(top[0].0, "Rust");
    }

    #[test]
    fn test_largest_files() {
        let mut results = ScanResults::new(PathBuf::from("/test"));

        for i in 0..3 {
            let mut entry = ScanEntry::new(PathBuf::from(format!("file{}.py", i)));
            entry.size_bytes = (i as u64 + 1) * 1000;
            results.add_entry(entry);
        }

        let largest = results.largest_files(2);
        assert_eq!(largest.len(), 2);
        assert!(largest[0].size_bytes >= largest[1].size_bytes);
    }

    #[test]
    fn test_scanner_skip() {
        let scanner = Scanner::new();
        assert!(scanner.should_skip_dir("node_modules"));
        assert!(scanner.should_skip_dir(".git"));
        assert!(!scanner.should_skip_dir("src"));
    }

    #[test]
    fn test_format_bytes() {
        assert_eq!(format_bytes(500), "500.0 B");
        assert_eq!(format_bytes(1024), "1.0 KB");
        assert_eq!(format_bytes(1048576), "1.0 MB");
    }

    #[test]
    fn test_detect_language() {
        assert_eq!(detect_language("rs"), "Rust");
        assert_eq!(detect_language("go"), "Go");
        assert_eq!(detect_language("py"), "Python");
        assert_eq!(detect_language("zig"), "Zig");
        assert_eq!(detect_language("unknown"), "");
    }

    #[test]
    fn test_report() {
        let results = ScanResults::new(PathBuf::from("/test"));
        let report = format_scan_report(&results);
        assert!(report.contains("SCAN ENGINE REPORT"));
    }
}
