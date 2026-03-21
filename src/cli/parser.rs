// ============================================================================
// AXAR CLI Parser — Complete argument grammar from CommandDesign.md
// the character of your code. the character of you.
// ============================================================================

use std::path::PathBuf;

/// Top-level AXAR CLI application definition.
/// Implements the command grammar documented in CommandDesign.md:
///   axar [--screen <name>] [--json] [--quiet] [--no-color] [--plain]
///   axar version [tool]
///   axar status
///   axar projects [--filter <query>] [--sort <field>] [--limit <n>]
///   axar health [project] [--json]
///   axar backup [--dest <path>] [--dry-run] [--incremental] [--exclude <patterns>]
///   axar restore <source> [--dest <path>]
///   axar clean [--dry-run] [--auto]
///   axar update [tool] [--all] [--yes]
///   axar doctor
///   axar export [--format <fmt>] [--output <path>]
///   axar scan [--full] [--path <dir>]
///   axar daemon [start|stop|status]
///   axar config [key] [value] [--reset]
///   axar identity
///   axar run <project>
#[derive(Debug, Clone)]
pub struct AxarCli {
    pub global_opts: GlobalOptions,
    pub command: Option<Command>,
}

/// Global options that apply to all commands.
/// From CommandDesign.md: "Arguments are an escape hatch."
#[derive(Debug, Clone, Default)]
pub struct GlobalOptions {
    /// Jump directly to a specific screen: home, projects, system, identity, backup, space, engine
    pub screen: Option<ScreenName>,
    /// Output JSON instead of TUI for piping/scripting
    pub json: bool,
    /// Suppress all non-essential output
    pub quiet: bool,
    /// Disable colors entirely (NFR-022)
    pub no_color: bool,
    /// Plain text mode: no TUI, no interactive, suitable for piping (NFR-023)
    pub plain: bool,
    /// Enable developer/debug mode
    pub dev: bool,
    /// Force rescan on startup
    pub rescan: bool,
    /// Custom config file path
    pub config: Option<PathBuf>,
    /// Database file path override
    pub db_path: Option<PathBuf>,
    /// Verbosity level (0=normal, 1=verbose, 2=debug, 3=trace)
    pub verbosity: u8,
}

/// Named screens from CommandDesign.md home navigation
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ScreenName {
    Home,
    Projects,
    System,
    Identity,
    Backup,
    Space,
    Engine,
    Settings,
    Help,
}

/// All supported commands
#[derive(Debug, Clone)]
pub enum Command {
    /// Show version info for AXAR or a specific tool
    Version(VersionArgs),
    /// Show quick system status summary
    Status,
    /// List/filter/sort projects
    Projects(ProjectsArgs),
    /// Show health score for all or specific project
    Health(HealthArgs),
    /// Run the backup engine
    Backup(BackupArgs),
    /// Restore from a backup
    Restore(RestoreArgs),
    /// Interactive cleanup
    Clean(CleanArgs),
    /// Update runtimes
    Update(UpdateArgs),
    /// System diagnostics
    Doctor,
    /// Export developer card or data
    Export(ExportArgs),
    /// Run a filesystem scan
    Scan(ScanArgs),
    /// Manage the background daemon
    Daemon(DaemonArgs),
    /// View or set configuration
    Config(ConfigArgs),
    /// Show developer identity card
    Identity,
    /// Launch a project
    Run(RunArgs),
    /// Conversational AI interface
    Ask(AskArgs),
}

// ============================================================================
// Command Argument Structures
// ============================================================================

#[derive(Debug, Clone, Default)]
pub struct VersionArgs {
    /// Specific tool to check version for (e.g., "node", "python", "rust")
    pub tool: Option<String>,
    /// Check all tools
    pub all: bool,
    /// Include latest available versions
    pub check_latest: bool,
}

#[derive(Debug, Clone, Default)]
pub struct ProjectsArgs {
    /// Filter expression (fuzzy search)
    pub filter: Option<String>,
    /// Sort field: name, language, size, activity, health, quality
    pub sort: Option<ProjectSort>,
    /// Sort direction
    pub ascending: bool,
    /// Maximum number of results
    pub limit: Option<usize>,
    /// Show only specific status
    pub status: Option<ProjectStatus>,
    /// Show only specific language
    pub language: Option<String>,
    /// Show only specific type
    pub project_type: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProjectSort {
    Name,
    Language,
    Size,
    Activity,
    Health,
    Quality,
    Created,
    Lines,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProjectStatus {
    Active,
    Dormant,
    Abandoned,
    Archived,
    All,
}

#[derive(Debug, Clone, Default)]
pub struct HealthArgs {
    /// Specific project name or path
    pub project: Option<String>,
    /// Show detailed breakdown
    pub detailed: bool,
    /// Include suggestions
    pub suggestions: bool,
}

#[derive(Debug, Clone, Default)]
pub struct BackupArgs {
    /// Destination path for backup
    pub destination: Option<PathBuf>,
    /// Only show what would be backed up, don't copy
    pub dry_run: bool,
    /// Perform incremental backup (only changed files)
    pub incremental: bool,
    /// Additional exclusion patterns
    pub exclude: Vec<String>,
    /// Include specific projects only
    pub include: Vec<String>,
    /// Number of parallel copy workers
    pub workers: Option<usize>,
    /// Verify checksums after copy
    pub verify: bool,
    /// Skip confirmation prompt
    pub yes: bool,
    /// Filter by project status
    pub status_filter: Option<ProjectStatus>,
    /// Minimum days since last backup
    pub min_age_days: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct RestoreArgs {
    /// Source backup path
    pub source: PathBuf,
    /// Destination directory for restored projects
    pub destination: Option<PathBuf>,
    /// Skip dependency installation
    pub skip_install: bool,
    /// Only restore specific projects
    pub projects: Vec<String>,
    /// Skip confirmation
    pub yes: bool,
    /// Number of parallel workers
    pub workers: Option<usize>,
}

#[derive(Debug, Clone, Default)]
pub struct CleanArgs {
    /// Show what would be cleaned without action
    pub dry_run: bool,
    /// Automatically clean safe items without prompting
    pub auto: bool,
    /// Minimum age in days for cleanup candidates
    pub min_age_days: Option<u32>,
    /// Only clean specific types (node_modules, venv, target, etc.)
    pub types: Vec<String>,
    /// Minimum size in MB for cleanup candidates
    pub min_size_mb: Option<u64>,
}

#[derive(Debug, Clone, Default)]
pub struct UpdateArgs {
    /// Specific tool to update
    pub tool: Option<String>,
    /// Update all outdated tools
    pub all: bool,
    /// Skip confirmation prompts
    pub yes: bool,
    /// Only check, don't update
    pub check_only: bool,
}

#[derive(Debug, Clone, Default)]
pub struct ExportArgs {
    /// Export format: png, svg, ansi, json, markdown
    pub format: Option<ExportFormat>,
    /// Output file path
    pub output: Option<PathBuf>,
    /// Card size: full, compact, minimal
    pub size: Option<CardSize>,
    /// Include QR code
    pub qr: bool,
    /// Custom display name override
    pub name: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExportFormat {
    Png,
    Svg,
    Ansi,
    Json,
    Markdown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CardSize {
    Full,      // Level 1: full terminal width
    Compact,   // Level 2: 80x32 fixed
    Minimal,   // Level 3: 60x16 minimal
}

#[derive(Debug, Clone, Default)]
pub struct ScanArgs {
    /// Force full rescan (ignore cache)
    pub full: bool,
    /// Scan specific directory only
    pub path: Option<PathBuf>,
    /// Maximum scan depth
    pub max_depth: Option<usize>,
    /// Include hidden directories
    pub include_hidden: bool,
}

#[derive(Debug, Clone)]
pub struct DaemonArgs {
    /// Daemon action
    pub action: DaemonAction,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DaemonAction {
    Start,
    Stop,
    Status,
    Restart,
    Logs,
}

#[derive(Debug, Clone, Default)]
pub struct ConfigArgs {
    /// Config key to get/set
    pub key: Option<String>,
    /// Value to set
    pub value: Option<String>,
    /// Reset to default
    pub reset: bool,
    /// List all config values
    pub list: bool,
    /// Show only specific category
    pub category: Option<String>,
}

#[derive(Debug, Clone)]
pub struct RunArgs {
    /// Project name or path to run
    pub project: String,
    /// Custom command override
    pub command: Option<String>,
    /// Pass arguments to the project's start command
    pub args: Vec<String>,
    /// Run in background
    pub background: bool,
}

#[derive(Debug, Clone, Default)]
pub struct AskArgs {
    /// Natural language question
    pub question: Option<String>,
    /// Use cloud AI (if configured)
    pub cloud: bool,
    /// Conversation mode (persistent context)
    pub chat: bool,
}

// ============================================================================
// Parsing Implementation
// ============================================================================

/// Parse errors that can occur during CLI argument parsing
#[derive(Debug, Clone)]
pub enum ParseError {
    UnknownCommand(String),
    MissingArgument(String),
    InvalidValue { flag: String, value: String, expected: String },
    ConflictingFlags(String, String),
    MissingRequiredArg(String),
}

impl std::fmt::Display for ParseError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ParseError::UnknownCommand(cmd) => write!(f, "Unknown command: '{cmd}'. Run 'axar --help' for usage."),
            ParseError::MissingArgument(flag) => write!(f, "Flag '{flag}' requires a value."),
            ParseError::InvalidValue { flag, value, expected } => {
                write!(f, "Invalid value '{value}' for '{flag}'. Expected: {expected}")
            }
            ParseError::ConflictingFlags(a, b) => write!(f, "Flags '{a}' and '{b}' cannot be used together."),
            ParseError::MissingRequiredArg(arg) => write!(f, "Missing required argument: {arg}"),
        }
    }
}

impl std::error::Error for ParseError {}

/// Exit code contract from CommandDesign.md:
/// 0 = success
/// 1 = general error (something went wrong)
/// 2 = user cancelled (Ctrl+C or explicit quit)
/// 3 = nothing to do (no projects found, nothing to clean, etc.)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum ExitCode {
    Success = 0,
    Error = 1,
    Cancelled = 2,
    NothingToDo = 3,
}

impl From<ExitCode> for i32 {
    fn from(code: ExitCode) -> i32 {
        code as i32
    }
}

impl AxarCli {
    /// Parse command line arguments into an AxarCli struct.
    /// If no arguments are provided, returns None for command (launches TUI).
    pub fn parse(args: &[String]) -> Result<Self, ParseError> {
        let mut global_opts = GlobalOptions::default();
        let mut command = None;
        let mut i = 0;

        // First pass: extract global flags
        while i < args.len() {
            match args[i].as_str() {
                "--json" => { global_opts.json = true; i += 1; }
                "--quiet" | "-q" => { global_opts.quiet = true; i += 1; }
                "--no-color" => { global_opts.no_color = true; i += 1; }
                "--plain" => { global_opts.plain = true; i += 1; }
                "--dev" => { global_opts.dev = true; i += 1; }
                "--rescan" => { global_opts.rescan = true; i += 1; }
                "-v" => { global_opts.verbosity = 1; i += 1; }
                "-vv" => { global_opts.verbosity = 2; i += 1; }
                "-vvv" => { global_opts.verbosity = 3; i += 1; }
                "--screen" => {
                    i += 1;
                    let name = args.get(i).ok_or(ParseError::MissingArgument("--screen".into()))?;
                    global_opts.screen = Some(parse_screen_name(name)?);
                    i += 1;
                }
                "--config" => {
                    i += 1;
                    let path = args.get(i).ok_or(ParseError::MissingArgument("--config".into()))?;
                    global_opts.config = Some(PathBuf::from(path));
                    i += 1;
                }
                "--db" => {
                    i += 1;
                    let path = args.get(i).ok_or(ParseError::MissingArgument("--db".into()))?;
                    global_opts.db_path = Some(PathBuf::from(path));
                    i += 1;
                }
                _ => break, // Not a global flag, must be a command
            }
        }

        // Second pass: parse command
        if i < args.len() {
            let cmd_str = &args[i];
            i += 1;
            let remaining = &args[i..];

            command = Some(match cmd_str.as_str() {
                "version" | "v" | "--version" | "-V" => Command::Version(parse_version_args(remaining)?),
                "status" | "s" => Command::Status,
                "projects" | "p" | "ls" => Command::Projects(parse_projects_args(remaining)?),
                "health" | "h" => Command::Health(parse_health_args(remaining)?),
                "backup" | "b" => Command::Backup(parse_backup_args(remaining)?),
                "restore" | "r" => Command::Restore(parse_restore_args(remaining)?),
                "clean" | "c" => Command::Clean(parse_clean_args(remaining)?),
                "update" | "u" => Command::Update(parse_update_args(remaining)?),
                "doctor" | "d" => Command::Doctor,
                "export" | "e" => Command::Export(parse_export_args(remaining)?),
                "scan" => Command::Scan(parse_scan_args(remaining)?),
                "daemon" => Command::Daemon(parse_daemon_args(remaining)?),
                "config" | "cfg" => Command::Config(parse_config_args(remaining)?),
                "identity" | "id" | "card" => Command::Identity,
                "run" | "start" => Command::Run(parse_run_args(remaining)?),
                "ask" | "ai" | "chat" => Command::Ask(parse_ask_args(remaining)?),
                "--help" | "-h" | "help" => {
                    // Help is handled separately in the handler
                    return Ok(AxarCli { global_opts, command: None });
                }
                other => return Err(ParseError::UnknownCommand(other.to_string())),
            });
        }

        // Validate conflicting flags
        if global_opts.json && global_opts.plain {
            return Err(ParseError::ConflictingFlags("--json".into(), "--plain".into()));
        }

        Ok(AxarCli { global_opts, command })
    }
}

// ============================================================================
// Individual command parsers
// ============================================================================

fn parse_screen_name(name: &str) -> Result<ScreenName, ParseError> {
    match name.to_lowercase().as_str() {
        "home" | "h" => Ok(ScreenName::Home),
        "projects" | "p" => Ok(ScreenName::Projects),
        "system" | "sys" | "s" => Ok(ScreenName::System),
        "identity" | "id" | "card" => Ok(ScreenName::Identity),
        "backup" | "b" => Ok(ScreenName::Backup),
        "space" | "disk" => Ok(ScreenName::Space),
        "engine" | "e" => Ok(ScreenName::Engine),
        "settings" | "config" => Ok(ScreenName::Settings),
        "help" | "?" => Ok(ScreenName::Help),
        other => Err(ParseError::InvalidValue {
            flag: "--screen".into(),
            value: other.into(),
            expected: "home, projects, system, identity, backup, space, engine, settings, help".into(),
        }),
    }
}

fn parse_version_args(args: &[String]) -> Result<VersionArgs, ParseError> {
    let mut result = VersionArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--all" | "-a" => { result.all = true; i += 1; }
            "--check" | "--latest" => { result.check_latest = true; i += 1; }
            _ if !args[i].starts_with('-') => { result.tool = Some(args[i].clone()); i += 1; }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_projects_args(args: &[String]) -> Result<ProjectsArgs, ParseError> {
    let mut result = ProjectsArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--filter" | "-f" => {
                i += 1;
                result.filter = Some(args.get(i).ok_or(ParseError::MissingArgument("--filter".into()))?.clone());
                i += 1;
            }
            "--sort" | "-s" => {
                i += 1;
                let sort_str = args.get(i).ok_or(ParseError::MissingArgument("--sort".into()))?;
                result.sort = Some(parse_project_sort(sort_str)?);
                i += 1;
            }
            "--asc" => { result.ascending = true; i += 1; }
            "--limit" | "-n" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--limit".into()))?;
                result.limit = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--limit".into(), value: n.clone(), expected: "positive integer".into()
                })?);
                i += 1;
            }
            "--status" => {
                i += 1;
                let s = args.get(i).ok_or(ParseError::MissingArgument("--status".into()))?;
                result.status = Some(parse_project_status(s)?);
                i += 1;
            }
            "--language" | "--lang" => {
                i += 1;
                result.language = Some(args.get(i).ok_or(ParseError::MissingArgument("--language".into()))?.clone());
                i += 1;
            }
            "--type" => {
                i += 1;
                result.project_type = Some(args.get(i).ok_or(ParseError::MissingArgument("--type".into()))?.clone());
                i += 1;
            }
            _ if !args[i].starts_with('-') && result.filter.is_none() => {
                result.filter = Some(args[i].clone()); i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_project_sort(s: &str) -> Result<ProjectSort, ParseError> {
    match s.to_lowercase().as_str() {
        "name" | "n" => Ok(ProjectSort::Name),
        "language" | "lang" | "l" => Ok(ProjectSort::Language),
        "size" | "s" => Ok(ProjectSort::Size),
        "activity" | "a" | "last" => Ok(ProjectSort::Activity),
        "health" | "h" => Ok(ProjectSort::Health),
        "quality" | "q" => Ok(ProjectSort::Quality),
        "created" | "c" | "new" => Ok(ProjectSort::Created),
        "lines" => Ok(ProjectSort::Lines),
        other => Err(ParseError::InvalidValue {
            flag: "--sort".into(), value: other.into(),
            expected: "name, language, size, activity, health, quality, created, lines".into()
        }),
    }
}

fn parse_project_status(s: &str) -> Result<ProjectStatus, ParseError> {
    match s.to_lowercase().as_str() {
        "active" | "a" => Ok(ProjectStatus::Active),
        "dormant" | "d" => Ok(ProjectStatus::Dormant),
        "abandoned" | "x" => Ok(ProjectStatus::Abandoned),
        "archived" => Ok(ProjectStatus::Archived),
        "all" | "*" => Ok(ProjectStatus::All),
        other => Err(ParseError::InvalidValue {
            flag: "--status".into(), value: other.into(),
            expected: "active, dormant, abandoned, archived, all".into()
        }),
    }
}

fn parse_health_args(args: &[String]) -> Result<HealthArgs, ParseError> {
    let mut result = HealthArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--detailed" | "-d" => { result.detailed = true; i += 1; }
            "--suggestions" | "--suggest" => { result.suggestions = true; i += 1; }
            _ if !args[i].starts_with('-') => { result.project = Some(args[i].clone()); i += 1; }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_backup_args(args: &[String]) -> Result<BackupArgs, ParseError> {
    let mut result = BackupArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--dest" | "--destination" | "-d" => {
                i += 1;
                result.destination = Some(PathBuf::from(
                    args.get(i).ok_or(ParseError::MissingArgument("--dest".into()))?
                ));
                i += 1;
            }
            "--dry-run" | "--dry" => { result.dry_run = true; i += 1; }
            "--incremental" | "-i" => { result.incremental = true; i += 1; }
            "--exclude" | "-e" => {
                i += 1;
                result.exclude.push(args.get(i).ok_or(ParseError::MissingArgument("--exclude".into()))?.clone());
                i += 1;
            }
            "--include" => {
                i += 1;
                result.include.push(args.get(i).ok_or(ParseError::MissingArgument("--include".into()))?.clone());
                i += 1;
            }
            "--workers" | "-w" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--workers".into()))?;
                result.workers = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--workers".into(), value: n.clone(), expected: "positive integer (1-32)".into()
                })?);
                i += 1;
            }
            "--verify" => { result.verify = true; i += 1; }
            "--yes" | "-y" => { result.yes = true; i += 1; }
            "--status" => {
                i += 1;
                let s = args.get(i).ok_or(ParseError::MissingArgument("--status".into()))?;
                result.status_filter = Some(parse_project_status(s)?);
                i += 1;
            }
            _ if !args[i].starts_with('-') && result.destination.is_none() => {
                result.destination = Some(PathBuf::from(&args[i])); i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_restore_args(args: &[String]) -> Result<RestoreArgs, ParseError> {
    let mut source = None;
    let mut dest = None;
    let mut skip_install = false;
    let mut projects = Vec::new();
    let mut yes = false;
    let mut workers = None;
    let mut i = 0;

    while i < args.len() {
        match args[i].as_str() {
            "--dest" | "-d" => {
                i += 1;
                dest = Some(PathBuf::from(args.get(i).ok_or(ParseError::MissingArgument("--dest".into()))?));
                i += 1;
            }
            "--skip-install" | "--no-install" => { skip_install = true; i += 1; }
            "--project" | "-p" => {
                i += 1;
                projects.push(args.get(i).ok_or(ParseError::MissingArgument("--project".into()))?.clone());
                i += 1;
            }
            "--yes" | "-y" => { yes = true; i += 1; }
            "--workers" | "-w" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--workers".into()))?;
                workers = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--workers".into(), value: n.clone(), expected: "positive integer".into()
                })?);
                i += 1;
            }
            _ if !args[i].starts_with('-') && source.is_none() => {
                source = Some(PathBuf::from(&args[i])); i += 1;
            }
            _ => { i += 1; }
        }
    }

    Ok(RestoreArgs {
        source: source.ok_or(ParseError::MissingRequiredArg("source path".into()))?,
        destination: dest,
        skip_install,
        projects,
        yes,
        workers,
    })
}

fn parse_clean_args(args: &[String]) -> Result<CleanArgs, ParseError> {
    let mut result = CleanArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--dry-run" | "--dry" => { result.dry_run = true; i += 1; }
            "--auto" | "-a" => { result.auto = true; i += 1; }
            "--min-age" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--min-age".into()))?;
                result.min_age_days = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--min-age".into(), value: n.clone(), expected: "days as integer".into()
                })?);
                i += 1;
            }
            "--type" | "-t" => {
                i += 1;
                result.types.push(args.get(i).ok_or(ParseError::MissingArgument("--type".into()))?.clone());
                i += 1;
            }
            "--min-size" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--min-size".into()))?;
                result.min_size_mb = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--min-size".into(), value: n.clone(), expected: "size in MB".into()
                })?);
                i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_update_args(args: &[String]) -> Result<UpdateArgs, ParseError> {
    let mut result = UpdateArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--all" | "-a" => { result.all = true; i += 1; }
            "--yes" | "-y" => { result.yes = true; i += 1; }
            "--check" | "--dry-run" => { result.check_only = true; i += 1; }
            _ if !args[i].starts_with('-') => { result.tool = Some(args[i].clone()); i += 1; }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_export_args(args: &[String]) -> Result<ExportArgs, ParseError> {
    let mut result = ExportArgs { qr: true, ..Default::default() };
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--format" | "-f" => {
                i += 1;
                let fmt = args.get(i).ok_or(ParseError::MissingArgument("--format".into()))?;
                result.format = Some(match fmt.to_lowercase().as_str() {
                    "png" => ExportFormat::Png,
                    "svg" => ExportFormat::Svg,
                    "ansi" | "ans" | "terminal" => ExportFormat::Ansi,
                    "json" => ExportFormat::Json,
                    "markdown" | "md" => ExportFormat::Markdown,
                    other => return Err(ParseError::InvalidValue {
                        flag: "--format".into(), value: other.into(),
                        expected: "png, svg, ansi, json, markdown".into()
                    }),
                });
                i += 1;
            }
            "--output" | "-o" => {
                i += 1;
                result.output = Some(PathBuf::from(
                    args.get(i).ok_or(ParseError::MissingArgument("--output".into()))?
                ));
                i += 1;
            }
            "--size" | "-s" => {
                i += 1;
                let size = args.get(i).ok_or(ParseError::MissingArgument("--size".into()))?;
                result.size = Some(match size.to_lowercase().as_str() {
                    "full" => CardSize::Full,
                    "compact" => CardSize::Compact,
                    "minimal" | "mini" => CardSize::Minimal,
                    other => return Err(ParseError::InvalidValue {
                        flag: "--size".into(), value: other.into(),
                        expected: "full, compact, minimal".into()
                    }),
                });
                i += 1;
            }
            "--no-qr" => { result.qr = false; i += 1; }
            "--name" => {
                i += 1;
                result.name = Some(args.get(i).ok_or(ParseError::MissingArgument("--name".into()))?.clone());
                i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_scan_args(args: &[String]) -> Result<ScanArgs, ParseError> {
    let mut result = ScanArgs::default();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--full" | "-f" => { result.full = true; i += 1; }
            "--path" | "-p" => {
                i += 1;
                result.path = Some(PathBuf::from(args.get(i).ok_or(ParseError::MissingArgument("--path".into()))?));
                i += 1;
            }
            "--depth" | "-d" => {
                i += 1;
                let n = args.get(i).ok_or(ParseError::MissingArgument("--depth".into()))?;
                result.max_depth = Some(n.parse().map_err(|_| ParseError::InvalidValue {
                    flag: "--depth".into(), value: n.clone(), expected: "positive integer".into()
                })?);
                i += 1;
            }
            "--hidden" => { result.include_hidden = true; i += 1; }
            _ if !args[i].starts_with('-') && result.path.is_none() => {
                result.path = Some(PathBuf::from(&args[i])); i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_daemon_args(args: &[String]) -> Result<DaemonArgs, ParseError> {
    let action = if let Some(arg) = args.first() {
        match arg.as_str() {
            "start" => DaemonAction::Start,
            "stop" => DaemonAction::Stop,
            "status" => DaemonAction::Status,
            "restart" => DaemonAction::Restart,
            "logs" | "log" => DaemonAction::Logs,
            other => return Err(ParseError::InvalidValue {
                flag: "daemon".into(), value: other.into(),
                expected: "start, stop, status, restart, logs".into()
            }),
        }
    } else {
        DaemonAction::Status
    };
    Ok(DaemonArgs { action })
}

fn parse_config_args(args: &[String]) -> Result<ConfigArgs, ParseError> {
    let mut result = ConfigArgs::default();
    let mut positional = 0;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--reset" => { result.reset = true; i += 1; }
            "--list" | "-l" => { result.list = true; i += 1; }
            "--category" | "-c" => {
                i += 1;
                result.category = Some(args.get(i).ok_or(ParseError::MissingArgument("--category".into()))?.clone());
                i += 1;
            }
            _ if !args[i].starts_with('-') => {
                if positional == 0 { result.key = Some(args[i].clone()); }
                else if positional == 1 { result.value = Some(args[i].clone()); }
                positional += 1;
                i += 1;
            }
            _ => { i += 1; }
        }
    }
    Ok(result)
}

fn parse_run_args(args: &[String]) -> Result<RunArgs, ParseError> {
    let project = args.first()
        .ok_or(ParseError::MissingRequiredArg("project name or path".into()))?
        .clone();
    let mut command = None;
    let mut pass_args = Vec::new();
    let mut background = false;
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--command" | "-c" => {
                i += 1;
                command = Some(args.get(i).ok_or(ParseError::MissingArgument("--command".into()))?.clone());
                i += 1;
            }
            "--background" | "--bg" => { background = true; i += 1; }
            "--" => { pass_args.extend(args[i+1..].iter().cloned()); break; }
            _ => { pass_args.push(args[i].clone()); i += 1; }
        }
    }
    Ok(RunArgs { project, command, args: pass_args, background })
}

fn parse_ask_args(args: &[String]) -> Result<AskArgs, ParseError> {
    let mut result = AskArgs::default();
    let mut question_parts = Vec::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--cloud" => { result.cloud = true; i += 1; }
            "--chat" => { result.chat = true; i += 1; }
            _ if !args[i].starts_with('-') => { question_parts.push(args[i].clone()); i += 1; }
            _ => { i += 1; }
        }
    }
    if !question_parts.is_empty() {
        result.question = Some(question_parts.join(" "));
    }
    Ok(result)
}

// ============================================================================
// Shell aliases and completions (from CommandDesign.md)
// ============================================================================

/// Generate shell alias suggestions
pub fn shell_aliases() -> Vec<(&'static str, &'static str)> {
    vec![
        ("alias ax='axar'", "Short alias"),
        ("alias axp='axar projects'", "Quick project list"),
        ("alias axb='axar backup'", "Quick backup"),
        ("alias axs='axar status'", "Quick status"),
        ("alias axh='axar health'", "Quick health check"),
        ("alias axu='axar update'", "Quick runtime update"),
        ("alias axc='axar clean'", "Quick cleanup"),
        ("alias axr='axar run'", "Quick project run"),
        ("alias axi='axar identity'", "Quick identity card"),
    ]
}

/// Generate completion suggestions for the current input
pub fn complete_command(partial: &str) -> Vec<&'static str> {
    let commands = [
        "version", "status", "projects", "health", "backup", "restore",
        "clean", "update", "doctor", "export", "scan", "daemon", "config",
        "identity", "run", "ask", "help",
    ];
    commands.iter()
        .filter(|cmd| cmd.starts_with(partial))
        .copied()
        .collect()
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_no_args_launches_tui() {
        let cli = AxarCli::parse(&[]).unwrap();
        assert!(cli.command.is_none());
    }

    #[test]
    fn test_global_json_flag() {
        let cli = AxarCli::parse(&["--json".into(), "status".into()]).unwrap();
        assert!(cli.global_opts.json);
    }

    #[test]
    fn test_version_command() {
        let cli = AxarCli::parse(&["version".into()]).unwrap();
        assert!(matches!(cli.command, Some(Command::Version(_))));
    }

    #[test]
    fn test_version_with_tool() {
        let cli = AxarCli::parse(&["version".into(), "node".into()]).unwrap();
        if let Some(Command::Version(args)) = cli.command {
            assert_eq!(args.tool, Some("node".into()));
        } else { panic!("Expected Version command"); }
    }

    #[test]
    fn test_projects_with_filter() {
        let cli = AxarCli::parse(&["projects".into(), "--filter".into(), "rust".into()]).unwrap();
        if let Some(Command::Projects(args)) = cli.command {
            assert_eq!(args.filter, Some("rust".into()));
        } else { panic!("Expected Projects command"); }
    }

    #[test]
    fn test_backup_with_dest() {
        let cli = AxarCli::parse(&["backup".into(), "--dest".into(), "/mnt/usb".into()]).unwrap();
        if let Some(Command::Backup(args)) = cli.command {
            assert_eq!(args.destination, Some(PathBuf::from("/mnt/usb")));
        } else { panic!("Expected Backup command"); }
    }

    #[test]
    fn test_restore_requires_source() {
        let result = AxarCli::parse(&["restore".into()]);
        assert!(result.is_err());
    }

    #[test]
    fn test_unknown_command() {
        let result = AxarCli::parse(&["foobar".into()]);
        assert!(matches!(result, Err(ParseError::UnknownCommand(_))));
    }

    #[test]
    fn test_conflicting_flags() {
        let result = AxarCli::parse(&["--json".into(), "--plain".into(), "status".into()]);
        assert!(matches!(result, Err(ParseError::ConflictingFlags(_, _))));
    }

    #[test]
    fn test_export_format_png() {
        let cli = AxarCli::parse(&["export".into(), "--format".into(), "png".into()]).unwrap();
        if let Some(Command::Export(args)) = cli.command {
            assert_eq!(args.format, Some(ExportFormat::Png));
        } else { panic!("Expected Export command"); }
    }

    #[test]
    fn test_daemon_status() {
        let cli = AxarCli::parse(&["daemon".into(), "status".into()]).unwrap();
        if let Some(Command::Daemon(args)) = cli.command {
            assert_eq!(args.action, DaemonAction::Status);
        } else { panic!("Expected Daemon command"); }
    }

    #[test]
    fn test_screen_navigation() {
        let cli = AxarCli::parse(&["--screen".into(), "identity".into()]).unwrap();
        assert_eq!(cli.global_opts.screen, Some(ScreenName::Identity));
        assert!(cli.command.is_none());
    }

    #[test]
    fn test_clean_dry_run() {
        let cli = AxarCli::parse(&["clean".into(), "--dry-run".into()]).unwrap();
        if let Some(Command::Clean(args)) = cli.command {
            assert!(args.dry_run);
        } else { panic!("Expected Clean command"); }
    }

    #[test]
    fn test_run_with_project() {
        let cli = AxarCli::parse(&["run".into(), "my-app".into()]).unwrap();
        if let Some(Command::Run(args)) = cli.command {
            assert_eq!(args.project, "my-app");
        } else { panic!("Expected Run command"); }
    }

    #[test]
    fn test_ask_with_question() {
        let cli = AxarCli::parse(&["ask".into(), "which".into(), "project".into(), "is".into(), "biggest".into()]).unwrap();
        if let Some(Command::Ask(args)) = cli.command {
            assert_eq!(args.question, Some("which project is biggest".into()));
        } else { panic!("Expected Ask command"); }
    }

    #[test]
    fn test_command_completions() {
        let completions = complete_command("ba");
        assert!(completions.contains(&"backup"));
    }
}
