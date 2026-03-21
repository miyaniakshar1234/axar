-- ============================================================================
-- AXAR SQL — Advanced Stored Procedures and Trigger System
-- From PRD.md: "Complex triggers, cascade operations, data integrity"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Project Auto-Classification Trigger
-- ============================================================================
-- Automatically classify project status and type when files are updated

CREATE TRIGGER IF NOT EXISTS trg_auto_classify_project
AFTER UPDATE ON project_file
FOR EACH ROW
WHEN NEW.line_count != OLD.line_count OR NEW.size_bytes != OLD.size_bytes
BEGIN
    -- Update project statistics
    UPDATE project SET
        total_files = (
            SELECT COUNT(*) FROM project_file WHERE project_id = NEW.project_id
        ),
        total_size_bytes = (
            SELECT COALESCE(SUM(size_bytes), 0) FROM project_file WHERE project_id = NEW.project_id
        ),
        primary_language = (
            SELECT detected_language
            FROM project_file
            WHERE project_id = NEW.project_id
              AND detected_language IS NOT NULL
            GROUP BY detected_language
            ORDER BY SUM(line_count) DESC
            LIMIT 1
        ),
        updated_at = DATETIME('now')
    WHERE id = NEW.project_id;

    -- Log the auto-classification event
    INSERT INTO audit_log (table_name, record_id, action, old_value, new_value, created_at)
    SELECT 'project',
           NEW.project_id,
           'auto_classify',
           (SELECT primary_language FROM project WHERE id = NEW.project_id),
           (SELECT detected_language FROM project_file WHERE project_id = NEW.project_id
            AND detected_language IS NOT NULL
            GROUP BY detected_language ORDER BY SUM(line_count) DESC LIMIT 1),
           DATETIME('now')
    WHERE EXISTS (SELECT 1 FROM project WHERE id = NEW.project_id);
END;

-- ============================================================================
-- 2. Cascade Delete Trigger — Clean up orphans
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_cascade_project_delete
AFTER DELETE ON project
FOR EACH ROW
BEGIN
    -- Remove all project files
    DELETE FROM project_file WHERE project_id = OLD.id;

    -- Remove all space items
    DELETE FROM space_item WHERE project_id = OLD.id;

    -- Remove all code issues
    DELETE FROM code_issue WHERE project_id = OLD.id;

    -- Remove all backup sessions
    DELETE FROM backup_entry
    WHERE session_id IN (SELECT id FROM backup_session WHERE project_id = OLD.id);
    DELETE FROM backup_session WHERE project_id = OLD.id;

    -- Remove all activity events
    DELETE FROM activity_event WHERE project_id = OLD.id;

    -- Remove all work sessions
    DELETE FROM work_session WHERE project_id = OLD.id;

    -- Remove all next steps
    DELETE FROM next_step WHERE project_id = OLD.id;

    -- Remove dependencies
    DELETE FROM project_dependency WHERE project_id = OLD.id;

    -- Log deletion
    INSERT INTO audit_log (table_name, record_id, action, old_value, created_at)
    VALUES ('project', OLD.id, 'cascade_delete', OLD.name, DATETIME('now'));
END;

-- ============================================================================
-- 3. Developer Statistics Auto-Computation
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_compute_developer_stats
AFTER INSERT ON activity_event
FOR EACH ROW
WHEN NEW.event_type IN ('file_created', 'file_modified', 'file_deleted', 'commit')
BEGIN
    -- Upsert developer daily statistics
    INSERT INTO developer_stat (developer_name, stat_date, primary_language, lines_added, commits)
    VALUES (
        COALESCE(NEW.metadata, 'unknown'),
        DATE(NEW.created_at),
        (SELECT primary_language FROM project WHERE id = NEW.project_id),
        CASE WHEN NEW.event_type = 'file_created' THEN 100
             WHEN NEW.event_type = 'file_modified' THEN 25
             ELSE 0
        END,
        CASE WHEN NEW.event_type = 'commit' THEN 1 ELSE 0 END
    )
    ON CONFLICT(developer_name, stat_date) DO UPDATE SET
        lines_added = developer_stat.lines_added + EXCLUDED.lines_added,
        commits = developer_stat.commits + EXCLUDED.commits,
        updated_at = DATETIME('now');
END;

-- ============================================================================
-- 4. Space Reclamation Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS reclamation_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    space_item_id INTEGER NOT NULL,
    project_id INTEGER NOT NULL,
    directory_name TEXT NOT NULL,
    size_bytes INTEGER NOT NULL DEFAULT 0,
    reclaimed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    method TEXT NOT NULL DEFAULT 'manual', -- manual, automatic, scheduled
    restored_after INTEGER DEFAULT NULL,     -- seconds until restore attempted
    status TEXT NOT NULL DEFAULT 'completed', -- completed, failed, restored
    FOREIGN KEY (project_id) REFERENCES project(id)
);

CREATE INDEX IF NOT EXISTS idx_reclamation_project ON reclamation_log(project_id);
CREATE INDEX IF NOT EXISTS idx_reclamation_date ON reclamation_log(reclaimed_at);

-- Trigger: Log reclamation when space item is deleted
CREATE TRIGGER IF NOT EXISTS trg_log_reclamation
AFTER DELETE ON space_item
FOR EACH ROW
BEGIN
    INSERT INTO reclamation_log (space_item_id, project_id, directory_name, size_bytes, method)
    VALUES (OLD.id, OLD.project_id, OLD.directory_name, OLD.size_bytes, 'manual');
END;

-- View: Reclamation summary
CREATE VIEW IF NOT EXISTS vw_reclamation_summary AS
SELECT
    strftime('%Y-%m', reclaimed_at) AS month,
    COUNT(*) AS items_reclaimed,
    SUM(size_bytes) AS total_bytes_reclaimed,
    CASE
        WHEN SUM(size_bytes) >= 1073741824 THEN ROUND(SUM(size_bytes) / 1073741824.0, 2) || ' GB'
        WHEN SUM(size_bytes) >= 1048576 THEN ROUND(SUM(size_bytes) / 1048576.0, 1) || ' MB'
        ELSE ROUND(SUM(size_bytes) / 1024.0, 1) || ' KB'
    END AS human_readable,
    COUNT(DISTINCT project_id) AS projects_affected,
    GROUP_CONCAT(DISTINCT method) AS methods_used,
    SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS successful,
    SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed
FROM reclamation_log
GROUP BY strftime('%Y-%m', reclaimed_at)
ORDER BY month DESC;

-- ============================================================================
-- 5. Telemetry Data Warehouse Tables
-- ============================================================================

CREATE TABLE IF NOT EXISTS telemetry_metrics (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    metric_name TEXT NOT NULL,
    metric_value REAL NOT NULL,
    metric_unit TEXT DEFAULT '',
    source TEXT NOT NULL DEFAULT 'system',
    dimensions TEXT DEFAULT '{}', -- JSON dimensions
    recorded_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    aggregation_window TEXT DEFAULT 'raw', -- raw, 1m, 5m, 1h, 1d
    tags TEXT DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_tmetrics_name ON telemetry_metrics(metric_name, recorded_at);
CREATE INDEX IF NOT EXISTS idx_tmetrics_source ON telemetry_metrics(source, recorded_at);
CREATE INDEX IF NOT EXISTS idx_tmetrics_window ON telemetry_metrics(aggregation_window, recorded_at);

-- Pre-aggregated 1-minute rollups trigger
CREATE TRIGGER IF NOT EXISTS trg_aggregate_1m
AFTER INSERT ON telemetry_metrics
FOR EACH ROW
WHEN NEW.aggregation_window = 'raw'
BEGIN
    INSERT OR REPLACE INTO telemetry_metrics (
        metric_name, metric_value, metric_unit, source, aggregation_window, recorded_at
    )
    SELECT
        NEW.metric_name,
        AVG(metric_value),
        NEW.metric_unit,
        NEW.source,
        '1m',
        strftime('%Y-%m-%d %H:%M:00', NEW.recorded_at)
    FROM telemetry_metrics
    WHERE metric_name = NEW.metric_name
      AND aggregation_window = 'raw'
      AND recorded_at >= strftime('%Y-%m-%d %H:%M:00', NEW.recorded_at)
      AND recorded_at < strftime('%Y-%m-%d %H:%M:00', NEW.recorded_at, '+1 minute');
END;

-- Telemetry dashboard view
CREATE VIEW IF NOT EXISTS vw_telemetry_dashboard AS
WITH latest AS (
    SELECT
        metric_name,
        metric_value,
        metric_unit,
        source,
        recorded_at,
        ROW_NUMBER() OVER (PARTITION BY metric_name ORDER BY recorded_at DESC) AS rn
    FROM telemetry_metrics
    WHERE aggregation_window = 'raw'
),
stats AS (
    SELECT
        metric_name,
        COUNT(*) AS sample_count,
        AVG(metric_value) AS avg_value,
        MIN(metric_value) AS min_value,
        MAX(metric_value) AS max_value,
        AVG(metric_value) - LAG(AVG(metric_value), 1) OVER (
            PARTITION BY metric_name ORDER BY strftime('%Y-%m-%d %H', recorded_at)
        ) AS hourly_delta
    FROM telemetry_metrics
    WHERE aggregation_window = 'raw'
      AND recorded_at >= DATETIME('now', '-24 hours')
    GROUP BY metric_name
)
SELECT
    l.metric_name,
    l.metric_value AS latest_value,
    l.metric_unit,
    l.source,
    l.recorded_at AS latest_recorded,
    s.sample_count,
    ROUND(s.avg_value, 2) AS avg_24h,
    ROUND(s.min_value, 2) AS min_24h,
    ROUND(s.max_value, 2) AS max_24h,
    CASE
        WHEN s.hourly_delta > 0 THEN 'INCREASING'
        WHEN s.hourly_delta < 0 THEN 'DECREASING'
        ELSE 'STABLE'
    END AS trend
FROM latest l
LEFT JOIN stats s ON s.metric_name = l.metric_name
WHERE l.rn = 1
ORDER BY l.metric_name;

-- ============================================================================
-- 6. Work Session Analytics
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_work_session_analytics AS
WITH session_data AS (
    SELECT
        ws.id,
        ws.project_id,
        p.name AS project_name,
        ws.started_at,
        ws.ended_at,
        ROUND(
            (JULIANDAY(COALESCE(ws.ended_at, DATETIME('now'))) - JULIANDAY(ws.started_at)) * 24 * 60,
            1
        ) AS duration_minutes,
        strftime('%w', ws.started_at) AS day_of_week,
        strftime('%H', ws.started_at) AS start_hour
    FROM work_session ws
    JOIN project p ON p.id = ws.project_id
),
enriched AS (
    SELECT *,
        CASE day_of_week
            WHEN '0' THEN 'Sunday'
            WHEN '1' THEN 'Monday'
            WHEN '2' THEN 'Tuesday'
            WHEN '3' THEN 'Wednesday'
            WHEN '4' THEN 'Thursday'
            WHEN '5' THEN 'Friday'
            WHEN '6' THEN 'Saturday'
        END AS day_name,
        CASE
            WHEN CAST(start_hour AS INTEGER) < 6 THEN 'Night Owl'
            WHEN CAST(start_hour AS INTEGER) < 12 THEN 'Morning Coder'
            WHEN CAST(start_hour AS INTEGER) < 18 THEN 'Afternoon Builder'
            ELSE 'Evening Hacker'
        END AS coding_persona,
        NTILE(4) OVER (ORDER BY duration_minutes) AS duration_quartile,
        SUM(duration_minutes) OVER (
            PARTITION BY project_id
            ORDER BY started_at
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS rolling_7_session_total
    FROM session_data
)
SELECT
    project_name,
    day_name,
    coding_persona,
    ROUND(duration_minutes, 1) AS duration_minutes,
    CASE duration_quartile
        WHEN 1 THEN 'SHORT'
        WHEN 2 THEN 'MEDIUM'
        WHEN 3 THEN 'LONG'
        WHEN 4 THEN 'MARATHON'
    END AS session_type,
    ROUND(rolling_7_session_total, 0) AS rolling_7_total_mins,
    started_at,
    ended_at
FROM enriched
ORDER BY started_at DESC;

-- ============================================================================
-- 7. Dependency Graph Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dependency_graph AS
WITH RECURSIVE dep_tree(project_id, dep_name, dep_version, depth, path) AS (
    -- Base: direct dependencies
    SELECT
        pd.project_id,
        pd.dependency_name,
        pd.version_constraint,
        1,
        pd.dependency_name
    FROM project_dependency pd

    UNION ALL

    -- Recursive: transitive dependencies (if we track them)
    SELECT
        dt.project_id,
        pd2.dependency_name,
        pd2.version_constraint,
        dt.depth + 1,
        dt.path || ' → ' || pd2.dependency_name
    FROM dep_tree dt
    JOIN project_dependency pd2 ON pd2.project_id = (
        SELECT id FROM project WHERE name = dt.dep_name LIMIT 1
    )
    WHERE dt.depth < 5  -- Limit recursion depth
      AND INSTR(dt.path, pd2.dependency_name) = 0  -- Prevent cycles
),
dep_stats AS (
    SELECT
        p.name AS project_name,
        COUNT(DISTINCT dt.dep_name) AS total_deps,
        MAX(dt.depth) AS max_depth,
        SUM(CASE WHEN dt.depth = 1 THEN 1 ELSE 0 END) AS direct_deps,
        SUM(CASE WHEN dt.depth > 1 THEN 1 ELSE 0 END) AS transitive_deps
    FROM dep_tree dt
    JOIN project p ON p.id = dt.project_id
    GROUP BY p.name
)
SELECT
    project_name,
    total_deps,
    direct_deps,
    transitive_deps,
    max_depth,
    CASE
        WHEN total_deps > 100 THEN 'CRITICAL - Dependency explosion'
        WHEN total_deps > 50 THEN 'HIGH - Consider reducing'
        WHEN total_deps > 20 THEN 'MODERATE'
        ELSE 'HEALTHY'
    END AS dependency_health,
    ROUND(100.0 * transitive_deps / NULLIF(total_deps, 0), 1) AS transitive_pct
FROM dep_stats
ORDER BY total_deps DESC;

-- ============================================================================
-- 8. Issue Lifecycle Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS issue_lifecycle (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    issue_id INTEGER NOT NULL,
    from_status TEXT NOT NULL,
    to_status TEXT NOT NULL,
    transitioned_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    transitioned_by TEXT DEFAULT 'system',
    notes TEXT DEFAULT '',
    FOREIGN KEY (issue_id) REFERENCES code_issue(id)
);

CREATE INDEX IF NOT EXISTS idx_issue_lifecycle ON issue_lifecycle(issue_id, transitioned_at);

-- Track issue status changes
CREATE TRIGGER IF NOT EXISTS trg_issue_status_change
AFTER UPDATE OF resolution_status ON code_issue
FOR EACH ROW
WHEN NEW.resolution_status != OLD.resolution_status
BEGIN
    INSERT INTO issue_lifecycle (issue_id, from_status, to_status)
    VALUES (NEW.id, OLD.resolution_status, NEW.resolution_status);

    -- Auto-set resolution date
    UPDATE code_issue
    SET resolved_at = CASE WHEN NEW.resolution_status = 'resolved' THEN DATETIME('now') ELSE NULL END
    WHERE id = NEW.id;
END;

-- Issue resolution metrics
CREATE VIEW IF NOT EXISTS vw_issue_resolution_metrics AS
WITH resolution_times AS (
    SELECT
        ci.id,
        ci.severity,
        ci.issue_type,
        ci.resolution_status,
        p.name AS project_name,
        ci.created_at,
        ci.resolved_at,
        CASE WHEN ci.resolved_at IS NOT NULL
            THEN ROUND(JULIANDAY(ci.resolved_at) - JULIANDAY(ci.created_at), 1)
            ELSE NULL
        END AS days_to_resolve,
        (SELECT COUNT(*) FROM issue_lifecycle il WHERE il.issue_id = ci.id) AS status_transitions
    FROM code_issue ci
    JOIN project p ON p.id = ci.project_id
)
SELECT
    project_name,
    severity,
    COUNT(*) AS total_issues,
    SUM(CASE WHEN resolution_status = 'resolved' THEN 1 ELSE 0 END) AS resolved,
    SUM(CASE WHEN resolution_status = 'open' THEN 1 ELSE 0 END) AS open_count,
    ROUND(AVG(days_to_resolve), 1) AS avg_resolution_days,
    MIN(days_to_resolve) AS fastest_resolution_days,
    MAX(days_to_resolve) AS slowest_resolution_days,
    ROUND(AVG(status_transitions), 1) AS avg_transitions,
    ROUND(100.0 * SUM(CASE WHEN resolution_status = 'resolved' THEN 1 ELSE 0 END) / COUNT(*), 1)
        AS resolution_rate
FROM resolution_times
GROUP BY project_name, severity
ORDER BY project_name, 
    CASE severity
        WHEN 'critical' THEN 1
        WHEN 'high' THEN 2
        WHEN 'medium' THEN 3
        WHEN 'low' THEN 4
        ELSE 5
    END;

-- ============================================================================
-- 9. Configuration Change Audit
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_config_audit
AFTER UPDATE ON config_store
FOR EACH ROW
WHEN NEW.config_value != OLD.config_value
BEGIN
    INSERT INTO audit_log (table_name, record_id, action, old_value, new_value, created_at)
    VALUES ('config_store', OLD.id, 'config_change',
            OLD.config_key || '=' || OLD.config_value,
            NEW.config_key || '=' || NEW.config_value,
            DATETIME('now'));
END;

CREATE TRIGGER IF NOT EXISTS trg_config_insert_audit
AFTER INSERT ON config_store
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, action, new_value, created_at)
    VALUES ('config_store', NEW.id, 'config_created',
            NEW.config_key || '=' || NEW.config_value,
            DATETIME('now'));
END;

-- ============================================================================
-- 10. Materialized View Refresh System
-- ============================================================================

CREATE TABLE IF NOT EXISTS materialized_view_state (
    view_name TEXT PRIMARY KEY,
    last_refresh TEXT NOT NULL DEFAULT (DATETIME('now')),
    refresh_count INTEGER NOT NULL DEFAULT 0,
    avg_refresh_ms REAL DEFAULT 0,
    last_row_count INTEGER DEFAULT 0,
    auto_refresh_interval_sec INTEGER DEFAULT 3600, -- 1 hour
    is_enabled INTEGER NOT NULL DEFAULT 1
);

-- Register built-in materialized views
INSERT OR IGNORE INTO materialized_view_state (view_name, auto_refresh_interval_sec)
VALUES
    ('vw_language_matrix', 3600),
    ('vw_health_trend', 1800),
    ('vw_developer_velocity', 3600),
    ('vw_code_debt_scorecard', 7200),
    ('vw_space_reclaim_analysis', 1800),
    ('vw_backup_coverage_dashboard', 900),
    ('vw_activity_heatmap', 3600),
    ('vw_tech_stack_diversity', 7200),
    ('vw_project_similarity', 14400),
    ('vw_telemetry_dashboard', 300),
    ('vw_work_session_analytics', 1800),
    ('vw_dependency_graph', 7200),
    ('vw_issue_resolution_metrics', 3600);

-- View refresh status
CREATE VIEW IF NOT EXISTS vw_materialized_view_health AS
SELECT
    view_name,
    last_refresh,
    refresh_count,
    ROUND(avg_refresh_ms, 1) AS avg_refresh_ms,
    last_row_count,
    auto_refresh_interval_sec,
    is_enabled,
    ROUND((JULIANDAY('now') - JULIANDAY(last_refresh)) * 86400) AS seconds_since_refresh,
    CASE
        WHEN is_enabled = 0 THEN 'DISABLED'
        WHEN (JULIANDAY('now') - JULIANDAY(last_refresh)) * 86400 > auto_refresh_interval_sec * 2 THEN 'STALE'
        WHEN (JULIANDAY('now') - JULIANDAY(last_refresh)) * 86400 > auto_refresh_interval_sec THEN 'DUE'
        ELSE 'FRESH'
    END AS freshness_status
FROM materialized_view_state
ORDER BY
    CASE
        WHEN is_enabled = 0 THEN 2
        WHEN (JULIANDAY('now') - JULIANDAY(last_refresh)) * 86400 > auto_refresh_interval_sec THEN 0
        ELSE 1
    END,
    last_refresh ASC;

-- ============================================================================
-- 11. Database Health Checks
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_database_health AS
SELECT 'table_count' AS metric,
       CAST((SELECT COUNT(*) FROM sqlite_master WHERE type = 'table') AS TEXT) AS value,
       '' AS detail

UNION ALL
SELECT 'view_count',
       CAST((SELECT COUNT(*) FROM sqlite_master WHERE type = 'view') AS TEXT), ''

UNION ALL
SELECT 'trigger_count',
       CAST((SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger') AS TEXT), ''

UNION ALL
SELECT 'index_count',
       CAST((SELECT COUNT(*) FROM sqlite_master WHERE type = 'index') AS TEXT), ''

UNION ALL
SELECT 'total_projects',
       CAST((SELECT COUNT(*) FROM project) AS TEXT), ''

UNION ALL
SELECT 'total_files',
       CAST((SELECT COUNT(*) FROM project_file) AS TEXT), ''

UNION ALL
SELECT 'total_issues',
       CAST((SELECT COUNT(*) FROM code_issue) AS TEXT), ''

UNION ALL
SELECT 'total_audit_entries',
       CAST((SELECT COUNT(*) FROM audit_log) AS TEXT), ''

UNION ALL
SELECT 'total_backups',
       CAST((SELECT COUNT(*) FROM backup_session) AS TEXT), ''

UNION ALL
SELECT 'total_config_entries',
       CAST((SELECT COUNT(*) FROM config_store) AS TEXT), ''

UNION ALL
SELECT 'total_runtimes',
       CAST((SELECT COUNT(*) FROM runtime) AS TEXT), ''

UNION ALL
SELECT 'integrity_check',
       (SELECT CASE WHEN integrity_check = 'ok' THEN 'PASSED' ELSE 'FAILED' END
        FROM pragma_integrity_check LIMIT 1),
       '';
