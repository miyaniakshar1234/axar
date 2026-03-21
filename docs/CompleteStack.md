# AXAR — Complete Technology & Language Stack

### Compiled from all project documents

> **Created by: Aksharbhai Miyani**

---

## Summary Count

```
Programming Languages       6
C Libraries (via FFI)       2
AI / ML Models              2
Rust Crates                23
Python Libraries            9
Go Libraries                2
Infrastructure / Cloud      4
Distribution Methods        9
OS-Level APIs               6
Build & Dev Tools           8
Data Formats                5
Terminal / Visual Tech      7
Platform Support            5
```

**Total distinct technologies: 87**

---

## 1. Programming Languages

| #   | Language         | Version      | Role                                                                                                                                                           | Why                                                                                        |
| --- | ---------------- | ------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| 1   | **Rust**         | 1.75+ stable | Core binary, TUI, parallel engine, scheduler, backup engine, daemon, all user-facing features                                                                  | Performance + memory safety + ratatui + fearless concurrency                               |
| 2   | **Zig**          | 0.12+        | Filesystem crawler, drive enumeration, USB scanner, libgit2 integration, tree-sitter integration, comptime task DAG, PNG bitmap font engine, cross-compilation | Direct syscalls, arena allocation, @cImport zero-overhead C interop, comptime verification |
| 3   | **Python**       | 3.11+        | AI brain — local LLM inference, code embeddings, semantic search, pattern detection, career analysis                                                           | Only language with mature ML/AI ecosystem (transformers, torch, faiss)                     |
| 4   | **Go**           | 1.22+        | Stats backend API server, telemetry endpoint                                                                                                                   | Single binary, trivial cross-compilation, 10MB RAM                                         |
| 5   | **Lua**          | 5.4          | Sandboxed plugin system                                                                                                                                        | Embeddable, 280KB, proven for plugins (Neovim, Redis, Nginx)                               |
| 6   | **SQL (SQLite)** | 3.45+        | All data persistence + IPC layer between Rust and Python                                                                                                       | Zero config, single file, WAL concurrent access, also serves as zero-serialization IPC     |

---

## 2. C Libraries (Called via Zig @cImport — Zero FFI Overhead)

| #   | Library         | Role                                                                  |
| --- | --------------- | --------------------------------------------------------------------- |
| 7   | **libgit2**     | Git repository reading — commit history, velocity, first commit dates |
| 8   | **tree-sitter** | AST parsing for all supported languages                               |

---

## 3. AI / ML Models (Local, Offline)

| #   | Model                                          | Size    | Role                                                        |
| --- | ---------------------------------------------- | ------- | ----------------------------------------------------------- |
| 9   | **DeepSeek Coder 6.7B Instruct** (GGUF Q4_K_M) | ~4 GB   | Local LLM — project summarization, chat, code understanding |
| 10  | **nomic-embed-code**                           | ~400 MB | Code embeddings for semantic search across projects         |

---

## 4. Rust Crates (Compiled into the AXAR Binary)

### TUI / Interface

| #   | Crate               | Version | Role                                                                 |
| --- | ------------------- | ------- | -------------------------------------------------------------------- |
| 11  | **ratatui**         | 0.26    | TUI framework — layout, widgets, 60fps rendering, Braille charts     |
| 12  | **crossterm**       | 0.27    | Cross-platform terminal handling — color, cursor, keyboard, raw mode |
| 13  | **tui-textarea**    | 0.4     | Multi-line text input for search and chat                            |
| 14  | **tui-tree-widget** | 0.18    | Tree navigation for project hierarchy                                |

### Parallelism & Concurrency

| #   | Crate         | Version | Role                                                                       |
| --- | ------------- | ------- | -------------------------------------------------------------------------- |
| 15  | **rayon**     | 1.8     | Work-stealing parallel iterator — `.par_iter()` across all CPU cores       |
| 16  | **tokio**     | 1.35    | Async runtime for I/O concurrency — 31+ concurrent network requests        |
| 17  | **crossbeam** | 0.8     | Lock-free concurrent data structures — channels, task queues, atomic state |

### Filesystem & System

| #   | Crate       | Version | Role                                                                 |
| --- | ----------- | ------- | -------------------------------------------------------------------- |
| 18  | **walkdir** | 2.4     | Recursive filesystem traversal (used alongside Zig layer)            |
| 19  | **notify**  | 6.1     | Filesystem event watching via OS-native APIs for daemon              |
| 20  | **sysinfo** | 0.30    | System info — CPU, RAM, processes, cross-platform                    |
| 21  | **memmap2** | 0.9     | Memory-mapped files — zero-copy data sharing between Rust and Python |

### Code Analysis

| #   | Crate                      | Version | Role                           |
| --- | -------------------------- | ------- | ------------------------------ |
| 22  | **tree-sitter** (Rust)     | 0.22    | Rust-side AST parsing bindings |
| 23  | **tree-sitter-javascript** | 0.21    | JavaScript grammar             |
| 24  | **tree-sitter-typescript** | 0.21    | TypeScript grammar             |
| 25  | **tree-sitter-python**     | 0.21    | Python grammar                 |
| 26  | **tree-sitter-rust**       | 0.21    | Rust grammar                   |
| 27  | **tree-sitter-go**         | 0.21    | Go grammar                     |
| 28  | **tree-sitter-java**       | 0.21    | Java grammar                   |
| 29  | **tree-sitter-cpp**        | 0.22    | C/C++ grammar                  |
| 30  | **tree-sitter-ruby**       | 0.21    | Ruby grammar                   |
| 31  | **tree-sitter-php**        | 0.21    | PHP grammar                    |
| 32  | **tree-sitter-c**          | 0.21    | C grammar                      |

### Database

| #   | Crate                  | Version        | Role                                   |
| --- | ---------------------- | -------------- | -------------------------------------- |
| 33  | **rusqlite**           | 0.31 (bundled) | SQLite bindings — database + IPC layer |
| 34  | **rusqlite_migration** | 1.3            | Schema migration management            |

### IPC & Serialization

| #   | Crate          | Version | Role                                                      |
| --- | -------------- | ------- | --------------------------------------------------------- |
| 35  | **rmp-serde**  | 1.1     | MessagePack serialization for Rust ↔ Python real-time IPC |
| 36  | **serde**      | 1.0     | Serialization framework (foundation for all formats)      |
| 37  | **serde_yaml** | 0.9     | YAML config file parsing                                  |
| 38  | **serde_json** | 1.0     | JSON manifest and export parsing                          |
| 39  | **toml**       | 0.8     | TOML parsing for Cargo.toml project analysis              |

### Plugin Runtime

| #   | Crate    | Version                | Role                                               |
| --- | -------- | ---------------------- | -------------------------------------------------- |
| 40  | **mlua** | 0.9 (lua54 + vendored) | Lua 5.4 runtime embedded in Rust for plugin system |

### CLI & UX

| #   | Crate         | Version      | Role                                                      |
| --- | ------------- | ------------ | --------------------------------------------------------- |
| 41  | **clap**      | 4.4 (derive) | Command-line argument parsing — all subcommands and flags |
| 42  | **indicatif** | 0.17         | Progress bars for backup operations                       |
| 43  | **dirs**      | 5.0          | Cross-platform directory paths (home, config, cache)      |
| 44  | **which**     | 6.0          | Find executables in PATH for runtime detection            |

### Error Handling & Logging

| #   | Crate                  | Version | Role                                           |
| --- | ---------------------- | ------- | ---------------------------------------------- |
| 45  | **anyhow**             | 1.0     | Flexible error handling with readable messages |
| 46  | **tracing**            | 0.1     | Structured logging                             |
| 47  | **tracing-subscriber** | 0.3     | Log output formatting and file writing         |

---

## 5. Python Libraries (Bundled via PyInstaller — Users Need Nothing Installed)

### AI Inference

| #   | Library              | Version       | Role                                                                        |
| --- | -------------------- | ------------- | --------------------------------------------------------------------------- |
| 48  | **llama-cpp-python** | 0.2.56        | Local LLM inference via llama.cpp — runs DeepSeek Coder GGUF models offline |
| 49  | **transformers**     | (HuggingFace) | Model hub access and transformer architecture                               |

### Embeddings & Search

| #   | Library                   | Version | Role                                                            |
| --- | ------------------------- | ------- | --------------------------------------------------------------- |
| 50  | **sentence-transformers** | 2.7.0   | Code embeddings — semantic similarity across projects           |
| 51  | **faiss-cpu**             | 1.8.0   | Billion-scale vector similarity search for semantic code search |

### ML & Analytics

| #   | Library          | Version   | Role                                                            |
| --- | ---------------- | --------- | --------------------------------------------------------------- |
| 52  | **scikit-learn** | 1.4.0     | Pattern detection, behavioral clustering, anomaly detection     |
| 53  | **numpy**        | 1.26.0    | Numerical computing — timeline processing, statistical analysis |
| 54  | **torch**        | (PyTorch) | Neural network operations underlying all ML models              |

### IPC & Communication

| #   | Library     | Version  | Role                                                          |
| --- | ----------- | -------- | ------------------------------------------------------------- |
| 55  | **msgpack** | 1.0.8    | MessagePack deserialization matching Rust's rmp-serde         |
| 56  | **asyncio** | built-in | Concurrent Unix socket server handling multiple Rust requests |

### Code Analysis & Language Detection

| #   | Library                  | Version | Role                                               |
| --- | ------------------------ | ------- | -------------------------------------------------- |
| 57  | **tree-sitter** (Python) | 0.21.3  | Python-side AST analysis                           |
| 58  | **pygments**             | 2.17.0  | Fallback language detection for unusual file types |

### Distribution

| #   | Library         | Version | Role                                                               |
| --- | --------------- | ------- | ------------------------------------------------------------------ |
| 59  | **PyInstaller** | 6.4.0   | Bundles Python brain into standalone binary — users need no Python |

---

## 6. Go Standard Library & Packages (Backend API)

| #   | Package               | Role                                    |
| --- | --------------------- | --------------------------------------- |
| 60  | **net/http**          | HTTP server for telemetry and stats API |
| 61  | **encoding/json**     | JSON response handling                  |
| 62  | **database/sql**      | SQL interface                           |
| 63  | **log/slog**          | Structured logging (Go 1.21+)           |
| 64  | **github.com/lib/pq** | PostgreSQL driver for Supabase          |

---

## 7. Data Formats

| #   | Format             | Role                                                                   |
| --- | ------------------ | ---------------------------------------------------------------------- |
| 65  | **SQLite** (`.db`) | Local database — all AXAR state, IPC, analytics                        |
| 66  | **YAML** (`.yml`)  | Global config (`~/.axar/config.yml`) and per-project (`.axar.yml`)     |
| 67  | **TOML** (`.toml`) | Cargo.toml analysis for Rust project detection                         |
| 68  | **JSON**           | Backup manifests, exports, `--json` flag output, version API responses |
| 69  | **MessagePack**    | Binary IPC protocol between Rust core and Python brain                 |
| 70  | **GGUF**           | Quantized LLM model format for DeepSeek Coder and nomic-embed          |

---

## 8. Infrastructure & Cloud Services (no need for now, only for last stage if i approve because i want to make changes in this)

| #   | Service                   | Role                                                  |
| --- | ------------------------- | ----------------------------------------------------- |
| 71  | **Supabase (PostgreSQL)** | Backend database for anonymous telemetry — free tier  |
| 72  | **Cloudflare**            | DNS for axar.dev + CDN protecting the VPS — free tier |
| 73  | **DigitalOcean VPS**      | Hosts the Go API binary — $4/month                    |
| 74  | **npm Registry**          | Package publishing for `npx`-style access (optional)  |

---

## 9. Distribution Methods (How Users Install AXAR)

| #   | Method             | Platform         | Command                             |
| --- | ------------------ | ---------------- | ----------------------------------- |
| 75  | **curl installer** | All platforms    | `curl -fsSL axar.dev/install \| sh` |
| 76  | **Homebrew**       | macOS + Linux    | `brew install axar`                 |
| 77  | **Cargo**          | Any OS with Rust | `cargo install axar`                |
| 78  | **apt**            | Debian / Ubuntu  | `apt install axar`                  |
| 79  | **dnf**            | Fedora / RHEL    | `dnf install axar`                  |
| 80  | **Scoop**          | Windows          | `scoop install axar`                |
| 81  | **winget**         | Windows          | `winget install axar`               |
| 82  | **Nix**            | NixOS + any      | `nix run nixpkgs#axar`              |

---

## 10. OS-Level APIs Used Directly (via Zig)

| #   | API                       | OS          | Used For                                                      |
| --- | ------------------------- | ----------- | ------------------------------------------------------------- |
| 83  | **getdents64**            | Linux       | High-throughput directory enumeration (18,000 files/sec)      |
| 84  | **getdirentries64**       | macOS       | Same — macOS equivalent of getdents64                         |
| 85  | **NtQueryDirectoryFile**  | Windows     | Native NT API — faster than Win32 FindFirstFile               |
| 86  | **inotify**               | Linux       | Filesystem change events for daemon                           |
| 87  | **FSEvents**              | macOS       | Filesystem change events for daemon                           |
| 88  | **ReadDirectoryChangesW** | Windows     | Filesystem change events for daemon                           |
| 89  | **TIOCGWINSZ** (ioctl)    | Linux/macOS | Get terminal pixel dimensions for Braille rendering precision |

---

## 11. Build & Development Tools

| #   | Tool               | Role                                                                 |
| --- | ------------------ | -------------------------------------------------------------------- |
| 90  | **Makefile**       | Top-level build orchestration — coordinates Rust + Python + Zig + Go |
| 91  | **Cargo**          | Rust package manager and build system                                |
| 92  | **uv**             | Fast Python package manager (replaces pip + venv)                    |
| 93  | **cargo-zigbuild** | Enables Zig as the C compiler for Rust cross-compilation             |
| 94  | **cross**          | Docker-based Rust cross-compilation (fallback)                       |
| 95  | **cargo-watch**    | Auto-rebuild Rust on file changes during development                 |
| 96  | **cargo-audit**    | Security audit of Rust dependencies                                  |
| 97  | **pytest**         | Python test runner for the brain module                              |

---

## 12. Terminal / Visual Technologies

| #   | Technology                               | Role                                                             |
| --- | ---------------------------------------- | ---------------------------------------------------------------- |
| 98  | **ANSI escape codes**                    | True-color (24-bit) text rendering, cursor control               |
| 99  | **Braille Unicode** (U+2800–U+28FF)      | Sub-character precision charts — 2×4 dot grid per cell           |
| 100 | **Sixel graphics protocol**              | Pixel images embedded in terminal output (WezTerm, xterm)        |
| 101 | **Kitty graphics protocol**              | PNG/JPEG images at arbitrary terminal positions (Kitty, Ghostty) |
| 102 | **Half/quarter-block Unicode** (▀▄▘▝▖▗)  | Sub-character visual resolution for UI elements                  |
| 103 | **HSL color interpolation**              | Perceptually uniform gradient rendering across character cells   |
| 104 | **Bitmap font engine** (Zig, 6×12 pixel) | PNG export of developer card at 2× Retina resolution             |

---

## 13. Export Formats (Developer Card & Reports)

| #   | Format                         | Role                                                                          |
| --- | ------------------------------ | ----------------------------------------------------------------------------- |
| 105 | **PNG** (1200×630)             | Developer card image for social media / GitHub README                         |
| 106 | **SVG**                        | Scalable vector developer card for print and large displays                   |
| 107 | **ANSI** (`.ans`)              | Raw terminal escape codes — `cat card.ans` renders in any true-color terminal |
| 108 | **Markdown**                   | GitHub README embed with base64 inline PNG                                    |
| 109 | **QR code** (Braille-rendered) | Inline axar.dev link in developer card signature row                          |

---

## 14. Target Platforms (Build Targets)

| #   | Target                                      | Architecture                   |
| --- | ------------------------------------------- | ------------------------------ |
| 110 | **macOS** (Sonoma 12+)                      | ARM64 (Apple Silicon M1/M2/M3) |
| 111 | **macOS** (Monterey 12+)                    | x86_64 (Intel Mac)             |
| 112 | **Linux** (Ubuntu 20.04+, Fedora 35+, Arch) | x86_64                         |
| 113 | **Linux** (Raspberry Pi, cloud ARM servers) | ARM64                          |
| 114 | **Windows** (10+, Windows Terminal)         | x86_64                         |

---

## 15. Shell Support (for Shell History Parsing + Tab Completion)

| #   | Shell    | History File                       | Tab Completion         |
| --- | -------- | ---------------------------------- | ---------------------- |
| 115 | **zsh**  | `~/.zsh_history` (with timestamps) | `axar completion zsh`  |
| 116 | **bash** | `~/.bash_history`                  | `axar completion bash` |
| 117 | **fish** | `~/.local/share/fish/fish_history` | `axar completion fish` |

---

## 16. Technologies Considered and Explicitly Rejected

These were fully analyzed and rejected for specific technical reasons:

| Technology               | Considered For                             | Rejected Because                                                                                |
| ------------------------ | ------------------------------------------ | ----------------------------------------------------------------------------------------------- |
| **Node.js / TypeScript** | Orchestration, TUI (Ink), npx distribution | JSON/stdout IPC too slow for 200K files, Ink can't match ratatui visually, 40MB RAM baseline    |
| **C / C++**              | Maximum performance, OS API access         | Rust achieves same performance with memory safety; C/C++ threading bugs silent and catastrophic |
| **C#**                   | Windows-native performance                 | Requires .NET runtime (breaks zero-install), worse Linux/macOS story                            |
| **Ruby**                 | Scripting layer                            | Slow startup, runtime dependency, no advantage over Python or Lua                               |
| **WebAssembly (WASM)**   | Cross-compilation alternative              | 20-30% performance hit; kept as Phase 1 fallback option if needed                               |
| **JSON over stdout**     | Rust ↔ Python IPC                          | 400,000 allocations for 200K files — measurably slow                                            |
| **Turbo / nx**           | Monorepo build system                      | Makefile sufficient; no JS dependency just to coordinate builds                                 |

---

## The Architecture in One View

```
┌─────────────────────────────────────────────────────────────────────┐
│                       USER TYPES: axar                              │
└─────────────────────────────────────────────────────────────────────┘
                               ↓
┌─────────────────────────────────────────────────────────────────────┐
│                    RUST BINARY  (main process)                      │
│                                                                     │
│  ratatui TUI  ·  clap CLI  ·  tokio async  ·  rayon parallel       │
│  crossbeam channels  ·  rusqlite  ·  rmp-serde  ·  mlua plugins    │
│  serde  ·  notify daemon  ·  memmap2  ·  tracing                   │
│                                                                     │
│              calls into ↓ via C ABI                                 │
├─────────────────────────────────────────────────────────────────────┤
│                    ZIG STATIC LIBRARY                               │
│                                                                     │
│  getdents64/FSEvents/NtQuery  ·  arena allocator                    │
│  @cImport(libgit2)  ·  @cImport(tree-sitter)                       │
│  comptime task DAG  ·  bitmap font engine  ·  zig cc cross-compile  │
│                                                                     │
└──────────────────┬──────────────────────────────────────────────────┘
                   │ Unix socket + MessagePack
                   ↓
┌─────────────────────────────────────────────────────────────────────┐
│                    PYTHON BRAIN  (subprocess)                       │
│                                                                     │
│  llama-cpp-python (DeepSeek 6.7B)  ·  sentence-transformers        │
│  faiss-cpu  ·  scikit-learn  ·  numpy  ·  torch                    │
│  asyncio socket server  ·  msgpack  ·  PyInstaller bundled          │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
                   ↑ HTTP + JSON (anonymous telemetry only)
┌─────────────────────────────────────────────────────────────────────┐
│                    GO API SERVER  (remote VPS)                      │
│                                                                     │
│  net/http  ·  lib/pq  →  Supabase PostgreSQL                       │
│  Cloudflare CDN  ·  DigitalOcean VPS                               │
│                                                                     │
└─────────────────────────────────────────────────────────────────────┘
```

---

## The Language Justification — One Line Each

| Language   | One Line                                                                 |
| ---------- | ------------------------------------------------------------------------ |
| **Rust**   | Fearless concurrency, zero GC pauses, ratatui, the whole ecosystem       |
| **Zig**    | Direct syscalls + @cImport + comptime + cross-compilation without Docker |
| **Python** | The ML ecosystem lives here and nowhere else                             |
| **Go**     | Single deployable binary for a simple HTTP server — no better option     |
| **Lua**    | Sandboxed plugins in 280KB — what Neovim, Redis, and Nginx chose         |
| **SQL**    | Data aggregation + zero-serialization IPC between Rust and Python        |

---

_Document Version: 1.0 — Compiled from all AXAR project documents_
_Author: Aksharbhai Miyani_
_Project: AXAR — the character of your code. the character of you._
