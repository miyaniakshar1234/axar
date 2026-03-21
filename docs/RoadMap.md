# AXAR — Development Roadmap
> *the character of your code. the character of you.*
> **Created by: Aksharbhai Miyani**

---

## Overview

This roadmap is organized into phases. Each phase has a clear deliverable — something that works, can be demoed, and represents a meaningful step forward. No phase ends without something shippable.

The philosophy: **build the spine first, then add the organs.**

---

## Phase 1 — The Spine (Month 1–2)
*Goal: A working binary that scans your machine and shows something real*

### What Gets Built
- Core Rust binary compiling and running on all three platforms
- Project discovery engine — finds all projects across the machine
- Runtime detection — detects Node, Python, Rust, Go, Java, Ruby versions
- Basic TUI with navigation — home screen, project list, runtime list
- SQLite database layer — stores everything discovered
- Background daemon — watches filesystem for changes
- `curl | sh` installer script for macOS and Linux
- Windows installer (.msi or winget)

### Deliverable
Run `axar` on any machine. See a list of all your projects and all your installed runtimes with version information. Navigate with keyboard. The foundation is solid.

### Success Criteria
- Scans 100 projects in under 60 seconds
- TUI renders correctly in all major terminals
- Binary size under 15MB
- Daemon uses under 5MB RAM
- Installs cleanly via curl installer

---

## Phase 2 — The Intelligence (Month 3)
*Goal: AXAR understands what your projects actually are*

### What Gets Built
- Tree-sitter AST analysis for top 8 languages
- Architecture pattern detection (MVC, REST API, monolith, library, script)
- Code quality scoring engine (0–100 with specific findings)
- Project activity heatmap from git history + file modification times
- Project status classification (active, dormant, abandoned)
- "What to build next" recommendation engine
- Project detail view — the full intelligence screen
- `axar inspect <project>` CLI command

### Deliverable
Press Enter on any project. See: what it is in plain English, its architecture, its quality score with specific issues flagged, an activity heatmap, and a prioritized list of what to build next.

### Success Criteria
- Architecture detection accurate for 90%+ of projects
- Code quality findings have specific file paths and line numbers
- Project summary is accurate and readable for 85%+ of projects
- Project detail view loads in under 2 seconds

---

## Phase 3 — The Brain (Month 4)
*Goal: AXAR gets genuinely intelligent using local AI*

### What Gets Built
- Python brain subprocess with MessagePack IPC over Unix socket
- Local LLM integration via llama-cpp-python (DeepSeek Coder 6.7B)
- Code embedding engine via sentence-transformers
- Developer DNA analytics — language distribution, trends over time
- Developer timeline reconstruction — machine history from evidence
- Behavioral pattern detection — stall points, recurring decisions
- Productivity fingerprint — peak hours, session lengths, best days
- Blind spot detection — architectural patterns never used
- Conversational interface — chat about YOUR specific system
- Developer identity card generator

### Deliverable
AXAR tells you who you are as a developer. The chat interface answers specific questions about your projects and your patterns. The developer card is shareable.

### Success Criteria
- Python brain starts in under 5 seconds
- Chat responses are accurate to actual machine data
- Developer DNA matches developer's self-assessment in user testing
- Identity card exports cleanly as both ASCII and PNG
- Full analytics screen loads in under 3 seconds

---

## Phase 4 — The Power Features (Month 5)
*Goal: The features that solve real daily pain*

### What Gets Built
- Parallel backup engine — the flagship feature
  - Finds all projects across all drives
  - Excludes all restorable dependencies automatically
  - Parallel copy with progress visualization
  - Backup manifest generation
  - Incremental backup (only changed projects)
  - File integrity verification via checksums
- Smart restore engine
  - Reads backup manifest
  - Copies projects to new locations
  - Auto-detects project type
  - Runs correct install command per project
- Space audit engine with full developer context
- Interactive cleaner — walk-through with per-item decisions
- Runtime update manager — one-session update for all tools
- `axar backup`, `axar restore`, `axar clean` CLI commands
- Lua plugin system (mlua embedded)
- 5 built-in plugins: Laravel, Django, Spring Boot, Rails, Next.js detectors

### Deliverable
`axar backup` backs up 100 projects to an external drive in under 10 minutes. `axar restore` restores them with dependencies on a new machine. Space audit shows exactly what to clean with one keypress execution.

### Success Criteria
- Backup achieves 70%+ of raw disk I/O throughput
- Backup of 100 typical projects (with node_modules excluded) completes in under 10 minutes
- Restore correctly identifies project type for 95%+ of projects
- Space savings (excluded dependencies) averaged 65-75% of raw project size
- Plugin system loads and sandboxes Lua scripts correctly

---

## Phase 5 — Polish, Launch, and Beyond (Month 6)
*Goal: Something the world is proud to use*

### What Gets Built
- Go backend API server for telemetry
- Supabase database setup for stats
- Public stats dashboard at axar.dev/stats
- Full documentation website
- 60-second demo video
- Polished onboarding experience (first run, telemetry ask, scan progress)
- Error messages — every error is clear, actionable, never a raw Rust panic
- `axar doctor` — self-diagnostics command
- Performance audit and optimization pass
- Security audit — review all IPC, plugin sandboxing, data handling
- Homebrew formula, apt package, cargo publish
- GitHub repository polish — README with demo GIF, contributing guide, issue templates
- University presentation preparation

### Deliverable
AXAR is publicly launched. The demo video is shared. The GitHub repo is polished. The stats dashboard shows real users. The university presentation is delivered.

### Success Criteria
- Install and first scan works flawlessly on clean machines for all target OSes
- All NFRs from PRD are met
- Public demo video published
- GitHub repo has complete README with demo GIF
- Stats dashboard shows real data
- University presentation delivered successfully

---

## Version 1.x — Post-Launch Enhancements

### v1.1
- Git deep analysis (commit velocity, stale branches, contributor analysis)
- Dependency security audit (CVE scanning across all projects)
- Team mode (aggregate insights for development teams)
- AXAR Wrapped — annual developer year-in-review export

### v1.2
- IDE integrations (VS Code extension, Neovim plugin)
- CI/CD mode (`axar ci` command for quality gates in pipelines)
- Docker inventory with cleanup
- SSH security audit

### v1.3
- AXAR Cloud (optional, encrypted sync across machines)
- AXAR Pro tier launch
- Plugin registry (community plugin discovery)
- Windows improvements (better PowerShell integration)

---

## Version 2.0 — The Next Evolution

- Full semantic codebase search ("find all places I handle authentication")
- Architecture diagram generation in terminal
- Project dependency graph visualization
- Multi-machine developer analytics (with AXAR Cloud)
- AXAR Team leaderboards and aggregate analytics
- Enterprise deployment guide

---

## What NOT to Build (Explicit Exclusions)

These are ideas that were considered and explicitly decided against:

- **Web app version**: Fundamentally incompatible with local-first, privacy-first philosophy
- **Cloud code analysis**: Your code stays on your machine. This is non-negotiable.
- **Automatic code modification**: AXAR observes and suggests. It never changes your code without explicit action.
- **Social features / public profiles**: AXAR is personal intelligence, not social media
- **Integration with GitHub/GitLab API**: Redundant with local git analysis and introduces external dependency
- **Browser extension**: Wrong environment entirely

---

*Document Version: 1.0*
*Author: Aksharbhai Miyani*
*Project: AXAR*
