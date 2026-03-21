# AXAR — Technology Stack Document

> _the character of your code. the character of you._
> **Created by: Aksharbhai Miyani**

---

## The Guiding Principle

> **Every language does exactly what it was born to do. Nothing it was not.**

AXAR uses seven technologies. Each one was chosen after asking a single question: _"Is there any other technology in this stack that could do this job better?"_ If the answer was yes, the candidate was rejected. Every technology in this stack is the undisputed best choice for its specific role.

This is not complexity for complexity's sake. This is respect for what each technology was designed to do.

---

## Technology Decision Summary

| Technology       | Role                                  | Why This and Not Something Else                                                                                        |
| ---------------- | ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| **Rust**         | Core binary, TUI, all engines         | Born for performance + memory safety. ratatui is the best TUI framework in existence. Native speed for file scanning.  |
| **Python**       | AI brain, embeddings, local inference | The entire ML/AI ecosystem is Python-native. No viable alternative for sentence-transformers, llama-cpp-python, torch. |
| **Go**           | Backend API server                    | Single binary, zero runtime deps, trivial cross-compilation, perfect for a simple telemetry server.                    |
| **Lua**          | Plugin system                         | Sandboxed, embeddable, 280KB, what Neovim/Redis/Nginx chose for the same reason.                                       |
| **SQL (SQLite)** | Data layer and IPC                    | The right tool for structured data and aggregation. Also serves as zero-overhead IPC between Rust and Python.          |
| **YAML**         | Configuration format                  | Human-readable structured config. serde_yaml in Rust, PyYAML in Python.                                                |
| **Makefile**     | Build orchestration                   | Coordinates Rust, Python, and Go builds in one place. Universal. No additional tooling required.                       |

---

## 1. Rust — The Core

**Version**: 1.75+ (stable)
**Role**: Everything the user directly experiences

### Why Rust

Rust was born for exactly what AXAR needs:

- **Performance**: Zero-cost abstractions, no garbage collector, no JVM, no interpreter. Scanning 18,000 files in 0.4 seconds (vs ~8 seconds in Node.js).
- **Memory Safety**: No null pointer exceptions, no use-after-free, no buffer overflows. A long-running daemon with zero memory leaks.
- **Concurrency**: rayon's work-stealing parallel iterator makes parallelizing the scanner trivial and correct.
- **Single Binary**: `cargo build --release` produces one binary with zero runtime dependencies. Copy it to any machine and run it.
- **Cross-Compilation**: One codebase compiles to macOS ARM64, macOS x86_64, Linux x86_64, Linux ARM64, Windows x86_64.
- **ratatui**: The most powerful TUI framework in existence for any language. No equivalent in Node, Python, or Go.

### Core Rust Crates

#### TUI and Interface

```toml
ratatui = "0.26"
# The TUI framework. Grids, charts, tables, custom widgets,
# Unicode Braille graphs, 60fps rendering, responsive layouts.
# Used by: gitui, bottom, zellij, many production tools.

crossterm = "0.27"
# Cross-platform terminal handling for ratatui.
# Handles: color, cursor, keyboard events, raw mode.
# Works on: Windows Terminal, macOS Terminal, every Linux terminal.

tui-textarea = "0.4"
# Multi-line text input for the chat interface and search.

tui-tree-widget = "0.18"
# Tree navigation widget for the project hierarchy view.
```

#### Parallelism and Performance

```toml
rayon = "1.8"
# Work-stealing parallel iterator library.
# Transforms sequential .iter() into parallel .par_iter()
# in one word change. Distributes work across all CPU cores.
# Used for: filesystem scanning, AST parsing, backup copying.

tokio = { version = "1.35", features = ["full"] }
# Async runtime for non-blocking I/O operations.
# Used for: network requests (version checking), IPC socket handling.
```

#### Filesystem and System

```toml
walkdir = "2.4"
# Fast recursive filesystem traversal. Memory-efficient, cross-platform.

notify = "6.1"
# File system event watching using OS-native APIs:
# Linux: inotify, macOS: FSEvents, Windows: ReadDirectoryChangesW.
# Used by the daemon for real-time project tracking.

sysinfo = "0.30"
# System information: running processes, memory usage, CPU info.
# Used for process detection and runtime version discovery.
```

#### Code Analysis

```toml
tree-sitter = "0.22"
# Incremental parsing library. Produces concrete syntax trees.
# Language-agnostic — one API for all languages.
# Used by GitHub's code search and Neovim's syntax highlighting.

tree-sitter-javascript = "0.21"
tree-sitter-typescript = "0.21"
tree-sitter-python     = "0.21"
tree-sitter-rust       = "0.21"
tree-sitter-go         = "0.21"
tree-sitter-java       = "0.21"
tree-sitter-cpp        = "0.22"
tree-sitter-ruby       = "0.21"
tree-sitter-php        = "0.21"
tree-sitter-c          = "0.21"
# Language grammars for Tree-sitter. One per language.
```

#### Database

```toml
rusqlite = { version = "0.31", features = ["bundled"] }
# SQLite bindings for Rust. "bundled" feature includes SQLite
# source code — no system SQLite required.

rusqlite_migration = "1.3"
# Schema migration management for SQLite.
```

#### IPC and Serialization

```toml
rmp-serde = "1.1"
# MessagePack serialization using serde. Binary protocol.
# 10x faster than JSON, 60% smaller payloads.
# Used for Rust ↔ Python socket communication.

memmap2 = "0.9"
# Memory-mapped file I/O. Zero-copy data sharing between processes.
# Used for large code samples sent to Python brain.
```

#### Configuration and Data

```toml
serde = { version = "1.0", features = ["derive"] }
serde_yaml = "0.9"
serde_json = "1.0"
# Serialization framework. serde_yaml for config files,
# serde_json for manifest files, rmp-serde for IPC.

toml = "0.8"
# TOML parsing for Cargo.toml analysis in Rust projects.
```

#### Plugin System

```toml
mlua = { version = "0.9", features = ["lua54", "vendored"] }
# Lua 5.4 runtime embedded in Rust. "vendored" bundles Lua source.
# No system Lua installation required.
# 280KB addition to binary size.
```

#### CLI and Distribution

```toml
clap = { version = "4.4", features = ["derive"] }
# Command-line argument parsing. Powers: axar backup, axar restore,
# axar doctor, all subcommands.

indicatif = "0.17"
# Progress bars for backup operations (feeding data to TUI layer).

dirs = "5.0"
# Cross-platform directory paths: home dir, config dir, cache dir.
# Returns correct paths on Windows, macOS, Linux.

which = "6.0"
# Finds executables in PATH. Used for runtime detection:
# which("node") → /usr/local/bin/node
```

#### Error Handling and Logging

```toml
anyhow = "1.0"
# Flexible error handling. Produces readable error messages.

tracing = "0.1"
tracing-subscriber = "0.3"
# Structured logging. Writes to ~/.axar/logs/axar.log.
```

### What Rust is NOT Used For

- AI model inference (Python owns this — no mature alternatives in Rust)
- HTTP backend serving (Go owns this — simpler for this use case)
- Plugin scripting (Lua owns this — sandboxing is the requirement)

---

## 2. Python — The Brain

**Version**: 3.11+ (bundled via PyInstaller — users do NOT need Python installed)
**Role**: All AI, ML, and intelligence features

### Why Python

The AI and machine learning ecosystem is Python-native. This is not a preference — it is a technical reality. The following libraries have no viable equivalents in any other language:

- `sentence-transformers`: State-of-the-art code embedding models. Rust equivalent: does not exist.
- `llama-cpp-python`: Local LLM inference using GGUF models. Rust equivalent: llm crate (immature, limited model support).
- `torch`: Neural network operations underlying all modern ML. Rust equivalent: tch-rs (experimental).
- `transformers`: HuggingFace model hub. Rust equivalent: does not exist.
- `faiss-cpu`: Billion-scale vector similarity search. Rust equivalent: does not exist at this maturity.

Any attempt to replicate AXAR's AI features in another language would mean building these libraries from scratch. Python is the only rational choice.

### Python Libraries

#### Local AI Inference

```python
llama-cpp-python==0.2.56
# Local LLM inference via llama.cpp Python bindings.
# Loads GGUF format models (quantized for local use).
# Runs DeepSeek Coder 6.7B in ~6GB RAM.
# Zero network calls. Completely offline.
# Used for: project summarization, code explanation, chat interface.

# Recommended model:
# deepseek-coder-6.7b-instruct.Q4_K_M.gguf (~4GB)
# Excellent at code understanding, runs on most developer machines.
```

#### Code Embeddings and Semantic Search

```python
sentence-transformers==2.7.0
# State-of-the-art sentence and code embedding models.
# Creates vector representations of code that capture semantic meaning.
# "Rust ownership model" and "C++ RAII" have similar vectors.
# Used for: cross-project semantic search, concept connections.

faiss-cpu==1.8.0
# Facebook AI Similarity Search.
# Billion-scale approximate nearest neighbor search.
# Used for: "find all code similar to this function across all projects"
# "what connects my notes on X to my notes on Y"
```

#### Pattern Analysis and ML

```python
scikit-learn==1.4.0
# General ML toolkit for pattern detection.
# Used for: clustering developer work patterns, anomaly detection
# in productivity data, behavioral pattern classification.

numpy==1.26.0
# Numerical computing. Used by all ML libraries above.
# Direct use: timeline data processing, statistical analysis.
```

#### IPC and Communication

```python
msgpack==1.0.8
# MessagePack serialization — matches Rust's rmp-serde.
# Binary protocol, not JSON. 10x faster, 60% smaller.

asyncio
# Built-in Python async runtime.
# Used for: handling concurrent requests from Rust core via socket.
```

#### Code Utilities

```python
tree-sitter==0.21.3
# Python bindings for Tree-sitter.
# Used alongside Rust's tree-sitter for Python-side code analysis.

pygments==2.17.0
# Syntax highlighting and language detection.
# Used as fallback language detector for unusual file types.
```

#### Distribution

```python
pyinstaller==6.4.0
# Bundles Python application + dependencies into standalone binary.
# AXAR users do NOT need Python installed.
# The brain binary is included in the AXAR distribution.
```

### Python Communication with Rust

```
Protocol:    MessagePack over Unix Domain Socket
Socket path: /tmp/axar-brain-{pid}.sock
Framing:     [4-byte big-endian length][MessagePack payload]
Concurrency: asyncio event loop handles concurrent Rust requests

Request types:
  summarize_project    → returns plain-English project description
  analyze_patterns     → returns developer behavioral patterns
  semantic_search      → returns projects/files matching concept
  chat_message         → returns conversational response
  generate_card        → returns developer identity card data
  detect_blind_spots   → returns technology gaps in portfolio
```

### What Python is NOT Used For

- TUI rendering (Rust/ratatui is dramatically better)
- Filesystem scanning (Rust is 20x faster with rayon)
- Distribution entry point (requires Python runtime — breaks zero-install)
- Database queries (Rust owns the SQLite connection)

---

## 3. Go — The Backend

**Version**: 1.22+
**Role**: The public-facing API server and telemetry backend

### Why Go

Go was designed for exactly this use case: network servers that need to be simple, fast, and deployable as a single binary.

**Single binary deployment**: `go build` produces one self-contained executable. No runtime. No dependencies. Copy to server and run. This is the single most operationally attractive property for AXAR's simple backend.

**Cross-compilation**: Building for any OS/architecture is one command:

```bash
GOOS=linux GOARCH=amd64 go build -o axar-api .
```

**Memory efficiency**: The Go API server uses ~10MB RAM serving thousands of requests. This is relevant because AXAR's backend runs on a small VPS.

**Simplicity**: The backend is a simple HTTP server with two endpoints. Go's standard library handles this without any framework. The entire backend is ~200 lines of clear, readable code.

### Go Libraries

```go
// Standard library — no external dependencies needed
net/http         // HTTP server
encoding/json    // JSON handling for API responses
database/sql     // SQL interface
log/slog         // Structured logging (Go 1.21+)

// One external dependency
github.com/lib/pq  // PostgreSQL driver for Supabase connection
```

### Backend Endpoints

```
POST /telemetry
  Body: { os, arch, version, feature_used, timestamp }
  Action: validates, strips any accidental PII, stores in Supabase
  Response: 200 OK

GET /stats
  Response: { total_runs, unique_machines, countries, top_features, last_run }
  Used by: axar.dev/stats public dashboard
  Cached: 60 seconds in memory
```

### What Go is NOT Used For

- TUI (Rust/ratatui is the clear winner)
- AI features (Python's ecosystem is non-negotiable here)
- Core file operations (Rust is faster, already doing this work)
- The main AXAR binary (Go doesn't have ratatui-quality TUI)

---

## 4. Lua — The Plugin System

**Version**: Lua 5.4 (embedded via mlua in Rust)
**Role**: Sandboxed community plugin execution

### Why Lua

The plugin system requirement is specific: execute untrusted community code safely inside the AXAR process without risk of data loss, privacy violation, or crashes.

Lua is the established solution to exactly this problem:

- **Neovim** uses Lua for plugins
- **Redis** uses Lua for server-side scripts
- **Nginx** uses Lua for request handling
- **World of Warcraft** uses Lua for addons
- **Wireshark** uses Lua for protocol dissectors

These are not coincidental choices. Lua was designed to be embedded, sandboxed, and controlled by the host application. At 280KB runtime overhead (embedded via mlua), it adds negligible size to the AXAR binary.

Python would be a security liability (too powerful, hard to sandbox). JavaScript (V8) would add 30MB+ to the binary. WebAssembly is possible but has a steeper learning curve for plugin authors. Lua is the correct answer.

### Plugin API Surface

```lua
-- Everything a plugin can access (nothing more)
axar.project.name           -- string
axar.project.path           -- string (read-only)
axar.project.has_file(name) -- boolean
axar.project.read_json(name) -- table (parsed JSON file)
axar.project.file_count     -- integer
axar.project.language       -- string

axar.register_detector(name, function)   -- register language/framework detector
axar.register_analyzer(name, function)   -- register code quality rule
axar.add_finding(severity, message, file, line) -- report a code issue
axar.add_tag(project_id, tag)            -- tag a project
```

### What Lua Cannot Do

```lua
-- These are NOT available in plugin context:
io        -- no file system access
os        -- no system commands
socket    -- no network access
require   -- no loading external modules
loadfile  -- no loading external scripts
dofile    -- no executing external files
```

---

## 5. SQL (SQLite) — The Data and IPC Layer

**Version**: SQLite 3.45+ (bundled via rusqlite "bundled" feature)
**Role**: All data persistence and as the primary IPC channel between Rust and Python

### Why SQLite

SQLite is the most deployed database in the world. It is battle-tested, fast, and requires zero configuration. For AXAR's local-first use case, it is the perfect choice.

**As a database**: Stores all project metadata, code analysis results, developer analytics, backup records, and timeline data in a single file that users can inspect, backup, or delete.

**As IPC**: This is SQLite's underappreciated superpower for AXAR. Instead of Rust serializing scan results to JSON, piping them to Python, and Python deserializing them — Rust writes directly to SQLite and Python reads directly from SQLite. Zero serialization overhead. Zero custom protocol. Concurrent access handled by SQLite's WAL mode.

```
WITHOUT SQLite as IPC (naive approach):
Rust scans → serialize JSON → pipe stdout → Python deserialize
= 400,000 allocations for 200,000 files

WITH SQLite as IPC (AXAR approach):
Rust scans → INSERT INTO project_files (binary write, no allocation)
Python reads → SELECT * FROM project_files (direct binary read)
= ~10x less overhead for bulk data exchange
```

### SQLite Configuration

```sql
-- Performance settings applied at startup
PRAGMA journal_mode = WAL;        -- concurrent reads while writing
PRAGMA synchronous = NORMAL;      -- fast writes, safe enough for our data
PRAGMA cache_size = -20000;       -- 20MB in-memory page cache
PRAGMA foreign_keys = ON;         -- enforce referential integrity
PRAGMA mmap_size = 268435456;     -- 256MB memory-mapped I/O
```

### Key Queries (Examples)

```sql
-- Developer DNA: language distribution
SELECT
    primary_language,
    COUNT(*) as project_count,
    SUM(line_count) as total_lines,
    MAX(last_opened_at) as last_used
FROM projects
GROUP BY primary_language
ORDER BY total_lines DESC;

-- Productivity fingerprint: peak hours
SELECT
    CAST(strftime('%H', datetime(last_modified_at, 'unixepoch')) AS INTEGER) as hour,
    COUNT(*) as modification_count
FROM project_files
WHERE last_modified_at > (strftime('%s', 'now') - 365*24*3600)
GROUP BY hour
ORDER BY modification_count DESC;

-- Space audit: recoverable space by project
SELECT
    p.name,
    SUM(s.size_bytes) as restorable_bytes,
    s.restore_command
FROM space_items s
JOIN projects p ON s.associated_project_id = p.id
WHERE s.is_restorable = TRUE
GROUP BY p.id
ORDER BY restorable_bytes DESC;
```

---

## 6. YAML — Configuration Format

**Role**: Human-readable configuration for AXAR settings and per-project overrides

### Why YAML

YAML is the established format for developer tooling configuration. Every developer who has used Docker, Kubernetes, GitHub Actions, or any modern CI system already knows YAML. It is readable, commentable, and well-supported in every language in the stack (serde_yaml in Rust, PyYAML in Python).

### Configuration Files

**Global configuration** (`~/.axar/config.yml`):

```yaml
# AXAR Global Configuration
version: 1

scan:
  exclude_paths:
    - ~/.Trash
    - /tmp
  max_depth: 10
  include_hidden: false

ai:
  model: deepseek-coder-6.7b-q4
  context_length: 4096
  use_cloud: false # opt-in only

backup:
  default_exclude:
    - node_modules
    - .venv
    - target
    - __pycache__
  verify_checksums: true
  incremental: true

telemetry:
  enabled: true # set on first run, never changed silently

display:
  color_scheme: default # default, high-contrast, minimal
  show_hidden_projects: false
```

**Per-project** (`.axar.yml` at project root):

```yaml
name: my-startup
description: "Full-stack SaaS with React + Node + PostgreSQL"

backup:
  exclude:
    - .next
    - .vercel
  include:
    - .env.example

analysis:
  language_override: TypeScript
  ignore_issues:
    - test_coverage

run:
  commands:
    - name: "dev"
      command: "npm run dev"
      description: "Start full development environment"
    - name: "api"
      command: "npm run server"
      description: "API server only"
```

---

## 7. Makefile — Build Orchestration

**Role**: Single entry point to build, test, and release all three language components

### Why Makefile

Every developer knows `make`. It requires no additional tooling. It works on every Unix system. For a polyglot project with three build systems (Cargo, uv/pip, go build), a Makefile provides a single unified interface.

```makefile
.PHONY: all build test release clean dev install

# Default target
all: build

# Build all components
build:
	@echo "Building AXAR core (Rust)..."
	cargo build --release --workspace
	@echo "Building AXAR brain (Python)..."
	cd brain && uv sync && uv run pyinstaller --onefile main.py -n axar-brain
	@echo "Building AXAR API (Go)..."
	cd api && go build -ldflags="-s -w" -o dist/axar-api .
	@echo "Build complete."

# Development mode (debug builds, faster compilation)
dev:
	cargo run -- --dev

# Run all tests
test:
	cargo test --workspace --all-features
	cd brain && uv run pytest tests/ -v
	cd api && go test ./... -v

# Release builds for all platforms
release: test
	./scripts/build-all.sh

# Install locally for testing
install: build
	cp target/release/axar ~/.local/bin/axar
	cp brain/dist/axar-brain ~/.local/bin/axar-brain
	@echo "AXAR installed. Run: axar"

# Clean all build artifacts
clean:
	cargo clean
	cd brain && rm -rf dist build *.spec __pycache__
	cd api && rm -rf dist
```

---

## 8. Technologies Considered and Rejected

### Zig

**Considered for**: Systems programming alternative to Rust, C interop layer
**Rejected because**: Ecosystem too immature (no stable 1.0), AI agents write poor Zig (Claude Code struggles), libraries AXAR needs don't exist, would fight the language instead of building the product. Revisit in 2026.

### Node.js / TypeScript

**Considered for**: Orchestration layer, TUI (Ink framework), npx distribution
**Rejected because**: JSON-over-stdout IPC for 200,000 files is measurably slow, Ink's TUI cannot match ratatui's visual quality, Node runtime overhead (40MB baseline RAM), ratatui produces objectively better terminal UI, npx advantage is outweighed by distribution via curl installer.

### C / C++

**Considered for**: Maximum performance, OS API access
**Rejected because**: Rust provides identical or better performance with memory safety. Every task where C/C++ would be used, Rust does it safer and with a better ecosystem. The cognitive overhead and risk of C/C++ in a student project is not justified.

### C#

**Considered for**: Windows-native performance, .NET ecosystem
**Rejected because**: Requires .NET runtime installation (breaks zero-install), worse story on Linux/macOS, nothing C# does that Rust + Go don't do better for this use case.

### Ruby

**Considered for**: Scripting layer
**Rejected because**: Slow startup time, requires Ruby runtime (breaks zero-install), no advantage over Python for AI tasks, no advantage over Lua for sandboxed plugins.

### WebAssembly (WASM)

**Considered for**: Distribution of Rust engine (avoid per-OS binary compilation)
**Considered as**: An intermediate step before native Napi-rs binaries
**Status**: Valid approach for v1 if cross-compilation proves difficult. Rust → WASM via WASI runs inside any WASM runtime without OS-specific binaries. 20-30% slower than native but still 10x faster than Node.js. Keep as fallback option.

### JSON over stdout (IPC)

**Considered for**: Rust-to-Python communication
**Rejected because**: Serializing 200,000 file scan results to JSON strings creates 400,000 unnecessary memory allocations. Rust → SQLite → Python is dramatically more efficient. Unix socket + MessagePack handles real-time request-response.

---

## 9. Development Environment

### Required for Development

```bash
# Rust
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup toolchain install stable

# Python
curl -LsSf https://astral.sh/uv/install.sh | sh  # uv for Python management

# Go
# Download from golang.org/dl or use your package manager

# Cross-compilation for release builds
cargo install cross
# cross uses Docker to build for other targets

# Optional but recommended
cargo install cargo-watch   # auto-rebuild on file change
cargo install cargo-audit   # security audit of dependencies
```

### Development Workflow

```bash
git clone https://github.com/akshar-miyani/axar
cd axar

# Install all dependencies
make deps

# Run in development mode (hot reload)
make dev

# Run tests
make test

# Build release binary
make build

# Install locally
make install
```

---

## 10. Dependency Philosophy

AXAR has a strict dependency philosophy:

1. **No dependency for something that can be implemented in <100 lines of clear code**
2. **Prefer well-maintained crates with large user bases**
3. **Audit every dependency for security issues before adding** (`cargo audit`)
4. **The bundled strategy**: Rust (rusqlite bundled), Python (PyInstaller bundle), Go (single binary) — users never install dependencies manually
5. **Lock files committed**: Cargo.lock, uv.lock, go.sum all committed to repository for reproducible builds

---

_Document Version: 1.0_
_Author: Aksharbhai Miyani_
_Project: AXAR_
