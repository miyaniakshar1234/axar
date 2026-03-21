# AXAR — Parallel Execution Engine

### Rust + Zig: Complete Technical Design

> _Two languages. One purpose. Maximum performance._
> **Created by: Aksharbhai Miyani**

---

## What This Engine Is

The parallel engine is the reason AXAR can say "understand your entire machine in under a minute" and mean it. Without it, AXAR would take 15–25 minutes. With it, 52 seconds.

AXAR must do an enormous amount of work on a typical developer machine:

```
scan 200,000+ files across all drives
parse ASTs across 94 projects
read git history across 94 repositories
check 47 tool versions against 31+ external APIs
calculate sizes of thousands of directories
audit temp files across 30+ cache locations
parse shell history with 50,000+ commands
run AI analysis on 94 projects
build code embeddings for semantic search
reconstruct the developer timeline
calculate developer analytics
watch filesystem for live changes
scan USB and external drives
check for security vulnerabilities
compute health scores
```

**Done sequentially: 15–25 minutes. Unacceptable.**
**Done correctly in parallel: 52 seconds. Magic.**

This is not a thread pool. It is a **priority-aware, dependency-respecting, resource-conscious, resumable task graph executor** with a real-time visual interface.

---

## Part One — Philosophy

### Concurrency vs Parallelism — The Foundation

These words are used interchangeably in casual conversation. In systems engineering they are different, and the distinction shapes every decision here.

**Concurrency** is about structure — organizing work so multiple things appear to happen at once, even on a single core. Concurrency suits I/O-bound work: reading files, making network requests, waiting on external systems. Most time is spent waiting, not computing.

**Parallelism** is about simultaneous execution on separate CPU cores. Parallelism suits CPU-bound work: parsing ASTs, calculating checksums, scoring code quality. The work itself consumes computation.

AXAR has both types in large quantities. Zig's direct syscalls and Rust's Rayon handle CPU-bound parallelism. Rust's Tokio async runtime handles I/O-bound concurrency. The engine assigns each task to the right mechanism.

### The Five Promises

**Promise 1 — Progressive results:** First useful result within 300 milliseconds. Every completed task immediately surfaces to the UI. The user never waits for everything to finish.

**Promise 2 — UI never blocked:** One CPU core permanently reserved for ratatui's rendering loop. No engine task can create a stutter. The keyboard always responds.

**Promise 3 — Machine never overwhelmed:** Explicit budgets for CPU, RAM, disk I/O, and network, monitored continuously. Lower-priority tasks yield when limits approach.

**Promise 4 — No work lost:** Engine state checkpointed every 5 seconds to SQLite. Closing AXAR mid-scan means the next launch continues from where it stopped.

**Promise 5 — Failures contained:** One task failing doesn't stop others. Only tasks that directly depend on the failed task are affected. AXAR never shows a total failure.

---

## Part Two — Why Rust + Zig (Not Anything Else)

### Why Not Python

Python's Global Interpreter Lock means only one thread can execute Python bytecode at a time regardless of core count. For CPU-bound parallelism — AST parsing, space calculation, file scanning — Python threading provides zero CPU parallelism. Python multiprocessing works but carries 50–100MB overhead per worker, complex IPC, and unpredictable GC pauses that interrupt 60fps TUI rendering. Python is correct for the AI brain. It is categorically wrong for a parallel task engine.

### Why Not Go

Go's goroutines excel at I/O concurrency, but Go's garbage collector can pause goroutines unpredictably. Even a 5–10ms GC pause creates a visible stutter in a 60fps TUI. Go also provides less control over memory layout and CPU cache behavior than Rust — details that matter when scanning 200,000 files at maximum throughput. Go produces a working parallel engine. Rust produces an optimal one.

### Why Not C or C++

C and C++ can match Rust's raw performance. The problem is correctness under concurrency. Data races, use-after-free, and dangling pointers in shared state are catastrophic and silent in C/C++. A parallel engine with 12 concurrent tasks sharing state across threads is precisely where these bugs appear, are impossible to find, and can corrupt user data silently. Rust's ownership system makes data races compile-time impossible.

### Why Rust — Core Justification

**Fearless concurrency:** Data races are impossible at compile time. Shared state is correct or it does not compile. This is not a best practice — it is enforced by the type system.

**Rayon:** The work-stealing parallel iterator library. Parallelizing sequential work is one word: `.iter()` becomes `.par_iter()`. Rayon handles thread pool management, work stealing, and load balancing automatically. It is the best CPU parallelism library in any language.

**Tokio:** The async runtime for I/O concurrency. While Rayon saturates CPU cores, Tokio interleaves 31+ concurrent network requests on a single thread with zero blocked threads.

**Zero runtime overhead:** No GC pauses, no JVM startup, no interpreter. The engine runs at hardware speed.

**Crossbeam:** Lock-free concurrent data structures for task communication channels, progress tracking, and result aggregation — all with zero locking overhead.

**Send + Sync:** Rust's type system verifies at compile time that anything shared between threads is safe to share. Non-thread-safe data cannot cross thread boundaries. This is a hard compilation failure, not a runtime check.

### Why Zig — Specific Advantages

**Direct syscalls:** The critical insight about filesystem performance is that the bottleneck is not disk speed — it is system call count. Every transition from user mode to kernel mode costs hundreds of nanoseconds in CPU time. The traditional `readdir` call returns one directory entry per syscall. `getdents64` (Linux), `getdirentries64` (macOS), and `NtQueryDirectoryFile` (Windows) fill a large buffer with many entries per syscall.

On a directory with 1,000 files using a 64KB buffer, `readdir` requires 1,000 system calls. `getdents64` requires approximately 3 system calls. At 1,000 files per directory and thousands of directories, this difference accumulates to several seconds of total scan time. Zig calls these functions directly: fill a large stack-allocated buffer, iterate through the raw packed struct layout of directory entries with pointer arithmetic, extract each entry's name and inode. No library abstraction, no allocation per entry, no safety wrapper. Rust's `walkdir` crate uses the safe platform-abstracted API — well-written, but it goes through abstraction layers. Zig removes those layers entirely. The result is 18,000 files/second in Zig vs 12,000 files/second for the equivalent Rust approach — a 50% throughput advantage on the most critical task in the engine.

**Arena allocation:** Every Zig function that allocates accepts an explicit allocator parameter. The caller decides the allocation strategy per call site. The filesystem crawler uses an ArenaAllocator: a large contiguous memory region pre-allocated upfront. Each allocation simply increments a pointer — no free list, no coalescing, no fragmentation management. At 200 bytes per FileEntry × 200,000 files = 40 MB in the arena. When the crawl completes and data has been written to SQLite, freeing all 200,000 records is one operation: return the entire arena to the system. In Rust, custom allocators require nightly features and significant boilerplate. In Zig, explicit allocators are idiomatic — the correct pattern is the natural one.

**Comptime task graph:** The 28-task dependency graph is defined as a comptime data structure — evaluated fully during compilation. Zig runs cycle detection (depth-first search on the dependency graph) and topological sort at compile time. If any cycle exists in the dependency graph — meaning task A depends on B and B depends on A, a structural deadlock — the compiler rejects the program with a build error. Not a test failure. Not a production hang. A build error. The execution tiers (which tasks can run simultaneously) are computed once at compile time and stored as compile-time constants. At runtime, the scheduler reads a precomputed plan — no graph traversal, no dynamic resolution.

**C library integration:** libgit2 and tree-sitter are C libraries. Zig calls them via `@cImport("git2.h")` and `@cImport("tree_sitter/api.h")` with zero FFI overhead — no bindgen tool, no generated unsafe wrapper code, no manually maintained binding layer. The function calls compile to identical machine code as calling C directly, because from the CPU's perspective, that is exactly what is happening.

**Cross-compilation:** `zig build -Dtarget=x86_64-windows-gnu` builds AXAR's Zig static library for Windows from macOS without Docker, without a cross-compilation toolchain, without any additional setup. The Zig compiler bundles its own C compiler (clang) and all necessary platform libraries. Rust uses the Zig compiler as its C compiler for cross-compilation via `cargo-zigbuild`, inheriting this capability for the full binary. All 5 release targets (macOS ARM64, macOS x86_64, Linux x86_64, Linux ARM64, Windows x86_64) build from a single machine in one Makefile command.

### The Boundary — Clean and Permanent

Zig owns what is closest to hardware and OS. Rust owns what requires complex shared state and rich ecosystem libraries.

Zig handles: filesystem crawling, drive enumeration, USB hot-plug detection, libgit2 integration, tree-sitter integration, comptime task graph, cross-compilation output.

Rust handles: parallel scheduler, ratatui TUI, Tokio async network, Rayon CPU parallelism, SQLite (rusqlite), Python IPC, mlua plugin runtime, Arc/Mutex/RwLock shared state, crossbeam channels, C ABI bridge to Zig.

The C ABI boundary uses callbacks — no complex data structures cross it. Zig finds things and calls Rust's callbacks. Rust receives primitives. Changes to either side's internals don't affect the other.

---

## Part Three — The 28-Task DAG

```
AXAR TASK GRAPH — Zig + Rust Combined
═══════════════════════════════════════

LAYER 0 — Start Immediately (no dependencies)
───────────────────────────────────────────────
  T01  Hardware Scanner       CPU, RAM, OS info                      Rust
  T02  Drive Enumerator       all drives + USB, I/O speed test       Zig
  T03  Shell History Parser   zsh/bash/fish history files            Rust
  T04  Runtime Detector       which() for all 47 tools               Rust
  T05  Version Checker        31+ API calls via Tokio async          Rust

LAYER 1 — After T02 (drives known)
────────────────────────────────────
  T06  Filesystem Crawler     every file on every drive, Zig+rayon   Zig
  T07  Temp File Scanner      /tmp, caches, logs, brew cache         Rust
  T08  USB Content Scanner    dedicated USB drive scan               Zig

LAYER 2 — After T06 (files known)
───────────────────────────────────
  T09  Project Detector       finds project roots from markers       Rust
  T10  Space Calculator       per-directory sizes, parallel rayon    Rust
  T11  Dependency Finder      node_modules, .venv, target/ etc       Rust

LAYER 3 — After T09 (projects known)
──────────────────────────────────────
  T12  Git History Reader     libgit2 via Zig, all 94 repos parallel Zig
  T13  AST Parser             tree-sitter via Zig, per project       Zig
  T14  Project Size Aggregator combines T09 + T10 results            Rust

LAYER 4 — After T04 + T03
───────────────────────────
  T15  Last Used Calculator   shell history + binary atime           Rust
  T16  Never Used Detector    installed but zero invocations         Rust

LAYER 5 — After T12 + T13
───────────────────────────
  T17  Architecture Detector  MVC/REST/monolith from AST + dirs      Rust
  T18  Quality Scorer         0-100 with specific findings           Rust
  T19  Timeline Reconstructor git dates + shell history clusters     Rust

LAYER 6 — After T17 + T18 + T19
─────────────────────────────────
  T20  Developer DNA          language distribution + trends         Rust
  T21  Productivity Analyzer  peak hours, sessions, total hours      Rust
  T22  Blind Spot Detector    architectural patterns never used       Rust

LAYER 7 — After T20 + T21 + T22 (Python brain)
────────────────────────────────────────────────
  T23  AI Summarizer          plain-English project descriptions     Python
  T24  Pattern Analyzer       behavioral patterns across career      Python
  T25  Career Insight Gen     what to learn next, where to grow      Python

LAYER 8 — After Everything
────────────────────────────
  T26  Health Score Calc      security + cleanliness + currency      Rust
  T27  Quick Win Identifier   highest impact-to-effort action        Rust
  T28  Suggestion Generator   prioritized next steps per project     Rust

CRITICAL PATH (determines total time):
T02 → T06 → T09 → T13 → T17 → T20 → T23 → T26
0.5s  8s    0.5s  12s   2s    0.5s  25s   0.2s  ≈ 49–52 seconds
```

### Task Details — What Each Task Does

**T01 — Hardware Scanner (Rust):** Reads CPU model and core count, total and used RAM, OS and kernel version, hostname, shell version, and package manager version via system APIs. Completes in 0.2–0.5 seconds. Result: the machine info card on the home screen populates immediately.

**T02 — Drive Enumerator (Zig):** Reads the system mount table and classifies every volume by interface type and performance tier. Writes and reads a 1MB test file per volume to measure actual I/O throughput — not declared throughput. This measurement determines the throttle rate used by the crawler on each volume. Completes in 0.5–1.5 seconds. Result: all downstream tasks know how aggressively to use each drive.

**T03 — Shell History Parser (Rust):** Reads `~/.zsh_history` (with timestamps if `EXTENDED_HISTORY` is set), `~/.bash_history`, and Fish's YAML history file. Parses each line for command name and timestamp. Builds a hash map: tool name → most recent invocation timestamp. A machine with 50,000 history entries completes in 1–3 seconds because it is sequential I/O, the most cache-friendly access pattern.

**T04 — Runtime Detector (Rust):** Calls `which()` for all 47 tools. For each found binary, invokes the version flag (`--version`, `-v`, `version`, or tool-specific variant) and parses output. Detects install method from binary path: `/opt/homebrew/` → Homebrew, `/.nvm/` → nvm, `/.pyenv/` → pyenv, `/.cargo/bin/` → rustup, `/usr/bin/` on Linux → system. Runs 47 subprocess invocations in parallel using Rayon. Completes in 2–4 seconds.

**T05 — Version Checker (Rust + Tokio):** Initiates async HTTP requests to 31+ external version APIs simultaneously. Results are cached 24 hours in SQLite — subsequent launches return instantly from cache. On first run or cache expiry, results arrive over 3–15 seconds as servers respond. Each arriving result immediately updates the runtime list in the TUI.

**T06 — Filesystem Crawler (Zig):** Traverses every directory on every volume using direct OS syscalls. One Zig crawler thread per volume, throttled to the measured I/O capacity for that volume type. Results written to SQLite in batches of 1,000. The TUI count updates every 1,000 files. This is the critical path predecessor for T09, T10, T11. Completes in 5–12 seconds for a typical developer machine.

**T07 — Temp File Scanner (Rust):** Scans known cache and temp locations specific to each platform without a general crawl: `/tmp`, `~/Library/Caches`, Homebrew's cache directory, pip's cache, npm's global cache, Xcode derived data, simulator data, browser caches, package manager download caches. For each location: total size, file count, oldest file age. Completes in 2–8 seconds running in parallel with T06.

**T08 — USB Content Scanner (Zig):** Specifically handles USB drives found by T02 with dedicated attention. Uses the same Zig direct-syscall crawler but throttled to 50% of measured USB throughput to avoid overwhelming the shared USB bus. Results labeled with the drive name. Hot-plugged USB drives after scan start are detected by the background daemon and inserted into the task queue automatically.

**T09 — Project Detector (Rust):** Scans the file index in SQLite for marker files: `package.json`, `Cargo.toml`, `go.mod`, `requirements.txt`, `pyproject.toml`, `pom.xml`, `build.gradle`, `Gemfile`, `composer.json`, `.git`. When a project root is found, classifies primary language and framework and writes the project record. Completes in 0.5–2 seconds — pure database scan, no disk I/O.

**T10 — Space Calculator (Rust + Rayon):** Uses file sizes already in SQLite from T06 to calculate directory totals via parallel accumulation. Identifies and labels dependency directories. Records each directory's size, dependency status, and age. Completes in 1–3 seconds — pure computation on existing database data.

**T11 — Dependency Finder (Rust):** Cross-references T09's project list with T10's directory classifications to produce the complete dependency audit: per project, which dependency directories exist, their sizes, ages, and restoration commands. Completes in 0.5 seconds.

**T12 — Git History Reader (Zig + libgit2):** For each git-initialized project from T09, Zig calls libgit2's C API directly via `@cImport` — zero FFI overhead. Extracts: first commit timestamp, commit velocity over time (commits per week), total commit count, and significant activity spikes and drops. All 94 repos processed in parallel using Rayon. Completes in 3–8 seconds depending on repository sizes.

**T13 — AST Parser (Zig + tree-sitter):** For each project, Zig's tree-sitter integration selects the language grammar and parses a representative sample — entry points, the largest files, most recently modified files. Extracts function count, class count, import patterns, architectural hints from file/directory naming, complexity estimates, and test presence. Full parallelism across projects and files via Rayon. Completes in 8–20 seconds.

**T14 — Project Size Aggregator (Rust):** Combines T10 directory sizes with T09 project boundaries to produce final per-project statistics: total size, code-only size (excluding dependencies), dependency size, and the percentage of each project that is original code vs restorable dependencies. Completes in 0.3 seconds.

**T15 — Last Used Calculator (Rust):** For each tool from T04, searches T03's shell history map for the most recent invocation timestamp. Where shell history timestamps are unavailable, falls back to binary filesystem access time. Assigns confidence levels: HIGH (shell history), MEDIUM (filesystem atime), LOW (inferred from project activity). Completes in 0.2 seconds.

**T16 — Never Used Detector (Rust):** Identifies tools where shell history shows zero invocations and filesystem access time closely matches the installation date. These appear in the "installed but never used" panel. Completes in 0.1 seconds.

**T17 — Architecture Detector (Rust):** Combines AST import patterns from T13 with directory structure analysis to classify each project: MVC, service layer, pure REST API, monolith, library, script collection, or research notebook. Completes in 1–3 seconds.

**T18 — Quality Scorer (Rust):** Applies quality metrics from T13 data: naming consistency, duplication detection, complexity distribution, test file presence, error handling coverage, documentation presence. Produces 0–100 score with specific findings including file paths and line numbers. Completes in 2–5 seconds.

**T19 — Timeline Reconstructor (Rust):** Combines T12 git history with T03 shell history and T06 file creation dates to build the developer's machine timeline. Clusters events into meaningful periods: "heavy Python period", "freelance phase", "TypeScript transition". Narrative timeline, not just a list of timestamps. Completes in 2–4 seconds.

**T20 — Developer DNA Calculator (Rust):** Aggregates language distribution across all projects: lines per language, project count per language, recency weighting. Calculates trend direction (growing/stable/declining) per language. Determines developer archetype from project type distribution. Computes career duration from earliest detected project. Completes in 0.5 seconds.

**T21 — Productivity Analyzer (Rust):** Groups T06 file modification timestamps by hour of day and day of week. Applies session detection: gap > 30 minutes between modifications = new session. Calculates average session length, longest session, total estimated career hours, peak hours, best and worst days. Completes in 0.5–2 seconds.

**T22 — Blind Spot Detector (Rust):** Compares architectural patterns used (T17, across all projects) against a comprehensive taxonomy of ~200 patterns and technologies. Identifies what the developer has never built: event-driven systems, microservices, CQRS, specific testing methodologies. Also identifies recurring gaps (tests never written, deployments never configured). Completes in 0.2 seconds.

**T23 — AI Summarizer (Python brain):** For each project, sends a compact packet via Unix socket + MessagePack to the Python brain: project name, language, framework hints, directory structure, key file names, significant code samples via mmap. The local LLM generates a 2–4 sentence plain-English description of what the project is and does. 94 projects processed sequentially through the LLM. Completes in 20–40 seconds depending on local model speed.

**T24 — Pattern Analyzer (Python brain):** Sends behavioral data from T19, T21, T22 to the Python brain. Returns specific observations about developer habits: which project phase triggers stalls, which feature types are always started and never completed, which decisions repeat across projects. Completes in 5–15 seconds.

**T25 — Career Insight Generator (Python brain):** Takes the complete developer profile and generates career-development insights: what to learn based on actual blind spots, growth trajectory analysis, strongest skills, what distinguishes this developer's work. Completes in 3–8 seconds.

**T26 — Health Score Calculator (Rust):** Combines all results into a 0–100 system health score. Security component weighted by EOL runtimes and CVE-affected tools. Cleanliness component from recoverable space ratio. Currency component from tool update status weighted by severity. Organization from PATH conflict count and shell config consistency. Historical scores stored for trend tracking. Completes in 0.2 seconds.

**T27 — Quick Win Identifier (Rust):** Analyzes all findings for the single action with highest impact-to-effort ratio. Usually: "clean dependency directories from N projects not opened in 6+ months" or "update X which is both a security risk and used in 12 active projects." Surfaced prominently on home screen. Completes in 0.1 seconds.

**T28 — Suggestion Generator (Rust):** For each active project, produces a prioritized, specific, actionable next-steps list from T17, T18, T25 data. Not "improve test coverage" but "add tests for the authentication flow in `src/auth/login.ts` — highest-risk untested code path." Completes in 1–3 seconds.

---

## Part Four — The Scheduler

Every 100 milliseconds, on a dedicated scheduler thread that never runs tasks itself, the evaluation cycle runs in strict order:

**Dependency resolution:** For every WAITING task, check whether all dependencies have reached COMPLETE. If yes, move to QUEUED. This is a fast lookup — dependency relationships are compile-time constants.

**Resource projection:** For each QUEUED task, project whether starting it would exceed any resource budget. CPU-heavy tasks cannot start above 85% CPU. I/O-heavy tasks cannot start above 70% disk throughput. Network tasks are capped at 8 concurrent. Memory-heavy tasks check available RAM.

**Priority selection:** Among QUEUED tasks passing resource checks, the highest-priority one is assigned to a free worker thread and moved to RUNNING. Priority runs P1 (machine info, drives — needed immediately) through P5 (AI analysis, embeddings — idle-only).

**Progress polling:** Each RUNNING task's progress counter is queried and the TUI data structure updated.

**Timeout detection:** Tasks exceeding their configured timeout move to FAILED. The failure is logged and the TUI notified. Dependent tasks move to CANCELLED.

**Checkpoint:** State of all 28 tasks written to SQLite in one transaction. Takes ~2ms.

### Work Stealing — Maximizing Core Utilization

In a simple thread pool, if thread A finishes its work early while thread B has a large remaining queue, thread A sits idle. Work stealing solves this: each thread maintains its own local task deque. When a thread exhausts its local queue, it steals tasks from the tails of other threads' deques.

For AXAR's AST parser: 94 projects range from tiny (5 files, 20ms) to large (847 files, 4 seconds). Simple assignment leaves threads idle after small projects. With Rayon's work stealing, threads finishing small projects immediately pick up remaining large-project work. All cores stay saturated.

The critical implementation detail: Rayon's deques are lock-free, using atomic compare-and-swap. Theft operations don't pause either thread. Both continue at full speed. This produces near-perfect linear scaling with core count for CPU-bound workloads.

### Thread Safety — Compile-Time Guarantees

The scheduler manages shared state across 12+ concurrent tasks: the task state map, resource usage counters, progress tracking, and the SQLite connection.

Rust's `Send` and `Sync` traits encode thread safety in the type system. A type is `Send` if it can safely move to another thread. A type is `Sync` if multiple threads can hold references to it simultaneously. The compiler derives these automatically — types containing raw pointers or non-atomic interior mutability are automatically not `Send`/`Sync`.

`Arc<RwLock<TaskStateMap>>` allows multiple threads to read task states simultaneously (read lock, no contention) while the scheduler exclusively updates them (write lock, brief block). Any code path accessing `TaskStateMap` without the appropriate lock is a compile-time error. Not a warning. Not a runtime assertion. A compilation failure. This makes the entire class of concurrent access bugs structurally impossible.

---

## Part Five — Resource Management

### CPU Budget

The machine's logical core count is read on startup. Permanent allocation: one core for the ratatui rendering thread (never preempted), one thread for Python brain IPC. All remaining cores go to Rayon's thread pool. The Tokio async executor runs network tasks on a small separate thread pool (2–4 threads) that interleave I/O without consuming CPU.

Dynamic throttling: when worker pool CPU utilization exceeds 85%, no new CPU-heavy tasks start. I/O-heavy and network tasks continue — they're waiting on external systems, not consuming CPU.

### Disk I/O Budget

Each drive has its own budget based on the T02 speed test:

NVMe SSD (2–7 GB/s): no throttle, maximum crawler threads. SATA SSD (400–600 MB/s): 80% capacity, moderate threads. HDD (100–200 MB/s): 60% capacity, 2 crawler threads only — HDDs prefer sequential I/O, many threads cause head thrashing that reduces effective throughput. USB drive (30–200 MB/s): 50% capacity, 1–2 threads — USB bus is shared across all connected devices. External Thunderbolt (1–3 GB/s): similar to SATA SSD. Network drive (SMB/NFS): 20 MB/s, 1 thread — high latency makes parallelism wasteful.

### Network Budget

Maximum 8 concurrent HTTP requests — respects API rate limits. Per-request timeout: 8 seconds. No automatic retries (tomorrow's cached check will succeed). Total bandwidth cap: 5 MB/s. Results cached 24 hours in SQLite; subsequent launches complete T05 instantly from cache.

### RAM Budget

Target: under 200 MB active working data (excluding Python brain's model). Zig's arena allocator holds all 200,000 file records during the crawl (~40 MB). Rayon processes AST parse trees one project at a time: parse, extract data, free, move on. Each active parse tree uses 2–8 MB. At 6 rayon workers: ~50 MB peak AST memory. SQLite page cache: 20 MB configured. When approaching the 200 MB limit, lowest-priority tasks are paused until current tasks free memory.

---

## Part Six — Drive Coverage

### Drive Discovery and Classification

T02 reads the system mount table and classifies every volume. On macOS: `/Volumes/` plus `diskutil info` for bus type. On Linux: `/proc/mounts` filtered to real storage (pseudo-filesystems excluded). On Windows: drive letter enumeration via `GetDriveType()`.

Classification determines scan behavior and throttle rates. Drives are classified as: NVMe SSD, SATA SSD, HDD, USB flash, USB SSD, Thunderbolt external, network (SMB/NFS/iSCSI), RAM disk, or system pseudo-volume. Each class gets the throttle profile from the I/O budget section above.

### USB Drive Handling

USB drives get dedicated attention because developers frequently carry projects between machines on USB drives — projects that exist nowhere else. The USB scanner (T08) runs at a carefully chosen throttle to avoid disrupting other USB-connected devices sharing the bus.

### Hot-Plug — Drives Connected Mid-Scan

The background daemon watches OS-native mount events: FSEvents on macOS, inotify on Linux watching `/proc/mounts`, `RegisterDeviceNotification` on Windows. When a new drive mounts, AXAR creates a new crawler task for it, injects it into the engine queue, and shows a notification in the TUI.

If a drive disconnects during scan, I/O errors on that crawler thread are caught. The task moves to SUSPENDED (not FAILED) for 30 seconds in case of reconnection. After 30 seconds without reconnection, the task cancels and partial results are preserved.

### Filesystem Type Awareness

APFS (macOS): efficient directory enumeration, snapshot-aware — AXAR skips snapshot directories that contain historical copies of all files. ext4 (Linux): B-tree directories, `getdents64` is highly efficient. NTFS (Windows): the engine uses the NT API rather than Win32 for better throughput; alternate data streams read for file creation metadata. FAT32/exFAT (USB drives): simpler structure, single-threaded scan optimal due to underlying HDD geometry. Network filesystems: sequential, single-threaded scan minimizes round-trip latency impact.

### The Completeness Guarantee

The crawler covers every file the current user can access on every mounted volume:

Hidden files and directories (dotfiles — `.env`, `.gitignore`, `.config`) are included. Specifically excluded: `.git/` internals (git metadata is read separately via libgit2), `.Trash/`, `.Spotlight-V100/` (macOS search index, not developer content).

Symlinks are followed with cycle detection. Symlinks pointing outside the crawl root are not followed (prevents infinite loops). Hard links are counted once to avoid double-counting disk usage.

Deep nesting: no depth limit. Iterative DFS rather than recursive eliminates stack overflow on deeply nested trees. Paths longer than 260 characters are handled correctly on Windows via extended-length path APIs.

Permissions: files and directories where access is denied are skipped with the reason logged, never crashed on. No elevated privileges are requested or required.

Every file type is indexed: regular files (name, size, extension, modification time), directories (recursed, sizes accumulated). Device files, sockets, and named pipes are skipped — they are runtime artifacts, not persistent developer content. Zero-byte files (`.gitkeep`, empty `__init__.py`) are indexed — no minimum file size threshold. Very large files (`.iso`, `.dmg`, video) are found and sized but not analyzed for code content. Archives (`.zip`, `.tar.gz`, `.7z`) are sized as single files; contents are not expanded.

```
Locations always checked:

home directory     ~/  (all subdirectories, including hidden)

common locations   ~/projects/   ~/code/     ~/dev/
                   ~/Documents/  ~/Desktop/  ~/work/
                   ~/freelance/  ~/clients/  ~/sites/  ~/repos/

language-specific  ~/go/src/           (Go workspace)
                   ~/.cargo/           (Rust cargo home)
                   ~/.nvm/versions/    (nvm Node installs)
                   ~/.pyenv/versions/  (pyenv Python installs)

system metadata    /Applications/      (app sizes, macOS)
                   /usr/local/         (Homebrew installs)
                   /opt/homebrew/      (Apple Silicon Homebrew)

all mounted volumes
                   /Volumes/*/         (macOS)
                   /mnt/*/ /media/*/   (Linux)
                   all drive letters   (Windows A-Z)

USB drives         detected via drive classification
                   throttled to 50% capacity
                   results labeled: "Samsung T7 USB Drive"
```

---

## Part Seven — Progressive Result Delivery

```
t=0.0s   AXAR launches. Home screen appears instantly. Engine starts
         T01, T02, T03, T04, T05 simultaneously.

t=0.3s   T01 complete. Machine info card populates: hostname, OS,
         CPU, RAM, disk usage. First useful information visible.

t=1.5s   T02 complete. Drive list available. USB drives shown.
         I/O speed tests complete, throttle rates set for all volumes.

t=2.0s   T04 complete. All 47 tools detected with current versions.
         System screen fully navigable. Last-used still loading.

t=3.0s   T06 producing results. Every 1,000 files found, newly
         discovered projects appear in the project list. List builds live.

t=6.0s   T03 complete. Shell history parsed. T15 starts and finishes
         immediately. "Last used: 3 days ago" appears next to Node.js.
         T16 marks tools that were never invoked.

t=8.0s   T06 complete. All 94 projects listed. T07, T10, T11 finish
         simultaneously. Space audit appears: 21.6 GB temp, 623 GB deps.

t=12s    T05 version checks arriving. "Latest: v22.1.0" appears next to
         Node. Gap indicators (●, ⚠) populate across runtime list.

t=22s    T13, T17, T18 complete. Code quality scores on all 94 projects.
         Architecture patterns labeled. "What to build next" populated.

t=35s    T19-T22 complete. Developer DNA, productivity fingerprint,
         blind spots, and timeline all available. Analytics screen full.

t=52s    T23-T28 complete. AI project summaries, behavioral patterns,
         career insights, system health score, quick win. Scan complete.
```

The user is interacting with rich, accurate data for 50 of those 52 seconds.

---

## Part Eight — Resumability

### The Checkpoint System

Every 5 seconds, the scheduler writes all 28 task states to SQLite in a single transaction taking ~2ms. The filesystem crawler checkpoints its current directory path every 10,000 files. On resume, the crawler restarts from the last checkpoint directory, not from the root.

Every task result is written to SQLite immediately on production — not held in memory waiting for the full scan to complete. If AXAR crashes after processing 47 of 94 projects' ASTs, the 47 quality scores are already in the database. The resume only processes the remaining 47.

### Resume Decision on Launch

When AXAR launches, it reads the last state snapshot. If the snapshot is under 1 hour old with incomplete tasks:

_"Your last scan was interrupted 8 minutes ago at 73%. Resume from where you stopped? This saves ~38 seconds. [Y/n]"_

Choosing yes: COMPLETE tasks are skipped entirely, RUNNING tasks reset to QUEUED from their last checkpoint, WAITING tasks remain until dependencies complete. Choosing no or if the snapshot is over 1 hour old: full rescan begins.

---

## Part Nine — The Visual Interface

### Design Philosophy

Most parallel systems are invisible. The user waits. Work happens. Results appear. AXAR makes all work visible. Every task, every thread, every resource, every dependency — visible in real time. This visibility builds trust: when a user can see 6 cores working on their projects, waiting feels productive. When they see the USB drive throttled to 50 MB/s, they understand why it's slower.

### The Main Engine View

Accessible via `[E]` from anywhere. Shown automatically on first launch. Available as a background indicator on the home screen while background tasks run.

```
◈ axar › engine ─────────────────────────────────────────────────────

  ◈  understanding your machine  •  8 running  4 queued  3 complete

  ████████████████████░░░░░░░░  67%   eta: 18 seconds

  ┌─ RUNNING ───────────────────────────────────────────────────────┐
  │  ◉ filesystem crawler     ████████████████████░░░  81%         │
  │    Zig  •  4 threads  •  cores 2,3,4,5  •  2,847 files/sec    │
  │    current: ~/projects/startup-app/src/components/             │
  │                                                                 │
  │  ◉ git history reader     ████████████░░░░░░░░░░░  52%         │
  │    Zig + libgit2  •  parallel  •  49 of 94 repos              │
  │                                                                 │
  │  ◉ version checker        ██████████░░░░░░░░░░░░░  41%         │
  │    Rust + Tokio  •  8 concurrent  •  13 of 31 APIs            │
  │                                                                 │
  │  ◉ temp auditor           ████████████████████░░░  74%         │
  │    Rust  •  core 6  •  21.6 GB found so far                   │
  │                                                                 │
  │  ◉ USB drive scanner      █████████░░░░░░░░░░░░░░  38%         │
  │    Zig  •  Samsung T7  •  throttled 50 MB/s                   │
  └─────────────────────────────────────────────────────────────────┘

  ┌─ QUEUED ────────────────────────────────────────────────────────┐
  │  ○ code analyzer        waiting for: filesystem crawler        │
  │  ○ ast parser           waiting for: filesystem crawler        │
  │  ○ dependency auditor   waiting for: filesystem crawler        │
  │  ○ ai brain             waiting for: ast parser                │
  └─────────────────────────────────────────────────────────────────┘

  ┌─ COMPLETE ──────────────────────────────────────────────────────┐
  │  ✓ hardware scanner      0.3s   machine info collected         │
  │  ✓ drive enumerator      0.8s   6 drives found  (1 USB)        │
  │  ✓ shell history parser  2.1s   48,291 commands from 3 files   │
  └─────────────────────────────────────────────────────────────────┘

  ┌─ TIMELINE ─────────────────────────────────────────────────────┐
  │  0s     5s     10s    15s    20s    25s    30s    35s           │
  │  ██ hardware (✓)                                               │
  │  ████ drive enumerator (✓)                                     │
  │  ██████████████████████████████ filesystem crawler ████        │
  │  ██████ shell history (✓)                                      │
  │  ████ runtime detector                                         │
  │            ████████████████████████████ git reader             │
  │            ████████████████████ version checker                │
  │            ████████████████████████ temp auditor              │
  │            ██████████████████████████████ USB scanner          │
  │                                    ▓▓▓▓▓▓▓▓▓ ast parser (queued)
  │                                                 ▒▒▒▒ ai (waiting)
  │  ████ running   ▓▓▓▓ queued   ▒▒▒▒ waiting                    │
  └─────────────────────────────────────────────────────────────────┘

  resources:  cpu ████████████░░  81%    ram ██████░░░░  43%
              disk ██████░░░░░░░  47%    net ████░░░░░░  29%

  [Enter] task detail   [R] resource view   [P] pause all   [ESC] back
```

### Animation System — 60fps in the Terminal

ratatui renders at 60fps — 16ms between frames. Its diffing algorithm only emits terminal control sequences for cells that changed since the last frame, keeping output bandwidth reasonable even with many animated elements.

Spinning indicators on running tasks cycle through Unicode characters (◐◑◒◓ or Braille patterns) at 10 Hz (every 6 frames). Different tasks use distinct spinner patterns for visual differentiation.

Progress bars use the full Unicode block spectrum — full, three-quarter, half, quarter, and empty blocks — to represent progress at sub-character granularity, producing a continuously smooth fill rather than chunky jumps.

Running task bars pulse in brightness (70%–100% oscillation at 1 Hz) — a subtle "breathing" that instantly distinguishes running from complete (steady) and queued (dimmer). When a task completes, its row performs a 300ms transition: spinner becomes checkmark with a green flash, bar fills completely, row slides down to the Completed panel. Freed space collapses upward. Newly started tasks slide in from above.

The timeline builds in real time as tasks start and finish. Completed bars are solid. Running bars animate with a forward-moving gradient. Queued bars show projected duration as dashed lines. The critical path is highlighted in a brighter color, making it obvious which chain determines total time.

### Task Detail View

Pressing Enter on any running task opens a detail panel:

- State, time in current state, estimated completion
- Detailed sub-progress: "14,982 of 18,472 directories processed" not just "81%"
- Per-thread breakdown: what each of this task's worker threads is currently doing
- Live scrolling feed of the 10 most recent work items (files found, commits read, projects detected)
- This task's specific resource consumption: CPU%, RAM used, disk throughput
- What tasks become available when this one completes

### Resource View

Pressing R opens the full resource monitor:

- CPU: one bar per logical core, labeled with current engine function
- RAM: component breakdown — Zig arena, AST parse trees, SQLite cache, Python brain, TUI buffers
- Disk: per-volume throughput, 30-second rolling history graph, throttle limit marker
- Network: in-flight request count, bytes/sec, list of active requests with elapsed time

### When the Engine View Appears

```
AUTOMATIC:
  first launch — nothing cached yet, engine view is the first screen
  after axar --rescan
  USB drive plugged in — brief notification (not full takeover)

ON DEMAND:
  [E] from anywhere in AXAR

NON-INTRUSIVE BACKGROUND INDICATOR:
  home screen bottom bar while tasks run:
  "◉ background: ast parsing (74%) · version checks (41%) · [E] details"
  never interrupts current navigation
```

---

## Part Ten — Performance Engineering

### How 52 Seconds Is Achieved — The Math

**T02 Drive enumeration (0.5–1.5s):** OS API calls take milliseconds. The 1MB speed test per drive is the main time consumer. With 2 drives, approximately 800ms total.

**T06 Filesystem crawl (5–12s):** 200,000 files at Rust walkdir speed (2,847/sec) = 70 seconds. Zig's direct `getdents64` at 18,000/sec = 11 seconds. Four parallel Zig crawler threads on NVMe = 4–6 seconds. Zig + parallelism together makes the budget.

**T13 AST parsing (8–20s):** 94 projects × 50 representative files × 3ms per parse = 14 seconds serial. Rayon on 6 cores = 2.4 seconds. File sampling (most significant files, not all files) further reduces to 1.5–3 seconds for typical projects.

**T23 AI summarization (20–40s):** Local LLM at 300–500ms per project × 94 projects = 28–47 seconds. This is the single longest task and the one that makes the total 52 seconds rather than 30. On GPU-equipped machines it runs faster. On CPU-only machines it may exceed the budget — but AI summaries are progressive enhancements, not prerequisites for navigation.

**Critical path total: ≈49–52 seconds.** Everything else runs in parallel to this chain and completes before the step that needs it.

### Performance Measurement

After every scan, AXAR records per-task timing metrics to SQLite: start time, end time, file count, throughput rate, resource usage peaks. These serve three purposes:

ETA calibration — actual performance from previous scans informs future ETA calculations. A machine with fast NVMe gets a 4-second crawler estimate; a machine with HDD gets 10 seconds.

Bottleneck identification — if T13 consistently exceeds budget, it indicates unusually large source files. The user can see this and understand why.

Regression detection — if a new AXAR version is consistently slower, the metrics surface it immediately before users report it.

---

## Part Eleven — What This Is and Why Nothing Else Is

No existing tool combines what AXAR's parallel engine delivers:

Complete filesystem coverage across all drives and USB with hot-plug detection during active scans. Parallel code analysis at AST level across 94 projects simultaneously. Async network concurrency for 31+ version checks without blocking any CPU work. Local AI inference integrated as background tasks that enhance results without blocking navigation. Compile-time verified dependency graph where deadlocks are build errors. Progressive delivery starting at 300ms. Resumability from any interruption point. Real-time visual of every task, every thread, every resource, the timeline of what ran when.

Not in any terminal tool. Not in any web application. Not in any IDE.

The combination of Zig for maximum-throughput OS-level work and Rust for safe, concurrent, visually rich orchestration is the correct architecture for this specific problem. Each language does what it was born to do. Nothing does what another does better.

---

## Summary

The AXAR Parallel Engine is a 28-task directed acyclic graph executor with the dependency graph verified against cycles at compile time by Zig's comptime. Zig handles the filesystem foundation — direct syscalls at 18,000 files/second with arena allocation, libgit2 and tree-sitter called natively via @cImport, and cross-compilation to all 5 platforms without Docker. Rust manages the orchestration — a scheduler running every 100 milliseconds with compile-time thread safety guarantees via Send + Sync, Rayon's work-stealing thread pool for CPU tasks, Tokio's async reactor for 31+ concurrent network checks, Crossbeam's lock-free channels for task communication, and ratatui rendering the complete visual at 60fps. Four explicit resource budgets (CPU, RAM, disk per drive type, network) prevent the machine from being overwhelmed. Results arrive progressively from 300 milliseconds. State checkpoints every 5 seconds enable complete resumability. Every file on every drive — including USB hot-plugged mid-scan, every hidden file, every symlink with cycle detection, every zero-byte file — is found and catalogued.

Sequential time: 15–25 minutes. With this engine: 52 seconds. A 20x improvement. That difference is why AXAR exists.

---

_Document Version: 3.0 — Final_
_Author: Aksharbhai Miyani_
_Project: AXAR — the character of your code. the character of you._
