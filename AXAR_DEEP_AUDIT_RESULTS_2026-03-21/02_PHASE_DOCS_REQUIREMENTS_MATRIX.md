# Phase 02 — Documentation Requirements Matrix

## Source Documents Used for Requirement Extraction

- `docs/CommandDesign.md`
- `docs/PRD.md`
- `docs/CompleteStack.md`
- `docs/Parallelengine.md`
- `docs/BackupEngine.md`
- `docs/IPCDesign.md`
- `docs/Developercard_&_Visualdesign.md`
- `README.md`

## Requirement Matrix (Condensed)

| Area | Documentation Expectation | Current Code Evidence | Status |
|---|---|---|---|
| CLI core | Commands like `version/status/projects/health/backup/restore/clean/update/doctor/export/scan/config/identity/run/ask` | Present in Rust parser command enum and parse dispatch | Implemented |
| CLI extra commands in docs | `report`, `dashboard`, `plugins`, `telemetry`, `universe`, `timeline` appear in docs/README references | Not represented as first-class Rust parser commands | Gap |
| Non-interactive JSON output patterns | Mentioned repeatedly in docs (`--json`) | Global options include JSON mode; command parser supports global json flag | Partial |
| Rust↔Python startup flow | Main runtime expects Python daemon process | Startup path pointed to non-existing file before fix; now points to existing python module path | Fixed |
| Rust test baseline | Core tests should execute | `cargo test` passes after dependency adjustment | Implemented |
| Rust linting | Clippy referenced by security guidance | `cargo clippy --all-targets` runs successfully, warnings remain | Implemented with warnings |
| Go telemetry validation | Telemetry module expected to build/test as stack component | `go test ./...` fails due package-layout conflicts in telemetry root | Gap |
| Python validation | pytest suggested in readme | `python -m pytest` runs but collects zero tests | Gap (test discovery) |
| Python internal self-tests | multiple modules include direct `_run_tests` blocks | `python test_runner.py` passes for that module | Partial |
| Docs directory completeness | `docs/` heavily referenced from code comments | Documents exist and are present in repository | Implemented |

## Key Consistency Observations

1. The repository has extensive implementation breadth across all documented technology layers.
2. The command surface in docs is broader than currently wired parser commands.
3. Validation posture differs by language:
   - Rust: testable and passing.
   - Go: structural package conflict at telemetry root.
   - Python: internal tests exist but are not organized as pytest-discoverable test suite.

