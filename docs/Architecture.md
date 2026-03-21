# AXAR — Architecture Document
> *the character of your code. the character of you.*
> **Created by: Aksharbhai Miyani**

---

## 1. Architectural Philosophy

AXAR is built on one principle: **every language does exactly what it was born to do, and nothing it was not.**

This is called Polyglot Architecture — not polyglot for complexity's sake, but polyglot because each language in the stack was chosen for a specific technical reason that no other language in the stack fulfills.

The result is a system where:
- Performance-critical paths run at native speed without compromise
- AI/ML features use the ecosystem that actually has the libraries
- The backend is a single deployable binary with zero runtime dependencies
- The plugin system is sandboxed and community-extensible
- Everything communicates without JSON-over-stdout overhead

---

## 2. The Problem with Monolingual Architecture

Most CLI tools are written in a single language for simplicity. For AXAR, this creates unacceptable tradeoffs:

**If pure Rust**: No viable AI/ML ecosystem. sentence-transformers, torch, llama-cpp-python do not exist in Rust in any mature form. The AI brain — the feature that makes AXAR intelligent rather than just fast — cannot exist.

**If pure Python**: The TUI would be inferior (no ratatui equivalent), the filesystem scanner would be 20x slower, the daemon would use 100MB+ RAM, and distribution would require Python to be installed.

**If pure Go**: No ratatui-quality TUI library, no mature local AI inference, and the cross-language orchestration advantage of Go's simplicity is lost.

**If Node.js + Rust via JSON/stdout**: Every file scan result serializes to JSON string, pipes through stdout, deserializes back. For 200,000 files this is thousands of unnecessary allocations. The glue is slower than the engine. Distribution requires Node.js runtime.

**The polyglot solution**: Each language contributes exactly its strength. The boundaries are clean. The communication protocol is efficient. The result is faster, more capable, and more maintainable than any monolingual alternative.

---

## 3. High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                         USER                                        │
│                    axar (command)                                   │
└──────────────────────────┬──────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────────────┐
│                    AXAR CORE BINARY                                  │
│                    (Rust — single binary)                            │
│                                                                     │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────────┐  │
│  │   TUI Layer  │  │ Orchestrator │  │      Engine Layer        │  │
│  │   ratatui    │  │              │  │                          │  │
│  │              │  │ coordinates  │  │  scanner (rayon)         │  │
│  │  all visual  │  │ all subsys   │  │  ast parser (tree-sitter)│  │
│  │  rendering   │  │              │  │  backup engine           │  │
│  │  navigation  │  │ manages IPC  │  │  daemon (file watch)     │  │
│  │  keyboard    │  │ owns SQLite  │  │  space auditor           │  │
│  └──────────────┘  └──────┬───────┘  └──────────────────────────┘  │
│                           │                                         │
│                    ┌──────▼───────┐                                 │
│                    │   IPC Layer  │                                 │
│                    │              │                                 │
│                    │  SQLite DB   │ ← bulk data exchange           │
│                    │  mmap        │ ← zero-copy large transfers    │
│                    │  Unix socket │ ← real-time streams            │
│                    │  MessagePack │ ← binary protocol, not JSON    │
│                    └──────┬───────┘                                 │
└──────────────────────────┬──────────────────────────────────────────┘
                           │
               ┌───────────┴────────────┐
               │                        │
               ▼                        ▼
┌──────────────────────┐   ┌────────────────────────┐
│   AXAR BRAIN         │   │   AXAR API             │
│   (Python process)   │   │   (Go binary)          │
│                      │   │                        │
│  local LLM inference │   │  telemetry endpoint    │
│  code embeddings     │   │  stats API             │
│  semantic search     │   │  public dashboard data │
│  pattern detection   │   │                        │
│  career analysis     │   │  single Go binary      │
│                      │   │  deploys anywhere      │
│  Unix socket server  │   │  10MB RAM              │
│  MessagePack IPC     │   └────────────────────────┘
└──────────────────────┘
         ▲
         │ embedded inside Rust binary
         ▼
┌──────────────────────┐
│   LUA RUNTIME        │
│   (mlua in Rust)     │
│                      │
│  community plugins   │
│  sandboxed execution │
│  280KB overhead      │
└──────────────────────┘
```

---

## 4. Component Architecture

### 4.1 AXAR Core (Rust)

The main binary. Everything the user directly interacts with.

#### 4.1.1 TUI Layer — ratatui

```rust
// crates used
ratatui          = "0.26"    // TUI framework — grids, charts, widgets
crossterm        = "0.27"    // cross-platform terminal handling
tui-textarea     = "0.4"     // text input for search and chat
tui-tree-widget  = "0.18"    // project tree navigation
```

The TUI layer owns:
- All screen rendering at 60fps
- Keyboard event handling
- Layout calculation (responsive to terminal size)
- Color theming (detects true color vs 256 vs 16 color support)
- Animation and progress indicators
- Chart rendering using Unicode Braille patterns for maximum resolution

The TUI never touches the filesystem, database, or AI directly. It receives data from the orchestrator via message passing channels and sends user actions back the same way. Complete separation of concerns.

#### 4.1.2 Orchestrator

```rust
// The central nervous system of AXAR
// Owns the SQLite connection
// Manages subprocess lifecycle for Python brain
// Coordinates all engine operations
// Handles IPC with external processes
```

The orchestrator:
- Starts the Python brain subprocess on launch
- Owns the single SQLite database connection (WAL mode for concurrent reads)
- Routes user actions from TUI to appropriate engine
- Aggregates results and sends to TUI for rendering
- Manages the IPC protocol with Python brain

#### 4.1.3 Scanner Engine — Parallel Filesystem

```rust
use rayon::prelude::*;
use walkdir::WalkDir;
use std::sync::Arc;

// Scans 94 projects × 200 files = 18,800 files
// rayon distributes across all available CPU cores
// typically completes in 0.4s vs ~8s sequential in Node
```

The scanner:
- Uses rayon for work-stealing parallel execution across CPU cores
- Detects project roots by presence of manifest files
- Calculates directory sizes using parallel accumulation
- Identifies dependency directories for exclusion
- Records file metadata: size, modification time, language by extension
- Writes results directly to SQLite — no intermediate JSON

#### 4.1.4 AST Analysis Engine — Tree-sitter

```rust
tree-sitter              = "0.22"
tree-sitter-javascript   = "0.21"
tree-sitter-typescript   = "0.21"
tree-sitter-python       = "0.21"
tree-sitter-rust         = "0.21"
tree-sitter-go           = "0.21"
tree-sitter-java         = "0.21"
tree-sitter-cpp          = "0.22"
tree-sitter-ruby         = "0.21"
tree-sitter-php          = "0.21"
```

The AST engine:
- Parses source files into syntax trees using Tree-sitter's native Rust bindings
- Extracts: function declarations, class definitions, import statements, export patterns
- Calculates: cyclomatic complexity per function, code duplication percentage
- Detects: architectural patterns from import/export structure and directory layout
- Identifies: unimplemented functions (empty bodies), TODO/FIXME markers with ages
- All parsing happens in parallel using rayon across files

#### 4.1.5 Backup Engine

```rust
use rayon::prelude::*;
use std::fs;
use indicatif::ProgressBar;  // progress reporting back to TUI
```

The backup engine is AXAR's most novel system feature:

**Copy Strategy**: Rather than delete-then-copy, AXAR copies WHILE excluding. It never touches the original node_modules. It reads the source directory tree, skips excluded patterns, and writes to destination. One pass. No deletion required. No waiting.

**Parallel Operation**: Multiple projects are backed up simultaneously. The engine maintains a work queue fed by rayon's work-stealing thread pool. On a typical SSD, this achieves near-maximum throughput.

**Exclusion Patterns** (built-in, user-configurable via .axar.yml):
```
node_modules/    .venv/           venv/            target/
__pycache__/     .gradle/         build/           dist/
.next/           out/             .nuxt/           vendor/
.cache/          tmp/             temp/            *.pyc
*.class          *.o              *.a              Thumbs.db
.DS_Store
```

**Manifest Generation**: On completion, writes `axar-manifest.json` to backup root:
```json
{
  "created_at": "2024-03-14T10:30:00Z",
  "axar_version": "1.0.0",
  "source_machine": "developer-macbook",
  "projects": [
    {
      "name": "my-startup",
      "source_path": "~/projects/my-startup",
      "dest_path": "axar-backup/projects/my-startup",
      "type": "node",
      "restore_command": "npm install",
      "language": "TypeScript",
      "backed_up_at": "2024-03-14T10:30:14Z"
    }
  ]
}
```

**Integrity Verification**: SHA-256 checksum computed for each file during copy. Verified on restore.

#### 4.1.6 Background Daemon

```rust
use notify::{Watcher, RecursiveMode, Event};
use std::sync::mpsc;

// Uses OS-native APIs via the notify crate:
// Linux:   inotify
// macOS:   FSEvents
// Windows: ReadDirectoryChangesW
```

The daemon:
- Runs as a separate OS process, started by AXAR and registered for auto-start
- Watches all known project directories for changes
- Debounces rapid changes (100ms window) to avoid database storm
- Updates SQLite index when projects change
- Communicates with the AXAR TUI via Unix domain socket when live
- Uses under 5MB RAM in steady state

#### 4.1.7 Space Auditor

The space auditor goes beyond simple directory sizing. It understands context:

- Classifies every directory and file by type with developer-relevant meaning
- Understands that node_modules is restorable with `npm install`
- Understands that .venv is restorable with `pip install -r requirements.txt`
- Understands that Xcode derived data is fully regeneratable
- Flags "orphan" dependency directories where the parent project has been deleted
- Calculates "recoverable space" — space that can be freed with no data loss

---

### 4.2 AXAR Brain (Python)

A separate subprocess that owns all AI/ML functionality. Runs locally. No external API calls for core intelligence.

#### 4.2.1 Why Python for AI

The AI/ML ecosystem is Python-native. These libraries have no viable equivalent in any other language:

```python
sentence-transformers   # code embeddings — semantic similarity
llama-cpp-python        # local LLM inference via GGUF models
torch                   # neural network operations
transformers            # HuggingFace model hub access
faiss-cpu               # vector similarity search at scale
```

Writing this in Rust would require building these libraries from scratch. Writing it in Go or Node would mean using inferior or non-existent alternatives. Python is the only rational choice.

#### 4.2.2 Local Model Selection

AXAR ships with a recommended local model and works with any GGUF-format model:

```
Default model:  deepseek-coder-6.7b-instruct.Q4_K_M.gguf
Size:           ~4GB
RAM required:   ~6GB during inference
Purpose:        Code understanding, project summarization, chat
```

For the embedding model (semantic search):
```
Model:          nomic-embed-code (400MB)
Purpose:        Semantic similarity between code concepts
                "what connects my notes on Rust to linear types"
```

#### 4.2.3 IPC Protocol

The Python brain communicates with the Rust core via:

```
Startup:     Rust spawns Python process, waits for ready signal
Transport:   Unix domain socket (/tmp/axar-brain.sock)
Protocol:    MessagePack (binary, not JSON — 10x smaller, 10x faster)
Framing:     4-byte length prefix + MessagePack payload

Request format:
{
  "id": "req_001",
  "type": "summarize_project",
  "payload": {
    "project_id": "proj_abc",
    "code_samples": [...]
  }
}

Response format:
{
  "id": "req_001",
  "status": "ok",
  "result": {
    "summary": "...",
    "architecture": "MVC",
    "confidence": 0.87
  }
}
```

**Why MessagePack over JSON**: MessagePack is a binary serialization format that encodes the same data as JSON but in ~60% less space and parses ~10x faster. For thousands of code analysis requests during a full scan, this matters.

**Why Unix socket over stdout/stdin**: Stdout/stdin is a unidirectional stream requiring complex framing for request-response multiplexing. A Unix socket is bidirectional, supports concurrent requests with ID correlation, and requires no complex stream parsing.

---

### 4.3 AXAR API (Go)

A single Go binary that runs the public-facing backend. Deployed on a server. Handles anonymous telemetry and the public stats dashboard.

#### 4.3.1 Why Go for the Backend

Go cross-compiles to a single static binary for any target. The entire backend is one file, ~10MB, with zero runtime dependencies. Deploying it means copying one binary to a server and running it. No Node.js runtime. No Python. No Java. One file.

Go's standard library http package handles the telemetry load trivially. For a project of AXAR's scale, Go's simplicity and single-binary distribution is exactly right.

```go
// The entire telemetry endpoint in concept
func telemetryHandler(w http.ResponseWriter, r *http.Request) {
    var ping TelemetryPing
    json.NewDecoder(r.Body).Decode(&ping)
    // validate, strip any PII, store in Supabase
    db.Insert(ping)
    w.WriteHeader(http.StatusOK)
}
```

#### 4.3.2 Backend Infrastructure

```
Runtime:     Go binary on a VPS (DigitalOcean $4/month)
Database:    Supabase (PostgreSQL) — free tier initially
CDN:         Cloudflare (free tier) — protects the VPS
Dashboard:   axar.dev/stats — reads Supabase directly
Domain:      axar.dev — Cloudflare DNS
```

---

### 4.4 Lua Plugin Runtime (embedded in Rust via mlua)

```rust
use mlua::prelude::*;

// Lua runtime is embedded directly in the AXAR binary
// No separate installation required
// Adds ~280KB to binary size
```

The plugin system allows community developers to extend AXAR without modifying the core. Plugins are sandboxed Lua scripts that run inside the Rust process with explicit capability grants.

**Plugin capabilities** (each must be declared in plugin manifest):
- `read_project_metadata` — access project name, language, path
- `read_file_list` — access list of files in a project
- `read_file_content` — access file contents (sensitive, requires explicit grant)
- `write_findings` — add code quality findings to the database
- `write_project_tags` — add custom tags to projects

**Plugin cannot**:
- Access the network
- Write to the filesystem
- Execute system commands
- Access other processes

**Plugin example** (Laravel detector):
```lua
-- ~/.axar/plugins/laravel-detector.lua
function detect(project)
  if project.has_file("artisan") and project.has_file("composer.json") then
    local composer = project.read_json("composer.json")
    if composer.require["laravel/framework"] then
      return {
        framework = "Laravel",
        language = "PHP",
        type = "full-stack MVC",
        confidence = 0.95
      }
    end
  end
end

axar.register_detector("laravel", detect)
```

---

## 5. IPC Architecture — The Critical Design

This is the most important architectural decision in AXAR. It solves the performance problem that makes most polyglot tools slow.

### 5.1 The Problem We Solved

```
NAIVE APPROACH (what most polyglot tools do):
─────────────────────────────────────────────
Rust scans file
→ serialize result to JSON string (allocation)
→ write to stdout pipe (syscall)
→ Node/Python reads from stdin (syscall)
→ deserialize JSON string (allocation + parsing)
→ use data
× 200,000 files = 400,000 allocations + 400,000 syscalls
= measurably slow

AXAR APPROACH:
──────────────
Rust scans file
→ write directly to SQLite (one syscall, binary, no allocation)
Python reads from SQLite when needed
= near zero overhead for bulk data
```

### 5.2 Three-Channel IPC

AXAR uses three different communication channels for three different data patterns:

**Channel 1: SQLite** — Bulk data exchange (most data)
```
Used for: project metadata, code analysis results, analytics data,
          developer stats, space audit results
Advantage: zero serialization overhead, concurrent reads,
           ACID guarantees, survives process restart
Pattern:   Rust writes → SQLite → Python reads
           Rust writes → SQLite → TUI reads via Rust query layer
```

**Channel 2: Unix Domain Socket + MessagePack** — Real-time request/response
```
Used for: AI analysis requests, semantic search queries,
          conversational interface messages
Advantage: bidirectional, multiplexed, binary protocol,
           request-response correlation via IDs
Pattern:   Rust sends request → Python processes → returns result
           Typically < 100ms for simple queries
```

**Channel 3: Memory Mapped Files** — Large data transfers
```
Used for: large code samples for AI analysis,
          bulk file contents for embedding generation
Advantage: zero-copy — OS maps same physical memory to both processes
           no serialization, no network stack, OS handles everything
Pattern:   Rust writes to mmap region
           Python reads from same mmap region
           Signal via Unix socket when ready
```

---

## 6. Data Architecture

### 6.1 SQLite Schema

AXAR uses a single SQLite database at `~/.axar/axar.db` in WAL (Write-Ahead Log) mode for concurrent access.

```sql
-- Core project data
CREATE TABLE projects (
    id TEXT PRIMARY KEY,
    path TEXT UNIQUE NOT NULL,
    name TEXT NOT NULL,
    primary_language TEXT,
    secondary_languages TEXT,  -- JSON array
    framework TEXT,
    architecture_pattern TEXT,
    project_type TEXT,         -- webapp, cli, library, script, research
    status TEXT,               -- active, dormant, abandoned
    health_score INTEGER,
    quality_score INTEGER,
    summary TEXT,              -- AI-generated plain English description
    total_size_bytes INTEGER,
    code_size_bytes INTEGER,
    dependency_size_bytes INTEGER,
    file_count INTEGER,
    line_count INTEGER,
    git_initialized BOOLEAN,
    git_remote_url TEXT,
    first_seen_at INTEGER,     -- unix timestamp
    last_opened_at INTEGER,
    last_modified_at INTEGER,
    last_scanned_at INTEGER
);

-- Individual files within projects
CREATE TABLE project_files (
    id TEXT PRIMARY KEY,
    project_id TEXT REFERENCES projects(id),
    relative_path TEXT NOT NULL,
    language TEXT,
    line_count INTEGER,
    last_modified_at INTEGER,
    size_bytes INTEGER
);

-- Code quality findings
CREATE TABLE code_issues (
    id TEXT PRIMARY KEY,
    project_id TEXT REFERENCES projects(id),
    file_path TEXT,
    line_number INTEGER,
    severity TEXT,             -- critical, warning, info
    issue_type TEXT,           -- duplication, complexity, security, incomplete
    description TEXT,
    suggestion TEXT,
    detected_at INTEGER
);

-- Next steps / recommendations per project
CREATE TABLE project_suggestions (
    id TEXT PRIMARY KEY,
    project_id TEXT REFERENCES projects(id),
    priority TEXT,             -- high, medium, low
    category TEXT,             -- security, architecture, quality, feature
    title TEXT,
    description TEXT,
    estimated_effort TEXT
);

-- Installed runtimes
CREATE TABLE runtimes (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    current_version TEXT,
    latest_version TEXT,
    install_path TEXT,
    install_method TEXT,       -- system, homebrew, nvm, pyenv, rustup, etc
    last_used_at INTEGER,
    last_checked_at INTEGER
);

-- Space audit entries
CREATE TABLE space_items (
    id TEXT PRIMARY KEY,
    path TEXT NOT NULL,
    item_type TEXT,            -- node_modules, venv, build_artifact, cache, etc
    size_bytes INTEGER,
    associated_project_id TEXT REFERENCES projects(id),
    is_restorable BOOLEAN,
    restore_command TEXT,
    age_days INTEGER,
    last_accessed_at INTEGER
);

-- Backup sessions
CREATE TABLE backup_sessions (
    id TEXT PRIMARY KEY,
    started_at INTEGER,
    completed_at INTEGER,
    destination_path TEXT,
    status TEXT,               -- running, completed, failed, partial
    projects_count INTEGER,
    total_source_bytes INTEGER,
    total_copied_bytes INTEGER,
    total_excluded_bytes INTEGER,
    error_message TEXT
);

-- Developer analytics (pre-computed, refreshed on scan)
CREATE TABLE developer_stats (
    id TEXT PRIMARY KEY,
    period TEXT,               -- all_time, year_2024, month_2024_03
    language TEXT,
    line_count INTEGER,
    project_count INTEGER,
    active_days INTEGER,
    peak_hour INTEGER,
    avg_session_minutes REAL,
    computed_at INTEGER
);

-- Machine timeline events (reconstructed from evidence)
CREATE TABLE timeline_events (
    id TEXT PRIMARY KEY,
    occurred_at INTEGER,
    event_type TEXT,           -- project_created, tool_installed, language_started
    title TEXT,
    description TEXT,
    associated_project_id TEXT,
    associated_runtime TEXT,
    evidence_source TEXT       -- git, shell_history, file_timestamp, package_manager
);

-- Telemetry (local record of what was sent, for user transparency)
CREATE TABLE telemetry_log (
    id TEXT PRIMARY KEY,
    sent_at INTEGER,
    feature_used TEXT,
    payload TEXT               -- JSON of exactly what was sent
);
```

### 6.2 File System Layout

```
~/.axar/
├── axar.db              # main SQLite database
├── config.yml           # user configuration
├── plugins/             # user-installed Lua plugins
│   └── *.lua
├── models/              # local AI models (user downloads)
│   ├── deepseek-coder-6.7b-q4.gguf
│   └── nomic-embed-code.gguf
├── cache/               # temporary scan results
├── backups/             # backup manifests (not the backups themselves)
│   └── 2024-03-14-backup-manifest.json
└── logs/
    ├── axar.log
    └── daemon.log
```

### 6.3 Project-Level Configuration

Each project can have an optional `.axar.yml` at its root:

```yaml
# .axar.yml — per-project AXAR configuration
name: my-startup
description: "Override auto-detected description"

backup:
  exclude:
    - node_modules
    - .next
    - .vercel
  include_extra:
    - .env.example  # normally excluded by pattern, force-include

analysis:
  ignore_issues:
    - type: test_coverage  # this project intentionally has no tests
  custom_start_commands:
    - name: "full stack"
      command: "npm run dev"
    - name: "api only"
      command: "npm run server"
```

---

## 7. Security Architecture

### 7.1 Local-First Security Model

AXAR's security model is based on one principle: **your code never leaves your machine without your explicit action.**

- All code analysis: local Rust + local Python (no API calls)
- All AI inference: local model via llama-cpp-python (no network)
- All data storage: local SQLite (no cloud sync by default)
- Telemetry: opt-in, no code/filenames/content, explicitly shown to user

### 7.2 Plugin Sandboxing

Lua plugins run inside mlua with a restricted environment:

```rust
let lua = Lua::new();
// Plugins get ONLY these globals:
// - axar.project (read-only project metadata API)
// - axar.register_detector (registration function)
// - string, table, math (safe Lua stdlib)
// Plugins do NOT get:
// - io (no filesystem access)
// - os (no system commands)
// - require (no loading external modules)
// - socket (no network access)
```

### 7.3 What AXAR Never Stores

- Source code content (only metadata, line counts, structure)
- File contents (only paths, sizes, timestamps)
- API keys or secrets (even if found in env files — detection only, not storage)
- Passwords or credentials
- Personally identifiable information

---

## 8. Build Architecture

### 8.1 Repository Structure

```
axar/                           # monorepo root
│
├── crates/
│   ├── axar-core/              # main binary (Rust)
│   │   ├── src/
│   │   │   ├── main.rs
│   │   │   ├── tui/            # ratatui TUI layer
│   │   │   │   ├── app.rs      # main app state machine
│   │   │   │   ├── screens/    # one file per screen
│   │   │   │   └── widgets/    # reusable TUI components
│   │   │   ├── engine/         # core engines
│   │   │   │   ├── scanner.rs  # parallel filesystem scanner
│   │   │   │   ├── analyzer.rs # AST analysis via tree-sitter
│   │   │   │   ├── backup.rs   # parallel backup engine
│   │   │   │   ├── daemon.rs   # background file watcher
│   │   │   │   └── space.rs    # space auditor
│   │   │   ├── ipc/            # inter-process communication
│   │   │   │   ├── socket.rs   # Unix socket + MessagePack
│   │   │   │   └── mmap.rs     # memory mapped file IPC
│   │   │   ├── db/             # SQLite layer
│   │   │   │   ├── schema.rs   # schema definitions
│   │   │   │   └── queries.rs  # all database queries
│   │   │   ├── plugins/        # Lua plugin runtime
│   │   │   │   └── runtime.rs  # mlua integration
│   │   │   └── config/         # configuration loading
│   │   └── Cargo.toml
│   │
│   └── axar-daemon/            # daemon binary (Rust)
│       ├── src/
│       │   └── main.rs
│       └── Cargo.toml
│
├── brain/                      # Python AI brain
│   ├── main.py                 # socket server entry point
│   ├── models/                 # model loading and inference
│   │   ├── llm.py
│   │   └── embeddings.py
│   ├── analyzers/              # code analysis using AI
│   │   ├── summarizer.py
│   │   ├── pattern_detector.py
│   │   └── career_analyzer.py
│   ├── ipc/                    # IPC protocol implementation
│   │   └── server.py
│   └── pyproject.toml
│
├── api/                        # Go backend
│   ├── main.go
│   ├── handlers/
│   │   ├── telemetry.go
│   │   └── stats.go
│   └── go.mod
│
├── plugins/                    # built-in Lua plugins
│   ├── laravel.lua
│   ├── django.lua
│   ├── spring.lua
│   └── rails.lua
│
├── scripts/                    # build and release scripts
│   ├── install.sh              # the curl | sh installer
│   ├── build-all.sh            # builds all targets
│   └── release.sh
│
├── Makefile                    # top-level build orchestration
├── Cargo.toml                  # Rust workspace
└── README.md
```

### 8.2 Build System (Makefile)

```makefile
.PHONY: build test release clean

# Build everything
build:
	cargo build --release --workspace
	cd api && go build -o dist/axar-api .
	cd brain && uv export --frozen > requirements.txt

# Build for all release targets
release:
	# macOS ARM64 (Apple Silicon)
	cross build --target aarch64-apple-darwin --release
	# macOS x86_64 (Intel)
	cross build --target x86_64-apple-darwin --release
	# Linux x86_64
	cross build --target x86_64-unknown-linux-gnu --release
	# Linux ARM64 (Raspberry Pi, cloud servers)
	cross build --target aarch64-unknown-linux-gnu --release
	# Windows x86_64
	cross build --target x86_64-pc-windows-msvc --release
	# Go API binary
	cd api && GOOS=linux GOARCH=amd64 go build -o dist/axar-api-linux .
	cd api && GOOS=darwin GOARCH=arm64 go build -o dist/axar-api-darwin .

# Run tests
test:
	cargo test --workspace
	cd brain && python -m pytest
	cd api && go test ./...

# Development mode
dev:
	cargo run -- --dev-mode
```

### 8.3 Distribution

```bash
# Primary installer (recommended)
# Detects OS, downloads correct binary, installs to ~/.local/bin
curl -fsSL axar.dev/install | sh

# Package managers
brew install axar                    # Homebrew (macOS/Linux)
cargo install axar                   # Cargo (any OS with Rust)
apt-get install axar                 # Debian/Ubuntu (PPA)
dnf install axar                     # Fedora/RHEL (COPR)
scoop install axar                   # Windows Scoop
winget install axar                  # Windows Package Manager
nix run nixpkgs#axar                 # Nix
```

The Python brain is bundled into the distribution. Users do not need Python installed. The brain binary is built using PyInstaller and included alongside the main axar binary.

---

## 9. Performance Architecture

### 9.1 Scan Performance

Target: Scan 100 projects, 20,000 files in under 60 seconds.

```
Achieved through:
1. rayon parallel scanner — all CPU cores utilized
2. SQLite batch inserts — 1000 rows per transaction
3. Skip excluded directories early — never descend into node_modules
4. File metadata only on first pass — defer content analysis
5. Incremental updates via daemon — subsequent scans are delta-only
```

### 9.2 TUI Performance

Target: 60fps rendering, <16ms input latency.

```
Achieved through:
1. ratatui double-buffered rendering — only redraws changed cells
2. UI state separate from data fetching — no blocking operations in render loop
3. Background tokio tasks for data loading — TUI never blocks
4. Pre-computed analytics — heavy queries run in background, results cached
5. Virtual scrolling for large lists — only renders visible rows
```

### 9.3 Memory Targets

```
axar TUI process:     < 50MB RSS
axar daemon:          < 5MB RSS
Python brain:         < 300MB RSS (model loaded)
Go API server:        < 10MB RSS
SQLite database:      < 20MB in-memory cache (configurable)
```

---

## 10. Observability

### 10.1 Logging

```
~/.axar/logs/axar.log     # main process log (INFO by default)
~/.axar/logs/daemon.log   # daemon log
~/.axar/logs/brain.log    # Python brain log

Log levels: ERROR, WARN, INFO, DEBUG, TRACE
Controlled by: AXAR_LOG=debug axar
Log rotation: 7 days, 50MB max per file
```

### 10.2 Debug Mode

```bash
axar --debug              # verbose output, shows IPC messages
axar --trace-scan         # shows every file as it's scanned
axar doctor               # runs self-diagnostics, checks all subsystems
```

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*
