# AXAR Lua Plugin System

Sandboxed Lua scripts extending AXAR's core functionality via the `mlua` runtime.

## Structure

```
plugins/
├── core/       # Init, logger, profiler, caching, HTTP router
├── config/     # Configuration loading, parsing, management
├── data/       # Data mapping, pipelines, serialization, SQL composition
├── engine/     # FSM, DSL, diff, validation, task runner, state machines
├── events/     # Event bus, emitter, pub/sub messaging
├── git/        # Git blame visualization, git stats
├── health/     # Health checks, security audits
├── linting/    # Lint crawling, debt scanning
├── security/   # Sandboxing, permission systems, jailing
└── ui/         # TUI rendering, template rendering, auto-formatting
```

## Usage

Plugins are embedded into the binary via `include_bytes!` in `src/plugins.rs` and loaded dynamically through the `mlua` engine during runtime.
