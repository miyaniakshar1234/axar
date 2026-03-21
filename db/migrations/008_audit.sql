-- ============================================================================
-- AXAR Migration System & Audit Extensions — v2.0
-- Schema migration tracking, rollback support, and extended audit queries
-- ============================================================================

-- ============================================================================
-- MIGRATION TRACKING — Version control for database schema
-- ============================================================================

CREATE TABLE IF NOT EXISTS migration_log (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    migration_id    TEXT NOT NULL UNIQUE,          -- e.g. "2024_03_20_001_add_secret_patterns"
    version         INTEGER NOT NULL,
    description     TEXT NOT NULL,
    migration_type  TEXT NOT NULL DEFAULT 'forward' CHECK (migration_type IN ('forward', 'rollback', 'seed', 'patch')),
    status          TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'running', 'completed', 'failed', 'rolled_back')
    ),
    sql_up          TEXT NOT NULL,                  -- Forward migration SQL
    sql_down        TEXT,                            -- Rollback SQL
    checksum        TEXT,                            -- SHA-256 of sql_up for integrity
    applied_at      TEXT,
    rolled_back_at  TEXT,
    duration_ms     INTEGER,
    error_message   TEXT,
    applied_by      TEXT DEFAULT 'axar',
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ml_version ON migration_log(version);
CREATE INDEX IF NOT EXISTS idx_ml_status ON migration_log(status);
CREATE INDEX IF NOT EXISTS idx_ml_applied ON migration_log(applied_at DESC);

-- ============================================================================
-- MIGRATION STATE — Current schema state
-- ============================================================================

CREATE TABLE IF NOT EXISTS migration_state (
    key             TEXT PRIMARY KEY,
    value           TEXT NOT NULL,
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

INSERT OR IGNORE INTO migration_state (key, value) VALUES
    ('current_version', '1'),
    ('schema_initialized', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    ('last_migration', 'initial_schema'),
    ('migration_count', '1'),
    ('integrity_check', 'pending');

-- ============================================================================
-- MIGRATION TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_migration_applied
AFTER UPDATE OF status ON migration_log
FOR EACH ROW
WHEN NEW.status = 'completed'
BEGIN
    UPDATE migration_log SET applied_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
    UPDATE migration_state SET value = CAST(NEW.version AS TEXT), updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE key = 'current_version';
    UPDATE migration_state SET value = NEW.migration_id, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE key = 'last_migration';
    UPDATE migration_state SET
        value = CAST(CAST(value AS INTEGER) + 1 AS TEXT),
        updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE key = 'migration_count';
END;

CREATE TRIGGER IF NOT EXISTS trg_migration_rolled_back
AFTER UPDATE OF status ON migration_log
FOR EACH ROW
WHEN NEW.status = 'rolled_back'
BEGIN
    UPDATE migration_log SET rolled_back_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_migration_failed
AFTER UPDATE OF status ON migration_log
FOR EACH ROW
WHEN NEW.status = 'failed'
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('migration_log', NEW.migration_id, 'UPDATE', json_object(
        'status', 'failed', 'error_message', NEW.error_message, 'version', NEW.version
    ));
END;

-- ============================================================================
-- MIGRATION VIEWS
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_migration_history AS
SELECT
    ml.migration_id,
    ml.version,
    ml.description,
    ml.migration_type,
    ml.status,
    ml.applied_at,
    ml.rolled_back_at,
    ml.duration_ms,
    ml.error_message,
    ml.applied_by,
    CASE
        WHEN ml.status = 'completed' THEN '✓'
        WHEN ml.status = 'failed' THEN '✗'
        WHEN ml.status = 'rolled_back' THEN '↩'
        ELSE '○'
    END AS status_icon
FROM migration_log ml
ORDER BY ml.version DESC;

CREATE VIEW IF NOT EXISTS vw_migration_current AS
SELECT
    (SELECT value FROM migration_state WHERE key = 'current_version') AS current_version,
    (SELECT value FROM migration_state WHERE key = 'last_migration') AS last_migration,
    (SELECT value FROM migration_state WHERE key = 'migration_count') AS total_migrations,
    (SELECT value FROM migration_state WHERE key = 'schema_initialized') AS initialized_at,
    (SELECT COUNT(*) FROM migration_log WHERE status = 'completed') AS completed,
    (SELECT COUNT(*) FROM migration_log WHERE status = 'failed') AS failed,
    (SELECT COUNT(*) FROM migration_log WHERE status = 'pending') AS pending;

-- ============================================================================
-- EXTENDED AUDIT VIEWS — Deep analysis of data mutations
-- ============================================================================

-- Audit activity by hour/day for patterns
CREATE VIEW IF NOT EXISTS vw_audit_activity AS
SELECT
    date(al.timestamp) AS audit_date,
    CAST(strftime('%H', al.timestamp) AS INTEGER) AS audit_hour,
    al.table_name,
    al.operation,
    COUNT(*) AS event_count,
    COUNT(DISTINCT al.record_id) AS unique_records
FROM audit_log al
GROUP BY date(al.timestamp), CAST(strftime('%H', al.timestamp) AS INTEGER), al.table_name, al.operation
ORDER BY audit_date DESC, audit_hour;

-- Most frequently changed records
CREATE VIEW IF NOT EXISTS vw_audit_hot_records AS
SELECT
    al.table_name,
    al.record_id,
    COUNT(*) AS change_count,
    MIN(al.timestamp) AS first_change,
    MAX(al.timestamp) AS last_change,
    GROUP_CONCAT(DISTINCT al.operation) AS operations,
    CASE al.table_name
        WHEN 'project' THEN (SELECT name FROM project WHERE id = al.record_id)
        WHEN 'runtime' THEN (SELECT display_name FROM runtime WHERE id = al.record_id)
        ELSE al.record_id
    END AS record_label
FROM audit_log al
GROUP BY al.table_name, al.record_id
HAVING COUNT(*) >= 5
ORDER BY change_count DESC
LIMIT 50;

-- Audit data volume over time
CREATE VIEW IF NOT EXISTS vw_audit_volume AS
SELECT
    strftime('%Y-%m', al.timestamp) AS month,
    COUNT(*) AS total_events,
    SUM(CASE WHEN al.operation = 'INSERT' THEN 1 ELSE 0 END) AS inserts,
    SUM(CASE WHEN al.operation = 'UPDATE' THEN 1 ELSE 0 END) AS updates,
    SUM(CASE WHEN al.operation = 'DELETE' THEN 1 ELSE 0 END) AS deletes,
    COUNT(DISTINCT al.table_name) AS tables_affected,
    COUNT(DISTINCT al.record_id) AS unique_records
FROM audit_log al
GROUP BY strftime('%Y-%m', al.timestamp)
ORDER BY month DESC;

-- Audit entries for a specific time window (last 24 hours)
CREATE VIEW IF NOT EXISTS vw_audit_recent AS
SELECT
    al.id,
    al.table_name,
    al.record_id,
    al.operation,
    al.changed_fields,
    al.timestamp,
    al.changed_by,
    CASE al.table_name
        WHEN 'project' THEN (SELECT name FROM project WHERE id = al.record_id)
        WHEN 'runtime' THEN (SELECT display_name FROM runtime WHERE id = al.record_id)
        WHEN 'backup_session' THEN 'Backup #' || substr(al.record_id, 1, 8)
        WHEN 'config_store' THEN 'Config: ' || al.record_id
        ELSE al.record_id
    END AS record_label,
    ROUND((julianday('now') - julianday(al.timestamp)) * 1440, 0) AS minutes_ago
FROM audit_log al
WHERE al.timestamp >= strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-24 hours')
ORDER BY al.timestamp DESC;

-- Database integrity check tracking
CREATE TABLE IF NOT EXISTS integrity_check (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    check_type      TEXT NOT NULL CHECK (check_type IN ('full', 'quick', 'fk', 'index', 'schema')),
    status          TEXT NOT NULL CHECK (status IN ('passed', 'failed', 'warnings')),
    results         TEXT,              -- JSON with check details
    tables_checked  INTEGER DEFAULT 0,
    errors_found    INTEGER DEFAULT 0,
    warnings_found  INTEGER DEFAULT 0,
    duration_ms     INTEGER,
    performed_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ic_status ON integrity_check(status);
CREATE INDEX IF NOT EXISTS idx_ic_performed ON integrity_check(performed_at DESC);

-- Database size tracking over time
CREATE TABLE IF NOT EXISTS db_size_history (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    total_pages     INTEGER NOT NULL,
    page_size       INTEGER NOT NULL,
    total_bytes     INTEGER GENERATED ALWAYS AS (total_pages * page_size) STORED,
    free_pages      INTEGER NOT NULL DEFAULT 0,
    table_count     INTEGER NOT NULL DEFAULT 0,
    index_count     INTEGER NOT NULL DEFAULT 0,
    view_count      INTEGER NOT NULL DEFAULT 0,
    trigger_count   INTEGER NOT NULL DEFAULT 0,
    row_counts      TEXT,              -- JSON: {"project": 100, "runtime": 20, ...}
    recorded_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ============================================================================
-- PRAGMA & Config Optimizations
-- ============================================================================

-- Performance PRAGMAs (applied at connection open)
-- PRAGMA journal_mode = WAL;              -- Write-Ahead Logging for concurrency
-- PRAGMA synchronous = NORMAL;            -- Balance safety and speed
-- PRAGMA cache_size = -8000;              -- 8MB page cache
-- PRAGMA mmap_size = 268435456;           -- 256MB memory-mapped I/O
-- PRAGMA temp_store = MEMORY;             -- Temp tables in memory
-- PRAGMA busy_timeout = 5000;             -- 5s busy retry
-- PRAGMA wal_autocheckpoint = 1000;       -- Checkpoint every 1000 pages
-- PRAGMA page_size = 4096;               -- 4KB pages (must set before db creation)

-- Safety PRAGMAs
-- PRAGMA foreign_keys = ON;               -- Enforce FK constraints
-- PRAGMA cell_size_check = ON;            -- Detect corruption early
-- PRAGMA integrity_check;                 -- Full database integrity verification

-- Analysis PRAGMAs (run periodically)
-- ANALYZE;                                -- Update query planner statistics
-- PRAGMA optimize;                        -- Automatic query plan optimization

-- ============================================================================
-- SEED: Default configurations
-- ============================================================================

INSERT OR IGNORE INTO config_store (key, value, value_type, category, description, default_value) VALUES
    ('scan.max_depth',           '10',       'integer', 'scanning',    'Maximum directory depth for project scanning', '10'),
    ('scan.excluded_dirs',       '["System Volume Information",".Trash","$RECYCLE.BIN"]', 'json', 'scanning', 'Directories to skip during scan', '[]'),
    ('scan.parallel_workers',    '4',        'integer', 'scanning',    'Number of parallel scan workers', '4'),
    ('scan.follow_symlinks',     'false',    'boolean', 'scanning',    'Follow symbolic links during scan', 'false'),
    ('backup.default_workers',   '4',        'integer', 'backup',      'Default parallel copy workers', '4'),
    ('backup.checksum_verify',   'true',     'boolean', 'backup',      'Verify file checksums after copy', 'true'),
    ('backup.incremental',       'true',     'boolean', 'backup',      'Enable incremental backups by default', 'true'),
    ('backup.compression',       'none',     'string',  'backup',      'Backup compression: none, gzip, zstd', 'none'),
    ('ui.color_mode',            'auto',     'string',  'ui',          'Color mode: auto, true_color, 256, 16', 'auto'),
    ('ui.animation_speed',       'normal',   'string',  'ui',          'Animation speed: off, slow, normal, fast', 'normal'),
    ('ui.show_hidden_files',     'false',    'boolean', 'ui',          'Show hidden files in project views', 'false'),
    ('ui.date_format',           'relative', 'string',  'ui',          'Date format: relative, absolute, iso', 'relative'),
    ('telemetry.enabled',        'false',    'boolean', 'telemetry',   'Enable anonymous telemetry', 'false'),
    ('telemetry.endpoint',       'https://api.axar.dev/v1/ping', 'string', 'telemetry', 'Telemetry endpoint URL', 'https://api.axar.dev/v1/ping'),
    ('telemetry.batch_size',     '50',       'integer', 'telemetry',   'Number of pings to batch before sending', '50'),
    ('security.scan_secrets',    'true',     'boolean', 'security',    'Scan for secrets in projects', 'true'),
    ('security.warn_env_files',  'true',     'boolean', 'security',    'Warn when .env files found in projects', 'true'),
    ('cache.version_ttl_hours',  '24',       'integer', 'cache',       'Hours to cache version check results', '24'),
    ('cache.max_computed_entries', '5000',   'integer', 'cache',       'Maximum cached computed values', '5000'),
    ('daemon.watch_interval_ms', '1000',     'integer', 'daemon',      'Filesystem watch interval in ms', '1000'),
    ('daemon.auto_start',        'false',    'boolean', 'daemon',      'Start daemon on system boot', 'false'),
    ('daemon.max_memory_mb',     '5',        'integer', 'daemon',      'Maximum daemon memory usage in MB', '5'),
    ('export.card_format',       'png',      'string',  'export',      'Default card export format: png, svg, ansi, json', 'png'),
    ('export.card_width',        '80',       'integer', 'export',      'Export card width in characters', '80'),
    ('export.include_qr',        'true',     'boolean', 'export',      'Include QR code in exported card', 'true');

-- ============================================================================
-- End of Migrations & Audit v2.0
-- ============================================================================
