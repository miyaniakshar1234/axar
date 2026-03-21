-- ============================================================================
-- AXAR Complex Triggers & Audit System — v2.0
-- Production-grade data integrity, computed fields, and audit trail
-- ============================================================================

-- ============================================================================
-- AUDIT LOG TABLE — Comprehensive mutation tracking (FR-related: NFR-017..020)
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_log (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    table_name      TEXT NOT NULL,
    record_id       TEXT NOT NULL,
    operation       TEXT NOT NULL CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
    changed_fields  TEXT,           -- JSON object of changed field names
    old_values      TEXT,           -- JSON object of previous values
    new_values      TEXT,           -- JSON object of new values
    changed_by      TEXT DEFAULT 'system',
    session_id      TEXT,
    timestamp       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_audit_table ON audit_log(table_name);
CREATE INDEX IF NOT EXISTS idx_audit_record ON audit_log(record_id);
CREATE INDEX IF NOT EXISTS idx_audit_operation ON audit_log(operation);
CREATE INDEX IF NOT EXISTS idx_audit_timestamp ON audit_log(timestamp DESC);
CREATE INDEX IF NOT EXISTS idx_audit_table_record ON audit_log(table_name, record_id);

-- ============================================================================
-- MACHINE TRIGGERS
-- ============================================================================

-- Auto-update timestamp on modification
CREATE TRIGGER IF NOT EXISTS trg_machine_updated_at
AFTER UPDATE ON machine
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE machine SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Audit: machine changes
CREATE TRIGGER IF NOT EXISTS trg_machine_audit_update
AFTER UPDATE ON machine
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values, new_values, changed_fields)
    VALUES (
        'machine', NEW.id, 'UPDATE',
        json_object(
            'hostname', OLD.hostname, 'os_type', OLD.os_type, 'os_version', OLD.os_version,
            'cpu_model', OLD.cpu_model, 'ram_bytes', OLD.ram_bytes,
            'axar_version', OLD.axar_version, 'last_scanned', OLD.last_scanned
        ),
        json_object(
            'hostname', NEW.hostname, 'os_type', NEW.os_type, 'os_version', NEW.os_version,
            'cpu_model', NEW.cpu_model, 'ram_bytes', NEW.ram_bytes,
            'axar_version', NEW.axar_version, 'last_scanned', NEW.last_scanned
        ),
        json_array(
            CASE WHEN OLD.hostname != NEW.hostname THEN 'hostname' ELSE NULL END,
            CASE WHEN OLD.os_type != NEW.os_type THEN 'os_type' ELSE NULL END,
            CASE WHEN OLD.axar_version != NEW.axar_version THEN 'axar_version' ELSE NULL END
        )
    );
END;

-- Increment scan_count on last_scanned change
CREATE TRIGGER IF NOT EXISTS trg_machine_scan_count
AFTER UPDATE OF last_scanned ON machine
FOR EACH ROW
WHEN OLD.last_scanned != NEW.last_scanned
BEGIN
    UPDATE machine SET scan_count = scan_count + 1 WHERE id = NEW.id;
END;

-- ============================================================================
-- DRIVE TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_drive_updated_at
AFTER UPDATE ON drive
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE drive SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_drive_audit_insert
AFTER INSERT ON drive
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('drive', NEW.id, 'INSERT', json_object(
        'mount_point', NEW.mount_point, 'drive_type', NEW.drive_type,
        'total_bytes', NEW.total_bytes, 'fs_type', NEW.fs_type
    ));
END;

-- Update machine total disk on drive changes
CREATE TRIGGER IF NOT EXISTS trg_drive_update_machine_disk
AFTER INSERT ON drive
FOR EACH ROW
BEGIN
    UPDATE machine SET
        total_disk_bytes = (SELECT COALESCE(SUM(total_bytes), 0) FROM drive WHERE machine_id = NEW.machine_id),
        free_disk_bytes = (SELECT COALESCE(SUM(free_bytes), 0) FROM drive WHERE machine_id = NEW.machine_id)
    WHERE id = NEW.machine_id;
END;

CREATE TRIGGER IF NOT EXISTS trg_drive_update_machine_disk_on_update
AFTER UPDATE OF total_bytes, free_bytes ON drive
FOR EACH ROW
BEGIN
    UPDATE machine SET
        total_disk_bytes = (SELECT COALESCE(SUM(total_bytes), 0) FROM drive WHERE machine_id = NEW.machine_id),
        free_disk_bytes = (SELECT COALESCE(SUM(free_bytes), 0) FROM drive WHERE machine_id = NEW.machine_id)
    WHERE id = NEW.machine_id;
END;

-- ============================================================================
-- PROJECT TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_project_updated_at
AFTER UPDATE ON project
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE project SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-detect status based on activity
CREATE TRIGGER IF NOT EXISTS trg_project_auto_status
AFTER UPDATE OF last_modified ON project
FOR EACH ROW
BEGIN
    UPDATE project SET status = CASE
        WHEN CAST(julianday('now') - julianday(NEW.last_modified) AS INTEGER) <= 30 THEN 'active'
        WHEN CAST(julianday('now') - julianday(NEW.last_modified) AS INTEGER) <= 180 THEN 'dormant'
        ELSE 'abandoned'
    END
    WHERE id = NEW.id AND status NOT IN ('archived', 'template');
END;

-- Audit: project creation
CREATE TRIGGER IF NOT EXISTS trg_project_audit_insert
AFTER INSERT ON project
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('project', NEW.id, 'INSERT', json_object(
        'name', NEW.name, 'path', NEW.path, 'primary_language', NEW.primary_language,
        'framework', NEW.framework, 'project_type', NEW.project_type,
        'status', NEW.status, 'size_bytes', NEW.size_bytes
    ));
END;

-- Audit: project updates
CREATE TRIGGER IF NOT EXISTS trg_project_audit_update
AFTER UPDATE ON project
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values, new_values)
    VALUES ('project', NEW.id, 'UPDATE',
        json_object(
            'name', OLD.name, 'status', OLD.status,
            'health_score', OLD.health_score, 'quality_score', OLD.quality_score,
            'size_bytes', OLD.size_bytes, 'total_lines', OLD.total_lines
        ),
        json_object(
            'name', NEW.name, 'status', NEW.status,
            'health_score', NEW.health_score, 'quality_score', NEW.quality_score,
            'size_bytes', NEW.size_bytes, 'total_lines', NEW.total_lines
        )
    );
END;

-- Audit: project deletion
CREATE TRIGGER IF NOT EXISTS trg_project_audit_delete
AFTER DELETE ON project
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values)
    VALUES ('project', OLD.id, 'DELETE', json_object(
        'name', OLD.name, 'path', OLD.path, 'primary_language', OLD.primary_language,
        'total_lines', OLD.total_lines, 'created_at', OLD.created_at
    ));
END;

-- Auto-compute health_score as weighted composite
CREATE TRIGGER IF NOT EXISTS trg_project_compute_health
AFTER UPDATE OF quality_score, security_score, completeness_score, test_coverage_pct ON project
FOR EACH ROW
BEGIN
    UPDATE project SET health_score = CAST(
        COALESCE(NEW.quality_score, 0) * 0.30 +
        COALESCE(NEW.security_score, 0) * 0.25 +
        COALESCE(NEW.completeness_score, 0) * 0.25 +
        COALESCE(NEW.test_coverage_pct, 0) * 0.20
    AS INTEGER)
    WHERE id = NEW.id;
END;

-- Recalculate project aggregates when files change
CREATE TRIGGER IF NOT EXISTS trg_project_recalc_on_file_insert
AFTER INSERT ON project_file
FOR EACH ROW
BEGIN
    UPDATE project SET
        total_files = (SELECT COUNT(*) FROM project_file WHERE project_id = NEW.project_id),
        total_lines = (SELECT COALESCE(SUM(line_count), 0) FROM project_file WHERE project_id = NEW.project_id),
        total_functions = (SELECT COALESCE(SUM(function_count), 0) FROM project_file WHERE project_id = NEW.project_id),
        total_classes = (SELECT COALESCE(SUM(class_count), 0) FROM project_file WHERE project_id = NEW.project_id),
        code_size_bytes = (SELECT COALESCE(SUM(byte_size), 0) FROM project_file WHERE project_id = NEW.project_id AND category IN ('source', 'test'))
    WHERE id = NEW.project_id;
END;

CREATE TRIGGER IF NOT EXISTS trg_project_recalc_on_file_delete
AFTER DELETE ON project_file
FOR EACH ROW
BEGIN
    UPDATE project SET
        total_files = (SELECT COUNT(*) FROM project_file WHERE project_id = OLD.project_id),
        total_lines = (SELECT COALESCE(SUM(line_count), 0) FROM project_file WHERE project_id = OLD.project_id),
        total_functions = (SELECT COALESCE(SUM(function_count), 0) FROM project_file WHERE project_id = OLD.project_id),
        total_classes = (SELECT COALESCE(SUM(class_count), 0) FROM project_file WHERE project_id = OLD.project_id),
        code_size_bytes = (SELECT COALESCE(SUM(byte_size), 0) FROM project_file WHERE project_id = OLD.project_id AND category IN ('source', 'test'))
    WHERE id = OLD.project_id;
END;

-- Auto-set primary_language from most-used language in files
CREATE TRIGGER IF NOT EXISTS trg_project_detect_primary_lang
AFTER INSERT ON project_file
FOR EACH ROW
WHEN NEW.language IS NOT NULL
BEGIN
    UPDATE project SET primary_language = (
        SELECT language FROM project_file
        WHERE project_id = NEW.project_id AND language IS NOT NULL
        GROUP BY language ORDER BY SUM(line_count) DESC LIMIT 1
    )
    WHERE id = NEW.project_id;
END;

-- ============================================================================
-- PROJECT_FILE TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_pf_updated_at
AFTER UPDATE ON project_file
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE project_file SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-extract extension from filename
CREATE TRIGGER IF NOT EXISTS trg_pf_auto_extension
AFTER INSERT ON project_file
FOR EACH ROW
WHEN NEW.extension IS NULL AND instr(NEW.filename, '.') > 0
BEGIN
    UPDATE project_file SET extension = lower(substr(NEW.filename, length(NEW.filename) - instr(NEW.filename, '.') + 2))
    WHERE id = NEW.id;
END;

-- Auto-detect language from extension if not set
CREATE TRIGGER IF NOT EXISTS trg_pf_auto_language
AFTER INSERT ON project_file
FOR EACH ROW
WHEN NEW.language IS NULL AND NEW.extension IS NOT NULL
BEGIN
    UPDATE project_file SET language = CASE lower(NEW.extension)
        WHEN 'rs' THEN 'Rust' WHEN 'py' THEN 'Python' WHEN 'js' THEN 'JavaScript'
        WHEN 'ts' THEN 'TypeScript' WHEN 'go' THEN 'Go' WHEN 'java' THEN 'Java'
        WHEN 'rb' THEN 'Ruby' WHEN 'php' THEN 'PHP' WHEN 'c' THEN 'C'
        WHEN 'cpp' THEN 'C++' WHEN 'h' THEN 'C/C++' WHEN 'hpp' THEN 'C++'
        WHEN 'cs' THEN 'C#' WHEN 'swift' THEN 'Swift' WHEN 'kt' THEN 'Kotlin'
        WHEN 'scala' THEN 'Scala' WHEN 'lua' THEN 'Lua' WHEN 'zig' THEN 'Zig'
        WHEN 'dart' THEN 'Dart' WHEN 'ex' THEN 'Elixir' WHEN 'exs' THEN 'Elixir'
        WHEN 'erl' THEN 'Erlang' WHEN 'hs' THEN 'Haskell' WHEN 'ml' THEN 'OCaml'
        WHEN 'r' THEN 'R' WHEN 'jl' THEN 'Julia' WHEN 'v' THEN 'V'
        WHEN 'nim' THEN 'Nim' WHEN 'cr' THEN 'Crystal'
        WHEN 'sh' THEN 'Shell' WHEN 'bash' THEN 'Shell' WHEN 'zsh' THEN 'Shell'
        WHEN 'fish' THEN 'Shell' WHEN 'ps1' THEN 'PowerShell' WHEN 'bat' THEN 'Batch'
        WHEN 'sql' THEN 'SQL' WHEN 'html' THEN 'HTML' WHEN 'css' THEN 'CSS'
        WHEN 'scss' THEN 'SCSS' WHEN 'sass' THEN 'Sass' WHEN 'less' THEN 'Less'
        WHEN 'vue' THEN 'Vue' WHEN 'svelte' THEN 'Svelte' WHEN 'jsx' THEN 'JSX'
        WHEN 'tsx' THEN 'TSX' WHEN 'json' THEN 'JSON' WHEN 'yaml' THEN 'YAML'
        WHEN 'yml' THEN 'YAML' WHEN 'toml' THEN 'TOML' WHEN 'xml' THEN 'XML'
        WHEN 'md' THEN 'Markdown' WHEN 'rst' THEN 'reStructuredText'
        WHEN 'proto' THEN 'Protobuf' WHEN 'graphql' THEN 'GraphQL'
        WHEN 'tf' THEN 'Terraform' WHEN 'dockerfile' THEN 'Docker'
        ELSE NULL
    END
    WHERE id = NEW.id;
END;

-- Auto-detect file category
CREATE TRIGGER IF NOT EXISTS trg_pf_auto_category
AFTER INSERT ON project_file
FOR EACH ROW
WHEN NEW.category = 'source'
BEGIN
    UPDATE project_file SET category = CASE
        WHEN NEW.relative_path LIKE '%test%' OR NEW.relative_path LIKE '%spec%' OR NEW.relative_path LIKE '%__tests__%' THEN 'test'
        WHEN NEW.extension IN ('json', 'yaml', 'yml', 'toml', 'ini', 'cfg', 'conf', 'env') THEN 'config'
        WHEN NEW.extension IN ('md', 'rst', 'txt', 'adoc') THEN 'documentation'
        WHEN NEW.extension IN ('png', 'jpg', 'jpeg', 'gif', 'svg', 'ico', 'webp', 'mp4', 'mp3') THEN 'asset'
        WHEN NEW.relative_path LIKE '%build%' OR NEW.relative_path LIKE '%dist%' THEN 'build'
        WHEN NEW.relative_path LIKE '%.github%' OR NEW.relative_path LIKE '%.gitlab%' OR NEW.relative_path LIKE '%Jenkinsfile%' THEN 'ci'
        WHEN NEW.relative_path LIKE '%node_modules%' OR NEW.relative_path LIKE '%vendor%' OR NEW.relative_path LIKE '%.venv%' THEN 'dependency'
        WHEN NEW.extension IN ('lock', 'sum') THEN 'dependency'
        WHEN NEW.extension IN ('csv', 'parquet', 'sqlite', 'db') THEN 'data'
        ELSE 'source'
    END
    WHERE id = NEW.id;
END;

-- ============================================================================
-- CODE_ISSUE TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_issue_updated_at
AFTER UPDATE ON code_issue
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE code_issue SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-set resolved_at when marking resolved
CREATE TRIGGER IF NOT EXISTS trg_issue_resolve_timestamp
AFTER UPDATE OF is_resolved ON code_issue
FOR EACH ROW
WHEN OLD.is_resolved = 0 AND NEW.is_resolved = 1
BEGIN
    UPDATE code_issue SET resolved_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Audit issue resolution
CREATE TRIGGER IF NOT EXISTS trg_issue_audit_resolve
AFTER UPDATE OF is_resolved ON code_issue
FOR EACH ROW
WHEN OLD.is_resolved = 0 AND NEW.is_resolved = 1
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values, new_values)
    VALUES ('code_issue', NEW.id, 'UPDATE',
        json_object('is_resolved', 0, 'severity', NEW.severity, 'category', NEW.category),
        json_object('is_resolved', 1, 'resolved_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
    );
END;

-- ============================================================================
-- RUNTIME TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_runtime_updated_at
AFTER UPDATE ON runtime
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE runtime SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-update projects_using count
CREATE TRIGGER IF NOT EXISTS trg_runtime_project_count_insert
AFTER INSERT ON project_runtime
FOR EACH ROW
BEGIN
    UPDATE runtime SET projects_using = (
        SELECT COUNT(*) FROM project_runtime WHERE runtime_id = NEW.runtime_id
    ) WHERE id = NEW.runtime_id;
END;

CREATE TRIGGER IF NOT EXISTS trg_runtime_project_count_delete
AFTER DELETE ON project_runtime
FOR EACH ROW
BEGIN
    UPDATE runtime SET projects_using = (
        SELECT COUNT(*) FROM project_runtime WHERE runtime_id = OLD.runtime_id
    ) WHERE id = OLD.runtime_id;
END;

-- Audit runtime version changes
CREATE TRIGGER IF NOT EXISTS trg_runtime_audit_version
AFTER UPDATE OF current_version ON runtime
FOR EACH ROW
WHEN OLD.current_version != NEW.current_version
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values, new_values)
    VALUES ('runtime', NEW.id, 'UPDATE',
        json_object('name', NEW.name, 'current_version', OLD.current_version),
        json_object('name', NEW.name, 'current_version', NEW.current_version)
    );
END;

-- ============================================================================
-- SPACE_ITEM TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_space_updated_at
AFTER UPDATE ON space_item
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE space_item SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-set cleaned_at timestamp
CREATE TRIGGER IF NOT EXISTS trg_space_clean_timestamp
AFTER UPDATE OF is_cleaned ON space_item
FOR EACH ROW
WHEN OLD.is_cleaned = 0 AND NEW.is_cleaned = 1
BEGIN
    UPDATE space_item SET
        cleaned_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
        cleaned_size_bytes = NEW.size_bytes
    WHERE id = NEW.id;
END;

-- Audit cleanup operations
CREATE TRIGGER IF NOT EXISTS trg_space_audit_clean
AFTER UPDATE OF is_cleaned ON space_item
FOR EACH ROW
WHEN OLD.is_cleaned = 0 AND NEW.is_cleaned = 1
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('space_item', NEW.id, 'UPDATE', json_object(
        'path', NEW.path, 'item_type', NEW.item_type,
        'size_bytes', NEW.size_bytes, 'cleaned_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    ));
END;

-- ============================================================================
-- BACKUP_SESSION TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_backup_updated_at
AFTER UPDATE ON backup_session
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE backup_session SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-set completed_at when status becomes terminal
CREATE TRIGGER IF NOT EXISTS trg_backup_complete_timestamp
AFTER UPDATE OF status ON backup_session
FOR EACH ROW
WHEN NEW.status IN ('completed', 'failed', 'cancelled') AND OLD.status NOT IN ('completed', 'failed', 'cancelled')
BEGIN
    UPDATE backup_session SET completed_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Recalculate session totals from entries
CREATE TRIGGER IF NOT EXISTS trg_backup_recalc_on_entry_complete
AFTER UPDATE OF status ON backup_entry
FOR EACH ROW
WHEN NEW.status IN ('completed', 'failed', 'skipped')
BEGIN
    UPDATE backup_session SET
        projects_backed_up = (SELECT COUNT(*) FROM backup_entry WHERE session_id = NEW.session_id AND status = 'completed'),
        projects_failed = (SELECT COUNT(*) FROM backup_entry WHERE session_id = NEW.session_id AND status = 'failed'),
        projects_skipped = (SELECT COUNT(*) FROM backup_entry WHERE session_id = NEW.session_id AND status = 'skipped'),
        copied_size_bytes = (SELECT COALESCE(SUM(copied_bytes), 0) FROM backup_entry WHERE session_id = NEW.session_id),
        excluded_size_bytes = (SELECT COALESCE(SUM(excluded_bytes), 0) FROM backup_entry WHERE session_id = NEW.session_id),
        files_copied = (SELECT COALESCE(SUM(copied_files), 0) FROM backup_entry WHERE session_id = NEW.session_id),
        files_failed = (SELECT COUNT(*) FROM backup_entry WHERE session_id = NEW.session_id AND status = 'failed')
    WHERE id = NEW.session_id;
END;

-- Audit backup completion
CREATE TRIGGER IF NOT EXISTS trg_backup_audit_complete
AFTER UPDATE OF status ON backup_session
FOR EACH ROW
WHEN NEW.status = 'completed'
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('backup_session', NEW.id, 'UPDATE', json_object(
        'status', 'completed', 'projects_backed_up', NEW.projects_backed_up,
        'copied_size_bytes', NEW.copied_size_bytes, 'excluded_size_bytes', NEW.excluded_size_bytes,
        'saved_pct', NEW.saved_pct
    ));
END;

-- ============================================================================
-- DEVELOPER_STAT TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_ds_updated_at
AFTER UPDATE ON developer_stat
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE developer_stat SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- ============================================================================
-- DEVELOPER_PROFILE TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_dp_updated_at
AFTER UPDATE ON developer_profile
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE developer_profile SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-recompute profile totals on project changes
CREATE TRIGGER IF NOT EXISTS trg_dp_recompute_on_project_insert
AFTER INSERT ON project
FOR EACH ROW
BEGIN
    UPDATE developer_profile SET
        total_projects = (SELECT COUNT(*) FROM project WHERE machine_id = NEW.machine_id),
        active_projects = (SELECT COUNT(*) FROM project WHERE machine_id = NEW.machine_id AND status = 'active'),
        total_lines_written = (SELECT COALESCE(SUM(total_lines), 0) FROM project WHERE machine_id = NEW.machine_id),
        avg_quality_score = (SELECT ROUND(AVG(quality_score), 1) FROM project WHERE machine_id = NEW.machine_id AND quality_score IS NOT NULL),
        languages_fluent = (SELECT COUNT(DISTINCT primary_language) FROM project WHERE machine_id = NEW.machine_id AND primary_language IS NOT NULL),
        last_computed = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    WHERE machine_id = NEW.machine_id;
END;

-- ============================================================================
-- TELEMETRY TRIGGERS
-- ============================================================================

-- Auto-set sent_at when marking as sent
CREATE TRIGGER IF NOT EXISTS trg_telemetry_sent_timestamp
AFTER UPDATE OF is_sent ON telemetry_ping
FOR EACH ROW
WHEN OLD.is_sent = 0 AND NEW.is_sent = 1
BEGIN
    UPDATE telemetry_ping SET sent_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- ============================================================================
-- ACTIVITY_EVENT TRIGGERS — Auto-link to work sessions
-- ============================================================================

-- Create activity event audit entry for file modifications
CREATE TRIGGER IF NOT EXISTS trg_ae_audit_insert
AFTER INSERT ON activity_event
FOR EACH ROW
WHEN NEW.event_type = 'file_modify' AND NEW.lines_changed > 100
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('activity_event', CAST(NEW.id AS TEXT), 'INSERT', json_object(
        'event_type', NEW.event_type, 'file_path', NEW.file_path,
        'lines_changed', NEW.lines_changed, 'language', NEW.language
    ));
END;

-- ============================================================================
-- CONFIG_STORE TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_config_updated_at
AFTER UPDATE ON config_store
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE config_store SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE key = NEW.key;
END;

-- Audit config changes (especially sensitive ones)
CREATE TRIGGER IF NOT EXISTS trg_config_audit_update
AFTER UPDATE ON config_store
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, old_values, new_values)
    VALUES ('config_store', NEW.key, 'UPDATE',
        json_object('value', CASE WHEN OLD.is_sensitive = 1 THEN '***REDACTED***' ELSE OLD.value END),
        json_object('value', CASE WHEN NEW.is_sensitive = 1 THEN '***REDACTED***' ELSE NEW.value END)
    );
END;

-- ============================================================================
-- NEXT_STEP TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_ns_updated_at
AFTER UPDATE ON next_step
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE next_step SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_ns_complete_timestamp
AFTER UPDATE OF is_completed ON next_step
FOR EACH ROW
WHEN OLD.is_completed = 0 AND NEW.is_completed = 1
BEGIN
    UPDATE next_step SET completed_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- ============================================================================
-- DEPENDENCY TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_dep_updated_at
AFTER UPDATE ON project_dependency
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE project_dependency SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Audit vulnerability detection
CREATE TRIGGER IF NOT EXISTS trg_dep_audit_vulnerability
AFTER UPDATE OF has_vulnerability ON project_dependency
FOR EACH ROW
WHEN OLD.has_vulnerability = 0 AND NEW.has_vulnerability = 1
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('project_dependency', NEW.id, 'UPDATE', json_object(
        'name', NEW.name, 'version', NEW.version,
        'vulnerability_severity', NEW.vulnerability_severity,
        'project_id', NEW.project_id
    ));
END;

-- ============================================================================
-- CROSS-TABLE INTEGRITY CONSTRAINTS (enforced via triggers)
-- ============================================================================

-- Prevent backup to same source location
CREATE TRIGGER IF NOT EXISTS trg_backup_prevent_same_source
BEFORE INSERT ON backup_entry
FOR EACH ROW
WHEN NEW.source_path = NEW.dest_path
BEGIN
    SELECT RAISE(ABORT, 'Backup destination cannot be the same as source path');
END;

-- Prevent cleaning space items with dangerous safety level without override
CREATE TRIGGER IF NOT EXISTS trg_space_prevent_dangerous_clean
BEFORE UPDATE OF is_cleaned ON space_item
FOR EACH ROW
WHEN NEW.is_cleaned = 1 AND OLD.safety_level = 'dangerous'
BEGIN
    SELECT RAISE(ABORT, 'Cannot auto-clean items with dangerous safety level — requires explicit confirmation');
END;

-- Prevent deleting projects that have active backups
CREATE TRIGGER IF NOT EXISTS trg_project_prevent_delete_during_backup
BEFORE DELETE ON project
FOR EACH ROW
WHEN EXISTS (
    SELECT 1 FROM backup_entry be
    JOIN backup_session bs ON be.session_id = bs.id
    WHERE be.project_id = OLD.id AND bs.status IN ('scanning', 'copying', 'verifying')
)
BEGIN
    SELECT RAISE(ABORT, 'Cannot delete project while backup is in progress');
END;

-- ============================================================================
-- DATA RETENTION — Auto-cleanup of old data
-- ============================================================================

-- Clean old telemetry pings (sent > 30 days ago)
CREATE TRIGGER IF NOT EXISTS trg_telemetry_retention
AFTER INSERT ON telemetry_ping
FOR EACH ROW
WHEN (SELECT COUNT(*) FROM telemetry_ping WHERE is_sent = 1) > 10000
BEGIN
    DELETE FROM telemetry_ping
    WHERE is_sent = 1
    AND sent_at < strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-30 days')
    AND id IN (SELECT id FROM telemetry_ping WHERE is_sent = 1 ORDER BY sent_at ASC LIMIT 1000);
END;

-- Clean old audit logs (> 90 days, keep last 50000)
CREATE TRIGGER IF NOT EXISTS trg_audit_retention
AFTER INSERT ON audit_log
FOR EACH ROW
WHEN (SELECT COUNT(*) FROM audit_log) > 50000
BEGIN
    DELETE FROM audit_log
    WHERE timestamp < strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '-90 days')
    AND id IN (SELECT id FROM audit_log ORDER BY timestamp ASC LIMIT 5000);
END;

-- ============================================================================
-- End of Triggers v2.0
-- ============================================================================
