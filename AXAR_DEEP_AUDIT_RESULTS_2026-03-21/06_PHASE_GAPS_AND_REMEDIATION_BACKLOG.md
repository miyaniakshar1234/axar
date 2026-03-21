# Phase 06 — Gaps and Remediation Backlog

## Open Gap A — Go Telemetry Root Package Layout

### Problem

`telemetry/` root mixes multiple package names in one folder (`telemetry`, `backup`, `checker`, `config`, `health`, `indexer`, `scanner`, `scheduler`, `server`, and `main`).

### Impact

- Blocks `go test ./...`
- Blocks `go vet ./...`
- Prevents module-level verification confidence

### Recommended Remediation

1. Move each logical package into its own directory (`telemetry/backup`, `telemetry/checker`, etc.).
2. Keep `main.go` alone under `telemetry/cmd/telemetryd` or equivalent command package.
3. Update imports to use module-relative package paths.
4. Re-run `go test ./...` and `go vet ./...`.

## Open Gap B — Docs Command Surface vs Parser Surface

### Problem

Docs and README mention command groups (`report`, `dashboard`, `plugins`, `telemetry`, `universe`, `timeline`) not currently present as first-class parser commands in `src/cli/parser.rs`.

### Impact

- User expectation mismatch from docs
- Potential broken onboarding path when users follow README examples

### Recommended Remediation

1. Add missing command variants and argument structs in parser.
2. Implement command dispatch behavior (or explicit temporary stubs with consistent output).
3. Add parser tests for every documented command sample.

## Open Gap C — Python Test Discoverability

### Problem

`python -m pytest` collects zero tests because many checks are embedded in module-level `_run_tests()` routines.

### Impact

- CI may report no tests without failing by default
- Lower confidence in future regressions

### Recommended Remediation

1. Introduce `python/tests/` with pytest-style `test_*.py`.
2. Convert core `_run_tests()` coverage into reusable test cases.
3. Add test matrix for key modules (`project_scanner`, `workspace_analyzer`, `report_generator`, `type_checker`).

## Final Completion Verdict

- **Project is substantial and partially complete**, but **not fully complete against all docs promises**.
- Core Rust path is operational and verified.
- Full cross-language completion requires structural telemetry refactor and command-surface alignment.

