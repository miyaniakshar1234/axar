# Phase 05 — Fixes Applied

## Fix 1 — Rust Windows Linker Reliability

- File: `Cargo.toml`
- Change:
  - `rusqlite = "0.39.0"`
  - → `rusqlite = { version = "0.39.0", features = ["bundled"] }`
- Reason:
  - Initial `cargo test` failed on Windows with missing `sqlite3.lib`.
  - Bundled SQLite removes external linker dependency for local build reliability.
- Validation:
  - `cargo test` passes after change.

## Fix 2 — Python Runtime Path in Rust Main Flow

- File: `src/main.rs`
- Change:
  - `brain/daemon.py` → `python/analytics_engine.py`
- Reason:
  - Referenced daemon path did not exist in repository.
  - This caused guaranteed startup warning/failure for Python daemon spawn attempt.
- Validation:
  - Path now resolves to an existing Python module.

## Fix 3 — Go Handler Type Error

- File: `telemetry/handlers/runtimes.go`
- Change:
  - `map[string]f64` → `map[string]float64`
- Reason:
  - Invalid Go type alias caused handler build failure.
- Validation:
  - `go test ./handlers` is now successful (as part of subpackage test run).

## Fix 4 — Go Root Package Harmonization (Partial)

- File: `telemetry/analytics_engine.go`
- Change:
  - `package analytics` → `package telemetry`
- Reason:
  - First root package conflict surfaced by `go test ./...`.
- Validation:
  - Root failure now advances to next mismatch (`backup` package), confirming progress but not full resolution.

## Fix 5 — Clippy Blocking Test Constant

- File: `src/cli/mod.rs`
- Change:
  - test float literal `3.14` replaced with `3.0` in one assertion
- Reason:
  - clippy `approx_constant` denial triggered compile failure under clippy run.
- Validation:
  - `cargo clippy --all-targets` succeeds (warnings only).

