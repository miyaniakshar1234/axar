# AXAR — Claude Code Build Prompts
> Exact prompts to hand to Claude Code, in order.
> **Created by: Aksharbhai Miyani**

---

## How to Use This Document

Each section below is a complete prompt to give to Claude Code. Work through them in order. Do not start Phase 2 until Phase 1 is working correctly.

Before starting: read Architecture.md, TechStack.md, and PRD.md so you understand what you're building.

---

## Phase 1, Sprint 1 — Project Foundation

### Prompt 1.1 — Repository Setup

```
Create a new Rust workspace project called "axar" with the following structure:

axar/
├── crates/
│   ├── axar-core/         # main binary
│   └── axar-daemon/       # background daemon binary
├── brain/                 # Python AI brain (empty for now)
├── api/                   # Go backend (empty for now)
├── plugins/               # Lua plugins (empty for now)
├── scripts/
│   └── install.sh         # curl installer script
├── Cargo.toml             # workspace root
├── Makefile
└── README.md

Cargo.toml workspace should include both crates.

axar-core/Cargo.toml should include these dependencies:
- ratatui = "0.26"
- crossterm = "0.27"
- rusqlite = { version = "0.31", features = ["bundled"] }
- walkdir = "2.4"
- rayon = "1.8"
- serde = { version = "1.0", features = ["derive"] }
- serde_json = "1.0"
- serde_yaml = "0.9"
- clap = { version = "4.4", features = ["derive"] }
- dirs = "5.0"
- which = "6.0"
- anyhow = "1.0"
- tracing = "0.1"
- tracing-subscriber = "0.3"
- chrono = "0.4"

Create a minimal main.rs that prints "axar starting..." and exits cleanly.
Ensure `cargo build` succeeds with no errors.
```

### Prompt 1.2 — Database Layer

```
In axar-core, create a database module at src/db/mod.rs that:

1. Defines the complete SQLite schema from the AXAR Architecture document
   Include all tables: projects, project_files, code_issues, runtimes,
   space_items, backup_sessions, backup_entries, developer_stats,
   timeline_events, telemetry_log

2. Applies these PRAGMA settings on connection:
   - journal_mode = WAL
   - synchronous = NORMAL
   - cache_size = -20000
   - foreign_keys = ON
   - mmap_size = 268435456

3. Creates a Database struct with methods:
   - Database::open(path: &Path) -> Result<Database>
   - Database::initialize_schema(&self) -> Result<()>
   - All schema creation in initialize_schema using IF NOT EXISTS

4. The database file should be stored at ~/.axar/axar.db
   Create the ~/.axar/ directory if it doesn't exist

5. Write a test that:
   - Creates a database in a temp directory
   - Calls initialize_schema
   - Verifies all tables exist by querying sqlite_master
   - Drops the temp directory after test

Ensure all tests pass with `cargo test`.
```

### Prompt 1.3 — Filesystem Scanner

```
In axar-core, create a scanner module at src/engine/scanner.rs that:

1. Defines ProjectMarker enum with variants for all project types:
   NodeJs (package.json), Rust (Cargo.toml), Go (go.mod),
   Python (requirements.txt, pyproject.toml, setup.py),
   Java (pom.xml, build.gradle), Ruby (Gemfile), PHP (composer.json),
   and a Generic variant for directories with .git but no manifest

2. Implements fn scan_machine(root_paths: &[PathBuf]) -> Vec<DiscoveredProject>
   using rayon's par_iter() for parallel scanning
   - Uses walkdir to traverse directories
   - Stops descending into: node_modules, .git, .venv, target, dist, build
   - Detects project roots by presence of marker files
   - Returns Vec<DiscoveredProject> with: path, name, marker type, sizes

3. Implements fn calculate_directory_size(path: &Path) -> (u64, u64)
   returning (total_bytes, code_bytes_excluding_deps)
   Code bytes excludes: node_modules, .venv, target, __pycache__, dist, build

4. Implements fn detect_project_name(path: &Path, marker: &ProjectMarker) -> String
   - For NodeJs: reads name from package.json
   - For Rust: reads name from Cargo.toml
   - For Go: reads module name from go.mod
   - Default: directory name

5. Benchmark: scanning ~/projects (simulated with 100 test directories)
   should complete in under 5 seconds

Write comprehensive tests. Ensure `cargo test` passes.
```

### Prompt 1.4 — Runtime Detector

```
In axar-core, create src/engine/runtimes.rs that detects installed runtimes:

1. Define Runtime struct:
   pub struct Runtime {
       pub name: String,
       pub current_version: String,
       pub install_path: String,
       pub install_method: String,  // system, homebrew, nvm, pyenv, rustup, manual
       pub last_used_at: Option<i64>,
   }

2. Implement detection for these runtimes:
   - Node.js: which("node"), parse `node --version` output
   - Python: which("python3") or which("python"), parse version
   - Rust: which("rustc"), parse `rustc --version`
   - Go: which("go"), parse `go version`
   - Java: which("java"), parse `java -version` stderr
   - Ruby: which("ruby"), parse `ruby --version`
   - PHP: which("php"), parse `php --version`
   - Bun: which("bun"), parse `bun --version`
   - Deno: which("deno"), parse `deno --version`

3. For each detected runtime, attempt to detect install method:
   - Check if path contains /homebrew or /opt/homebrew → Homebrew
   - Check if path contains /.nvm → nvm
   - Check if path contains /.pyenv → pyenv
   - Check if path contains /.cargo → rustup
   - Check if path contains /usr/bin or /usr/local → system

4. Implement fn detect_all_runtimes() -> Vec<Runtime>
   Run all detections, return results. Handle errors gracefully (missing tools = empty, not crash).

5. Cross-platform: must work on macOS, Linux, Windows
   On Windows, use .exe extensions and different path separators

Write tests with mocked PATH for predictable results.
```

### Prompt 1.5 — Basic TUI Foundation

```
In axar-core, build the TUI foundation using ratatui:

1. Create src/tui/app.rs with:
   - AppState enum: Loading, Home, Projects, Runtimes, Quit
   - App struct containing: state, projects list, runtimes list, scan_complete bool
   - App::new() constructor
   - App::handle_key(key: KeyEvent) -> bool (returns true if should quit)

2. Create src/tui/screens/home.rs with:
   - render_home(f: &mut Frame, app: &App, area: Rect)
   - Shows: AXAR ASCII title, health score placeholder, quick stats
   - Navigation hints at bottom: [P]rojects [R]untimes [Q]uit

3. Create src/tui/screens/projects.rs with:
   - render_projects(f: &mut Frame, app: &App, area: Rect)
   - Shows list of discovered projects using ratatui List widget
   - Each item shows: name, language icon, status, size
   - Arrow keys navigate the list
   - [ESC] returns to home

4. Create src/tui/screens/runtimes.rs with:
   - render_runtimes(f: &mut Frame, app: &App, area: Rect)
   - Shows table of detected runtimes: name, version, path, method
   - [ESC] returns to home

5. Wire everything in main.rs:
   - Initialize terminal with crossterm
   - Run scanner in background thread, update App when complete
   - Main loop: draw current screen, handle keyboard events
   - Clean terminal restore on exit (even on panic)

6. Color scheme:
   - Background: default terminal (transparent)
   - Primary accent: cyan (#00FFFF or Color::Cyan)
   - Success: green, Warning: yellow, Error: red
   - Borders: dark gray

The TUI must:
- Not flicker
- Handle terminal resize
- Restore terminal on Ctrl+C
- Show "scanning..." animation while scanner runs

Test by running the binary and manually verifying it works.
```

---

## Phase 1, Sprint 2 — Polish and Distribution

### Prompt 1.6 — Configuration System

```
Create a configuration system for AXAR:

1. src/config/mod.rs defining:

   #[derive(Deserialize, Serialize)]
   pub struct AxarConfig {
       pub version: u32,
       pub scan: ScanConfig,
       pub backup: BackupConfig,
       pub ai: AiConfig,
       pub telemetry: TelemetryConfig,
       pub display: DisplayConfig,
   }

   With sensible defaults for all fields (implement Default trait).

2. Load config from ~/.axar/config.yml
   If file doesn't exist, write default config and use it.
   If file exists but is invalid YAML, show error and use defaults.

3. Per-project config: read .axar.yml from project root if it exists.
   Define ProjectConfig struct for project-level overrides.

4. Expose config to all modules via Arc<AxarConfig> passed through App.

Write tests for: default config creation, config file loading,
invalid YAML handling, missing fields using defaults.
```

### Prompt 1.7 — Install Script

```
Create scripts/install.sh — the curl | sh installer:

The script must:
1. Detect OS: macOS (darwin), Linux, Windows (print message to use winget)
2. Detect architecture: x86_64, arm64/aarch64
3. Map to release binary name:
   macOS arm64:  axar-aarch64-apple-darwin
   macOS x86_64: axar-x86_64-apple-darwin
   Linux x86_64: axar-x86_64-unknown-linux-gnu
   Linux arm64:  axar-aarch64-unknown-linux-gnu

4. Download from: https://github.com/akshar-miyani/axar/releases/latest/download/
5. Verify SHA256 checksum (download .sha256 file alongside binary)
6. Install to: ~/.local/bin/axar (Linux) or /usr/local/bin/axar (macOS)
7. Add to PATH if not already there (modify ~/.bashrc, ~/.zshrc, ~/.fish/config.fish)
8. Print: "axar installed. run: axar"

The script must:
- Work with both bash and sh (POSIX sh compatible)
- Print clear error messages if anything fails
- Not require sudo (install to user directory)
- Check if already installed and offer to update
- Be safe to run multiple times
```

---

## Phase 2 — Code Intelligence

### Prompt 2.1 — Tree-sitter Integration

```
Add tree-sitter AST analysis to axar-core:

1. Add to Cargo.toml:
   tree-sitter = "0.22"
   tree-sitter-javascript = "0.21"
   tree-sitter-typescript = "0.21"
   tree-sitter-python = "0.21"
   tree-sitter-rust = "0.21"
   tree-sitter-go = "0.21"

2. Create src/engine/analyzer.rs with:

   pub struct CodeAnalysis {
       pub language: String,
       pub function_count: u32,
       pub class_count: u32,
       pub import_count: u32,
       pub avg_function_complexity: f32,
       pub max_function_complexity: u32,
       pub duplicate_patterns: Vec<DuplicatePattern>,
       pub todo_count: u32,
       pub has_tests: bool,
       pub architecture_hints: Vec<String>,  // "uses MVC", "has service layer", etc.
   }

   pub fn analyze_file(path: &Path, language: &str) -> Result<CodeAnalysis>
   - Selects correct tree-sitter parser based on language
   - Parses file into AST
   - Counts: functions, classes, imports
   - Calculates cyclomatic complexity per function
   - Detects TODO/FIXME comments
   - Detects test files (test_, _test, spec_, _spec in filename or path)

   pub fn analyze_project(project_path: &Path) -> Result<ProjectAnalysis>
   - Finds all source files (respects exclusion patterns)
   - Analyzes each file in parallel using rayon
   - Aggregates results
   - Detects architecture pattern from:
     * Directory structure (src/controllers → MVC hint)
     * Import patterns (imports "express" → Express.js)
     * File naming conventions

3. Architecture pattern detection rules (at minimum):
   MVC:          has controllers/ AND models/ AND views/ dirs
   Service layer: has services/ dir with .service. files
   REST API:     has routes/ or controllers/, imports express/fastify/gin
   Monolith:     large single main file, minimal directory structure
   Library:      has src/lib.rs or src/index.ts with exports, no views

Write tests using real code samples (create test fixture files).
```

### Prompt 2.2 — Quality Scoring

```
Create a code quality scoring system in src/engine/quality.rs:

1. Define QualityScore with components:
   - naming_score (0-20): consistent camelCase/snake_case per language
   - duplication_score (0-20): low duplication = high score
   - complexity_score (0-20): low avg cyclomatic complexity = high score
   - testing_score (0-20): presence and coverage of tests
   - documentation_score (0-10): README exists, functions have comments
   - completeness_score (0-10): no empty function bodies, no half-finished patterns

   total: 0-100

2. Implement fn calculate_quality_score(analysis: &ProjectAnalysis) -> QualityScore
   with clear, documented rules for each component.

3. Implement fn generate_findings(analysis: &ProjectAnalysis) -> Vec<CodeFinding>
   Each finding has: severity (critical/warning/info), file_path, line_number,
   issue_type, description (plain English), suggestion (concrete action)

   Findings to detect:
   - Duplicated logic: same code block appearing in 3+ places
   - Auth middleware in multiple files (should be shared)
   - Empty catch blocks: catch(e) {} with nothing inside
   - TODO comments older than 90 days (from git blame dates)
   - Missing error handling in async functions
   - Functions with complexity > 15 (too complex)
   - Files longer than 500 lines (candidate for splitting)

4. Store findings in SQLite code_issues table
5. Add findings count to project quality display in TUI

Write tests with known-quality code fixtures.
```

---

## Phase 3 — Python Brain

### Prompt 3.1 — Python Brain Foundation

```
Set up the Python brain subprocess in brain/:

1. brain/pyproject.toml with dependencies:
   llama-cpp-python = "0.2.56"
   sentence-transformers = "2.7.0"
   msgpack = "1.0.8"
   asyncio (built-in)

2. brain/main.py:
   - Parses command line args: --socket-path, --db-path, --model-path
   - Starts asyncio Unix socket server at --socket-path
   - Writes "READY\n" to stdout when server is listening
   - Handles graceful shutdown on SIGTERM

3. brain/ipc/server.py:
   - AsyncIO Unix socket server
   - Reads MessagePack frames (4-byte length prefix + payload)
   - Dispatches to handler based on message "type" field
   - Returns MessagePack response with matching "id" field
   - Handles concurrent requests via asyncio tasks

4. brain/handlers/summarize.py:
   - async def handle_summarize(payload: dict) -> dict
   - For now: return a placeholder summary based on file extensions
     (real LLM integration comes in next sprint)
   - Returns: { "summary": "...", "architecture": "...", "confidence": 0.5 }

5. In Rust axar-core, create src/ipc/brain_client.rs:
   - Spawns axar-brain subprocess
   - Waits for "READY\n" on stdout (timeout: 10 seconds)
   - Connects to Unix socket
   - Implements async fn request(type: &str, payload: Value) -> Result<Value>
   - Handles: send MessagePack frame, await response with matching ID
   - Implements graceful shutdown: sends shutdown message, waits for process exit

6. Integration test: Rust spawns brain, sends test request, receives response

All tests must pass. Brain must start and respond within 10 seconds.
```

### Prompt 3.2 — Local LLM Integration

```
Integrate local LLM inference into the Python brain:

1. brain/models/llm.py:
   class LocalLLM:
       def __init__(self, model_path: str, context_length: int = 4096):
           # Load GGUF model via llama-cpp-python
           # Use n_gpu_layers=-1 if GPU available, else 0

       def generate(self, prompt: str, max_tokens: int = 500) -> str:
           # Run inference, return generated text

       def is_available(self) -> bool:
           # Returns True if model file exists and loaded successfully

2. brain/handlers/summarize.py — update to use LLM:
   SUMMARIZE_PROMPT = """You are analyzing a software project.
   Based on the following information, write a 2-3 sentence plain English
   description of what this project is and does.
   Be specific. Mention the main technology and purpose.
   Do not mention file names or technical details unless necessary.

   Project name: {name}
   Primary language: {language}
   Framework hints: {frameworks}
   Directory structure: {structure}
   Key files: {key_files}

   Description:"""

   - If model not available: return placeholder summary
   - If model available: use LLM to generate summary
   - Cache results in SQLite to avoid re-generating on every scan

3. brain/models/model_manager.py:
   - Check if model exists at ~/.axar/models/
   - If not: print helpful message about downloading
   - Provide fn download_default_model() that downloads
     deepseek-coder-6.7b-instruct.Q4_K_M.gguf with progress bar

4. Update Rust TUI to show:
   - "AI: not available (model not downloaded)" if brain returns placeholder
   - "AI: local (DeepSeek Coder 6.7B)" if LLM is working
   - [D] key on home screen to trigger model download

All code must handle the case where the model is not downloaded gracefully.
```

---

## Phase 4 — Backup Engine

### Prompt 4.1 — Core Backup Engine

```
Build the parallel backup engine in src/engine/backup.rs:

1. ExclusionSet struct:
   - Contains: HashSet<String> of directory names to exclude
   - Built-in exclusions list (see BackupEngine.md)
   - fn matches(&self, path: &Path) -> bool
   - fn from_config(config: &BackupConfig) -> ExclusionSet

2. BackupEngine struct and implementation:
   pub struct BackupEngine {
       projects: Vec<ProjectInfo>,
       destination: PathBuf,
       exclusions: ExclusionSet,
       db: Arc<Database>,
   }

   pub fn run(&self, progress_tx: Sender<BackupProgress>) -> Result<BackupSummary>
   - Phase 1: Pre-flight (calculate sizes, check destination space)
   - Phase 2: Parallel copy using rayon par_iter()
   - Phase 3: Write manifest JSON to destination
   - Phase 4: Verify checksums (SHA-256 each file)

3. Parallel copy implementation:
   - projects.par_iter().map(|p| self.backup_project(p, &progress_tx))
   - For each project: walkdir traversal, skip excluded dirs, copy files
   - File copy: std::fs::copy() — OS handles optimization
   - Progress: send BackupProgress::FilesCopied every 100 files

4. Manifest generation:
   - Write axar-manifest.json to destination root
   - For each project: name, source_path, dest_path, project_type, restore_command
   - Include: axar_version, created_at, source_machine hostname

5. Restore engine: src/engine/restore.rs
   - Reads axar-manifest.json
   - Copies projects back to specified destination
   - Detects restore command from project_type
   - Runs restore command for each project using std::process::Command
   - Reports results per project

6. BackupProgress enum for TUI:
   All variants needed for the backup TUI screen (see BackupEngine.md)

Write tests:
- Backup small test directory tree, verify: destination correct, exclusions applied
- Verify manifest JSON is valid and complete
- Verify restore correctly identifies and runs restore commands
```

### Prompt 4.2 — Backup TUI Screens

```
Build the backup TUI screens in src/tui/screens/backup.rs:

1. Backup flow has 4 screens:
   a. BackupDestination: show projects found, show size analysis, pick destination
   b. BackupRunning: live progress with project list, speed, ETA
   c. BackupComplete: summary with stats, how-to-restore instructions
   d. BackupError: if something went wrong, clear explanation

2. BackupDestination screen:
   - Show: projects found count and locations
   - Show table: "raw size", "code only", "dependencies excluded", "savings %"
   - Show: detected external drives as numbered options
   - Show: custom path option
   - Estimated time based on destination write speed (measured by writing 1MB test file)

3. BackupRunning screen:
   - Overall progress bar (projects completed / total)
   - Current project progress bar
   - Completed projects list (scrollable)
   - Stats: speed (GB/min), copied, skipped, elapsed, remaining
   - [P] to pause (stops launching new project backups, finishes current)
   - [ESC] to cancel (offers to keep completed projects)

4. BackupComplete screen:
   - Summary table with all key stats
   - Exact restore command in a highlighted box
   - [V] view backup in projects screen (filtered to backed-up projects)

5. Wire backup flow into main app navigation:
   [B] from home → BackupDestination screen
   Backup runs on background thread, sends progress via channel
   TUI receives progress and re-renders

Test by running backup on a small real directory.
```

---

## Phase 5 — Analytics and Developer Identity

### Prompt 5.1 — Developer Analytics Engine

```
Build the developer analytics engine in src/engine/analytics.rs:

1. fn calculate_developer_dna(db: &Database) -> DeveloperDna
   - Query project_files grouped by language
   - Calculate: lines per language, project count per language, percentage
   - Detect trends: compare this year vs last year per language
   - Classify: Growing (>10% increase), Declining (>10% decrease), Stable

2. fn calculate_productivity_fingerprint(db: &Database) -> ProductivityFingerprint
   - Query project_files modification timestamps
   - Group by hour of day (0-23) and day of week (0-6)
   - Find peak_hour, peak_day, dead_zone_hours
   - Estimate session lengths: gaps >30min between modifications = new session
   - Calculate: avg_session_minutes, longest_session, total_estimated_hours

3. fn reconstruct_timeline(db: &Database) -> Vec<TimelineEvent>
   - Read git history from all git-initialized projects
   - Extract: first commit date per project, commit velocity over time
   - Parse shell history for tool installation commands
   - Generate narrative events: "Started X", "Heavy Y period", "Installed Z"
   - Return sorted by timestamp

4. fn calculate_career_stats(db: &Database) -> CareerStats
   - Total projects, active/dormant/abandoned counts
   - Total lines written (sum across all project_files)
   - Career start (earliest git commit or project directory date)
   - Language started dates

5. Analytics TUI screen: src/tui/screens/analytics.rs
   Three sub-views navigable with left/right:
   a. DNA view: language bars with trends
   b. Timeline view: scrollable reconstructed history
   c. Productivity view: hour-of-day chart, peak stats

Write tests with synthetic database data.
```

---

## Phase 6 — Go Backend

### Prompt 6.1 — Telemetry Backend

```
Build the Go backend in api/:

1. api/go.mod:
   module github.com/akshar-miyani/axar-api
   go 1.22
   require github.com/lib/pq v1.10.9

2. api/main.go:
   - HTTP server on PORT env var (default 8080)
   - POST /telemetry endpoint
   - GET /stats endpoint
   - Health check GET /health

3. api/handlers/telemetry.go:
   - Parse JSON body: { os, arch, version, feature_used, timestamp }
   - Validate: all fields present, version is semver, feature_used is known value
   - Strip: reject any fields not in the above list (extra field = rejected)
   - Store in PostgreSQL (Supabase) via DATABASE_URL env var
   - Return 200 OK or 400 Bad Request

4. api/handlers/stats.go:
   - Query database for: total_runs, unique_machines (by daily hash), countries, top_features
   - Cache in memory for 60 seconds
   - Return JSON response
   - This powers axar.dev/stats public dashboard

5. Database schema (PostgreSQL on Supabase):
   CREATE TABLE telemetry (
       id SERIAL PRIMARY KEY,
       os TEXT NOT NULL,
       arch TEXT NOT NULL,
       version TEXT NOT NULL,
       feature_used TEXT NOT NULL,
       country_code TEXT,
       created_at TIMESTAMPTZ DEFAULT NOW()
   );
   CREATE INDEX ON telemetry(created_at);
   CREATE INDEX ON telemetry(feature_used);

6. Makefile targets for Go:
   make api-build: go build -o dist/axar-api .
   make api-run: PORT=8080 DATABASE_URL=... ./dist/axar-api
   make api-test: go test ./...

7. In Rust axar-core, create src/telemetry.rs:
   - Read telemetry consent from config
   - If consented: send async HTTP POST to https://api.axar.dev/telemetry
   - Fire-and-forget: don't block, don't error if fails
   - Log what was sent to ~/.axar/logs/telemetry.log for user transparency

All Go tests must pass. Binary must build for linux/amd64.
```

---

## Final Polish Prompts

### Prompt F.1 — First Run Experience

```
Build the first-run onboarding experience:

1. On first launch (no ~/.axar/axar.db exists):
   Show a welcome screen:
   - AXAR ASCII logo (large, using block characters)
   - "welcome. let's learn your machine."
   - Telemetry question:
     "can axar share anonymous usage stats?
      what's sent: OS type, features used, country
      what's never sent: your code, projects, or any personal data
      [Y] yes, happy to help   [N] no thanks   [?] see exactly what's sent"

2. After telemetry choice:
   Start scan with progress:
   - Animated scanner (show files being found)
   - "finding projects..." → count updates in real time
   - "reading runtimes..." → list fills in
   - "this is the only time i'll need to do this"
   - Completion: "found N projects. i know your machine now."
   - Transition to home screen

3. On subsequent launches:
   - Read from database immediately
   - Show home screen in <500ms
   - Trigger background re-scan for any changes since last run
   - Subtle indicator: "updating..." in corner while background scan runs

4. `axar --reset` command:
   - Deletes ~/.axar/axar.db
   - Triggers first-run flow on next launch
   - Useful for testing and for users who want a fresh scan
```

### Prompt F.2 — axar doctor Command

```
Implement `axar doctor` — a self-diagnostics command:

axar doctor should check and report on:

1. System checks:
   ✓ or ✗ for each:
   - axar binary version
   - axar-daemon running (check for process)
   - axar-brain available (check binary exists)
   - ~/.axar/ directory writable
   - ~/.axar/axar.db exists and readable (run PRAGMA integrity_check)
   - ~/.axar/models/ exists (warn if empty)

2. Capability checks:
   ✓ or ✗ for each:
   - File system scanning: scan temp test directory
   - Git analysis: run git log on a known repo
   - AI brain: send test request to brain subprocess
   - Version checking: make test HTTP request to version API

3. Configuration checks:
   ✓ or ✗ for each:
   - config.yml valid YAML
   - All required config fields present
   - Telemetry setting configured

4. Output format:
   axar doctor
   ─────────────────────────────────────
   system
   ✓  axar v1.0.0
   ✓  daemon running (PID 1234)
   ✓  brain binary available
   ✓  database healthy (94 projects, 0 corruption)
   ⚠  no AI model downloaded
      run: axar model download  to get started

   capabilities
   ✓  file scanning
   ✓  git analysis
   ✗  AI brain (model not available)
   ✓  version checking

   configuration
   ✓  config.yml valid
   ✓  telemetry: enabled
   ─────────────────────────────────────
   1 warning. run `axar model download` to resolve.
```

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*
