# AXAR — System Intelligence

> The original core feature. The reason AXAR exists.
> **Created by: Aksharbhai Miyani**

---

## The Original Vision

> _"A project which runs on any OS — Windows, Mac, all Linux distros — which scans the entire system and finds all information about the system and all installed applications and tools like Node and Python. Shows their version, when the last time the user used them, what is the latest version, and the user can update all to the latest version in one click. Also fetches all temp files and all project dependency files which consume lots of space, shows their time and how old they are."_

This is the soul of AXAR. Everything else — the code intelligence, the developer identity, the backup engine — was built on top of this foundation.

Before AXAR understands your projects, before it knows your patterns, before it can back anything up — it needs to understand your machine completely. Every tool. Every version. Every byte of wasted space. Every forgotten temp file.

**This is what AXAR does first. Every time. On every machine.**

---

## What AXAR Scans

### Category 1: The Full System Profile

The moment you run `axar`, it reads your machine at the hardware and OS level:

```
◈ axar › system ─────────────────────────────────────────────────────

  ┌── YOUR MACHINE ─────────────────────────────────────────────────┐
  │                                                                  │
  │  hostname        akshar-macbook-pro                             │
  │  OS              macOS Sonoma 14.3.1  (latest: 14.4 available) │
  │  kernel          Darwin 23.3.0                                  │
  │  architecture    ARM64 (Apple M2)                               │
  │  uptime          3 days, 14 hours                               │
  │                                                                  │
  │  CPU             Apple M2 Pro  10 cores (6P + 4E)               │
  │  RAM             16 GB total   12.4 GB used   3.6 GB free       │
  │  GPU             Apple M2 Pro integrated  16-core               │
  │                                                                  │
  │  disk            /           994 GB total   847 GB used   85%   │
  │                  /Volumes/T7  1 TB total     224 GB used   22%  │
  │                                                                  │
  │  shell           zsh 5.9     (latest: 5.9 — up to date)        │
  │  terminal        iTerm2 3.4.22                                  │
  │  package mgr     Homebrew 4.2.9  (latest: 4.2.10 — update avail)│
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘
```

**What this tells you that nothing else does:**

- Is your OS up to date? Exact version, exact latest.
- Is your package manager up to date? (Outdated brew = slower installs, missing features)
- How much RAM is actually free right now?
- Which disks are mounted and how full?

---

### Category 2: Every Runtime and Tool — With Last Used + Latest Version

This is the feature that developers have needed for years and nobody has built correctly.

AXAR detects **every** developer tool on your machine — not just the obvious ones — and for each one shows:

1. **Current version** — what you have installed
2. **Latest version** — what is available right now
3. **Last used** — when did you actually use this tool (from shell history + file access)
4. **How outdated** — how far behind you are
5. **Install method** — how it was installed (affects how to update it)
6. **Risk level** — is being this outdated a security risk?

```
◈ axar › system › runtimes ──────────────────────────────────────────

  ┌── RUNTIMES & TOOLS ─────────────────────────────────────────────┐
  │                                                                  │
  │  name         installed    latest      gap        last used     │
  │  ──────────── ──────────── ─────────── ────────── ──────────── │
  │                                                                  │
  │  ● node       v18.2.0      v22.1.0     +4 MAJOR   3 days ago   │
  │    LTS expired. Security patches stopped. UPDATE SOON.          │
  │    installed via: nvm                                            │
  │                                                                  │
  │  ✓ python     3.12.2       3.12.2      current    today         │
  │    installed via: pyenv                                          │
  │                                                                  │
  │  ● rust       1.71.0       1.77.0      +6 minor   yesterday     │
  │    6 versions behind. Missing perf improvements.                 │
  │    installed via: rustup                                         │
  │                                                                  │
  │  ● go         1.20.4       1.22.1      +2 minor   2 weeks ago  │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ⚠  java      11.0.2       21.0.2      +10 major  6 months ago │
  │    You are using Java 11. Java 21 is LTS. Java 11 EOL.          │
  │    installed via: system                                         │
  │                                                                  │
  │  ✓ bun        1.0.30       1.0.30      current    today         │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ● deno       1.38.0       1.42.0      +4 minor   never used   │
  │    installed via: homebrew   ← you installed this, never used  │
  │                                                                  │
  │  ✓ git        2.43.0       2.44.0      +1 minor   today        │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ● docker     24.0.5       25.0.3      +1 major   1 week ago   │
  │    installed via: Docker Desktop                                 │
  │                                                                  │
  │  ● kubectl    1.28.0       1.29.2      +1 minor   3 weeks ago  │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ✓ gh         2.46.0       2.46.0      current    2 days ago   │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ● terraform  1.5.0        1.7.4       +2 minor   2 months ago │
  │    installed via: homebrew                                       │
  │                                                                  │
  │  ● aws-cli    2.13.0       2.15.20     +2 minor   1 month ago  │
  │    installed via: pip                                            │
  │                                                                  │
  │  ● composer   2.5.8        2.7.2       +2 minor   never used   │
  │    installed via: homebrew   ← installed, never used           │
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘

  legend:  ✓ current   ● update available   ⚠ critical / EOL

  [U] update all   [S] update selected   [/] search   [ESC] back
```

---

### Category 3: Tools Installed But Never Used

AXAR identifies tools you installed and then forgot about. These are:

- Cluttering your PATH
- Potentially conflicting with other tools
- Consuming disk space
- Security risks if they have known vulnerabilities

```
  ┌── INSTALLED BUT NEVER USED ─────────────────────────────────────┐
  │                                                                  │
  │  deno          installed 8 months ago    never used    45 MB   │
  │  composer      installed 1 year ago      never used    12 MB   │
  │  redis-cli     installed 6 months ago    never used     8 MB   │
  │  heroku        installed 2 years ago     never used    89 MB   │
  │  expo-cli      installed 1 year ago      never used   120 MB   │
  │                                                                  │
  │  total:  5 tools   274 MB   never touched                       │
  │                                                                  │
  │  [R] remove unused   [K] keep all   [S] select which to remove  │
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘
```

---

### Category 4: The One-Click Updater

This is the feature users will talk about. Every tool. One session. Every update method handled automatically. No manual commands. No visiting websites.

```
◈ axar › system › update ────────────────────────────────────────────

  7 tools need updating.
  axar knows how to update each one.

  ┌── UPDATE PLAN ──────────────────────────────────────────────────┐
  │                                                                  │
  │  tool        from        to          method          risk       │
  │  ─────────── ─────────── ─────────── ─────────────── ────────  │
  │  node        18.2.0      22.1.0      nvm install 22  MAJOR ⚠   │
  │  rust        1.71.0      1.77.0      rustup update   safe  ✓   │
  │  go          1.20.4      1.22.1      brew upgrade    safe  ✓   │
  │  java        11.0.2      21.0.2      manual needed   MAJOR ⚠   │
  │  docker      24.0.5      25.0.3      Docker Desktop  safe  ✓   │
  │  kubectl     1.28.0      1.29.2      brew upgrade    safe  ✓   │
  │  terraform   1.5.0       1.7.4       brew upgrade    safe  ✓   │
  │                                                                  │
  │  ⚠ node  18 → 22 is a major version jump.                      │
  │    Some projects may have compatibility issues.                  │
  │    AXAR detected: 3 of your projects use node 18 features.      │
  │    Recommendation: update nvm, keep v18 installed alongside v22 │
  │                                                                  │
  │  ⚠ java  11 → 21 requires manual download.                     │
  │    AXAR cannot auto-update Java. See: adoptium.net              │
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘

  [A] update all safe ones  [S] select individual  [C] cancel
  [?] what does each update do
```

After confirming:

```
  updating 5 tools  (skipping node major, skipping java manual)

  ✓  rustup update            done   1.77.0 installed    12s
  ✓  brew upgrade go          done   1.22.1 installed    34s
  ✓  brew upgrade kubectl     done   1.29.2 installed    18s
  ✓  brew upgrade terraform   done   1.7.4 installed     22s
  ◉  Docker Desktop           updating...  (runs in background)

  4 of 5 complete.
  Docker Desktop updating in background — check system tray.

  skipped:
  ●  node  (major version — kept v18, install v22 manually with: nvm install 22)
  ●  java  (manual download required: adoptium.net)
```

---

### Category 5: Temp Files — Complete Audit

Temp files accumulate silently over years. AXAR finds all of them:

```
◈ axar › system › temp ──────────────────────────────────────────────

  ┌── TEMP FILE AUDIT ──────────────────────────────────────────────┐
  │                                                                  │
  │  category                    size      files     oldest        │
  │  ─────────────────────────── ───────── ───────── ──────────    │
  │                                                                  │
  │  System temp (/tmp)          4.2 GB    12,847    3 years       │
  │    ├─ crash reports           892 MB              2 years       │
  │    ├─ application logs        1.4 GB              1 year        │
  │    └─ random temp files       1.9 GB              3 years       │
  │                                                                  │
  │  macOS Caches                8.7 GB    --                        │
  │    ├─ ~/Library/Caches        3.2 GB   app caches               │
  │    ├─ Xcode derived data      4.1 GB   safe to delete           │
  │    └─ Simulator data          1.4 GB   safe to delete           │
  │                                                                  │
  │  Browser caches               2.1 GB                            │
  │    ├─ Chrome cache            1.4 GB                            │
  │    └─ Firefox cache           0.7 GB                            │
  │                                                                  │
  │  Package manager caches       3.8 GB                            │
  │    ├─ Homebrew cache          1.2 GB   old versions             │
  │    ├─ pip cache               0.9 GB   downloadable again       │
  │    ├─ npm cache (global)      1.1 GB   downloadable again       │
  │    └─ cargo registry cache    0.6 GB   downloadable again       │
  │                                                                  │
  │  Log files                    1.6 GB                            │
  │    ├─ system logs             0.8 GB   > 30 days old            │
  │    └─ app logs                0.8 GB   > 30 days old            │
  │                                                                  │
  │  Trash (not emptied)          1.2 GB   you forgot to empty this │
  │                                                                  │
  │  ─────────────────────────────────────────────────────────────  │
  │  total recoverable            21.6 GB  ← all safe to clean      │
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘

  [C] clean all safe   [S] select categories   [V] view file list
```

---

### Category 6: Project Dependencies — Age, Size, Safety

Every dependency directory across every project. With age. With size. With whether it's safe to delete.

```
◈ axar › system › dependencies ─────────────────────────────────────

  623 GB of dependency files found across 94 projects.
  ALL of it is restorable with one command per project.

  ┌── BY PROJECT (sorted by size) ─────────────────────────────────┐
  │                                                                 │
  │  project              dep type       size     age      safe    │
  │  ──────────────────── ────────────── ──────── ──────── ──────  │
  │  startup-app          node_modules   4.2 GB   3 days   ✓       │
  │    └─ restore: npm install                                      │
  │                                                                 │
  │  ml-research          .venv          2.1 GB   2 weeks  ✓       │
  │    └─ restore: pip install -r requirements.txt                  │
  │                                                                 │
  │  old-ecommerce        node_modules   3.8 GB   14 months ✓      │
  │    project not opened in 14 months — high cleanup candidate     │
  │    └─ restore: npm install                                      │
  │                                                                 │
  │  rust-systems         target/        8.9 GB   1 week   ✓       │
  │    └─ restore: cargo build                                      │
  │                                                                 │
  │  tutorial-2022        node_modules   1.2 GB   2 years  ✓       │
  │    tutorial repo — never going to open this again               │
  │    └─ restore: npm install                                      │
  │                                                                 │
  │  ... 89 more projects                                           │
  │                                                                 │
  └─────────────────────────────────────────────────────────────────┘

  ┌── BY TYPE ──────────────────────────────────────────────────────┐
  │  node_modules    487 GB   across 61 projects                   │
  │  target/ (Rust)   89 GB   across 8 projects                    │
  │  .venv (Python)   31 GB   across 12 projects                   │
  │  __pycache__       8 GB   across 14 projects                   │
  │  .gradle           5 GB   across 3 projects                    │
  │  dist/             3 GB   across 22 projects                   │
  └─────────────────────────────────────────────────────────────────┘

  smart suggestions:
  ⚡ 312 projects not opened in 6+ months hold 18 GB of node_modules
     cleaning those alone frees 18 GB with zero risk

  [C] clean by category   [A] clean all   [P] clean by project age
```

---

### Category 7: Installed Applications (Beyond Developer Tools)

AXAR goes beyond runtimes. It reads all installed applications on the system:

```
  ┌── ALL INSTALLED APPS ───────────────────────────────────────────┐
  │  sort by: [size] [last used] [name] [install date]             │
  │                                                                 │
  │  category: development (31 apps)                               │
  │  ─────────────────────────────────────────────────────────     │
  │  Xcode            14.3     15 GB    last used: 6 months ago   │
  │  Android Studio   2023.1    4.2 GB  last used: 1 year ago     │
  │  VS Code          1.87     489 MB   last used: today          │
  │  Docker Desktop   4.27     1.8 GB   last used: 3 days ago     │
  │  TablePlus        5.3      142 MB   last used: 2 weeks ago    │
  │  Postman          10.22    312 MB   last used: never (!)      │
  │                                                                 │
  │  category: browsers (4 apps)                                   │
  │  ─────────────────────────────────────────────────────────     │
  │  Chrome           123.0    1.2 GB   last used: today          │
  │  Firefox          124.0    892 MB   last used: 1 month ago    │
  │  Safari           17.3     built-in last used: today          │
  │  Arc              1.28     456 MB   last used: today          │
  │                                                                 │
  │  never used (5 apps) — 8.4 GB total                           │
  │  ─────────────────────────────────────────────────────────     │
  │  Postman          10.22    312 MB   installed: 8 months ago   │
  │  Sketch           99.0     178 MB   installed: 2 years ago    │
  │  Android Studio   2023.1   4.2 GB   last used: 1 year ago    │
  │  ...                                                           │
  └─────────────────────────────────────────────────────────────────┘
```

**Platform-specific app detection:**

- **macOS**: reads `/Applications/` and `~/Applications/` + `plist` metadata for last launch time
- **Linux**: reads `.desktop` files from `/usr/share/applications/`, APT/DNF/Pacman package database
- **Windows**: reads registry `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall`, WinGet manifest

---

### Category 8: Environment Variables and Shell Configuration

```
  ┌── SHELL ENVIRONMENT AUDIT ──────────────────────────────────────┐
  │                                                                  │
  │  shell config files                                             │
  │  ~/.zshrc          847 lines   last modified: 2 weeks ago      │
  │  ~/.zprofile        23 lines   last modified: 6 months ago     │
  │  ~/.bashrc          12 lines   last modified: 1 year ago       │
  │                                                                  │
  │  PATH entries: 47 entries (3 duplicates, 2 dead paths)          │
  │                                                                  │
  │  ⚠ PATH conflicts detected:                                     │
  │    /usr/local/bin/python3      (system Python 3.9)             │
  │    /opt/homebrew/bin/python3   (Homebrew Python 3.12)          │
  │    /Users/akshar/.pyenv/shims/python3 (pyenv Python 3.12.2)   │
  │    Three python3 commands in PATH — pyenv wins, others ignored  │
  │                                                                  │
  │  ⚠ dead PATH entries:                                           │
  │    /usr/local/go/bin           (Go not installed here)         │
  │    /Users/akshar/.deno/bin     (Deno directory empty)          │
  │                                                                  │
  │  environment variables: 89 set                                  │
  │    sensitive keys detected (not shown): 3                       │
  │    [?] run 'axar env audit' for full security scan              │
  │                                                                  │
  └──────────────────────────────────────────────────────────────────┘
```

---

## The Full System Screen Navigation

```
◈ axar › system ─────────────────────────────────────────────────────

  [1] machine           full hardware and OS info
  [2] runtimes          all dev tools — versions, last used, latest
  [3] applications      all installed apps — size, last used
  [4] temp files        everything in /tmp, caches, logs
  [5] dependencies      node_modules, .venv, target/ across all projects
  [6] environment       shell config, PATH, env vars
  [7] update all        one-session updater for everything
  [8] space summary     combined view — everything eating disk
  [9] health score      overall system health 0–100

  overall system health    67 / 100   ████████████░░░░░░░░
  last full scan           today at 14:32
  next scheduled scan      tomorrow at 14:32 (background)

  critical:  node v18 — security support ended
  warning:   java v11 — EOL, v21 LTS available
  warning:   21.6 GB temp files accumulating
  info:      7 tools have updates available
```

---

## The System Health Score

AXAR assigns a system health score (0–100) that updates over time. This is different from project quality score — this is about the machine itself.

```
system health  67 / 100

components:
  security     55 / 100  ██████████░░░░░░░░░░
    node v18 EOL, java v11 EOL, 3 tools with known CVEs

  currency     71 / 100  ██████████████░░░░░░
    7 tools outdated, OS minor update available

  cleanliness  58 / 100  ███████████░░░░░░░░░
    21.6 GB temp files, 623 GB restorable deps uncleaned

  organization 74 / 100  ██████████████░░░░░░
    PATH conflicts, some dead entries

  performance  82 / 100  ████████████████░░░░
    RAM usage normal, disk I/O healthy

history:
  this month    67   ↓ from 71 last month
  last month    71
  3 months ago  78
  6 months ago  81

  your score is declining. main causes:
  - never updating tools (security score dropping over time)
  - temp files accumulating (cleanliness declining)
  - node_modules growing as you add projects (cleanliness declining)
```

---

## How AXAR Detects "Last Used"

This is the technically interesting part. There is no single source of truth for "when was this tool last used." AXAR triangulates from multiple sources:

### Source 1: Shell History Timestamps

```
# zsh history format (with timestamps):
: 1710234567:0;node --version
: 1710198234:0;python3 manage.py runserver
: 1709892341:0;cargo build --release
```

AXAR parses ALL shell histories — zsh, bash, fish — and extracts the timestamp of the most recent invocation of each tool.

### Source 2: Binary Access Time

```rust
// On Linux/macOS, the OS records when a binary was last executed
let metadata = fs::metadata("/usr/local/bin/node")?;
let atime = metadata.accessed()?; // last access time
```

Not perfect (some systems mount with noatime) but useful as a fallback.

### Source 3: Project File Activity Correlation

If a Node.js project was actively worked on last Tuesday, and node_modules exists in that project, Node was probably used last Tuesday. AXAR uses this correlation when direct evidence is missing.

### Source 4: Process History

On macOS, AXAR reads from the system logs to find recent process executions. On Linux, it checks `/proc` history and audit logs where available.

### Combined Result

```
Tool: node
  shell history last invocation:   3 days ago  (strongest evidence)
  binary last access time:         3 days ago  (confirms)
  project activity correlation:    3 days ago  (confirms)
  verdict: last used 3 days ago    confidence: HIGH
```

---

## How AXAR Checks Latest Versions

For each tool, AXAR knows where to check for the latest version:

```rust
const VERSION_SOURCES: &[VersionSource] = &[
    VersionSource {
        tool: "node",
        method: VersionMethod::NodeVersionApi,
        url: "https://nodejs.org/dist/index.json",
        // parse: latest LTS version
    },
    VersionSource {
        tool: "python",
        method: VersionMethod::PypiApi,
        url: "https://pypi.org/pypi/pip/json",
        // use python.org/downloads page
    },
    VersionSource {
        tool: "rust",
        method: VersionMethod::RustupReleases,
        url: "https://static.rust-lang.org/dist/channel-rust-stable.toml",
    },
    VersionSource {
        tool: "go",
        method: VersionMethod::GoDownloads,
        url: "https://go.dev/dl/?mode=json",
    },
    VersionSource {
        tool: "git",
        method: VersionMethod::GithubReleases,
        url: "https://api.github.com/repos/git/git/releases/latest",
    },
    // ... all tools
];
```

Version checks are:

- **Cached for 24 hours** — not checked on every launch, only once per day
- **Non-blocking** — checked in background, UI doesn't wait for them
- **Graceful on failure** — if no internet, shows "version check unavailable" not an error
- **Privacy-respecting** — only public API endpoints, no tracking

---

## The Update Engine

### Update Method Detection

AXAR knows how each tool was installed and therefore how to update it correctly:

```rust
fn detect_update_command(tool: &Runtime) -> UpdateCommand {
    match tool.install_method.as_str() {
        "homebrew"  => UpdateCommand::Shell(format!("brew upgrade {}", tool.name)),
        "nvm"       => UpdateCommand::Shell(format!("nvm install {}", tool.latest_version)),
        "pyenv"     => UpdateCommand::Shell(format!("pyenv install {}", tool.latest_version)),
        "rustup"    => UpdateCommand::Shell("rustup update stable".to_string()),
        "cargo"     => UpdateCommand::Shell(format!("cargo install {}", tool.name)),
        "pip"       => UpdateCommand::Shell(format!("pip install --upgrade {}", tool.name)),
        "apt"       => UpdateCommand::Shell(format!("sudo apt upgrade {}", tool.name)),
        "dnf"       => UpdateCommand::Shell(format!("sudo dnf upgrade {}", tool.name)),
        "pacman"    => UpdateCommand::Shell(format!("sudo pacman -Su {}", tool.name)),
        "winget"    => UpdateCommand::Shell(format!("winget upgrade {}", tool.name)),
        "scoop"     => UpdateCommand::Shell(format!("scoop update {}", tool.name)),
        "system"    => UpdateCommand::Manual("installed by OS — update via system updater".to_string()),
        "manual"    => UpdateCommand::Manual(format!("manually installed — check {}", tool.homepage)),
        _           => UpdateCommand::Unknown,
    }
}
```

### Major Version Safety Check

Before updating anything with a major version jump, AXAR checks your projects:

```
node 18 → 22 is a major jump.

checking your projects for compatibility...

  ✓  rust-adventure      no node dependency
  ✓  ml-experiments      no node dependency
  ⚠  startup-app         uses node 18 — package.json: "engines": {"node": "18.x"}
  ⚠  freelance-2022      may use node 18 APIs
  ✓  portfolio            simple static site — no node issues

recommendation:
  install node 22 alongside node 18 via nvm:
    nvm install 22
    nvm alias default 22
  keep node 18 available:
    nvm use 18 (when working on startup-app)
  test startup-app on node 22 before making it default
```

---

## Platform-Specific Implementation

### macOS

```rust
// App detection
let apps = scan_directory("/Applications")
    .chain(scan_directory("~/Applications"))
    .filter_map(|path| read_app_info_plist(&path));

// Last launch time from LaunchServices database
let last_launch = lsregister_query(&app.bundle_id);

// Homebrew package list
let brew_list = Command::new("brew").args(["list", "--versions"]).output();

// System info via sysctl
let cpu_brand = sysctl("machdep.cpu.brand_string");
let total_ram = sysctl("hw.memsize");
```

### Linux

```rust
// Installed packages (auto-detects package manager)
let packages = if has_command("apt") {
    Command::new("dpkg").args(["--list"]).output()
} else if has_command("dnf") {
    Command::new("rpm").args(["-qa", "--queryformat", "%{NAME} %{VERSION}\n"]).output()
} else if has_command("pacman") {
    Command::new("pacman").args(["-Q"]).output()
};

// Last used via audit log or process accounting
let last_used = read_acct_log("/var/log/pacct");

// System info
let cpu_info = read_file("/proc/cpuinfo");
let mem_info = read_file("/proc/meminfo");
```

### Windows

```rust
// Installed apps from registry
let uninstall_key = RegKey::predef(HKEY_LOCAL_MACHINE)
    .open_subkey("SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall");

// WinGet for package management
let winget_list = Command::new("winget").args(["list"]).output();

// Last used from prefetch files
let prefetch_dir = "C:\\Windows\\Prefetch";
let last_used = scan_prefetch_files(&prefetch_dir);

// System info via WMI
let sys_info = wmi_query("SELECT * FROM Win32_ComputerSystem");
```

---

## Rust Implementation — Key Structs

```rust
// The complete system scan result
pub struct SystemScan {
    pub machine: MachineInfo,
    pub runtimes: Vec<Runtime>,
    pub applications: Vec: Application>,
    pub temp_files: TempFileAudit,
    pub dependencies: DependencyAudit,
    pub environment: EnvironmentAudit,
    pub health_score: SystemHealthScore,
    pub scanned_at: i64,
}

pub struct MachineInfo {
    pub hostname: String,
    pub os_name: String,
    pub os_version: String,
    pub os_latest_version: Option<String>,
    pub kernel_version: String,
    pub architecture: String,
    pub cpu_model: String,
    pub cpu_cores: u32,
    pub total_ram_bytes: u64,
    pub used_ram_bytes: u64,
    pub disks: Vec<DiskInfo>,
    pub uptime_seconds: u64,
    pub shell: String,
    pub shell_version: String,
    pub package_manager: Option<String>,
    pub package_manager_version: Option<String>,
}

pub struct Runtime {
    pub name: String,
    pub display_name: String,         // "Node.js" not "node"
    pub current_version: String,
    pub latest_version: Option<String>,
    pub latest_lts_version: Option<String>,
    pub version_gap: VersionGap,      // Same, Minor, Major, Critical
    pub install_path: String,
    pub install_method: String,
    pub last_used_at: Option<i64>,
    pub last_used_evidence: String,   // "shell history", "binary atime", "inferred"
    pub never_used: bool,
    pub update_command: Option<String>,
    pub is_security_risk: bool,
    pub security_note: Option<String>,
    pub homepage: String,
}

pub struct TempFileAudit {
    pub system_temp: TempCategory,
    pub os_caches: TempCategory,
    pub browser_caches: TempCategory,
    pub package_manager_caches: Vec<TempCategory>,
    pub log_files: TempCategory,
    pub trash: TempCategory,
    pub total_recoverable_bytes: u64,
}

pub struct DependencyAudit {
    pub by_project: Vec<ProjectDependencies>,
    pub by_type: Vec<DependencyTypeSummary>,
    pub total_bytes: u64,
    pub total_restorable_bytes: u64,    // should be = total_bytes (all restorable)
    pub cleanup_candidates: Vec<CleanupCandidate>,
}

pub struct SystemHealthScore {
    pub overall: u8,                  // 0-100
    pub security: u8,
    pub currency: u8,
    pub cleanliness: u8,
    pub organization: u8,
    pub performance: u8,
    pub history: Vec<HealthSnapshot>, // historical scores for trend
    pub critical_issues: Vec<String>,
    pub warnings: Vec<String>,
}
```

---

## Integration with the Rest of AXAR

The system scan is the foundation everything else builds on:

```
SystemScan
    │
    ├── feeds → ProjectDiscovery (knows where projects are)
    ├── feeds → DependencyAudit (knows what deps exist)
    ├── feeds → BackupEngine (knows all project locations)
    ├── feeds → RuntimeManager (knows all installed tools)
    ├── feeds → SpaceAuditor (knows all space consumers)
    ├── feeds → DeveloperIdentity (last used times for DNA)
    └── feeds → HealthScore (system + project combined)
```

The system scan runs once fully on first boot (~40 seconds). After that:

- The background daemon keeps it updated in real time
- Runtime versions are re-checked every 24 hours
- Space calculations update as files change
- Last-used times update from shell history on each launch

---

## The Numbers That Matter

When you present AXAR, these are the numbers that land:

```
Before AXAR:
  "How many tools do you have installed?"  → "I don't know, maybe 10?"
  "When did you last use Java?"            → "I have Java installed??"
  "What's your latest Node version?"       → goes to nodejs.org
  "Why is your disk full?"                 → opens Activity Monitor, still confused
  "How much space is node_modules?"        → no idea
  "How many temp files do you have?"       → never checked

After AXAR (first scan):
  47 tools detected
  12 need updates
  2 are security risks (EOL versions)
  8 tools you installed and never used (274 MB)
  21.6 GB of temp files (safe to clean)
  623 GB of dependencies (73% of project space — fully restorable)
  System health: 67/100 — here's exactly why and how to fix it
```

That transformation — from "I don't know" to "I know everything" — in 40 seconds.

**That is the core of AXAR.**

---

_Document Version: 1.0_
_Author: Aksharbhai Miyani_
_Project: AXAR — the character of your code. the character of you._
