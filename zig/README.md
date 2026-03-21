# AXAR Zig Crawler

High-performance filesystem crawler compiled as a C-ABI static library for FFI integration with Rust.

## Structure

```
zig/
└── src/
    ├── core/       # Crawler, FFI exports, event loop, git-diff
    ├── ds/         # Data structures: B-tree, hash map, priority queue, ring buffer
    ├── memory/     # Memory management: arena, pool, mmap, regions
    ├── net/        # Network protocols, sys-net interfaces
    ├── parsers/    # AST, JSON, CLI, HTTP, regex parsers
    └── utils/      # String utilities, compression
```

## Building

Compiled automatically via `build.rs` during `cargo build`:

```bash
zig build-lib zig/src/core/crawler.zig -O ReleaseFast -lc
```
