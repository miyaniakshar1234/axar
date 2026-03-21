# AXAR Python Brain IPC Surface (`daemon.py`)

The AXAR Python Intelligence Daemon runs asynchronously using Python `asyncio` Streams natively mapping to Rust UNIX Domain Sockets. 

## IPC Wire Specification

1. **Header**: 4-Byte Big-Endian `usize` Length (e.g., `struct.pack('>I', len)`).
2. **Payload**: `msgpack` encoded dictionary mapping strictly to `MessagePayload` Discriminators.

## Exposed Handlers

All requests emit `{"type": "HANDLER_NAME", ...kwargs}` and expect `{"status": "success", ...data}` or `{"status": "error", "message": "ERR"}`.

### `EmbeddingRequest`
Invokes the CPU loaded `all-MiniLM-L6-v2` huggingface tensor.
- **Request**: `{"type": "EmbeddingRequest", "text_blocks": ["fn foo() {}"]}`
- **Response**: `{"status": "success", "vectors": <bytes>}`

### `AstExtractionRequest`
Passes a mapped memory file descriptor for zero-copy parsing.
- **Request**: `{"type": "AstExtractionRequest", "ast_mmap_descriptor": "path_to_mmap"}`
- **Response**: `{"status": "success", "summary": "Analyzed AST..."}`

### `InsightRequest`
Uses native Python `ast` modules to generate Cyclomatic Complexity.
- **Request**: `{"type": "InsightRequest", "scan_path": "/var/axar/target"}`
- **Response**: `{"status": "success", "predicted_expertise": "B_TIER", "cyclomatic_complexity": 4.5, "total_loc": 2300, "technical_debt": 41.2}`

### `PatternAnalysis` / `HeatmapQuery`
Performs `git log --numstat` analysis to project Codebase Heatmaps.
- **Request**: `{"type": "PatternAnalysis", "scan_path": "/var/axar/target"}`
- **Response**: `{"status": "success", "heatmap_loc_metrics": {"src/main.rs": 402}}`

### `IntelligentDiskCleanup`
Uses `math.ceil(size / 4096) * 4096` to perfectly predict freeable OS Blocks across Node and Rust caching architectures.

### `RuntimeVersionManagement`
Subprocesses `node -v`, `cargo --version`, and `sys.executable --version`.

## ML Pipeline Warmup
The Brain gracefully uses `threading.Thread` internally to lazily launch PyTorch on startup, mitigating immediate 5-second connection freezes on `127.0.0.1:49152`.

## Handshake
Send `{"type": "TelemetryPing"}`. Wait for `{"status": "success", "ml_ready": true}` indicating embeddings are active.
