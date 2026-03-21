<p align="center">
  <img src="docs/assets/axar-logo.png" alt="AXAR Logo" width="200" />
</p>

<h1 align="center">AXAR</h1>

<p align="center">
  <strong>The Intelligent Polyglot Workspace Engine</strong><br/>
  <em>A next-generation developer tool that scans, analyzes, and manages your entire software ecosystem.</em>
</p>

<p align="center">
  <a href="#features">Features</a> •
  <a href="#architecture">Architecture</a> •
  <a href="#installation">Installation</a> •
  <a href="#usage">Usage</a> •
  <a href="#tech-stack">Tech Stack</a> •
  <a href="#contributing">Contributing</a> •
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Rust-Systems%20Core-orange?style=flat-square&logo=rust" alt="Rust" />
  <img src="https://img.shields.io/badge/Go-Telemetry%20Server-00ADD8?style=flat-square&logo=go" alt="Go" />
  <img src="https://img.shields.io/badge/Zig-Performance%20Engine-F7A41D?style=flat-square&logo=zig" alt="Zig" />
  <img src="https://img.shields.io/badge/Python-Analytics%20%26%20AI-3776AB?style=flat-square&logo=python" alt="Python" />
  <img src="https://img.shields.io/badge/Lua-Plugin%20System-2C2D72?style=flat-square&logo=lua" alt="Lua" />
  <img src="https://img.shields.io/badge/SQL-Data%20Layer-4479A1?style=flat-square&logo=sqlite" alt="SQL" />
  <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT License" />
</p>

---

## Overview

**AXAR** is a production-grade polyglot workspace engine designed to be the ultimate developer companion. It understands your entire codebase — across every language, every framework, every file — and provides deep intelligence about your projects.

Built with a philosophy of **zero compromise**, AXAR combines the raw performance of systems languages (Rust, Zig) with the flexibility of scripting languages (Python, Lua) and the reliability of battle-tested infrastructure (Go, SQL).

> *"The character of your code. The character of you."*

---

## Features

### 🔍 Intelligent Project Scanning
- Recursive multi-drive workspace discovery
- Language detection for 20+ programming languages
- Framework and build system identification
- File classification (source, test, config, docs, generated)
- SHA-256 file integrity verification

### 📊 Deep Code Analytics
- Cyclomatic and cognitive complexity analysis
- Maintainability index scoring with letter grades
- Code smell detection and technical debt estimation
- Dependency graph analysis with cycle detection
- Test coverage correlation

### 🏗️ Polyglot Architecture
- **Rust Core** — TUI interface, file crawling, workspace management, CLI framework
- **Zig Engine** — High-performance JSON parsing, B-tree indexing, arena allocation, network protocols
- **Go Telemetry** — Configuration server, health monitoring, metrics collection, task scheduling, plugin system
- **Python Analytics** — Async runtime, code metrics, dependency analysis, report generation, caching
- **Lua Plugins** — DSL engine, TUI rendering, data pipelines, state machines, event system
- **SQL Data Layer** — Migration framework, security auditing, performance analytics, compliance governance

### 🛡️ Enterprise Security
- Role-based access control (RBAC) with 6 default roles
- API key management with SHA-256 hashing
- Encrypted secret storage with rotation scheduling
- Threat detection with 8 pattern-based rules
- SOC2/ISO27001/GDPR/HIPAA compliance framework

### 📈 Telemetry & Monitoring
- Real-time health scoring across 10 system components
- Code velocity tracking with heatmap generation
- Build performance analytics with cache optimization
- Developer contribution metrics and productivity scoring
- Anomaly detection with configurable alert thresholds

### 🔌 Extensible Plugin System
- Lua-based DSL for custom rules and transformations
- Event-driven architecture with publish/subscribe bus
- State machine engine for complex workflow automation
- Data pipeline framework with 11 composable operations
- Hot-reloadable configuration with schema validation

---

## Architecture

```
┌─────────────────────────────────────────────────────┐
│                    AXAR TUI (Rust)                   │
│  Dashboard • Scanner • Analytics • Settings          │
├──────────┬──────────┬──────────┬────────────────────┤
│ CLI      │ Template │ Config   │ Workspace           │
│ Framework│ Engine   │ Manager  │ Registry            │
├──────────┴──────────┴──────────┴────────────────────┤
│              Core Engine (Rust + Zig)                │
│  Crawler · Scanner · Backup · DAG · AST Parser      │
├──────────┬──────────┬───────────────────────────────┤
│ Zig      │ Go       │ Python                         │
│ JSON     │ Telemetry│ Analytics · Metrics · Reports  │
│ B-Tree   │ Health   │ Dependencies · Cache · Scanner │
│ Arena    │ Plugins  │ Async Runtime                  │
│ Protocol │ Router   │ Report Generator               │
│ Network  │ Indexer  │ Workspace Manager              │
├──────────┴──────────┴───────────────────────────────┤
│              Lua Plugin Layer                        │
│  DSL Engine · TUI Renderer · Data Pipeline           │
│  State Machine · Config Parser · Event System        │
│  Logger                                              │
├─────────────────────────────────────────────────────┤
│              SQLite Data Layer                        │
│  Migrations · Security Audit · Performance Analytics │
│  Timeline · Data Warehouse · Compliance Framework    │
└─────────────────────────────────────────────────────┘
```

---

## Tech Stack

| Layer | Technology | Purpose |
|-------|-----------|---------|
| **Systems Core** | Rust 1.75+ | TUI, CLI, file I/O, workspace management |
| **Performance Engine** | Zig 0.13+ | JSON parsing, B-tree indexing, memory management |
| **Telemetry Server** | Go 1.22+ | HTTP server, health monitoring, plugin orchestration |
| **Analytics Engine** | Python 3.11+ | Code metrics, reports, dependency analysis |
| **Plugin System** | Lua 5.4+ | DSL rules, data pipelines, state machines |
| **Data Layer** | SQLite 3.40+ | Persistence, analytics, migrations, compliance |

---

## Installation

### Prerequisites

- **Rust** ≥ 1.75 (`rustup install stable`)
- **Go** ≥ 1.22 (`go version`)
- **Zig** ≥ 0.13 (`zig version`)
- **Python** ≥ 3.11 (`python --version`)
- **Lua** ≥ 5.4 (`lua -v`)
- **SQLite** ≥ 3.40 (bundled with rusqlite)

### Build from Source

```bash
# Clone the repository
git clone https://github.com/miyaniakshar1234/axar.git
cd axar

# Build the Rust core
cargo build --release

# Run the application
cargo run --release

# Run tests
cargo test

# Build Go telemetry server
cd telemetry
go build ./...

# Run Python analytics
cd python
python -m pytest
```

### Quick Start

```bash
# Scan your workspace
axar scan ~/projects

# View project health
axar health

# Generate a report
axar report --format markdown --output report.md

# Start the TUI dashboard
axar dashboard
```

---

## Usage

### CLI Commands

```bash
axar scan [PATH]        # Scan a directory for projects
axar health             # Show workspace health summary
axar report             # Generate analytics report
axar dashboard          # Launch interactive TUI
axar config             # Manage configuration
axar backup             # Create workspace backup
axar plugins            # Manage Lua plugins
```

### Configuration

AXAR uses a layered configuration system with the following priority:

1. **Command-line flags** (highest)
2. **Environment variables** (`AXAR_*`)
3. **Config file** (`~/.axar/config.toml`)
4. **Built-in defaults** (lowest)

```toml
# ~/.axar/config.toml
[scan]
max_depth = 10
skip_hidden = true
follow_symlinks = false

[telemetry]
enabled = true
port = 9090

[security]
api_key_rotation_days = 90
audit_retention_days = 365
```

---

## Project Structure

```
axar/
├── src/                    # Rust source code
│   ├── main.rs             # Application entry point
│   ├── engine/             # Core scanning engine
│   ├── storage/            # Database layer
│   ├── tui/                # Terminal user interface
│   ├── cli/                # CLI framework
│   ├── config/             # Configuration management
│   ├── scanner/            # Project scanner
│   ├── template/           # Template engine
│   ├── notify/             # Notification system
│   └── workspace/          # Workspace management
├── zig/                    # Zig modules
│   ├── json_parser.zig     # JSON parser
│   ├── btree.zig           # B-tree implementation
│   ├── arena_allocator.zig # Memory arena
│   ├── string_utils.zig    # String utilities
│   ├── event_loop.zig      # Event loop
│   ├── thread_pool.zig     # Thread pool
│   └── network_protocol.zig# IPC protocol
├── telemetry/              # Go telemetry server
│   ├── config_server.go    # Configuration service
│   ├── health_monitor.go   # Health monitoring
│   ├── metrics_collector.go# Metrics collection
│   ├── task_scheduler.go   # Task scheduling
│   ├── plugin_system.go    # Plugin orchestration
│   ├── project_indexer.go  # Full-text indexing
│   ├── api_router.go       # HTTP routing
│   ├── project_analyzer.go # Code analysis
│   └── backup_service.go   # Backup management
├── python/                 # Python analytics
│   ├── async_runtime.py    # Async task scheduler
│   ├── code_metrics.py     # Code analysis
│   ├── report_generator.py # Report generation
│   ├── dependency_analyzer.py # Dependency graphing
│   ├── project_scanner.py  # Project discovery
│   ├── workspace_manager.py# Workspace management
│   └── cache_layer.py      # Multi-strategy caching
├── plugins/                # Lua plugins
│   ├── dsl_engine.lua      # Domain-specific language
│   ├── tui_renderer.lua    # TUI components
│   ├── data_pipeline.lua   # Data transformation
│   ├── state_machine.lua   # State machine engine
│   ├── config_parser.lua   # Config file parsing
│   ├── event_system.lua    # Event pub/sub bus
│   └── logger.lua          # Structured logging
├── db/                     # SQL migrations & analytics
│   ├── 001-013_*.sql       # Schema migrations
│   ├── 014_procedures.sql  # Stored procedures
│   ├── 015_performance.sql # Performance analytics
│   ├── 016_migration_framework.sql
│   ├── 017_security_audit.sql
│   ├── 018_timeline_analytics.sql
│   ├── 019_data_warehouse.sql
│   └── 020_compliance_framework.sql
├── docs/                   # Documentation
├── tests/                  # Integration tests
├── .github/                # GitHub configuration
│   ├── workflows/          # CI/CD pipelines
│   └── ISSUE_TEMPLATE/     # Issue templates
├── Cargo.toml              # Rust dependencies
├── Makefile                # Build automation
└── README.md               # This file
```

---

## Contributing

We welcome contributions! Please see [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

## Security

For security vulnerabilities, please see [SECURITY.md](SECURITY.md).

## Code of Conduct

This project adheres to a Code of Conduct. See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

## License

This project is licensed under the **MIT License**. See [LICENSE](LICENSE) for details.

---

<p align="center">
  Built with ❤️ by <a href="https://github.com/miyaniakshar1234">Akshar Miyani</a>
</p>
<p align="center">
  <em>"The character of your code. The character of you."</em>
</p>
