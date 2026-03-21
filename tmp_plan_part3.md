
## Phase 6: Complete Database Synchronization (Tasks 276-350)
**Objective:** Replace the tiny 4-table runtime DB implementation with the full 19-table specification defined in the 43 migrations, fully wiring the SQLite rust components.

276. Delete legacy tables from `src/storage/db.rs` ensuring zero remaining references.
277. Wire the `IntegrityReport` directly when validating the DB path to avoid `SQLITE_CORRUPT` failures.
278. Add triggers in Rust translating `rusqlite` row returns into `axar::models::ProjectFile`.
279. Bind the recursive CTEs from `008_recursive_paths.sql` natively into the Rust `ProjectQuery` filters.
280. Integrate FTS5 (Full-Text Search) pragmas in connection initialization for instant codebase searching.
... (Tasks 281-350 implement every single database table CRUD operation strictly matching the SQL definitions: `code_issue`, `telemetry_ping`, `backup_session`, `developer_dna`, etc., mapping them to Serde JSON structs for IPC).

---

## Phase 7: Unified Configuration & Exporter (Tasks 351-400)
**Objective:** Ensure TOML configurations properly influence the UI, Python brain, and Go Telemetry, passing attributes via IPC successfully.

351. Hook `config/manager.rs` into the filesystem watcher for `~/.config/axar.toml`.
352. Parse `theme=dark` strings translating perfectly into `theme::AxarPalette` generation.
353. Wire `BackupEngine` to natively detect `.axarignore` configs in local sub-projects.
354. Replace JSON-embedded HTML strings in Export Module with fully-typed Tera templates.
355. Ensure `HtmlExporter` natively pulls the syntax-highlighting styles dictated by `axar.toml`.
... (Tasks 356-400 map every configuration key natively into the execution engines preventing default-fallbacks).

---

## Phase 8: E2E Integration Testing Pipeline (Tasks 401-450)
**Objective:** Validate that Rust, Go, Python, Zig, and Lua correctly communicate, ensuring 80+ existing tests and 400 new ones pass successfully without "Ghost Code".

401. Write `test_e2e_python_ipc.rs` simulating an actual `EmbeddingRequest` and waiting for Python's JSON bytes.
402. Write `test_e2e_go_telemetry.rs` verifying websocket push/pull states under heavy load using mock-clients.
403. Write `test_lua_sandbox.rs` executing arbitrary mathematical functions proving isolation boundaries.
404. Write `test_dag_cycle_failure.rs` proving dependency failures trigger "Skip" statuses.
405. Integrate the 13 `cli::tests` with the actual initialized TUI terminal environments using headless frame buffers.
... (Tasks 406-450 script automated CI actions (GitHub Actions) executing all language testing permutations across Ubuntu, Windows, and MacOS environments).

---

## Phase 9: Final Finalization & Build (Tasks 451-500)
**Objective:** Ensure the AXAR binary builds cleanly across targets and accurately executes the PRD "Single-Binary" constraints correctly embedding auxiliary assets.

451. Include the `plugins/*.lua` folder using `include_bytes!` generating a fully standalone executable.
452. Package the Python dependencies cleanly bypassing environmental dependency hell (e.g., PyInstaller/PyOxidizer).
453. Build the Go telemetry agent into a statically linked `axar-telemetry` lib natively invocable through Rust.
454. Ensure `cargo doc` outputs 100% successful warnings covering all linked ghost code documentation.
455. Optimize SQLite settings natively via PRAGMAs achieving <50ms query loads under 1 million rows.
... (Tasks 456-500 establish the production build caching, final memory-leak audits, fuzz testing protocols, and version 1.0.0 stamping processes).
