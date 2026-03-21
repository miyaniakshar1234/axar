# Contributing to AXAR

Thank you for your interest in contributing to **AXAR**! This document provides guidelines and information to help you contribute effectively.

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Getting Started](#getting-started)
- [Development Setup](#development-setup)
- [How to Contribute](#how-to-contribute)
- [Pull Request Process](#pull-request-process)
- [Coding Standards](#coding-standards)
- [Commit Message Convention](#commit-message-convention)
- [Reporting Issues](#reporting-issues)

---

## Code of Conduct

By participating in this project, you agree to abide by our [Code of Conduct](CODE_OF_CONDUCT.md). Please read it before contributing.

---

## Getting Started

1. **Fork** the repository on GitHub.
2. **Clone** your fork locally:
   ```bash
   git clone https://github.com/<your-username>/axar.git
   cd axar
   ```
3. **Create a branch** for your changes:
   ```bash
   git checkout -b feature/your-feature-name
   ```
4. **Make your changes**, following the [coding standards](#coding-standards).
5. **Test** your changes thoroughly.
6. **Submit** a pull request.

---

## Development Setup

### Prerequisites

| Tool | Version | Purpose |
|------|---------|---------|
| Rust | ≥ 1.75 | Core engine, TUI, CLI |
| Go | ≥ 1.22 | Telemetry server |
| Zig | ≥ 0.13 | Performance modules |
| Python | ≥ 3.11 | Analytics engine |
| Lua | ≥ 5.4 | Plugin system |
| SQLite | ≥ 3.40 | Data layer |

### Build Steps

```bash
# Build Rust core
cargo build

# Run Rust tests
cargo test

# Build Go telemetry
cd telemetry && go build ./... && cd ..

# Run Python tests
cd python && python -m pytest && cd ..

# Run Zig tests
cd zig && zig test json_parser.zig && cd ..
```

---

## How to Contribute

### Types of Contributions

- **🐛 Bug Fixes** — Fix issues, improve error handling, resolve edge cases
- **✨ Features** — New functionality, modules, or integrations
- **📝 Documentation** — README improvements, code comments, guides
- **🧪 Tests** — Unit tests, integration tests, benchmarks
- **🎨 Refactoring** — Code cleanup, performance improvements, architecture
- **🌍 Localization** — Translations and internationalization

### Areas of Interest

| Area | Language | Description |
|------|----------|-------------|
| Core Engine | Rust | File scanning, workspace management, TUI |
| Performance | Zig | Memory management, parsing, networking |
| Telemetry | Go | Health monitoring, metrics, REST API |
| Analytics | Python | Code analysis, reports, dependency graphing |
| Plugins | Lua | DSL rules, data pipelines, state machines |
| Data Layer | SQL | Migrations, analytics views, compliance |

---

## Pull Request Process

1. **Ensure all tests pass** before submitting.
2. **Update documentation** if your change affects the public API.
3. **Follow the commit convention** described below.
4. **Fill out the PR template** completely.
5. **Request review** from a maintainer.
6. **Address review feedback** promptly.

### PR Checklist

- [ ] Tests pass locally (`cargo test`, `go test ./...`)
- [ ] Code follows project style guidelines
- [ ] Documentation updated (if applicable)
- [ ] No unresolved merge conflicts
- [ ] Commit messages follow convention
- [ ] PR description explains the "why" not just the "what"

---

## Coding Standards

### Rust
- Follow [Rust API Guidelines](https://rust-lang.github.io/api-guidelines/)
- Use `rustfmt` for formatting
- Use `clippy` for linting: `cargo clippy -- -D warnings`
- Write doc comments for all public items

### Go
- Follow [Effective Go](https://go.dev/doc/effective_go)
- Use `gofmt` for formatting
- Use `golint` and `go vet` for linting
- Write godoc comments for exported functions

### Zig
- Follow [Zig Style Guide](https://ziglang.org/documentation/master/#Style-Guide)
- Prefer comptime over runtime when possible
- Write thorough tests using `std.testing`

### Python
- Follow [PEP 8](https://peps.python.org/pep-0008/)
- Use type hints (PEP 484) for all function signatures
- Use `black` for formatting, `ruff` for linting
- Write docstrings for all public functions/classes

### Lua
- Use `local` for all variables
- Use consistent 4-space indentation
- Document functions with `--- @param` annotations

### SQL
- Use uppercase keywords (`SELECT`, `CREATE TABLE`)
- Use meaningful aliases and comments
- Include `IF NOT EXISTS` on all `CREATE` statements

---

## Commit Message Convention

This project follows [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <description>

[optional body]

[optional footer(s)]
```

### Types

| Type | Description |
|------|-------------|
| `feat` | New feature |
| `fix` | Bug fix |
| `docs` | Documentation only |
| `style` | Formatting, no logic change |
| `refactor` | Code restructuring, no behavior change |
| `test` | Adding or updating tests |
| `perf` | Performance improvement |
| `build` | Build system or dependencies |
| `ci` | CI/CD configuration |
| `chore` | Maintenance tasks |

### Scopes

`rust`, `go`, `zig`, `python`, `lua`, `sql`, `docs`, `ci`, `tui`, `cli`, `telemetry`, `plugins`

### Examples

```
feat(rust): add workspace registry with project discovery
fix(go): resolve race condition in health monitor
docs: update README with architecture diagram
test(python): add cache layer eviction tests
refactor(zig): optimize arena allocator block growth
```

---

## Reporting Issues

When reporting a bug, please include:

1. **Environment** — OS, language versions, AXAR version
2. **Steps to reproduce** — Exact commands or actions
3. **Expected behavior** — What you expected to happen
4. **Actual behavior** — What actually happened
5. **Logs/Screenshots** — Any relevant output or screenshots

Use the [bug report template](.github/ISSUE_TEMPLATE/bug_report.md) when creating issues.

---

## Questions?

If you have questions or need guidance:

- Open a [GitHub Discussion](https://github.com/miyaniakshar1234/axar/discussions)
- Check existing [issues](https://github.com/miyaniakshar1234/axar/issues)

Thank you for helping make AXAR better! 🚀
