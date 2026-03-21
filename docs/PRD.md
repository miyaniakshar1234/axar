# AXAR — Product Requirements Document (PRD)
> *the character of your code. the character of you.*
> **Created by: Aksharbhai Miyani**

---

## 1. Product Overview

### 1.1 Product Name
AXAR

### 1.2 Tagline
*the character of your code. the character of you.*

### 1.3 One-Line Description
A terminal-native developer intelligence system that understands your entire machine, every project you've built, and who you are as a developer — running locally, privately, on every OS, as a single binary.

### 1.4 Entry Point
```bash
curl -fsSL axar.dev/install | sh   # primary installation
brew install axar                   # macOS Homebrew
cargo install axar                  # via Cargo
apt install axar                    # Debian/Ubuntu
dnf install axar                    # Fedora/RHEL
axar                                # run after installation
```

---

## 2. Goals and Non-Goals

### 2.1 Goals
- Provide every developer with a complete, accurate, intelligent view of their machine
- Make developer self-knowledge objective and data-driven rather than subjective
- Eliminate the pain of project backup through intelligent automation
- Deliver a TUI experience so visually impressive it redefines expectations for terminal applications
- Run entirely locally with no mandatory cloud dependency
- Work identically on Windows, macOS, and all major Linux distributions
- Ship as a single binary with zero required dependencies

### 2.2 Non-Goals
- AXAR is not a code editor or IDE
- AXAR is not a replacement for version control (git)
- AXAR is not a deployment tool
- AXAR is not a cloud-first product — local is the foundation
- AXAR does not modify your code without explicit permission
- AXAR does not require internet access for core features

---

## 3. User Stories

### 3.1 Discovery and Orientation

**US-001**: As a developer with projects scattered across my machine, I want to see all my projects in one place regardless of where they are stored, so I can have a complete picture of my work.

**US-002**: As a developer opening an old project, I want AXAR to tell me what this project is, what stack it uses, and what state it was left in, so I don't have to spend 20 minutes reverse-engineering my own code.

**US-003**: As a developer on a new machine, I want AXAR to scan everything and give me a complete orientation in under 1 minute, so I immediately understand the environment I'm working in.

### 3.2 Code Intelligence

**US-004**: As a developer, I want to see the architecture pattern of each project (MVC, microservices, monolith, etc.) automatically detected, so I can understand how my codebase is structured.

**US-005**: As a developer, I want to see a code quality score for each project with specific findings and their locations, so I know exactly what needs improvement.

**US-006**: As a developer, I want to see what is missing or incomplete in each project with a prioritized list of next steps, so I know what to build next.

**US-007**: As a developer, I want to compare my architecture and code quality across all my projects over time, so I can see whether my engineering is improving.

### 3.3 Developer Identity and Analytics

**US-008**: As a developer, I want to see my language distribution across all projects with trend lines showing how it has changed over years, so I understand my technical identity.

**US-009**: As a developer, I want to see my productivity fingerprint — when I work, how long my sessions are, which days I'm most productive — derived from actual filesystem activity, not self-reporting.

**US-010**: As a developer, I want to see my recurring behavioral patterns — the places I stall, the types of features I never finish, the decisions I repeat — so I can address them intentionally.

**US-011**: As a developer, I want to see my technical blind spots — architectural patterns and technologies I have never used — so I know what to learn next.

**US-012**: As a developer, I want to export a beautiful developer identity card showing my stats, languages, and fingerprint, so I can share it professionally and personally.

### 3.4 Space Management

**US-013**: As a developer with a full disk, I want to see a context-aware breakdown of what is consuming my space — not just sizes but what the files ARE and whether they can be safely removed.

**US-014**: As a developer, I want to walk through an interactive cleanup process where AXAR shows me each candidate for deletion with full context (what is it, how old is it, is it safe to delete) and I make each decision, so I can reclaim space confidently.

**US-015**: As a developer, I want AXAR to identify which node_modules, Python venvs, Rust build artifacts, and other restorable dependencies are consuming space across all my projects simultaneously.

### 3.5 Backup and Restore

**US-016**: As a developer wanting to back up my projects, I want AXAR to find all my projects automatically across all locations, exclude all restorable dependencies, and copy everything to my external drive in parallel, so backing up takes minutes instead of hours.

**US-017**: As a developer setting up a new machine from a backup, I want AXAR to restore all my projects and automatically run the correct dependency installation command for each project type, so I am fully operational without manual steps.

**US-018**: As a developer, I want to choose which projects to include or exclude from backup, filter by activity level, and configure which dependency patterns to skip, so I have full control.

**US-019**: As a developer, I want to see a clear summary showing how much space I saved by excluding dependencies and how long the backup took, so I understand the value of the operation.

### 3.6 Runtime Management

**US-020**: As a developer, I want to see all runtimes installed on my machine, their current versions, the latest available versions, and when I last used each one, in a single unified view.

**US-021**: As a developer, I want to update all outdated runtimes with a single interactive session rather than visiting each tool's website and running separate commands.

**US-022**: As a developer, I want AXAR to warn me when a project requires a runtime version that conflicts with what I have installed.

### 3.7 Project Running

**US-023**: As a developer, I want to launch any project from AXAR with a single keypress without having to cd into the directory or remember the start command.

**US-024**: As a developer, I want AXAR to detect the correct start command for any project automatically — npm run dev, python main.py, cargo run, go run main.go — without configuration.

### 3.8 Conversational Interface

**US-025**: As a developer, I want to ask AXAR questions about my specific system and projects in natural language and receive accurate answers based on real data, not generic advice.

**US-026**: As a developer, I want to ask AXAR "which of my projects is closest to being shippable?" and receive a specific, reasoned answer based on actual code analysis.

**US-027**: As a developer, I want to ask AXAR "what should I learn next?" and receive a recommendation based on my actual skill gaps, not generic suggestions.

---

## 4. Functional Requirements

### 4.1 Project Discovery Engine

**FR-001**: AXAR MUST scan all mounted drives and common project locations to find every project on the machine.

**FR-002**: AXAR MUST detect projects by identifying language-specific markers: package.json (Node), Cargo.toml (Rust), go.mod (Go), requirements.txt/pyproject.toml (Python), pom.xml (Java), composer.json (PHP), Gemfile (Ruby), and others.

**FR-003**: AXAR MUST remember discovered projects in a local SQLite database and update the index when files change via the background daemon.

**FR-004**: AXAR MUST classify each project by: primary language, framework, project type (web app, CLI tool, library, script, research), and activity status (active, dormant, abandoned).

**FR-005**: AXAR MUST display all projects in a navigable TUI list with sorting by: last opened, size, language, activity, health score.

**FR-006**: AXAR MUST support fuzzy search across all projects by name, language, and description.

### 4.2 Code Intelligence Engine

**FR-007**: AXAR MUST parse source code using Tree-sitter to build an Abstract Syntax Tree for any supported language.

**FR-008**: AXAR MUST detect architectural patterns: MVC, service layer, monolith, REST API, microservice, event-driven, repository pattern, and others.

**FR-009**: AXAR MUST generate a plain-English description of what each project does, derived from code analysis — not from README or comments alone.

**FR-010**: AXAR MUST calculate a code quality score (0–100) for each project based on: naming consistency, code duplication, complexity metrics, test coverage presence, error handling consistency, and documentation coverage.

**FR-011**: AXAR MUST identify specific code quality issues with file paths and line numbers: duplicated logic, inconsistent patterns, missing error handling, incomplete implementations, security risks.

**FR-012**: AXAR MUST generate a prioritized "what to build next" list based on detected incomplete implementations, missing patterns, and identified risks.

**FR-013**: AXAR MUST generate a project activity heatmap derived from git commit history and file modification times.

### 4.3 Developer Analytics Engine

**FR-014**: AXAR MUST calculate language distribution across all projects weighted by lines of code, project count, and recency.

**FR-015**: AXAR MUST reconstruct a developer timeline from: git commit dates, file creation dates, tool installation dates from shell history, and package install records.

**FR-016**: AXAR MUST detect recurring behavioral patterns by analyzing: project abandonment points, technology repetition, feature completion rates, and work session patterns.

**FR-017**: AXAR MUST calculate a productivity fingerprint from: file modification timestamps across all projects, showing peak hours, peak days, average session length, longest session.

**FR-018**: AXAR MUST identify technical blind spots by comparing the developer's project portfolio against a comprehensive taxonomy of software architecture patterns and technologies.

**FR-019**: AXAR MUST generate an exportable developer identity card in both terminal-renderable ASCII and PNG format.

### 4.4 Space Management Engine

**FR-020**: AXAR MUST perform a space audit categorizing all disk usage by: project dependencies, build artifacts, cache files, unused projects, media files, and other categories — with full developer context.

**FR-021**: AXAR MUST identify all restorable dependency directories: node_modules, .venv, venv, target/, __pycache__, .gradle, build/, dist/, .next/, out/, .nuxt/, vendor/.

**FR-022**: AXAR MUST present an interactive cleanup interface showing each candidate with: size, age, project association, safety assessment, and restoration instructions.

**FR-023**: AXAR MUST never delete anything without explicit user confirmation. Every deletion must show exactly what will be removed.

### 4.5 Backup Engine

**FR-024**: AXAR MUST discover all projects across all drives and locations before backup, presenting a complete list for confirmation.

**FR-025**: AXAR MUST perform backup using a parallel copy engine that reads from multiple source projects simultaneously.

**FR-026**: AXAR MUST exclude all detected dependency directories during the copy operation — never copying them in the first place, not deleting them from source.

**FR-027**: AXAR MUST generate a backup manifest in the destination: a JSON file recording every project backed up, its source location, its type, and the restoration command needed.

**FR-028**: AXAR MUST display real-time backup progress: projects completed, current project, speed in GB/min, space saved vs raw size, estimated time remaining.

**FR-029**: AXAR MUST support incremental backup: only copying projects that have changed since the last backup, using git status and file modification times to determine changes.

**FR-030**: The restore engine MUST read the backup manifest, copy all projects to specified destinations, detect each project's type, and run the appropriate dependency installation command automatically.

### 4.6 Runtime Management Engine

**FR-031**: AXAR MUST detect all installed runtimes by checking: PATH, common installation directories, version managers (nvm, pyenv, rustup, gvm, rbenv, etc.), and system package managers.

**FR-032**: AXAR MUST check latest available versions for all detected runtimes by querying official version APIs.

**FR-033**: AXAR MUST record last-used timestamps for each runtime by analyzing shell history and file access patterns.

**FR-034**: AXAR MUST support one-session update of multiple runtimes with individual confirmation per tool.

### 4.7 Background Daemon

**FR-035**: AXAR MUST include a background daemon that starts on system boot and watches the filesystem for changes to project directories.

**FR-036**: The daemon MUST update the SQLite index when projects are created, modified, or deleted.

**FR-037**: The daemon MUST use less than 5MB of RAM during normal operation.

**FR-038**: The daemon MUST use OS-native file watching APIs: inotify (Linux), FSEvents (macOS), ReadDirectoryChangesW (Windows).

### 4.8 Conversational Interface

**FR-039**: AXAR MUST include a conversational interface that answers questions about the user's specific system using data from the local database.

**FR-040**: The conversational interface MUST use a local AI model by default with no data leaving the machine.

**FR-041**: The conversational interface MUST have access to: all project data, code quality findings, developer analytics, space information, and runtime state.

**FR-042**: AXAR MUST support an optional cloud AI mode (Claude API) for deeper analysis, with explicit user opt-in and clear labeling when cloud is being used.

### 4.9 Telemetry and Analytics Backend

**FR-043**: AXAR MUST ask for telemetry permission on first run with a clear explanation of exactly what is collected.

**FR-044**: Telemetry data MUST be limited to: OS type, architecture, AXAR version, feature used, country (from IP, not stored in database), timestamp. Nothing personal. Nothing from user's code or projects.

**FR-045**: AXAR MUST maintain a public stats dashboard at axar.dev/stats showing: total runs, unique machines, countries, most used features — updated in real time.

---

## 5. Non-Functional Requirements

### 5.1 Performance

**NFR-001**: Initial full scan of a machine with 100 projects MUST complete in under 60 seconds.

**NFR-002**: AXAR TUI MUST achieve 60fps rendering with no perceptible lag on keyboard input.

**NFR-003**: The background daemon MUST respond to filesystem changes within 500ms.

**NFR-004**: Parallel backup engine MUST achieve at least 80% of the raw disk I/O throughput available — no artificial bottlenecks.

**NFR-005**: AXAR binary MUST use less than 50MB of RAM during normal TUI operation.

**NFR-006**: AXAR daemon MUST use less than 5MB of RAM.

**NFR-007**: AXAR MUST start (from binary launch to interactive TUI) in under 500ms after first scan.

### 5.2 Compatibility

**NFR-008**: AXAR MUST run on macOS 12+, Windows 10+, Ubuntu 20.04+, Fedora 35+, Arch Linux, and any other Linux distribution with glibc 2.31+.

**NFR-009**: AXAR MUST support x86_64 and ARM64 architectures on all platforms.

**NFR-010**: AXAR MUST work correctly in: macOS Terminal, iTerm2, Windows Terminal, PowerShell, CMD, GNOME Terminal, Konsole, Alacritty, Kitty, WezTerm, tmux, and screen.

**NFR-011**: AXAR MUST degrade gracefully in terminals without true color support, falling back to 256-color or 16-color modes.

**NFR-012**: AXAR MUST work correctly over SSH sessions including those without PTY allocation for non-interactive operations.

### 5.3 Privacy and Security

**NFR-013**: All code analysis MUST happen locally. Source code MUST never be transmitted to any remote server.

**NFR-014**: The local SQLite database MUST be stored in a user-accessible location (~/.axar/axar.db) and MUST be deletable by the user at any time.

**NFR-015**: Telemetry MUST be strictly opt-in. AXAR with telemetry declined MUST function identically to AXAR with telemetry enabled.

**NFR-016**: AXAR MUST never store or transmit: source code, file contents, API keys, environment variables, or any personally identifiable information.

### 5.4 Reliability

**NFR-017**: AXAR MUST handle corrupted or unreadable files gracefully without crashing.

**NFR-018**: AXAR MUST handle projects with unusual or invalid package.json / Cargo.toml / go.mod files without crashing.

**NFR-019**: The backup engine MUST verify each copied file's integrity using checksums and report any failures.

**NFR-020**: AXAR MUST be restartable at any point during a backup operation and resume from where it left off.

### 5.5 Accessibility

**NFR-021**: All TUI navigation MUST be fully keyboard-operable. No mouse required.

**NFR-022**: AXAR MUST include a --no-color flag for environments where color is not appropriate.

**NFR-023**: AXAR MUST include a --plain flag for fully non-interactive, text-only output suitable for piping and scripting.

---

## 6. UI/UX Requirements

### 6.1 Visual Design Principles

**UX-001**: The TUI MUST feel native to the terminal — not like a web app rendered in a terminal, but like something that belongs there.

**UX-002**: Every screen MUST have a clear hierarchy: what is important, what is secondary, what is contextual help.

**UX-003**: Colors MUST be used semantically: green for healthy/good, yellow for warning/attention needed, red for critical/dangerous, blue for informational, gray for secondary content.

**UX-004**: The interface MUST be navigable by any developer who has never seen AXAR before within 30 seconds — discoverable without documentation.

### 6.2 Navigation

**UX-005**: Global keyboard shortcuts MUST be consistent across all screens: `?` for help, `q`/`ESC` for back, `h/j/k/l` and arrow keys for navigation, `/` for search, `Enter` for select.

**UX-006**: The current location within AXAR MUST always be visible in the breadcrumb header: `◈ axar › projects › my-startup`.

**UX-007**: Every destructive action (delete, overwrite, remove) MUST require explicit confirmation showing exactly what will be affected.

### 6.3 Information Density

**UX-008**: The default view MUST show the most important information without overwhelming — progressive disclosure for details.

**UX-009**: Charts and graphs MUST use Unicode block characters and Braille patterns to achieve maximum resolution in terminal.

**UX-010**: Numbers MUST always be contextualized — not just "23GB" but "23GB across 847 projects — 71% is node_modules".

---

## 7. Data Model

### 7.1 Core Entities

```
Machine
  - id, hostname, os, arch, first_seen, last_scanned

Project
  - id, path, name, primary_language, framework, type
  - health_score, quality_score, size_bytes, code_size_bytes
  - last_opened, last_modified, created_at, git_initialized
  - summary, architecture_pattern, status (active/dormant/abandoned)

ProjectFile
  - id, project_id, path, language, line_count, last_modified

CodeIssue
  - id, project_id, file_path, line_number, severity, type, description

Runtime
  - id, name, version, latest_version, install_path, last_used

SpaceItem
  - id, path, type, size_bytes, restorable, associated_project_id

BackupSession
  - id, started_at, completed_at, destination, projects_backed_up
  - total_size, excluded_size, status

BackupEntry
  - id, session_id, project_id, source_path, dest_path, restore_command

DeveloperStat
  - id, period (day/week/month), language, lines_written
  - projects_touched, peak_hour, session_count, avg_session_minutes

TelemetryPing (sent to backend, anonymized)
  - os, arch, version, feature_used, country_code, timestamp
```

---

## 8. Error Handling

**EH-001**: AXAR MUST provide clear, actionable error messages — never raw Rust panic messages to the user.

**EH-002**: Scan failures on individual files or projects MUST be logged internally and reported as a summary, not individual errors that interrupt the flow.

**EH-003**: Network failures (version checking, telemetry) MUST fail silently or with a non-blocking notice. AXAR MUST work fully offline.

**EH-004**: Backup failures on individual files MUST be logged and reported in the completion summary without aborting the entire backup.

---

## 9. Localization

**L10N-001**: All user-facing strings MUST be externalized for future localization.

**L10N-002**: Numbers MUST use locale-appropriate formatting for file sizes, durations, and counts.

**L10N-003**: The initial release will be English-only with localization infrastructure in place for future languages.

---

## 10. Release Criteria

### Alpha (Internal)
- Project discovery working on all three platforms
- Basic TUI navigation functional
- Runtime detection working

### Beta (Limited Public)
- Code intelligence for top 5 languages
- Developer analytics basic features
- Backup engine functional
- Telemetry infrastructure live

### 1.0 (Public Launch)
- All Tier 1 features complete and tested
- Performance requirements met
- Works on all target platforms and terminals
- Public stats dashboard live
- Documentation complete
- Demo video published

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*
