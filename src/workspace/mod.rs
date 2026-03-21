// ============================================================================
// AXAR Rust Workspace Manager — Drive scanning and project registry
// From PRD.md: "Multi-drive workspace scanning, project registration"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::fmt;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

// ============================================================================
// Drive Information
// ============================================================================

/// Represents a storage drive/volume
#[derive(Debug, Clone)]
pub struct DriveInfo {
    pub mount_point: PathBuf,
    pub label: String,
    pub total_bytes: u64,
    pub free_bytes: u64,
    pub drive_type: DriveType,
    pub filesystem: String,
    pub is_removable: bool,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum DriveType {
    SSD,
    HDD,
    NVMe,
    Network,
    Removable,
    Unknown,
}

impl fmt::Display for DriveType {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DriveType::SSD => write!(f, "SSD"),
            DriveType::HDD => write!(f, "HDD"),
            DriveType::NVMe => write!(f, "NVMe"),
            DriveType::Network => write!(f, "Network"),
            DriveType::Removable => write!(f, "Removable"),
            DriveType::Unknown => write!(f, "Unknown"),
        }
    }
}

impl DriveInfo {
    pub fn usage_percent(&self) -> f64 {
        if self.total_bytes == 0 {
            return 0.0;
        }
        let used = self.total_bytes.saturating_sub(self.free_bytes);
        (used as f64 / self.total_bytes as f64) * 100.0
    }

    pub fn used_bytes(&self) -> u64 {
        self.total_bytes.saturating_sub(self.free_bytes)
    }

    pub fn is_nearly_full(&self) -> bool {
        self.usage_percent() > 90.0
    }

    pub fn human_total(&self) -> String {
        format_bytes(self.total_bytes)
    }

    pub fn human_free(&self) -> String {
        format_bytes(self.free_bytes)
    }
}

// ============================================================================
// Project Registry Entry
// ============================================================================

/// Represents a registered project in the workspace
#[derive(Debug, Clone)]
pub struct ProjectEntry {
    pub id: u64,
    pub name: String,
    pub path: PathBuf,
    pub primary_language: Option<String>,
    pub total_files: usize,
    pub total_lines: u64,
    pub total_size_bytes: u64,
    pub status: ProjectStatus,
    pub health_score: f64,
    pub tags: Vec<String>,
    pub last_scanned: Option<u64>, // unix timestamp
    pub created_at: u64,
    pub drive_mount: PathBuf,
    pub has_git: bool,
    pub has_readme: bool,
    pub has_tests: bool,
    pub framework: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum ProjectStatus {
    Active,
    Recent,
    Dormant,
    Abandoned,
    Archived,
}

impl fmt::Display for ProjectStatus {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProjectStatus::Active => write!(f, "active"),
            ProjectStatus::Recent => write!(f, "recent"),
            ProjectStatus::Dormant => write!(f, "dormant"),
            ProjectStatus::Abandoned => write!(f, "abandoned"),
            ProjectStatus::Archived => write!(f, "archived"),
        }
    }
}

impl ProjectStatus {
    pub fn from_days_inactive(days: u32) -> Self {
        match days {
            0..=7 => ProjectStatus::Active,
            8..=30 => ProjectStatus::Recent,
            31..=180 => ProjectStatus::Dormant,
            181..=365 => ProjectStatus::Abandoned,
            _ => ProjectStatus::Archived,
        }
    }

    pub fn color_code(&self) -> &str {
        match self {
            ProjectStatus::Active => "#3FB950",
            ProjectStatus::Recent => "#58A6FF",
            ProjectStatus::Dormant => "#D29922",
            ProjectStatus::Abandoned => "#F85149",
            ProjectStatus::Archived => "#7D8590",
        }
    }
}

// ============================================================================
// Workspace Registry
// ============================================================================

/// Thread-safe registry of all discovered projects
pub struct WorkspaceRegistry {
    projects: Arc<Mutex<HashMap<u64, ProjectEntry>>>,
    drives: Arc<Mutex<Vec<DriveInfo>>>,
    next_id: Arc<Mutex<u64>>,
    scan_history: Arc<Mutex<Vec<ScanRecord>>>,
}

#[derive(Debug, Clone)]
pub struct ScanRecord {
    pub started_at: Instant,
    pub completed_at: Option<Instant>,
    pub drive_path: PathBuf,
    pub projects_found: usize,
    pub files_scanned: usize,
    pub errors: Vec<String>,
    pub duration_ms: u64,
}

impl WorkspaceRegistry {
    pub fn new() -> Self {
        WorkspaceRegistry {
            projects: Arc::new(Mutex::new(HashMap::new())),
            drives: Arc::new(Mutex::new(Vec::new())),
            next_id: Arc::new(Mutex::new(1)),
            scan_history: Arc::new(Mutex::new(Vec::new())),
        }
    }

    /// Register a new drive
    pub fn register_drive(&self, drive: DriveInfo) {
        let mut drives = self.drives.lock().unwrap();
        // Don't duplicate
        if !drives.iter().any(|d| d.mount_point == drive.mount_point) {
            drives.push(drive);
        }
    }

    /// Get all registered drives
    pub fn drives(&self) -> Vec<DriveInfo> {
        self.drives.lock().unwrap().clone()
    }

    /// Register a project
    pub fn register_project(&self, mut entry: ProjectEntry) -> u64 {
        let mut id_counter = self.next_id.lock().unwrap();
        entry.id = *id_counter;
        *id_counter += 1;

        let id = entry.id;
        self.projects.lock().unwrap().insert(id, entry);
        id
    }

    /// Get a project by ID
    pub fn get_project(&self, id: u64) -> Option<ProjectEntry> {
        self.projects.lock().unwrap().get(&id).cloned()
    }

    /// Get all projects
    pub fn all_projects(&self) -> Vec<ProjectEntry> {
        self.projects.lock().unwrap().values().cloned().collect()
    }

    /// Find projects by language
    pub fn by_language(&self, language: &str) -> Vec<ProjectEntry> {
        self.projects
            .lock()
            .unwrap()
            .values()
            .filter(|p| {
                p.primary_language
                    .as_ref()
                    .map_or(false, |l| l.eq_ignore_ascii_case(language))
            })
            .cloned()
            .collect()
    }

    /// Find projects by status
    pub fn by_status(&self, status: ProjectStatus) -> Vec<ProjectEntry> {
        self.projects
            .lock()
            .unwrap()
            .values()
            .filter(|p| p.status == status)
            .cloned()
            .collect()
    }

    /// Search projects by name substring
    pub fn search(&self, query: &str) -> Vec<ProjectEntry> {
        let query_lower = query.to_lowercase();
        self.projects
            .lock()
            .unwrap()
            .values()
            .filter(|p| p.name.to_lowercase().contains(&query_lower))
            .cloned()
            .collect()
    }

    /// Get projects sorted by health score
    pub fn by_health(&self, ascending: bool) -> Vec<ProjectEntry> {
        let mut projects = self.all_projects();
        projects.sort_by(|a, b| {
            if ascending {
                a.health_score.partial_cmp(&b.health_score).unwrap_or(std::cmp::Ordering::Equal)
            } else {
                b.health_score.partial_cmp(&a.health_score).unwrap_or(std::cmp::Ordering::Equal)
            }
        });
        projects
    }

    /// Get projects sorted by size
    pub fn by_size(&self) -> Vec<ProjectEntry> {
        let mut projects = self.all_projects();
        projects.sort_by(|a, b| b.total_size_bytes.cmp(&a.total_size_bytes));
        projects
    }

    /// Remove a project
    pub fn remove_project(&self, id: u64) -> Option<ProjectEntry> {
        self.projects.lock().unwrap().remove(&id)
    }

    /// Total project count
    pub fn project_count(&self) -> usize {
        self.projects.lock().unwrap().len()
    }

    /// Record a scan
    pub fn record_scan(&self, record: ScanRecord) {
        self.scan_history.lock().unwrap().push(record);
    }

    /// Get scan history
    pub fn scan_history(&self) -> Vec<ScanRecord> {
        self.scan_history.lock().unwrap().clone()
    }

    /// Aggregate statistics
    pub fn stats(&self) -> WorkspaceStats {
        let projects = self.projects.lock().unwrap();
        let drives = self.drives.lock().unwrap();

        let mut stats = WorkspaceStats::default();
        stats.total_projects = projects.len();
        stats.total_drives = drives.len();

        let mut lang_counts: HashMap<String, usize> = HashMap::new();

        for p in projects.values() {
            stats.total_files += p.total_files;
            stats.total_lines += p.total_lines;
            stats.total_bytes += p.total_size_bytes;

            match p.status {
                ProjectStatus::Active => stats.active_projects += 1,
                ProjectStatus::Recent => stats.recent_projects += 1,
                ProjectStatus::Dormant => stats.dormant_projects += 1,
                ProjectStatus::Abandoned => stats.abandoned_projects += 1,
                ProjectStatus::Archived => stats.archived_projects += 1,
            }

            if let Some(ref lang) = p.primary_language {
                *lang_counts.entry(lang.clone()).or_insert(0) += 1;
            }

            stats.total_health_score += p.health_score;
        }

        if stats.total_projects > 0 {
            stats.avg_health_score = stats.total_health_score / stats.total_projects as f64;
        }

        // Top languages
        let mut lang_list: Vec<(String, usize)> = lang_counts.into_iter().collect();
        lang_list.sort_by(|a, b| b.1.cmp(&a.1));
        stats.top_languages = lang_list.into_iter().take(10).collect();

        for d in drives.iter() {
            stats.total_drive_space += d.total_bytes;
            stats.total_drive_free += d.free_bytes;
        }

        stats
    }
}

#[derive(Debug, Default, Clone)]
pub struct WorkspaceStats {
    pub total_projects: usize,
    pub active_projects: usize,
    pub recent_projects: usize,
    pub dormant_projects: usize,
    pub abandoned_projects: usize,
    pub archived_projects: usize,
    pub total_files: usize,
    pub total_lines: u64,
    pub total_bytes: u64,
    pub total_drives: usize,
    pub total_drive_space: u64,
    pub total_drive_free: u64,
    pub avg_health_score: f64,
    pub total_health_score: f64,
    pub top_languages: Vec<(String, usize)>,
}

// ============================================================================
// Scan Configuration
// ============================================================================

/// Configuration for workspace scanning
#[derive(Debug, Clone)]
pub struct ScanConfig {
    pub roots: Vec<PathBuf>,
    pub max_depth: usize,
    pub skip_patterns: Vec<String>,
    pub min_files: usize,
    pub include_hidden: bool,
    pub follow_symlinks: bool,
}

impl Default for ScanConfig {
    fn default() -> Self {
        ScanConfig {
            roots: Vec::new(),
            max_depth: 5,
            skip_patterns: vec![
                "node_modules".into(), ".git".into(), "__pycache__".into(),
                ".venv".into(), "target".into(), "build".into(),
                "dist".into(), ".next".into(), "vendor".into(),
                ".gradle".into(), "zig-cache".into(), "zig-out".into(),
            ],
            min_files: 2,
            include_hidden: false,
            follow_symlinks: false,
        }
    }
}

// ============================================================================
// Project Markers — Detect what makes a directory a "project"
// ============================================================================

/// Well-known project marker files
pub const PROJECT_MARKERS: &[(&str, &str)] = &[
    ("Cargo.toml", "Rust"),
    ("package.json", "JavaScript"),
    ("go.mod", "Go"),
    ("pyproject.toml", "Python"),
    ("setup.py", "Python"),
    ("requirements.txt", "Python"),
    ("build.zig", "Zig"),
    ("Gemfile", "Ruby"),
    ("pom.xml", "Java"),
    ("build.gradle", "Java"),
    ("build.gradle.kts", "Kotlin"),
    ("composer.json", "PHP"),
    ("sln", "C#"),
    ("CMakeLists.txt", "C++"),
    ("Makefile", "C"),
    ("dub.json", "D"),
    ("Stack.yaml", "Haskell"),
    ("mix.exs", "Elixir"),
    ("Project.toml", "Julia"),
    ("pubspec.yaml", "Dart"),
];

/// Detect if a directory is a project root
pub fn detect_project(dir: &Path) -> Option<(String, String)> {
    for (marker, lang) in PROJECT_MARKERS {
        if dir.join(marker).exists() {
            let name = dir.file_name()
                .map(|n| n.to_string_lossy().to_string())
                .unwrap_or_else(|| "unknown".to_string());
            return Some((name, lang.to_string()));
        }
    }
    None
}

/// Detect frameworks from project files
pub fn detect_framework(dir: &Path) -> Option<String> {
    // Node.js frameworks
    let pkg_json = dir.join("package.json");
    if pkg_json.exists() {
        if let Ok(content) = std::fs::read_to_string(&pkg_json) {
            if content.contains("\"next\"") { return Some("Next.js".into()); }
            if content.contains("\"react\"") { return Some("React".into()); }
            if content.contains("\"vue\"") { return Some("Vue".into()); }
            if content.contains("\"angular\"") { return Some("Angular".into()); }
            if content.contains("\"svelte\"") { return Some("Svelte".into()); }
            if content.contains("\"express\"") { return Some("Express".into()); }
            if content.contains("\"fastify\"") { return Some("Fastify".into()); }
            if content.contains("\"@nestjs\"") { return Some("NestJS".into()); }
        }
    }

    // Python frameworks
    let requirements = dir.join("requirements.txt");
    if requirements.exists() {
        if let Ok(content) = std.fs::read_to_string(&requirements) {
            if content.contains("django") { return Some("Django".into()); }
            if content.contains("flask") { return Some("Flask".into()); }
            if content.contains("fastapi") { return Some("FastAPI".into()); }
        }
    }

    // Rust frameworks
    let cargo = dir.join("Cargo.toml");
    if cargo.exists() {
        if let Ok(content) = std::fs::read_to_string(&cargo) {
            if content.contains("actix-web") { return Some("Actix Web".into()); }
            if content.contains("axum") { return Some("Axum".into()); }
            if content.contains("rocket") { return Some("Rocket".into()); }
            if content.contains("warp") { return Some("Warp".into()); }
        }
    }

    None
}

// ============================================================================
// Utility Functions
// ============================================================================

/// Format bytes to human-readable string
pub fn format_bytes(bytes: u64) -> String {
    const KB: u64 = 1024;
    const MB: u64 = 1024 * KB;
    const GB: u64 = 1024 * MB;
    const TB: u64 = 1024 * GB;

    if bytes >= TB {
        format!("{:.1} TB", bytes as f64 / TB as f64)
    } else if bytes >= GB {
        format!("{:.1} GB", bytes as f64 / GB as f64)
    } else if bytes >= MB {
        format!("{:.1} MB", bytes as f64 / MB as f64)
    } else if bytes >= KB {
        format!("{:.1} KB", bytes as f64 / KB as f64)
    } else {
        format!("{} B", bytes)
    }
}

/// Get current unix timestamp
pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_drive_info() {
        let drive = DriveInfo {
            mount_point: PathBuf::from("C:\\"),
            label: "System".into(),
            total_bytes: 500 * 1024 * 1024 * 1024,
            free_bytes: 100 * 1024 * 1024 * 1024,
            drive_type: DriveType::SSD,
            filesystem: "NTFS".into(),
            is_removable: false,
        };
        assert!((drive.usage_percent() - 80.0).abs() < 0.1);
        assert!(!drive.is_nearly_full());
        assert!(drive.human_total().contains("500"));
    }

    #[test]
    fn test_project_status() {
        assert_eq!(ProjectStatus::from_days_inactive(3), ProjectStatus::Active);
        assert_eq!(ProjectStatus::from_days_inactive(15), ProjectStatus::Recent);
        assert_eq!(ProjectStatus::from_days_inactive(100), ProjectStatus::Dormant);
        assert_eq!(ProjectStatus::from_days_inactive(300), ProjectStatus::Abandoned);
        assert_eq!(ProjectStatus::from_days_inactive(500), ProjectStatus::Archived);
    }

    #[test]
    fn test_workspace_registry() {
        let registry = WorkspaceRegistry::new();

        let entry = ProjectEntry {
            id: 0,
            name: "test-project".into(),
            path: PathBuf::from("/home/user/test"),
            primary_language: Some("Rust".into()),
            total_files: 50,
            total_lines: 5000,
            total_size_bytes: 512000,
            status: ProjectStatus::Active,
            health_score: 85.0,
            tags: vec!["cli".into(), "tool".into()],
            last_scanned: Some(now_unix()),
            created_at: now_unix(),
            drive_mount: PathBuf::from("/"),
            has_git: true,
            has_readme: true,
            has_tests: true,
            framework: None,
        };

        let id = registry.register_project(entry.clone());
        assert_eq!(id, 1);
        assert_eq!(registry.project_count(), 1);

        let retrieved = registry.get_project(id).unwrap();
        assert_eq!(retrieved.name, "test-project");

        let by_lang = registry.by_language("Rust");
        assert_eq!(by_lang.len(), 1);

        let by_status = registry.by_status(ProjectStatus::Active);
        assert_eq!(by_status.len(), 1);

        let search = registry.search("test");
        assert_eq!(search.len(), 1);

        let stats = registry.stats();
        assert_eq!(stats.total_projects, 1);
        assert_eq!(stats.active_projects, 1);
        assert!((stats.avg_health_score - 85.0).abs() < 0.1);
    }

    #[test]
    fn test_format_bytes() {
        assert_eq!(format_bytes(500), "500 B");
        assert_eq!(format_bytes(1500), "1.5 KB");
        assert_eq!(format_bytes(1500000), "1.4 MB");
        assert_eq!(format_bytes(1500000000), "1.4 GB");
    }

    #[test]
    fn test_scan_config_default() {
        let config = ScanConfig::default();
        assert_eq!(config.max_depth, 5);
        assert!(!config.include_hidden);
        assert!(config.skip_patterns.contains(&"node_modules".to_string()));
    }

    #[test]
    fn test_drive_type_display() {
        assert_eq!(format!("{}", DriveType::SSD), "SSD");
        assert_eq!(format!("{}", DriveType::NVMe), "NVMe");
    }
}
