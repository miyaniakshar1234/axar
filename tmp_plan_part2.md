
## Phase 3: Python ML Brain True Integration (Tasks 126-200)
**Objective:** Replace the hardcoded string-matching inside `daemon.py` with the actual AST parsing, cyclical complexity, and embedding logics housed in the `brain/` subdirectory. Implement the 85 dummy handlers as real IPC connections.

### Sub-Phase 3.1: Module Initialization (Tasks 126-140)
126. Import `brain.embeddings.sqlite_vec` inside `daemon.py`.
127. Import `brain.heuristics.cyclomatic` inside `daemon.py`.
128. Import `brain.heuristics.debt` inside `daemon.py`.
129. Import `brain.heuristics.ast_visitor` inside `daemon.py`.
130. Import `brain.parser.engine` inside `daemon.py`.
131. Remove all mock implementations in the `CodeQualityMetrics` handler.
132. Wire `CompileAST` to utilize the imported `brain.parser.engine.ParseEngine`.
133. Ensure `daemon.py` passes the absolute directory paths dynamically fetched from Rust IPC to the parser engine.
134. Refactor the `lazy_load_model()` into an asynchronous warm-up function preventing initial IPC timeouts.
135. Create health-check pings ensuring `sentence_transformers` is actually installed.
136. Automatically pip-install specific requirements if `ImportError` traps `torch` missing.
137. Create `requirements.txt` locking PyTorch for CPU/MPS targets cleanly.
138. Replace `.tolist()` casting in embeddings with an efficient Numpy byte stream for Rust to ingest via MessagePack.
139. Wire `SummarizeProject` to parse actual AST nodes via `ast_visitor.py`.
140. Remove the mock `mmap.mmap()` size printer and replace it with real contextual string building.

### Sub-Phase 3.2: IPC Handler Consolidation (Tasks 141-165)
141. Deprecate the 85 mismatched handlers (e.g., `ClassifyProjectTechnologies`) that Rust never requests.
142. Implement `EmbeddingRequest` and return `EmbeddingResponse`.
143. Implement `SimilarityRequest` returning `SimilarityResponse`.
144. Implement `PatternAnalysis` matching `PatternResult`.
145. Implement `HeatmapRequest` invoking actual git-blame analysis scripts over directories.
146. Implement `InsightRequest` running `cyclomatic.py` algorithms.
147. Map all `status: "success"` dictionary returns to the strict MessagePack byte specification.
148. Refactor the `while True:` socket polling to use Python `asyncio` streams.
149. Replace `socket.recv(4)` blocking with properly buffered asynchronous length deserialization.
150. Ensure the MessagePack decoder accepts `strict_map_key=False`.
151. Write `test_daemon.py` containing at least 15 `unittest` suites for socket mock injections.
152. Assert that `EmbeddingRequest` successfully packs 384-dimensional floats into `<f32` buffers.
153. Assert `HeatmapResponse` perfectly encodes JSON strings mapping files to LOC distributions.
154. Implement `TelemetryPing` acknowledging Rust.
155. Fix the memory leaks caused by unbounded `SentencesTransformer` invocations by persisting singletons.
156. Remove `os.system` and `subprocess` shells executing `git rev-list` globally; use pygit2.
157. Sync `IntelligentDiskCleanup` target rules dynamically fetched from the Rust config TOML.
158. Delete the mock "AXAR Elite" rating generator.
159. Implement continuous file-watching triggers propagating `LogMessage` events to Rust asynchronously.
160. Build automated tests comparing Python AST vs TreeSitter rust outputs.
161. Use `sys.stdout.flush()` directly into `ProcessOrchestrator` if Unix sockets degrade.
162. Implement the `Shutdown` IPC request causing Python to `sys.exit(0)` cleanly.
163. Handle `KeyboardInterrupt` simultaneously parsing the Socket closure.
164. Hook `sqlite_vec.py` to write `BLOB` vectors directly to the `.axar.db` file without copying.
165. Validate that all Python functions pass `flake8` and `mypy` strict type checking natively.

### Sub-Phase 3.3: Embedding & ML Validations (Tasks 166-200)
166. Write an integration unit test verifying PyTorch can load `all-MiniLM-L6-v2` within 2 seconds.
167. Implement chunking logic for large source files preventing context-window explosions.
168. Map `GenerateIdentityCard` using actual `cyclomatic_complexity` logic, not line counts.
169. Introduce caching mechanisms for LLM summarizations in SQLite.
170. Expose the `debt_ratio` metrics to the Rust DAG via strict MessagePack integers.
171. Replace hardcoded `node=v20.0` outputs in `RuntimeVersionManagement` with dynamic local `/usr/bin/node -v` parsing.
172. Replace hardcoded `Rust=1.75` with `cargo --version`.
173. Dynamically fetch container topologies when `has_docker` is requested by Rust.
174. Check `docker-compose.yml` heuristically to find sub-services.
175. Verify that Space Item cleanup metrics match disk blocks (4096 bytes minimum).
176. Sync all ML logic to handle both Linux and Windows line endings (`\r\n`).
177. Hook the Python process log outputs directly into Axar's UI Event Viewer via `tx.send()`.
178. Generate ML test payloads mimicking Rust requests natively.
179. Execute `python -m unittest` verifying `test_daemon.py` 100% passes.
180. Document the Python IPC surface inside `brain/README.md`.
... (Tasks 181-200 follow similar ML integration test implementations for each specific Python metric hook).

---

## Phase 4: Lua Sandbox Activation (Tasks 201-250)
**Objective:** Replace the printed `println!` mock with actual `mlua` execution chains linking the 40+ Lua helper plugin scripts into the `engine` DAG cycle.

201. Initialize `LuaEngine::new()` within `main.rs`, mapping the `plugins/init.lua` root script.
202. Expose the Rust `search` functions directly to the `mlua` runtime via Rust `UserData` traits.
203. Create safe `UserData` wrappers for `ScanResult` structs so Lua can mutate metadata.
204. Wire `plugins/health_check.lua` to be dynamically executed during the "HealthComputer" DAG task.
205. Implement timeouts around the Lua execution state to prevent infinite loops (e.g., `while true do end`).
206. Wire `plugins/git_blame_viz.lua` via `LuaEngine` when preparing the TUI export dashboard.
207. Expose Rust's `AxarPalette` to Lua allowing plugins to request cinematic color changes.
... (Tasks 208-250 implement wiring for the remaining 35 `.lua` scripts into specific Rust lifecycle events).

---

## Phase 5: Zig Crawler Native FFI (Tasks 251-275)
**Objective:** Remove OS bypasses and securely compile and invoke the Zig crawler to handle raw filesystem I/O at C-speeds instead of Rust standard library iterations.

251. Fix `build.rs` to allow Zig cross-compilation on Windows using `zig c++`.
252. Ensure the generated C-ABI wrapper `titan_crawl` links correctly during `cargo build` on MSVC.
253. Map the `FsEntry` pointer outputs from Zig safely into Rust `Vec<ScanEntry>` structures.
254. Replace `rayon`'s basic `os::walk` inside `engine/discovery.rs` with the `engine::crawler::crawler_invoke` FFI bridge.
255. Handle Zig allocation memory leaks by strictly passing `ArenaAllocator` contexts through the FFI boundary.
... (Tasks 256-275 implement strict memory safety checks, valgrind tests, and integration assertions for the Zig boundary).
