// ============================================================================
// AXAR Engine Scanner — Project discovery and file analysis
// From Parallelengine.md: DAG-based parallel scanning with Rayon
// the character of your code. the character of you.
// ============================================================================

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime};

// ============================================================================
// Scan configuration
// ============================================================================

/// Configuration for a filesystem scan operation
#[derive(Debug, Clone)]
pub struct ScanConfig {
    /// Root directories to scan
    pub roots: Vec<PathBuf>,
    /// Maximum directory traversal depth
    pub max_depth: usize,
    /// Directories to skip during scanning
    pub excluded_dirs: Vec<String>,
    /// Follow symbolic links
    pub follow_symlinks: bool,
    /// Include hidden directories (starting with '.')
    pub include_hidden: bool,
    /// Maximum file size to analyze (bytes)
    pub max_file_size: u64,
    /// Number of parallel worker threads
    pub worker_count: usize,
    /// Force full rescan ignoring cache
    pub force_full: bool,
    /// Minimum directory size to report as space item
    pub min_space_item_bytes: u64,
}

impl Default for ScanConfig {
    fn default() -> Self {
        Self {
            roots: vec![],
            max_depth: 10,
            excluded_dirs: vec![
                "System Volume Information".into(),
                "$RECYCLE.BIN".into(),
                ".Trash".into(),
                "lost+found".into(),
                "Windows".into(),
                "Program Files".into(),
                "Program Files (x86)".into(),
            ],
            follow_symlinks: false,
            include_hidden: false,
            max_file_size: 10 * 1024 * 1024, // 10 MB
            worker_count: 4,
            force_full: false,
            min_space_item_bytes: 10 * 1024 * 1024, // 10 MB
        }
    }
}

// ============================================================================
// Scan results
// ============================================================================

/// Result of a complete scan operation
#[derive(Debug, Clone)]
pub struct ScanResult {
    pub scan_id: String,
    pub started_at: Instant,
    pub duration: Duration,
    pub dirs_scanned: u64,
    pub files_scanned: u64,
    pub projects_found: Vec<DiscoveredProject>,
    pub projects_new: usize,
    pub projects_updated: usize,
    pub space_items: Vec<SpaceItem>,
    pub runtimes: Vec<DiscoveredRuntime>,
    pub errors: Vec<ScanError>,
    pub peak_memory_kb: u64,
}

/// A discovered project during scanning
#[derive(Debug, Clone)]
pub struct DiscoveredProject {
    pub path: PathBuf,
    pub name: String,
    pub project_type: ProjectType,
    pub primary_language: Option<String>,
    pub framework: Option<String>,
    pub indicators: Vec<ProjectIndicator>,
    pub total_files: u32,
    pub total_size: u64,
    pub dep_size: u64,
    pub dep_dirs: Vec<PathBuf>,
    pub has_git: bool,
    pub git_branch: Option<String>,
    pub has_readme: bool,
    pub has_license: bool,
    pub has_tests: bool,
    pub has_ci: bool,
    pub has_docker: bool,
    pub has_env_file: bool,
    pub run_command: Option<String>,
    pub last_modified: Option<SystemTime>,
}

/// What type of project was detected
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProjectType {
    Application,
    Library,
    Api,
    Website,
    Cli,
    Plugin,
    Script,
    Data,
    Documentation,
    Unknown,
}

/// Evidence for detecting a project
#[derive(Debug, Clone)]
pub struct ProjectIndicator {
    pub indicator_type: IndicatorType,
    pub file_name: String,
    pub confidence: f64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum IndicatorType {
    PackageManager,     // package.json, Cargo.toml, go.mod, etc.
    BuildConfig,        // Makefile, CMakeLists.txt, build.gradle
    ProjectConfig,      // .editorconfig, .gitignore
    FrameworkMarker,    // next.config.js, angular.json
    LanguageMarker,     // main.rs, main.py, main.go
    TestDirectory,      // tests/, __tests__/, spec/
    CiConfig,           // .github/workflows/, .gitlab-ci.yml
    DockerConfig,       // Dockerfile, docker-compose.yml
    IdeProject,         // .vscode/, .idea/
}

/// A space-consuming item found during scanning
#[derive(Debug, Clone)]
pub struct SpaceItem {
    pub path: PathBuf,
    pub item_type: SpaceItemType,
    pub size_bytes: u64,
    pub file_count: u32,
    pub is_restorable: bool,
    pub restore_command: Option<String>,
    pub safety_level: SafetyLevel,
    pub safety_reason: String,
    pub project_path: Option<PathBuf>,
    pub last_accessed: Option<SystemTime>,
    pub age_days: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SpaceItemType {
    NodeModules,
    PythonVenv,
    RustTarget,
    GoBuild,
    DotNetBin,
    BuildOutput,
    PodInstall,
    GradleCache,
    MavenRepo,
    CacheDir,
    LogDir,
    TempDir,
    Other,
}

impl SpaceItemType {
    pub fn display_name(&self) -> &str {
        match self {
            Self::NodeModules => "node_modules",
            Self::PythonVenv => "Python venv",
            Self::RustTarget => "Rust target",
            Self::GoBuild => "Go build cache",
            Self::DotNetBin => ".NET bin/obj",
            Self::BuildOutput => "Build output",
            Self::PodInstall => "CocoaPods",
            Self::GradleCache => "Gradle cache",
            Self::MavenRepo => "Maven repo",
            Self::CacheDir => "Cache directory",
            Self::LogDir => "Log directory",
            Self::TempDir => "Temp directory",
            Self::Other => "Other",
        }
    }

    pub fn is_restorable(&self) -> bool {
        matches!(self, Self::NodeModules | Self::PythonVenv | Self::RustTarget |
                       Self::GoBuild | Self::DotNetBin | Self::PodInstall |
                       Self::GradleCache | Self::MavenRepo)
    }

    pub fn restore_command(&self) -> Option<&str> {
        match self {
            Self::NodeModules => Some("npm install"),
            Self::PythonVenv => Some("python -m venv .venv && pip install -r requirements.txt"),
            Self::RustTarget => Some("cargo build"),
            Self::GoBuild => Some("go build ./..."),
            Self::DotNetBin => Some("dotnet restore"),
            Self::PodInstall => Some("pod install"),
            Self::GradleCache => Some("gradle build"),
            Self::MavenRepo => Some("mvn install"),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SafetyLevel {
    Safe,       // Can be deleted without data loss
    Caution,    // Review before deleting
    Dangerous,  // May cause data loss
}

/// A discovered runtime/SDK
#[derive(Debug, Clone)]
pub struct DiscoveredRuntime {
    pub name: String,
    pub display_name: String,
    pub category: RuntimeCategory,
    pub version: String,
    pub install_path: PathBuf,
    pub install_method: String,
    pub version_manager: Option<String>,
    pub update_command: Option<String>,
    pub homepage_url: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RuntimeCategory {
    Language,
    Framework,
    Package,
    Database,
    DevTool,
    Container,
    Cloud,
}

/// Scan errors that don't halt the scan
#[derive(Debug, Clone)]
pub struct ScanError {
    pub path: PathBuf,
    pub error_type: ScanErrorType,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ScanErrorType {
    PermissionDenied,
    IoError,
    ParseError,
    Timeout,
    TooDeep,
}

// ============================================================================
// Project detection rules
// ============================================================================

/// Detection rules for identifying project types from filesystem markers
pub struct DetectionRule {
    pub marker_file: &'static str,
    pub language: &'static str,
    pub framework: Option<&'static str>,
    pub project_type: ProjectType,
    pub run_command: Option<&'static str>,
    pub confidence: f64,
}

/// All known project detection rules
pub fn detection_rules() -> Vec<DetectionRule> {
    vec![
        // ── Rust ──
        DetectionRule { marker_file: "Cargo.toml", language: "Rust", framework: None, project_type: ProjectType::Application, run_command: Some("cargo run"), confidence: 0.95 },

        // ── JavaScript / TypeScript ──
        DetectionRule { marker_file: "package.json", language: "JavaScript", framework: None, project_type: ProjectType::Application, run_command: Some("npm start"), confidence: 0.90 },
        DetectionRule { marker_file: "tsconfig.json", language: "TypeScript", framework: None, project_type: ProjectType::Application, run_command: Some("npm start"), confidence: 0.85 },
        DetectionRule { marker_file: "next.config.js", language: "TypeScript", framework: Some("Next.js"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },
        DetectionRule { marker_file: "next.config.mjs", language: "TypeScript", framework: Some("Next.js"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },
        DetectionRule { marker_file: "nuxt.config.ts", language: "TypeScript", framework: Some("Nuxt"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },
        DetectionRule { marker_file: "angular.json", language: "TypeScript", framework: Some("Angular"), project_type: ProjectType::Website, run_command: Some("ng serve"), confidence: 0.95 },
        DetectionRule { marker_file: "svelte.config.js", language: "JavaScript", framework: Some("Svelte"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },
        DetectionRule { marker_file: "vite.config.ts", language: "TypeScript", framework: Some("Vite"), project_type: ProjectType::Application, run_command: Some("npm run dev"), confidence: 0.80 },
        DetectionRule { marker_file: "vite.config.js", language: "JavaScript", framework: Some("Vite"), project_type: ProjectType::Application, run_command: Some("npm run dev"), confidence: 0.80 },
        DetectionRule { marker_file: "astro.config.mjs", language: "TypeScript", framework: Some("Astro"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },
        DetectionRule { marker_file: "remix.config.js", language: "TypeScript", framework: Some("Remix"), project_type: ProjectType::Website, run_command: Some("npm run dev"), confidence: 0.95 },

        // ── Python ──
        DetectionRule { marker_file: "pyproject.toml", language: "Python", framework: None, project_type: ProjectType::Library, run_command: Some("python -m"), confidence: 0.90 },
        DetectionRule { marker_file: "setup.py", language: "Python", framework: None, project_type: ProjectType::Library, run_command: Some("python setup.py"), confidence: 0.85 },
        DetectionRule { marker_file: "requirements.txt", language: "Python", framework: None, project_type: ProjectType::Application, run_command: Some("python main.py"), confidence: 0.70 },
        DetectionRule { marker_file: "manage.py", language: "Python", framework: Some("Django"), project_type: ProjectType::Website, run_command: Some("python manage.py runserver"), confidence: 0.95 },
        DetectionRule { marker_file: "app.py", language: "Python", framework: Some("Flask"), project_type: ProjectType::Api, run_command: Some("flask run"), confidence: 0.75 },

        // ── Go ──
        DetectionRule { marker_file: "go.mod", language: "Go", framework: None, project_type: ProjectType::Application, run_command: Some("go run ."), confidence: 0.95 },
        DetectionRule { marker_file: "go.sum", language: "Go", framework: None, project_type: ProjectType::Application, run_command: Some("go run ."), confidence: 0.70 },

        // ── Java / JVM ──
        DetectionRule { marker_file: "pom.xml", language: "Java", framework: Some("Maven"), project_type: ProjectType::Application, run_command: Some("mvn spring-boot:run"), confidence: 0.90 },
        DetectionRule { marker_file: "build.gradle", language: "Java", framework: Some("Gradle"), project_type: ProjectType::Application, run_command: Some("gradle run"), confidence: 0.90 },
        DetectionRule { marker_file: "build.gradle.kts", language: "Kotlin", framework: Some("Gradle"), project_type: ProjectType::Application, run_command: Some("gradle run"), confidence: 0.90 },

        // ── C# / .NET ──
        DetectionRule { marker_file: "*.csproj", language: "C#", framework: Some(".NET"), project_type: ProjectType::Application, run_command: Some("dotnet run"), confidence: 0.90 },
        DetectionRule { marker_file: "*.sln", language: "C#", framework: Some(".NET"), project_type: ProjectType::Application, run_command: Some("dotnet run"), confidence: 0.85 },

        // ── Ruby ──
        DetectionRule { marker_file: "Gemfile", language: "Ruby", framework: None, project_type: ProjectType::Application, run_command: Some("bundle exec"), confidence: 0.85 },
        DetectionRule { marker_file: "Rakefile", language: "Ruby", framework: None, project_type: ProjectType::Library, run_command: None, confidence: 0.70 },
        DetectionRule { marker_file: "config.ru", language: "Ruby", framework: Some("Rack"), project_type: ProjectType::Api, run_command: Some("rackup"), confidence: 0.90 },

        // ── PHP ──
        DetectionRule { marker_file: "composer.json", language: "PHP", framework: None, project_type: ProjectType::Application, run_command: Some("php artisan serve"), confidence: 0.85 },
        DetectionRule { marker_file: "artisan", language: "PHP", framework: Some("Laravel"), project_type: ProjectType::Website, run_command: Some("php artisan serve"), confidence: 0.95 },

        // ── Zig ──
        DetectionRule { marker_file: "build.zig", language: "Zig", framework: None, project_type: ProjectType::Application, run_command: Some("zig build run"), confidence: 0.95 },

        // ── Elixir ──
        DetectionRule { marker_file: "mix.exs", language: "Elixir", framework: None, project_type: ProjectType::Application, run_command: Some("mix run"), confidence: 0.95 },

        // ── Swift ──
        DetectionRule { marker_file: "Package.swift", language: "Swift", framework: None, project_type: ProjectType::Application, run_command: Some("swift run"), confidence: 0.95 },

        // ── Dart / Flutter ──
        DetectionRule { marker_file: "pubspec.yaml", language: "Dart", framework: Some("Flutter"), project_type: ProjectType::Application, run_command: Some("flutter run"), confidence: 0.90 },

        // ── C/C++ ──
        DetectionRule { marker_file: "CMakeLists.txt", language: "C++", framework: Some("CMake"), project_type: ProjectType::Application, run_command: Some("cmake --build . && ./build/main"), confidence: 0.85 },
        DetectionRule { marker_file: "Makefile", language: "C", framework: None, project_type: ProjectType::Application, run_command: Some("make && ./main"), confidence: 0.60 },
        DetectionRule { marker_file: "meson.build", language: "C", framework: Some("Meson"), project_type: ProjectType::Application, run_command: Some("meson build && ninja -C build"), confidence: 0.85 },

        // ── Lua ──
        DetectionRule { marker_file: ".luarocks", language: "Lua", framework: None, project_type: ProjectType::Script, run_command: Some("lua main.lua"), confidence: 0.80 },

        // ── Haskell ──
        DetectionRule { marker_file: "stack.yaml", language: "Haskell", framework: Some("Stack"), project_type: ProjectType::Application, run_command: Some("stack run"), confidence: 0.95 },
        DetectionRule { marker_file: "*.cabal", language: "Haskell", framework: Some("Cabal"), project_type: ProjectType::Application, run_command: Some("cabal run"), confidence: 0.90 },
    ]
}

/// Space item detection rules
pub fn space_item_rules() -> Vec<(&'static str, SpaceItemType)> {
    vec![
        ("node_modules", SpaceItemType::NodeModules),
        (".venv", SpaceItemType::PythonVenv),
        ("venv", SpaceItemType::PythonVenv),
        ("__pycache__", SpaceItemType::CacheDir),
        (".tox", SpaceItemType::CacheDir),
        ("target", SpaceItemType::RustTarget),
        ("bin/Debug", SpaceItemType::DotNetBin),
        ("bin/Release", SpaceItemType::DotNetBin),
        ("obj", SpaceItemType::DotNetBin),
        ("build", SpaceItemType::BuildOutput),
        ("dist", SpaceItemType::BuildOutput),
        (".next", SpaceItemType::BuildOutput),
        (".nuxt", SpaceItemType::BuildOutput),
        ("Pods", SpaceItemType::PodInstall),
        (".gradle", SpaceItemType::GradleCache),
        (".m2/repository", SpaceItemType::MavenRepo),
        (".cache", SpaceItemType::CacheDir),
        ("tmp", SpaceItemType::TempDir),
        ("logs", SpaceItemType::LogDir),
    ]
}

// ============================================================================
// Exclusion patterns — files/dirs to skip during backup
// From BackupEngine.md "Universal Exclusion Taxonomy"
// ============================================================================

/// Patterns of directories that should be excluded from backups
/// because they can be regenerated via package manager commands
pub fn backup_exclusion_patterns() -> Vec<ExclusionPattern> {
    vec![
        // ── Dependency Directories ──
        ExclusionPattern { pattern: "node_modules".into(), category: ExclusionCategory::Dependencies, restore_cmd: Some("npm install".into()), estimated_savings_pct: 60.0 },
        ExclusionPattern { pattern: ".venv".into(), category: ExclusionCategory::Dependencies, restore_cmd: Some("python -m venv .venv".into()), estimated_savings_pct: 15.0 },
        ExclusionPattern { pattern: "venv".into(), category: ExclusionCategory::Dependencies, restore_cmd: Some("python -m venv venv".into()), estimated_savings_pct: 10.0 },
        ExclusionPattern { pattern: "__pycache__".into(), category: ExclusionCategory::Cache, restore_cmd: None, estimated_savings_pct: 1.0 },
        ExclusionPattern { pattern: ".tox".into(), category: ExclusionCategory::Cache, restore_cmd: None, estimated_savings_pct: 1.0 },
        ExclusionPattern { pattern: "target".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("cargo build".into()), estimated_savings_pct: 30.0 },
        ExclusionPattern { pattern: "Pods".into(), category: ExclusionCategory::Dependencies, restore_cmd: Some("pod install".into()), estimated_savings_pct: 5.0 },
        ExclusionPattern { pattern: "vendor".into(), category: ExclusionCategory::Dependencies, restore_cmd: Some("go mod vendor".into()), estimated_savings_pct: 5.0 },

        // ── Build Output ──
        ExclusionPattern { pattern: "dist".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("npm run build".into()), estimated_savings_pct: 3.0 },
        ExclusionPattern { pattern: "build".into(), category: ExclusionCategory::BuildOutput, restore_cmd: None, estimated_savings_pct: 3.0 },
        ExclusionPattern { pattern: ".next".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("npm run build".into()), estimated_savings_pct: 2.0 },
        ExclusionPattern { pattern: ".nuxt".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("npm run build".into()), estimated_savings_pct: 1.0 },
        ExclusionPattern { pattern: "bin/Debug".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("dotnet build".into()), estimated_savings_pct: 2.0 },
        ExclusionPattern { pattern: "bin/Release".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("dotnet build -c Release".into()), estimated_savings_pct: 2.0 },
        ExclusionPattern { pattern: "obj".into(), category: ExclusionCategory::BuildOutput, restore_cmd: Some("dotnet restore".into()), estimated_savings_pct: 1.0 },

        // ── IDE / Tool Cache ──
        ExclusionPattern { pattern: ".idea".into(), category: ExclusionCategory::IdeCache, restore_cmd: None, estimated_savings_pct: 0.1 },
        ExclusionPattern { pattern: ".vs".into(), category: ExclusionCategory::IdeCache, restore_cmd: None, estimated_savings_pct: 0.5 },
        ExclusionPattern { pattern: "*.suo".into(), category: ExclusionCategory::IdeCache, restore_cmd: None, estimated_savings_pct: 0.01 },
        ExclusionPattern { pattern: ".gradle".into(), category: ExclusionCategory::Cache, restore_cmd: None, estimated_savings_pct: 1.0 },
        ExclusionPattern { pattern: ".m2".into(), category: ExclusionCategory::Cache, restore_cmd: None, estimated_savings_pct: 5.0 },

        // ── OS / Temp ──
        ExclusionPattern { pattern: ".DS_Store".into(), category: ExclusionCategory::SystemJunk, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: "Thumbs.db".into(), category: ExclusionCategory::SystemJunk, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: "desktop.ini".into(), category: ExclusionCategory::SystemJunk, restore_cmd: None, estimated_savings_pct: 0.001 },

        // ── Security-sensitive ──
        ExclusionPattern { pattern: ".env".into(), category: ExclusionCategory::Sensitive, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: ".env.local".into(), category: ExclusionCategory::Sensitive, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: "*.pem".into(), category: ExclusionCategory::Sensitive, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: "*.key".into(), category: ExclusionCategory::Sensitive, restore_cmd: None, estimated_savings_pct: 0.001 },
        ExclusionPattern { pattern: "id_rsa".into(), category: ExclusionCategory::Sensitive, restore_cmd: None, estimated_savings_pct: 0.001 },
    ]
}

#[derive(Debug, Clone)]
pub struct ExclusionPattern {
    pub pattern: String,
    pub category: ExclusionCategory,
    pub restore_cmd: Option<String>,
    pub estimated_savings_pct: f64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExclusionCategory {
    Dependencies,
    BuildOutput,
    Cache,
    IdeCache,
    SystemJunk,
    Sensitive,
}

// ============================================================================
// Scan progress reporting
// ============================================================================

/// Progress updates sent from scanner to UI via channels
#[derive(Debug, Clone)]
pub enum ScanProgress {
    /// Scanning has started
    Started { roots: Vec<PathBuf>, worker_count: usize },
    /// A new directory is being scanned
    DirectoryEntered { path: PathBuf, depth: usize },
    /// A project was discovered
    ProjectFound { path: PathBuf, name: String, language: String },
    /// A space item was found
    SpaceItemFound { path: PathBuf, size_bytes: u64, item_type: SpaceItemType },
    /// A runtime was detected
    RuntimeFound { name: String, version: String },
    /// Progress percentage update
    Progress { dirs_scanned: u64, files_scanned: u64, projects_found: u64, pct: f64 },
    /// A non-fatal error occurred
    Error(ScanError),
    /// Scanning is complete
    Completed(ScanResult),
}

// ============================================================================
// Language statistics aggregation
// ============================================================================

/// Aggregate language statistics across all files
#[derive(Debug, Clone, Default)]
pub struct LanguageStats {
    pub language: String,
    pub files: u32,
    pub lines: u64,
    pub code_lines: u64,
    pub blank_lines: u64,
    pub comment_lines: u64,
    pub bytes: u64,
    pub avg_complexity: f64,
    pub max_complexity: f64,
}

/// Calculate language distribution from file data
pub fn calculate_language_distribution(
    files: &[(String, u64)], // (language, line_count)
) -> Vec<LanguageDistribution> {
    let total_lines: u64 = files.iter().map(|(_, lines)| lines).sum();
    if total_lines == 0 { return vec![]; }

    let mut by_lang: HashMap<String, (u64, u32)> = HashMap::new();
    for (lang, lines) in files {
        let entry = by_lang.entry(lang.clone()).or_insert((0, 0));
        entry.0 += lines;
        entry.1 += 1;
    }

    let mut result: Vec<LanguageDistribution> = by_lang.into_iter()
        .map(|(lang, (lines, file_count))| LanguageDistribution {
            language: lang,
            total_lines: lines,
            file_count,
            percentage: (lines as f64 / total_lines as f64) * 100.0,
        })
        .collect();

    result.sort_by(|a, b| b.total_lines.cmp(&a.total_lines));
    result
}

#[derive(Debug, Clone)]
pub struct LanguageDistribution {
    pub language: String,
    pub total_lines: u64,
    pub file_count: u32,
    pub percentage: f64,
}

// ============================================================================
// File analysis helpers
// ============================================================================

/// Detect language from file extension
pub fn detect_language(extension: &str) -> Option<&'static str> {
    match extension.to_lowercase().as_str() {
        "rs" => Some("Rust"),
        "py" | "pyw" | "pyi" => Some("Python"),
        "js" | "mjs" | "cjs" => Some("JavaScript"),
        "ts" | "mts" | "cts" => Some("TypeScript"),
        "go" => Some("Go"),
        "java" => Some("Java"),
        "kt" | "kts" => Some("Kotlin"),
        "swift" => Some("Swift"),
        "rb" => Some("Ruby"),
        "php" => Some("PHP"),
        "c" => Some("C"),
        "cpp" | "cc" | "cxx" => Some("C++"),
        "h" | "hpp" | "hxx" => Some("C/C++"),
        "cs" => Some("C#"),
        "lua" => Some("Lua"),
        "zig" => Some("Zig"),
        "dart" => Some("Dart"),
        "ex" | "exs" => Some("Elixir"),
        "erl" | "hrl" => Some("Erlang"),
        "hs" | "lhs" => Some("Haskell"),
        "ml" | "mli" => Some("OCaml"),
        "r" => Some("R"),
        "jl" => Some("Julia"),
        "v" => Some("V"),
        "nim" => Some("Nim"),
        "cr" => Some("Crystal"),
        "sh" | "bash" | "zsh" | "fish" => Some("Shell"),
        "ps1" | "psm1" | "psd1" => Some("PowerShell"),
        "bat" | "cmd" => Some("Batch"),
        "sql" => Some("SQL"),
        "html" | "htm" => Some("HTML"),
        "css" => Some("CSS"),
        "scss" | "sass" => Some("SCSS"),
        "less" => Some("Less"),
        "vue" => Some("Vue"),
        "svelte" => Some("Svelte"),
        "jsx" => Some("JSX"),
        "tsx" => Some("TSX"),
        "json" => Some("JSON"),
        "yaml" | "yml" => Some("YAML"),
        "toml" => Some("TOML"),
        "xml" => Some("XML"),
        "md" | "markdown" => Some("Markdown"),
        "proto" => Some("Protobuf"),
        "graphql" | "gql" => Some("GraphQL"),
        "tf" | "hcl" => Some("Terraform"),
        "dockerfile" => Some("Docker"),
        _ => None,
    }
}

/// Estimate code quality from basic file metrics
pub fn estimate_file_quality(
    line_count: u64,
    function_count: u32,
    complexity_avg: f64,
    has_tests: bool,
    has_comments: bool,
) -> u8 {
    let mut score: f64 = 50.0;

    // Size scoring: very small files are suspicious, very large files are bad
    if line_count < 10 { score -= 5.0; }
    else if line_count < 50 { score += 5.0; }
    else if line_count < 500 { score += 10.0; }
    else if line_count < 2000 { score += 5.0; }
    else if line_count > 5000 { score -= 10.0; }

    // Function count: more modular = better
    if function_count > 0 {
        let lines_per_func = line_count / function_count as u64;
        if lines_per_func < 50 { score += 10.0; }
        else if lines_per_func < 100 { score += 5.0; }
        else { score -= 5.0; }
    }

    // Complexity: lower is better
    if complexity_avg < 5.0 { score += 10.0; }
    else if complexity_avg < 10.0 { score += 5.0; }
    else if complexity_avg > 20.0 { score -= 15.0; }
    else if complexity_avg > 15.0 { score -= 10.0; }

    // Test presence
    if has_tests { score += 15.0; }

    // Comments presence
    if has_comments { score += 5.0; }

    score.clamp(0.0, 100.0) as u8
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_detect_language_rs() {
        assert_eq!(detect_language("rs"), Some("Rust"));
    }

    #[test]
    fn test_detect_language_unknown() {
        assert_eq!(detect_language("xyz"), None);
    }

    #[test]
    fn test_language_distribution() {
        let files = vec![
            ("Rust".into(), 5000u64),
            ("Python".into(), 3000),
            ("Rust".into(), 2000),
            ("Go".into(), 1000),
        ];
        let dist = calculate_language_distribution(&files);
        assert_eq!(dist[0].language, "Rust");
        assert_eq!(dist[0].total_lines, 7000);
        assert!(dist[0].percentage > 60.0);
    }

    #[test]
    fn test_space_item_restorable() {
        assert!(SpaceItemType::NodeModules.is_restorable());
        assert!(!SpaceItemType::LogDir.is_restorable());
    }

    #[test]
    fn test_detection_rules_count() {
        let rules = detection_rules();
        assert!(rules.len() >= 30);
    }

    #[test]
    fn test_exclusion_patterns_count() {
        let patterns = backup_exclusion_patterns();
        assert!(patterns.len() >= 20);
    }

    #[test]
    fn test_quality_estimate_good() {
        let q = estimate_file_quality(200, 10, 5.0, true, true);
        assert!(q >= 70);
    }

    #[test]
    fn test_quality_estimate_poor() {
        let q = estimate_file_quality(10000, 2, 25.0, false, false);
        assert!(q < 50);
    }
}
