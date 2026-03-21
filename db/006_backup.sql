-- ============================================================================
-- AXAR Backup & Restore Tables — v2.0
-- Extended tables and queries for backup management (FR-024..FR-030)
-- ============================================================================

-- ============================================================================
-- BACKUP_MANIFEST — JSON manifest stored at destination
-- ============================================================================

CREATE TABLE IF NOT EXISTS backup_manifest (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    session_id      TEXT NOT NULL REFERENCES backup_session(id) ON DELETE CASCADE,
    manifest_json   TEXT NOT NULL,      -- Full JSON manifest for portable restore
    version         TEXT NOT NULL DEFAULT '1.0',
    machine_hostname TEXT NOT NULL,
    machine_os      TEXT NOT NULL,
    total_projects  INTEGER NOT NULL DEFAULT 0,
    total_bytes     INTEGER NOT NULL DEFAULT 0,
    excluded_bytes  INTEGER NOT NULL DEFAULT 0,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_bm_session ON backup_manifest(session_id);

-- ============================================================================
-- BACKUP_EXCLUSION_LOG — Track what was excluded and why
-- ============================================================================

CREATE TABLE IF NOT EXISTS backup_exclusion_log (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id      TEXT NOT NULL REFERENCES backup_session(id) ON DELETE CASCADE,
    entry_id        TEXT REFERENCES backup_entry(id) ON DELETE CASCADE,
    excluded_path   TEXT NOT NULL,
    pattern_matched TEXT NOT NULL,
    size_bytes      INTEGER NOT NULL DEFAULT 0,
    file_count      INTEGER NOT NULL DEFAULT 0,
    reason          TEXT NOT NULL DEFAULT 'pattern_match',
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_bel_session ON backup_exclusion_log(session_id);
CREATE INDEX IF NOT EXISTS idx_bel_pattern ON backup_exclusion_log(pattern_matched);
CREATE INDEX IF NOT EXISTS idx_bel_size ON backup_exclusion_log(size_bytes DESC);

-- ============================================================================
-- BACKUP_CHECKSUM — Per-file integrity verification
-- ============================================================================

CREATE TABLE IF NOT EXISTS backup_checksum (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    entry_id        TEXT NOT NULL REFERENCES backup_entry(id) ON DELETE CASCADE,
    file_path       TEXT NOT NULL,
    source_hash     TEXT NOT NULL,        -- SHA-256 of source file
    dest_hash       TEXT,                  -- SHA-256 of destination file (after copy)
    match_status    INTEGER GENERATED ALWAYS AS (
        CASE WHEN dest_hash IS NOT NULL AND source_hash = dest_hash THEN 1 ELSE 0 END
    ) STORED,
    file_size       INTEGER NOT NULL DEFAULT 0,
    verified_at     TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_bc_entry ON backup_checksum(entry_id);
CREATE INDEX IF NOT EXISTS idx_bc_match ON backup_checksum(match_status);

-- ============================================================================
-- INCREMENTAL_STATE — Track file states for incremental backup (FR-029)
-- ============================================================================

CREATE TABLE IF NOT EXISTS incremental_state (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    session_id      TEXT NOT NULL REFERENCES backup_session(id) ON DELETE CASCADE,
    file_path       TEXT NOT NULL,
    file_hash       TEXT NOT NULL,
    file_size       INTEGER NOT NULL DEFAULT 0,
    last_modified   TEXT NOT NULL,
    change_type     TEXT NOT NULL DEFAULT 'unchanged' CHECK (
        change_type IN ('new', 'modified', 'deleted', 'unchanged')
    ),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(session_id, file_path)
);

CREATE INDEX IF NOT EXISTS idx_is_project ON incremental_state(project_id);
CREATE INDEX IF NOT EXISTS idx_is_session ON incremental_state(session_id);
CREATE INDEX IF NOT EXISTS idx_is_change ON incremental_state(change_type);

-- ============================================================================
-- RESTORE_SESSION — Track restore operations
-- ============================================================================

CREATE TABLE IF NOT EXISTS restore_session (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    source_path     TEXT NOT NULL,
    manifest_id     TEXT REFERENCES backup_manifest(id),
    status          TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'reading_manifest', 'restoring', 'installing_deps', 'completed', 'failed')
    ),
    started_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    completed_at    TEXT,
    projects_total  INTEGER NOT NULL DEFAULT 0,
    projects_restored INTEGER NOT NULL DEFAULT 0,
    projects_failed INTEGER NOT NULL DEFAULT 0,
    deps_installed  INTEGER NOT NULL DEFAULT 0,
    deps_failed     INTEGER NOT NULL DEFAULT 0,
    total_bytes     INTEGER NOT NULL DEFAULT 0,
    error_message   TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_rs_machine ON restore_session(machine_id);
CREATE INDEX IF NOT EXISTS idx_rs_status ON restore_session(status);

-- ============================================================================
-- RESTORE_ENTRY — Individual project restore records
-- ============================================================================

CREATE TABLE IF NOT EXISTS restore_entry (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    session_id      TEXT NOT NULL REFERENCES restore_session(id) ON DELETE CASCADE,
    source_path     TEXT NOT NULL,
    dest_path       TEXT NOT NULL,
    project_name    TEXT,
    project_type    TEXT,
    restore_command TEXT,
    status          TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'copying', 'installing', 'completed', 'failed')
    ),
    copy_status     TEXT DEFAULT 'pending',
    install_status  TEXT DEFAULT 'pending',
    install_output  TEXT,
    error_message   TEXT,
    started_at      TEXT,
    completed_at    TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_re_session ON restore_entry(session_id);
CREATE INDEX IF NOT EXISTS idx_re_status ON restore_entry(status);

-- ============================================================================
-- BACKUP ANALYTICS VIEWS
-- ============================================================================

-- Total space saved across all backups
CREATE VIEW IF NOT EXISTS vw_backup_savings AS
SELECT
    COUNT(*) AS total_backups,
    SUM(bs.total_size_bytes) AS raw_total_bytes,
    ROUND(CAST(SUM(bs.total_size_bytes) AS REAL) / (1024*1024*1024), 2) AS raw_total_gb,
    SUM(bs.copied_size_bytes) AS actual_copied_bytes,
    ROUND(CAST(SUM(bs.copied_size_bytes) AS REAL) / (1024*1024*1024), 2) AS actual_copied_gb,
    SUM(bs.excluded_size_bytes) AS total_excluded_bytes,
    ROUND(CAST(SUM(bs.excluded_size_bytes) AS REAL) / (1024*1024*1024), 2) AS total_saved_gb,
    ROUND(
        CAST(SUM(bs.excluded_size_bytes) AS REAL) /
        NULLIF(SUM(bs.total_size_bytes), 0) * 100, 1
    ) AS overall_savings_pct,
    ROUND(AVG(bs.duration_secs), 1) AS avg_duration_secs,
    ROUND(AVG(bs.speed_bytes_per_sec) / (1024*1024), 1) AS avg_speed_mbps,
    SUM(bs.files_copied) AS total_files_copied,
    SUM(bs.projects_backed_up) AS total_projects_backed_up
FROM backup_session bs
WHERE bs.status = 'completed';

-- Top excluded directories by total size across all backups
CREATE VIEW IF NOT EXISTS vw_top_exclusions AS
SELECT
    bel.pattern_matched,
    COUNT(*) AS occurrence_count,
    SUM(bel.size_bytes) AS total_excluded_bytes,
    ROUND(CAST(SUM(bel.size_bytes) AS REAL) / (1024*1024*1024), 2) AS total_excluded_gb,
    SUM(bel.file_count) AS total_files_excluded,
    ROUND(AVG(bel.size_bytes) / (1024*1024), 1) AS avg_size_mb
FROM backup_exclusion_log bel
GROUP BY bel.pattern_matched
ORDER BY total_excluded_bytes DESC;

-- Checksum verification summary
CREATE VIEW IF NOT EXISTS vw_checksum_summary AS
SELECT
    be.session_id,
    COUNT(*) AS total_files_checked,
    SUM(CASE WHEN bc.match_status = 1 THEN 1 ELSE 0 END) AS passed,
    SUM(CASE WHEN bc.match_status = 0 THEN 1 ELSE 0 END) AS failed,
    ROUND(
        CAST(SUM(CASE WHEN bc.match_status = 1 THEN 1 ELSE 0 END) AS REAL) /
        NULLIF(COUNT(*), 0) * 100, 2
    ) AS pass_rate,
    SUM(bc.file_size) AS total_bytes_verified
FROM backup_checksum bc
JOIN backup_entry be ON bc.entry_id = be.id
GROUP BY be.session_id;

-- Incremental change summary per session
CREATE VIEW IF NOT EXISTS vw_incremental_summary AS
SELECT
    ist.session_id,
    COUNT(*) AS total_files,
    SUM(CASE WHEN ist.change_type = 'new' THEN 1 ELSE 0 END) AS new_files,
    SUM(CASE WHEN ist.change_type = 'modified' THEN 1 ELSE 0 END) AS modified_files,
    SUM(CASE WHEN ist.change_type = 'deleted' THEN 1 ELSE 0 END) AS deleted_files,
    SUM(CASE WHEN ist.change_type = 'unchanged' THEN 1 ELSE 0 END) AS unchanged_files,
    ROUND(
        CAST(SUM(CASE WHEN ist.change_type != 'unchanged' THEN ist.file_size ELSE 0 END) AS REAL) /
        NULLIF(SUM(ist.file_size), 0) * 100, 1
    ) AS change_percentage,
    SUM(CASE WHEN ist.change_type != 'unchanged' THEN ist.file_size ELSE 0 END) AS changed_bytes,
    SUM(ist.file_size) AS total_bytes
FROM incremental_state ist
GROUP BY ist.session_id;

-- ============================================================================
-- BACKUP TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_restore_updated_at
AFTER UPDATE ON restore_session
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE restore_session SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_restore_complete_timestamp
AFTER UPDATE OF status ON restore_session
FOR EACH ROW
WHEN NEW.status IN ('completed', 'failed')
BEGIN
    UPDATE restore_session SET completed_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Update restore session counters
CREATE TRIGGER IF NOT EXISTS trg_restore_recount
AFTER UPDATE OF status ON restore_entry
FOR EACH ROW
WHEN NEW.status IN ('completed', 'failed')
BEGIN
    UPDATE restore_session SET
        projects_restored = (SELECT COUNT(*) FROM restore_entry WHERE session_id = NEW.session_id AND status = 'completed'),
        projects_failed = (SELECT COUNT(*) FROM restore_entry WHERE session_id = NEW.session_id AND status = 'failed')
    WHERE id = NEW.session_id;
END;

-- Audit backup start
CREATE TRIGGER IF NOT EXISTS trg_backup_audit_start
AFTER INSERT ON backup_session
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('backup_session', NEW.id, 'INSERT', json_object(
        'session_type', NEW.session_type, 'destination', NEW.destination,
        'projects_total', NEW.projects_total, 'worker_count', NEW.worker_count
    ));
END;

-- Audit restore start
CREATE TRIGGER IF NOT EXISTS trg_restore_audit_start
AFTER INSERT ON restore_session
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('restore_session', NEW.id, 'INSERT', json_object(
        'source_path', NEW.source_path, 'projects_total', NEW.projects_total
    ));
END;

-- ============================================================================
-- End of Backup Tables v2.0
-- ============================================================================
