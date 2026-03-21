-- ============================================================================
-- AXAR SQL — Migration Framework and Version Control
-- From CompleteStack.md: "Database migration system with version tracking"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Migration Tracking System
-- ============================================================================

CREATE TABLE IF NOT EXISTS schema_migration (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    version TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    description TEXT DEFAULT '',
    checksum TEXT NOT NULL, -- SHA-256 of migration SQL
    applied_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    execution_time_ms INTEGER DEFAULT 0,
    applied_by TEXT DEFAULT 'system',
    rollback_sql TEXT DEFAULT '', -- SQL to undo this migration
    status TEXT NOT NULL DEFAULT 'applied' CHECK (status IN ('pending', 'applied', 'rolled_back', 'failed')),
    batch_number INTEGER NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS idx_migration_version ON schema_migration(version);
CREATE INDEX IF NOT EXISTS idx_migration_status ON schema_migration(status);
CREATE INDEX IF NOT EXISTS idx_migration_batch ON schema_migration(batch_number);

-- ============================================================================
-- 2. Migration Lock Table (prevent concurrent migrations)
-- ============================================================================

CREATE TABLE IF NOT EXISTS migration_lock (
    id INTEGER PRIMARY KEY DEFAULT 1,
    locked INTEGER NOT NULL DEFAULT 0,
    locked_at TEXT DEFAULT NULL,
    locked_by TEXT DEFAULT NULL,
    lock_expires_at TEXT DEFAULT NULL,
    CHECK (id = 1)
);

INSERT OR IGNORE INTO migration_lock (id, locked) VALUES (1, 0);

-- ============================================================================
-- 3. Schema Snapshot History
-- ============================================================================

CREATE TABLE IF NOT EXISTS schema_snapshot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    snapshot_version TEXT NOT NULL,
    table_count INTEGER NOT NULL DEFAULT 0,
    view_count INTEGER NOT NULL DEFAULT 0,
    index_count INTEGER NOT NULL DEFAULT 0,
    trigger_count INTEGER NOT NULL DEFAULT 0,
    total_rows INTEGER NOT NULL DEFAULT 0,
    schema_hash TEXT NOT NULL, -- Hash of all SQL definitions
    captured_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    metadata TEXT DEFAULT '{}' -- JSON extra info
);

-- ============================================================================
-- 4. Migration Dependency Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS migration_dependency (
    migration_version TEXT NOT NULL,
    depends_on_version TEXT NOT NULL,
    dependency_type TEXT NOT NULL DEFAULT 'required' CHECK (dependency_type IN ('required', 'optional', 'soft')),
    PRIMARY KEY (migration_version, depends_on_version),
    FOREIGN KEY (migration_version) REFERENCES schema_migration(version),
    FOREIGN KEY (depends_on_version) REFERENCES schema_migration(version)
);

-- ============================================================================
-- 5. Current Migration Status View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_migration_status AS
SELECT
    sm.version,
    sm.name,
    sm.status,
    sm.applied_at,
    sm.execution_time_ms,
    sm.applied_by,
    sm.batch_number,
    LENGTH(sm.rollback_sql) > 0 AS has_rollback,
    sm.checksum,
    SUBSTR(sm.description, 1, 80) AS description_preview,
    ROW_NUMBER() OVER (ORDER BY sm.version) AS sequence_number,
    COUNT(*) OVER () AS total_migrations,
    SUM(CASE WHEN sm.status = 'applied' THEN 1 ELSE 0 END) OVER () AS applied_count,
    SUM(sm.execution_time_ms) OVER () AS total_execution_time_ms,
    CASE
        WHEN sm.status = 'failed' THEN '🔴 FAILED'
        WHEN sm.status = 'rolled_back' THEN '🟡 ROLLED BACK'
        WHEN sm.status = 'pending' THEN '⏳ PENDING'
        WHEN sm.status = 'applied' THEN '✅ APPLIED'
        ELSE '❓ UNKNOWN'
    END AS status_display
FROM schema_migration sm
ORDER BY sm.version;

-- ============================================================================
-- 6. Batch History View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_migration_batches AS
SELECT
    batch_number,
    COUNT(*) AS migrations_in_batch,
    MIN(version) AS first_version,
    MAX(version) AS last_version,
    MIN(applied_at) AS batch_started,
    MAX(applied_at) AS batch_completed,
    SUM(execution_time_ms) AS total_time_ms,
    GROUP_CONCAT(name, ', ') AS migration_names,
    CASE
        WHEN SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) > 0 THEN 'FAILED'
        WHEN SUM(CASE WHEN status = 'rolled_back' THEN 1 ELSE 0 END) = COUNT(*) THEN 'ROLLED_BACK'
        WHEN SUM(CASE WHEN status = 'applied' THEN 1 ELSE 0 END) = COUNT(*) THEN 'COMPLETE'
        ELSE 'PARTIAL'
    END AS batch_status
FROM schema_migration
GROUP BY batch_number
ORDER BY batch_number DESC;

-- ============================================================================
-- 7. Seed Data Management
-- ============================================================================

CREATE TABLE IF NOT EXISTS seed_data (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    seed_name TEXT NOT NULL UNIQUE,
    target_table TEXT NOT NULL,
    row_count INTEGER NOT NULL DEFAULT 0,
    checksum TEXT NOT NULL,
    applied_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    status TEXT NOT NULL DEFAULT 'applied' CHECK (status IN ('applied', 'rolled_back')),
    seed_sql TEXT NOT NULL -- The actual insert SQL
);

-- ============================================================================
-- 8. Schema Diff Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_schema_diff_analysis AS
WITH current_schema AS (
    SELECT
        type,
        name,
        tbl_name,
        sql,
        LENGTH(sql) AS definition_size
    FROM sqlite_master
    WHERE type IN ('table', 'view', 'trigger', 'index')
      AND name NOT LIKE 'sqlite_%'
),
schema_summary AS (
    SELECT
        type AS object_type,
        COUNT(*) AS object_count,
        SUM(definition_size) AS total_definition_bytes,
        AVG(definition_size) AS avg_definition_bytes,
        MAX(definition_size) AS max_definition_bytes,
        MIN(definition_size) AS min_definition_bytes
    FROM current_schema
    GROUP BY type
)
SELECT
    object_type,
    object_count,
    total_definition_bytes,
    ROUND(avg_definition_bytes, 0) AS avg_definition_bytes,
    max_definition_bytes,
    min_definition_bytes,
    ROUND(100.0 * total_definition_bytes / SUM(total_definition_bytes) OVER (), 1) AS pct_of_schema
FROM schema_summary
ORDER BY total_definition_bytes DESC;

-- ============================================================================
-- 9. Migration Triggers for Integrity
-- ============================================================================

-- Prevent applying a migration if dependencies aren't met
CREATE TRIGGER IF NOT EXISTS trg_check_migration_deps
BEFORE UPDATE ON schema_migration
WHEN NEW.status = 'applied'
BEGIN
    SELECT CASE
        WHEN EXISTS (
            SELECT 1
            FROM migration_dependency md
            WHERE md.migration_version = NEW.version
              AND md.dependency_type = 'required'
              AND NOT EXISTS (
                  SELECT 1
                  FROM schema_migration sm2
                  WHERE sm2.version = md.depends_on_version
                    AND sm2.status = 'applied'
              )
        )
        THEN RAISE(ABORT, 'Cannot apply migration: required dependencies not met')
    END;
END;

-- Auto-set lock expiration
CREATE TRIGGER IF NOT EXISTS trg_migration_lock_expiry
AFTER UPDATE ON migration_lock
WHEN NEW.locked = 1
BEGIN
    UPDATE migration_lock
    SET lock_expires_at = DATETIME('now', '+30 minutes')
    WHERE id = 1 AND lock_expires_at IS NULL;
END;

-- ============================================================================
-- 10. Database Consistency Checks
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_consistency_checks AS
SELECT
    'Foreign Key Violations' AS check_name,
    (SELECT COUNT(*) FROM pragma_foreign_key_check) AS issue_count,
    CASE WHEN (SELECT COUNT(*) FROM pragma_foreign_key_check) = 0
        THEN '✅ PASS' ELSE '❌ FAIL' END AS status

UNION ALL

SELECT
    'Orphaned Indexes' AS check_name,
    (SELECT COUNT(*)
     FROM sqlite_master sm
     WHERE sm.type = 'index'
       AND sm.name NOT LIKE 'sqlite_%'
       AND sm.tbl_name NOT IN (
           SELECT name FROM sqlite_master WHERE type = 'table'
       )
    ) AS issue_count,
    CASE WHEN (SELECT COUNT(*)
     FROM sqlite_master sm
     WHERE sm.type = 'index'
       AND sm.name NOT LIKE 'sqlite_%'
       AND sm.tbl_name NOT IN (
           SELECT name FROM sqlite_master WHERE type = 'table'
       )
    ) = 0 THEN '✅ PASS' ELSE '⚠️ WARN' END AS status

UNION ALL

SELECT
    'Unapplied Migrations' AS check_name,
    (SELECT COUNT(*) FROM schema_migration WHERE status = 'pending') AS issue_count,
    CASE WHEN (SELECT COUNT(*) FROM schema_migration WHERE status = 'pending') = 0
        THEN '✅ PASS' ELSE '⏳ PENDING' END AS status

UNION ALL

SELECT
    'Failed Migrations' AS check_name,
    (SELECT COUNT(*) FROM schema_migration WHERE status = 'failed') AS issue_count,
    CASE WHEN (SELECT COUNT(*) FROM schema_migration WHERE status = 'failed') = 0
        THEN '✅ PASS' ELSE '🔴 FAIL' END AS status

UNION ALL

SELECT
    'Stale Locks' AS check_name,
    (SELECT COUNT(*)
     FROM migration_lock
     WHERE locked = 1
       AND lock_expires_at < DATETIME('now')
    ) AS issue_count,
    CASE WHEN (SELECT COUNT(*)
     FROM migration_lock
     WHERE locked = 1
       AND lock_expires_at < DATETIME('now')
    ) = 0 THEN '✅ PASS' ELSE '⚠️ STALE LOCK' END AS status

UNION ALL

SELECT
    'Schema Snapshots' AS check_name,
    (SELECT COUNT(*) FROM schema_snapshot) AS issue_count,
    CASE WHEN (SELECT COUNT(*) FROM schema_snapshot) > 0
        THEN '✅ HAS SNAPSHOTS' ELSE '⚠️ NO SNAPSHOTS' END AS status;

-- ============================================================================
-- 11. Migration Analytics
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_migration_analytics AS
SELECT
    COUNT(*) AS total_migrations,
    SUM(CASE WHEN status = 'applied' THEN 1 ELSE 0 END) AS applied,
    SUM(CASE WHEN status = 'rolled_back' THEN 1 ELSE 0 END) AS rolled_back,
    SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed,
    SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END) AS pending,
    ROUND(AVG(execution_time_ms), 1) AS avg_execution_ms,
    MAX(execution_time_ms) AS max_execution_ms,
    SUM(execution_time_ms) AS total_execution_ms,
    MAX(batch_number) AS latest_batch,
    MIN(applied_at) AS first_migration_at,
    MAX(applied_at) AS latest_migration_at,
    ROUND(JULIANDAY(MAX(applied_at)) - JULIANDAY(MIN(applied_at))) AS migration_span_days,
    SUM(LENGTH(rollback_sql) > 0) AS with_rollback,
    ROUND(100.0 * SUM(LENGTH(rollback_sql) > 0) / COUNT(*), 1) AS rollback_coverage_pct,
    CASE
        WHEN SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) > 0 THEN 'NEEDS ATTENTION'
        WHEN SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END) > 0 THEN 'PENDING WORK'
        WHEN ROUND(100.0 * SUM(LENGTH(rollback_sql) > 0) / COUNT(*), 1) < 80 THEN 'LOW ROLLBACK COVERAGE'
        ELSE 'HEALTHY'
    END AS overall_status
FROM schema_migration;

-- ============================================================================
-- 12. Temporal Query Patterns
-- ============================================================================

-- Time-bucketed project creation rates
CREATE VIEW IF NOT EXISTS vw_project_creation_timeline AS
WITH RECURSIVE dates(d) AS (
    SELECT DATE('now', '-365 days')
    UNION ALL
    SELECT DATE(d, '+7 days') FROM dates WHERE d < DATE('now')
),
weekly_counts AS (
    SELECT
        DATE(p.created_at) AS week_start,
        COUNT(*) AS projects_created
    FROM project p
    WHERE p.created_at >= DATE('now', '-365 days')
    GROUP BY DATE(p.created_at)
)
SELECT
    d.d AS week,
    COALESCE(wc.projects_created, 0) AS created,
    SUM(COALESCE(wc.projects_created, 0)) OVER (ORDER BY d.d) AS cumulative,
    AVG(COALESCE(wc.projects_created, 0)) OVER (
        ORDER BY d.d ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
    ) AS moving_avg_4w
FROM dates d
LEFT JOIN weekly_counts wc ON d.d = wc.week_start
ORDER BY d.d;

-- File change velocity per project
CREATE VIEW IF NOT EXISTS vw_file_change_velocity AS
SELECT
    p.name AS project_name,
    COUNT(DISTINCT pf.id) AS total_files,
    (SELECT COUNT(*) FROM activity_event ae
     WHERE ae.project_id = p.id
       AND ae.created_at >= DATE('now', '-7 days')
    ) AS changes_7d,
    (SELECT COUNT(*) FROM activity_event ae
     WHERE ae.project_id = p.id
       AND ae.created_at >= DATE('now', '-30 days')
    ) AS changes_30d,
    CASE
        WHEN (SELECT COUNT(*) FROM activity_event ae
              WHERE ae.project_id = p.id
                AND ae.created_at >= DATE('now', '-7 days')) > 20
        THEN 'VERY_ACTIVE'
        WHEN (SELECT COUNT(*) FROM activity_event ae
              WHERE ae.project_id = p.id
                AND ae.created_at >= DATE('now', '-7 days')) > 5
        THEN 'ACTIVE'
        WHEN (SELECT COUNT(*) FROM activity_event ae
              WHERE ae.project_id = p.id
                AND ae.created_at >= DATE('now', '-30 days')) > 0
        THEN 'LOW_ACTIVITY'
        ELSE 'DORMANT'
    END AS velocity_tier,
    ROUND(
        (SELECT COUNT(*) FROM activity_event ae
         WHERE ae.project_id = p.id
           AND ae.created_at >= DATE('now', '-30 days')) * 1.0 / 30, 1
    ) AS avg_changes_per_day
FROM project p
LEFT JOIN project_file pf ON pf.project_id = p.id
GROUP BY p.id, p.name
ORDER BY changes_7d DESC;

-- ============================================================================
-- 13. Comprehensive Health Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_migration_health_dashboard AS
SELECT
    -- Migration health
    (SELECT COUNT(*) FROM schema_migration WHERE status = 'applied') AS applied_migrations,
    (SELECT COUNT(*) FROM schema_migration WHERE status = 'failed') AS failed_migrations,
    (SELECT MAX(version) FROM schema_migration WHERE status = 'applied') AS current_version,
    (SELECT ROUND(AVG(execution_time_ms), 0) FROM schema_migration) AS avg_migration_time_ms,

    -- Lock status
    (SELECT locked FROM migration_lock WHERE id = 1) AS is_locked,
    (SELECT locked_by FROM migration_lock WHERE id = 1) AS locked_by,

    -- Schema health
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%') AS table_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'view') AS view_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger') AS trigger_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%') AS index_count,

    -- Seed status
    (SELECT COUNT(*) FROM seed_data WHERE status = 'applied') AS active_seeds,
    (SELECT SUM(row_count) FROM seed_data WHERE status = 'applied') AS seeded_rows,

    -- Rollback coverage
    (SELECT ROUND(100.0 * SUM(LENGTH(rollback_sql) > 0) / NULLIF(COUNT(*), 0), 0) FROM schema_migration) AS rollback_coverage_pct,

    -- Latest snapshot
    (SELECT captured_at FROM schema_snapshot ORDER BY captured_at DESC LIMIT 1) AS last_snapshot_at,
    (SELECT schema_hash FROM schema_snapshot ORDER BY captured_at DESC LIMIT 1) AS last_schema_hash;
