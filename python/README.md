# AXAR Python ML Brain

The Python subsystem provides machine learning, AST analysis, and heuristic intelligence for the AXAR developer intelligence platform.

## Structure

```
python/
├── core/           # Entry points: daemon, main IPC loop
├── services/       # Analytics, scanning, pattern matching
├── brain/
│   ├── parser/     # AST parsing engine
│   ├── embeddings/ # sqlite-vec vector storage
│   └── heuristics/ # Cyclomatic complexity, debt analysis
└── tests/          # Unit and integration tests
```

## Running

```bash
python -m python.core.main
```

## Dependencies

```bash
pip install -r requirements.txt
```
