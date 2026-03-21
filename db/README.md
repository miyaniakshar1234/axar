# AXAR Database Migrations

Production-grade SQLite schema with 39 versioned migrations covering 19+ tables.

## Structure

```
db/
└── migrations/
    ├── 001_core_schema.sql          # Core tables: machine, drive, project
    ├── 002_views.sql                # Materialized views
    ├── 003_triggers.sql             # Audit triggers, auto-timestamps
    ├── 004_pragma_audits.sql        # PRAGMA diagnostics
    ├── 005_analytics.sql            # Developer DNA analytics
    ├── 006_backup.sql               # Backup manifests & checksums
    ├── 007_search.sql               # FTS5 full-text search indexes
    ├── 008_audit.sql - 039_time_series.sql  # Extended schemas
    └── ...
```

## Usage

Migrations are loaded via `include_str_stub()` in `src/db/mod.rs` and executed sequentially during database initialization.
