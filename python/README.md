# AXAR Python ML Brain

The Python subsystem provides machine learning, AST analysis, and heuristic intelligence for the AXAR developer intelligence platform.

## Structure

```
python/
├── brain/            # AST parsing, visitors, analyzers
│   ├── parser/       # Core parsing engine
│   ├── embeddings/   # sqlite-vec vector storage
│   └── heuristics/   # Cyclomatic complexity, debt analysis
├── analysis/         # Static analysis: metrics, dependencies, profiling, type checking
├── ml/               # ML pipelines, metric pipelines, developer card generation
├── core/             # Entry points, async runtime, config, logging, plugin management
├── services/         # Business logic: reports, templates, formatting, workflows
├── infra/            # Infrastructure: ORM, caching, queues, i18n, schema validation
├── tests/            # Unit and integration tests
├── __init__.py
└── README.md
```

## Running

```bash
python -m python.core.main
```

## Dependencies

```bash
pip install -r requirements.txt
```
