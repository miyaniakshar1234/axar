# Changelog

All notable changes to the AXAR project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Added

#### Rust Core
- Workspace registry with multi-drive project discovery and framework detection
- Notification system with 7 severity levels, 10 categories, and thread-safe store
- Template engine with Jinja2-like syntax, variables, loops, includes, and filters
- CLI framework with 8 argument types, subcommand routing, and auto-generated help
- Project scanner engine with file classification and language detection
- Configuration system with layered overrides, schema validation, and env binding

#### Zig Performance Engine
- Event loop system with timer wheel and lock-free event queue
- Generic B-tree implementation with configurable order and range queries
- String utilities including Levenshtein distance, Jaccard similarity, Base64
- Arena allocator with region-based memory management and object pooling
- JSON parser with recursive descent, escape handling, and pretty-print writer
- Thread pool with priority queues, batch processing, and worker statistics
- Binary network protocol with message framing, checksums, and connection state

#### Go Telemetry Server
- Configuration server with layered config, environment overrides, hot-reload
- Backup service with full lifecycle management and manifest handling
- Health monitor with 10 components, 5 built-in checkers, and trend analysis
- Project indexer with TF-IDF search and symbol extraction for 5 languages
- Task scheduler with priority queue, middleware, retry strategies, rate limiting
- Plugin system with 6 types, 7 lifecycle states, and event bus
- Metrics collector with Counter, Gauge, Histogram, Timer, and RateMeter
- API router with regex matching, middleware chain, CORS, auth, rate limiting
- Project analyzer with language detection, complexity analysis, quality scoring

#### Python Analytics
- Asynchronous runtime with TaskScheduler, Promise, EventBus, CircuitBreaker
- Code metrics engine with complexity, code smells, and maintainability scoring
- Report generator supporting Markdown, JSON, HTML, CSV, and Text formats
- Dependency analyzer with DAG, cycle detection, topological sort, license classification
- Project scanner with 18 languages, 15 markers, framework detection, health scoring
- Workspace manager with project registry, persistence, watchers, and statistics
- Multi-strategy caching layer with LRU, LFU, multi-layer, TTL, and decorator

#### Lua Plugin System
- DSL engine with lexer, AST, rule engine, pattern matching, and statistics
- TUI renderer with Braille canvas, progress bars, sparklines, table rendering
- Data pipeline with 11 composable operations, schema validation, aggregators
- State machine engine with hierarchical states, guards, actions, Mermaid export
- Configuration parser supporting TOML, JSON, YAML, INI with schema validation
- Event system with pub/sub bus, middleware, interceptors, mediator pattern
- Structured logger with 6 levels, 5 formatters, 6 handlers, 5 filters

#### SQL Data Layer
- Advanced stored procedures and triggers for auto-classification
- Performance analytics with query profiling and index effectiveness
- Migration framework with version tracking and schema snapshots
- Security audit framework with RBAC, API keys, threat detection, compliance
- Project timeline analytics with velocity tracking and productivity scoring
- Data warehouse with fact/dimension tables and executive dashboards
- Compliance governance framework with 10 standards and gap analysis

#### Project Infrastructure
- Comprehensive `.gitignore` for polyglot workspace
- Professional `README.md` with badges, architecture, and documentation
- MIT License
- `CONTRIBUTING.md` with coding standards and PR process
- `CODE_OF_CONDUCT.md` (Contributor Covenant v2.1)
- `SECURITY.md` with responsible disclosure policy
- GitHub issue templates and PR templates
- CI/CD workflow configuration
- EditorConfig for consistent formatting

---

## [0.1.0] - 2024-12-01

### Added
- Initial AXAR repository with Rust core
- Basic project scanner and file crawler
- SQLite storage layer
- Terminal user interface (TUI) foundation
- Core documentation

---

[Unreleased]: https://github.com/miyaniakshar1234/axar/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/miyaniakshar1234/axar/releases/tag/v0.1.0
