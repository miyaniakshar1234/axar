// ============================================================================
// AXAR Backup Engine — Parallel project backup and restore
// From BackupEngine.md: "The 37-project backup problem"
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};

// ============================================================================
// Backup Configuration
// ============================================================================

/// Configuration for a backup operation
#[derive(Debug, Clone)]
pub struct BackupConfig {
    /// Destination directory for the backup
    pub destination: PathBuf,
    /// Perform incremental backup (only changed files)
    pub incremental: bool,
    /// Number of parallel copy workers (from Rayon thread pool)
    pub worker_count: usize,
    /// Verify checksums after copy
    pub verify_checksums: bool,
    /// Additional exclusion patterns beyond defaults
    pub extra_exclusions: Vec<String>,
    /// Include only these projects (empty = all)
    pub include_projects: Vec<String>,
    /// Skip confirmation prompts
    pub auto_confirm: bool,
    /// Dry run mode (simulate without copying)
    pub dry_run: bool,
    /// Compression algorithm
    pub compression: CompressionAlg,
    /// Maximum backup size in bytes (0 = unlimited)
    pub max_size_bytes: u64,
    /// Filter projects by minimum days since last backup
    pub min_days_since_backup: Option<u32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CompressionAlg {
    None,
    Gzip,
    Zstd,
    Lz4,
}

impl Default for BackupConfig {
    fn default() -> Self {
        Self {
            destination: PathBuf::new(),
            incremental: true,
            worker_count: 4,
            verify_checksums: true,
            extra_exclusions: Vec::new(),
            include_projects: Vec::new(),
            auto_confirm: false,
            dry_run: false,
            compression: CompressionAlg::None,
            max_size_bytes: 0,
            min_days_since_backup: None,
        }
    }
}

// ============================================================================
// Backup State Machine
// ============================================================================

/// States of a backup operation (from BackupEngine.md flow)
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BackupState {
    /// Initial state: gathering project list
    Initializing,
    /// Scanning projects to calculate sizes and exclusions
    Scanning { total_projects: usize, scanned: usize },
    /// Waiting for user confirmation (shows what will be backed up)
    AwaitingConfirmation { plan: BackupPlan },
    /// Actively copying files
    Copying { progress: CopyProgress },
    /// Verifying checksums of copied files
    Verifying { verified: usize, total: usize },
    /// Writing backup manifest
    WritingManifest,
    /// Backup completed successfully
    Completed { summary: BackupSummary },
    /// Backup failed
    Failed { error: String },
    /// Backup was cancelled by user
    Cancelled,
}

/// The backup plan computed during scanning phase
#[derive(Debug, Clone)]
pub struct BackupPlan {
    pub entries: Vec<BackupPlanEntry>,
    pub total_projects: usize,
    pub total_source_bytes: u64,
    pub total_copy_bytes: u64,
    pub total_excluded_bytes: u64,
    pub estimated_savings_pct: f64,
    pub estimated_duration_secs: f64,
    pub destination: PathBuf,
    pub destination_free_bytes: u64,
    pub has_enough_space: bool,
}

impl BackupPlan {
    /// Format total sizes for human display
    pub fn format_source_size(&self) -> String {
        format_bytes(self.total_source_bytes)
    }

    pub fn format_copy_size(&self) -> String {
        format_bytes(self.total_copy_bytes)
    }

    pub fn format_saved_size(&self) -> String {
        format_bytes(self.total_excluded_bytes)
    }
}

/// A single project entry in the backup plan
#[derive(Debug, Clone)]
pub struct BackupPlanEntry {
    pub project_name: String,
    pub source_path: PathBuf,
    pub dest_path: PathBuf,
    pub total_size_bytes: u64,
    pub copy_size_bytes: u64,
    pub excluded_size_bytes: u64,
    pub excluded_dirs: Vec<ExcludedDir>,
    pub file_count: u32,
    pub copy_file_count: u32,
    pub primary_language: String,
    pub framework: Option<String>,
    pub last_modified: Option<SystemTime>,
    pub has_git: bool,
}

/// A directory excluded from backup
#[derive(Debug, Clone)]
pub struct ExcludedDir {
    pub path: PathBuf,
    pub size_bytes: u64,
    pub file_count: u32,
    pub pattern_matched: String,
    pub restore_command: Option<String>,
}

// ============================================================================
// Copy Progress
// ============================================================================

/// Real-time progress tracking during file copy
#[derive(Debug, Clone)]
pub struct CopyProgress {
    pub bytes_copied: u64,
    pub bytes_total: u64,
    pub files_copied: u32,
    pub files_total: u32,
    pub files_failed: u32,
    pub current_project: String,
    pub current_file: String,
    pub projects_done: usize,
    pub projects_total: usize,
    pub elapsed: Duration,
    pub speed_bytes_per_sec: f64,
    pub estimated_remaining: Duration,
    pub worker_utilization: Vec<WorkerStatus>,
}

impl CopyProgress {
    pub fn percentage(&self) -> f64 {
        if self.bytes_total == 0 { return 0.0; }
        (self.bytes_copied as f64 / self.bytes_total as f64) * 100.0
    }

    pub fn speed_mbps(&self) -> f64 {
        self.speed_bytes_per_sec / (1024.0 * 1024.0)
    }

    pub fn format_elapsed(&self) -> String {
        format_duration(self.elapsed)
    }

    pub fn format_remaining(&self) -> String {
        format_duration(self.estimated_remaining)
    }
}

/// Status of a single copy worker thread
#[derive(Debug, Clone)]
pub struct WorkerStatus {
    pub worker_id: usize,
    pub state: WorkerState,
    pub current_file: Option<String>,
    pub bytes_copied: u64,
    pub files_done: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WorkerState {
    Idle,
    Copying,
    Hashing,
    WaitingForIo,
}

// ============================================================================
// Backup Summary
// ============================================================================

/// Final summary of a completed backup
#[derive(Debug, Clone)]
pub struct BackupSummary {
    pub session_id: String,
    pub destination: PathBuf,
    pub duration: Duration,
    pub projects_backed_up: usize,
    pub projects_failed: usize,
    pub projects_skipped: usize,
    pub total_source_bytes: u64,
    pub total_copied_bytes: u64,
    pub total_excluded_bytes: u64,
    pub savings_pct: f64,
    pub files_copied: u32,
    pub files_failed: u32,
    pub avg_speed_mbps: f64,
    pub checksum_verified: bool,
    pub checksum_pass_rate: f64,
    pub manifest_path: PathBuf,
    pub per_project: Vec<ProjectBackupResult>,
    pub errors: Vec<BackupError>,
}

impl BackupSummary {
    /// Generate a human-readable summary string
    pub fn to_summary_string(&self) -> String {
        let mut s = String::new();
        s.push_str(&format!("Backup completed in {}\n", format_duration(self.duration)));
        s.push_str(&format!(
            "  {} projects backed up, {} failed, {} skipped\n",
            self.projects_backed_up, self.projects_failed, self.projects_skipped
        ));
        s.push_str(&format!(
            "  {} copied (saved {} — {:.1}% savings)\n",
            format_bytes(self.total_copied_bytes),
            format_bytes(self.total_excluded_bytes),
            self.savings_pct
        ));
        s.push_str(&format!("  {:.1} MB/s avg speed\n", self.avg_speed_mbps));
        if self.checksum_verified {
            s.push_str(&format!("  Checksums verified: {:.1}% pass rate\n", self.checksum_pass_rate));
        }
        s.push_str(&format!("  Manifest: {}\n", self.manifest_path.display()));
        s
    }
}

/// Result for a single project backup
#[derive(Debug, Clone)]
pub struct ProjectBackupResult {
    pub project_name: String,
    pub source_path: PathBuf,
    pub dest_path: PathBuf,
    pub status: ProjectBackupStatus,
    pub copied_bytes: u64,
    pub excluded_bytes: u64,
    pub file_count: u32,
    pub duration: Duration,
    pub error: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProjectBackupStatus {
    Success,
    PartialSuccess,
    Failed,
    Skipped,
}

/// Backup errors
#[derive(Debug, Clone)]
pub struct BackupError {
    pub project_name: Option<String>,
    pub file_path: Option<PathBuf>,
    pub error_type: BackupErrorType,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BackupErrorType {
    PermissionDenied,
    DiskFull,
    IoError,
    ChecksumMismatch,
    FileNotFound,
    Timeout,
    DestinationNotAvailable,
}

// ============================================================================
// Backup manifest
// ============================================================================

/// JSON manifest stored at the backup destination
#[derive(Debug, Clone)]
pub struct BackupManifest {
    pub version: String,
    pub session_id: String,
    pub machine_hostname: String,
    pub machine_os: String,
    pub axar_version: String,
    pub created_at: String,
    pub projects: Vec<ManifestProject>,
    pub total_bytes: u64,
    pub excluded_bytes: u64,
    pub file_count: u32,
}

impl BackupManifest {
    /// Serialize to JSON string
    pub fn to_json(&self) -> String {
        let mut json = String::new();
        json.push_str("{\n");
        json.push_str(&format!("  \"version\": \"{}\",\n", self.version));
        json.push_str(&format!("  \"session_id\": \"{}\",\n", self.session_id));
        json.push_str(&format!("  \"machine_hostname\": \"{}\",\n", self.machine_hostname));
        json.push_str(&format!("  \"machine_os\": \"{}\",\n", self.machine_os));
        json.push_str(&format!("  \"axar_version\": \"{}\",\n", self.axar_version));
        json.push_str(&format!("  \"created_at\": \"{}\",\n", self.created_at));
        json.push_str(&format!("  \"total_bytes\": {},\n", self.total_bytes));
        json.push_str(&format!("  \"excluded_bytes\": {},\n", self.excluded_bytes));
        json.push_str(&format!("  \"file_count\": {},\n", self.file_count));
        json.push_str("  \"projects\": [\n");
        for (i, proj) in self.projects.iter().enumerate() {
            json.push_str(&format!("    {{\n"));
            json.push_str(&format!("      \"name\": \"{}\",\n", proj.name));
            json.push_str(&format!("      \"source_path\": \"{}\",\n", proj.source_path.display()));
            json.push_str(&format!("      \"language\": \"{}\",\n", proj.language));
            if let Some(fw) = &proj.framework {
                json.push_str(&format!("      \"framework\": \"{}\",\n", fw));
            }
            json.push_str(&format!("      \"copied_bytes\": {},\n", proj.copied_bytes));
            json.push_str(&format!("      \"excluded_bytes\": {},\n", proj.excluded_bytes));
            json.push_str(&format!("      \"file_count\": {},\n", proj.file_count));
            json.push_str("      \"excluded_dirs\": [\n");
            for (j, exc) in proj.excluded_dirs.iter().enumerate() {
                json.push_str(&format!("        {{\n"));
                json.push_str(&format!("          \"pattern\": \"{}\",\n", exc.pattern));
                json.push_str(&format!("          \"size_bytes\": {},\n", exc.size_bytes));
                if let Some(cmd) = &exc.restore_command {
                    json.push_str(&format!("          \"restore_command\": \"{}\"\n", cmd));
                }
                json.push_str(&format!("        }}{}\n", if j < proj.excluded_dirs.len() - 1 { "," } else { "" }));
            }
            json.push_str("      ]\n");
            json.push_str(&format!("    }}{}\n", if i < self.projects.len() - 1 { "," } else { "" }));
        }
        json.push_str("  ]\n");
        json.push_str("}\n");
        json
    }
}

#[derive(Debug, Clone)]
pub struct ManifestProject {
    pub name: String,
    pub source_path: PathBuf,
    pub language: String,
    pub framework: Option<String>,
    pub copied_bytes: u64,
    pub excluded_bytes: u64,
    pub file_count: u32,
    pub excluded_dirs: Vec<ManifestExclusion>,
}

#[derive(Debug, Clone)]
pub struct ManifestExclusion {
    pub pattern: String,
    pub size_bytes: u64,
    pub restore_command: Option<String>,
}

// ============================================================================
// Restore
// ============================================================================

/// Configuration for a restore operation
#[derive(Debug, Clone)]
pub struct RestoreConfig {
    /// Path to backup source
    pub source: PathBuf,
    /// Destination directory
    pub destination: Option<PathBuf>,
    /// Skip dependency installation
    pub skip_install: bool,
    /// Restore only specific projects
    pub include_projects: Vec<String>,
    /// Number of parallel workers
    pub worker_count: usize,
    /// Skip confirmation
    pub auto_confirm: bool,
}

/// Restore state machine
#[derive(Debug, Clone)]
pub enum RestoreState {
    ReadingManifest,
    PlanningRestore { manifest: BackupManifest },
    AwaitingConfirmation { plan: RestorePlan },
    CopyingFiles { progress: CopyProgress },
    InstallingDependencies { project: String, step: usize, total: usize },
    Completed { summary: RestoreSummary },
    Failed { error: String },
}

#[derive(Debug, Clone)]
pub struct RestorePlan {
    pub projects: Vec<RestorePlanEntry>,
    pub total_bytes: u64,
    pub deps_to_install: usize,
    pub estimated_duration_secs: f64,
}

#[derive(Debug, Clone)]
pub struct RestorePlanEntry {
    pub project_name: String,
    pub source_path: PathBuf,
    pub dest_path: PathBuf,
    pub size_bytes: u64,
    pub deps_to_install: Vec<DependencyInstall>,
}

#[derive(Debug, Clone)]
pub struct DependencyInstall {
    pub pattern: String,
    pub restore_command: String,
    pub estimated_size_bytes: u64,
}

#[derive(Debug, Clone)]
pub struct RestoreSummary {
    pub duration: Duration,
    pub projects_restored: usize,
    pub projects_failed: usize,
    pub bytes_copied: u64,
    pub deps_installed: usize,
    pub deps_failed: usize,
}

// ============================================================================
// Checksum verification
// ============================================================================

/// File checksum for integrity verification
#[derive(Debug, Clone)]
pub struct FileChecksum {
    pub file_path: PathBuf,
    pub source_hash: String,
    pub dest_hash: Option<String>,
    pub file_size: u64,
    pub verified: bool,
    pub matches: bool,
}

/// Checksum algorithm selection
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChecksumAlg {
    Xxhash64,    // Fast, good for non-cryptographic use
    Blake3,      // Fast cryptographic hash
    Sha256,      // Standard cryptographic hash
    Crc32,       // Fast CRC check
}

impl ChecksumAlg {
    pub fn name(&self) -> &str {
        match self {
            Self::Xxhash64 => "xxhash64",
            Self::Blake3 => "blake3",
            Self::Sha256 => "sha256",
            Self::Crc32 => "crc32",
        }
    }
}

// ============================================================================
// Progress channel events
// ============================================================================

/// Events emitted by backup engine for TUI display
#[derive(Debug, Clone)]
pub enum BackupEvent {
    /// Backup state changed
    StateChanged(BackupState),
    /// Copy progress updated
    CopyProgressUpdate(CopyProgress),
    /// A file was successfully copied
    FileCopied { project: String, file: String, size: u64 },
    /// A file copy failed
    FileFailed { project: String, file: String, error: String },
    /// A project backup completed
    ProjectCompleted { name: String, copied_bytes: u64, duration: Duration },
    /// A project backup failed
    ProjectFailed { name: String, error: String },
    /// Checksum verification result
    ChecksumResult { file: String, passed: bool },
    /// Speed measurement update
    SpeedUpdate { bytes_per_sec: f64, files_per_sec: f64 },
    /// Worker status update
    WorkerUpdate(WorkerStatus),
    /// Log message
    Log { level: LogLevel, message: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LogLevel {
    Debug,
    Info,
    Warn,
    Error,
}

// ============================================================================
// Utility functions
// ============================================================================

/// Format bytes into human-readable string
pub fn format_bytes(bytes: u64) -> String {
    if bytes == 0 { return "0 B".into(); }
    let units = ["B", "KB", "MB", "GB", "TB", "PB"];
    let exp = ((bytes as f64).ln() / 1024_f64.ln()).floor() as usize;
    let exp = exp.min(units.len() - 1);
    let value = bytes as f64 / 1024_f64.powi(exp as i32);
    if exp == 0 {
        format!("{} B", bytes)
    } else {
        format!("{:.1} {}", value, units[exp])
    }
}

/// Format duration into human-readable string
pub fn format_duration(duration: Duration) -> String {
    let secs = duration.as_secs();
    if secs < 60 {
        format!("{:.1}s", duration.as_secs_f64())
    } else if secs < 3600 {
        format!("{}m {}s", secs / 60, secs % 60)
    } else {
        format!("{}h {}m", secs / 3600, (secs % 3600) / 60)
    }
}

/// Calculate copy speed from bytes and duration
pub fn calculate_speed(bytes: u64, duration: Duration) -> f64 {
    let secs = duration.as_secs_f64();
    if secs > 0.0 { bytes as f64 / secs } else { 0.0 }
}

/// Estimate remaining time based on current progress
pub fn estimate_remaining(bytes_done: u64, bytes_total: u64, elapsed: Duration) -> Duration {
    if bytes_done == 0 { return Duration::from_secs(0); }
    let speed = bytes_done as f64 / elapsed.as_secs_f64();
    if speed > 0.0 {
        let remaining_bytes = bytes_total.saturating_sub(bytes_done) as f64;
        Duration::from_secs_f64(remaining_bytes / speed)
    } else {
        Duration::from_secs(0)
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_format_bytes() {
        assert_eq!(format_bytes(0), "0 B");
        assert_eq!(format_bytes(512), "512 B");
        assert_eq!(format_bytes(1536), "1.5 KB");
        assert_eq!(format_bytes(1024 * 1024 * 5), "5.0 MB");
        assert_eq!(format_bytes(1024 * 1024 * 1024 * 2), "2.0 GB");
    }

    #[test]
    fn test_format_duration() {
        assert_eq!(format_duration(Duration::from_secs_f64(0.5)), "0.5s");
        assert_eq!(format_duration(Duration::from_secs(90)), "1m 30s");
        assert_eq!(format_duration(Duration::from_secs(3661)), "1h 1m");
    }

    #[test]
    fn test_calculate_speed() {
        let speed = calculate_speed(1024 * 1024, Duration::from_secs(1));
        assert!((speed - 1048576.0).abs() < 1.0);
    }

    #[test]
    fn test_estimate_remaining() {
        let remaining = estimate_remaining(500, 1000, Duration::from_secs(10));
        assert!((remaining.as_secs_f64() - 10.0).abs() < 0.1);
    }

    #[test]
    fn test_copy_progress_percentage() {
        let progress = CopyProgress {
            bytes_copied: 500,
            bytes_total: 1000,
            files_copied: 5,
            files_total: 10,
            files_failed: 0,
            current_project: "test".into(),
            current_file: "test.rs".into(),
            projects_done: 1,
            projects_total: 2,
            elapsed: Duration::from_secs(5),
            speed_bytes_per_sec: 100.0,
            estimated_remaining: Duration::from_secs(5),
            worker_utilization: vec![],
        };
        assert!((progress.percentage() - 50.0).abs() < 0.1);
    }

    #[test]
    fn test_backup_manifest_json() {
        let manifest = BackupManifest {
            version: "1.0".into(),
            session_id: "test-id".into(),
            machine_hostname: "dev".into(),
            machine_os: "linux".into(),
            axar_version: "0.1.0".into(),
            created_at: "2024-01-01T00:00:00Z".into(),
            projects: vec![],
            total_bytes: 1024,
            excluded_bytes: 512,
            file_count: 10,
        };
        let json = manifest.to_json();
        assert!(json.contains("\"version\": \"1.0\""));
        assert!(json.contains("\"session_id\": \"test-id\""));
    }

    #[test]
    fn test_backup_summary_string() {
        let summary = BackupSummary {
            session_id: "s1".into(),
            destination: PathBuf::from("/backup"),
            duration: Duration::from_secs(60),
            projects_backed_up: 5,
            projects_failed: 0,
            projects_skipped: 1,
            total_source_bytes: 1024 * 1024 * 100,
            total_copied_bytes: 1024 * 1024 * 40,
            total_excluded_bytes: 1024 * 1024 * 60,
            savings_pct: 60.0,
            files_copied: 500,
            files_failed: 0,
            avg_speed_mbps: 80.0,
            checksum_verified: true,
            checksum_pass_rate: 100.0,
            manifest_path: PathBuf::from("/backup/manifest.json"),
            per_project: vec![],
            errors: vec![],
        };
        let text = summary.to_summary_string();
        assert!(text.contains("5 projects backed up"));
        assert!(text.contains("60.0% savings"));
    }
}
