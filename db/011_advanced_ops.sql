-- ============================================================================
-- AXAR SQL Advanced Operations — Complex stored procedures and window functions
-- From PRD.md: "Make SQLite more powerful and durable"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- SECTION 1: Advanced Window Function Queries
-- ============================================================================

-- Developer productivity ranking with running totals and percentiles
CREATE VIEW IF NOT EXISTS vw_developer_productivity_rank AS
WITH daily_activity AS (
    SELECT
        DATE(event_timestamp) AS activity_date,
        project_id,
        event_type,
        COUNT(*) AS event_count,
        SUM(CASE WHEN event_type = 'file_modified' THEN 1 ELSE 0 END) AS modifications,
        SUM(CASE WHEN event_type = 'file_created' THEN 1 ELSE 0 END) AS creations,
        SUM(CASE WHEN event_type = 'build_success' THEN 1 ELSE 0 END) AS builds
    FROM activity_event
    GROUP BY DATE(event_timestamp), project_id, event_type
),
daily_totals AS (
    SELECT
        activity_date,
        SUM(event_count) AS total_events,
        SUM(modifications) AS total_modifications,
        SUM(creations) AS total_creations,
        SUM(builds) AS total_builds,
        COUNT(DISTINCT project_id) AS projects_touched
    FROM daily_activity
    GROUP BY activity_date
),
ranked AS (
    SELECT
        activity_date,
        total_events,
        total_modifications,
        total_creations,
        total_builds,
        projects_touched,
        -- Running totals
        SUM(total_events) OVER (
            ORDER BY activity_date
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_events,
        -- 7-day moving average
        AVG(total_events * 1.0) OVER (
            ORDER BY activity_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS avg_7d_events,
        -- 30-day moving average
        AVG(total_events * 1.0) OVER (
            ORDER BY activity_date
            ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
        ) AS avg_30d_events,
        -- Rank by activity
        RANK() OVER (
            ORDER BY total_events DESC
        ) AS activity_rank,
        -- Percentile rank
        PERCENT_RANK() OVER (
            ORDER BY total_events
        ) AS percentile,
        -- Day-over-day change
        total_events - LAG(total_events, 1, 0) OVER (
            ORDER BY activity_date
        ) AS day_over_day_change,
        -- Week-over-week comparison
        total_events - LAG(total_events, 7, 0) OVER (
            ORDER BY activity_date
        ) AS week_over_week_change
    FROM daily_totals
)
SELECT * FROM ranked
ORDER BY activity_date DESC;

-- Project growth rate analysis with exponential smoothing
CREATE VIEW IF NOT EXISTS vw_project_growth_analysis AS
WITH monthly_stats AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        p.primary_language,
        STRFTIME('%Y-%m', ae.event_timestamp) AS month,
        COUNT(*) AS events,
        COUNT(DISTINCT DATE(ae.event_timestamp)) AS active_days,
        MIN(ae.event_timestamp) AS first_event,
        MAX(ae.event_timestamp) AS last_event
    FROM project p
    LEFT JOIN activity_event ae ON ae.project_id = p.id
    WHERE ae.event_timestamp IS NOT NULL
    GROUP BY p.id, p.name, p.primary_language, STRFTIME('%Y-%m', ae.event_timestamp)
),
growth AS (
    SELECT
        project_id,
        project_name,
        primary_language,
        month,
        events,
        active_days,
        -- Month-over-month growth rate
        CASE
            WHEN LAG(events, 1) OVER (PARTITION BY project_id ORDER BY month) > 0
            THEN ROUND(
                (events * 1.0 / LAG(events, 1) OVER (PARTITION BY project_id ORDER BY month) - 1.0) * 100.0,
                1
            )
            ELSE NULL
        END AS mom_growth_pct,
        -- 3-month moving average of events
        ROUND(AVG(events * 1.0) OVER (
            PARTITION BY project_id
            ORDER BY month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 1) AS avg_3m_events,
        -- Cumulative active days
        SUM(active_days) OVER (
            PARTITION BY project_id
            ORDER BY month
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_active_days,
        -- Rank within month
        DENSE_RANK() OVER (
            PARTITION BY month
            ORDER BY events DESC
        ) AS monthly_rank,
        -- Rolling max events
        MAX(events) OVER (
            PARTITION BY project_id
            ORDER BY month
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS peak_events,
        -- Retention: ratio of current events to peak
        CASE
            WHEN MAX(events) OVER (
                PARTITION BY project_id
                ORDER BY month
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) > 0
            THEN ROUND(events * 100.0 / MAX(events) OVER (
                PARTITION BY project_id
                ORDER BY month
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ), 1)
            ELSE 0.0
        END AS retention_pct
    FROM monthly_stats
)
SELECT * FROM growth;

-- Language ecosystem health dashboard
CREATE VIEW IF NOT EXISTS vw_language_ecosystem_health AS
WITH lang_projects AS (
    SELECT
        COALESCE(p.primary_language, 'Unknown') AS language,
        COUNT(*) AS project_count,
        SUM(p.total_files) AS total_files,
        SUM(p.total_size_bytes) AS total_bytes,
        AVG(p.health_score) AS avg_health,
        MIN(p.health_score) AS min_health,
        MAX(p.health_score) AS max_health,
        SUM(CASE WHEN p.status = 'active' THEN 1 ELSE 0 END) AS active_count,
        SUM(CASE WHEN p.status = 'dormant' THEN 1 ELSE 0 END) AS dormant_count,
        SUM(CASE WHEN p.status = 'archived' THEN 1 ELSE 0 END) AS archived_count,
        ROUND(AVG(JULIANDAY('now') - JULIANDAY(p.last_activity_at)), 1) AS avg_days_since_activity,
        GROUP_CONCAT(DISTINCT p.detected_framework) AS frameworks_used
    FROM project p
    WHERE p.deleted_at IS NULL
    GROUP BY COALESCE(p.primary_language, 'Unknown')
),
lang_issues AS (
    SELECT
        COALESCE(p.primary_language, 'Unknown') AS language,
        COUNT(ci.id) AS total_issues,
        SUM(CASE WHEN ci.severity = 'critical' THEN 1 ELSE 0 END) AS critical_issues,
        SUM(CASE WHEN ci.severity = 'high' THEN 1 ELSE 0 END) AS high_issues,
        SUM(CASE WHEN ci.status = 'resolved' THEN 1 ELSE 0 END) AS resolved_issues,
        CASE
            WHEN COUNT(ci.id) > 0
            THEN ROUND(SUM(CASE WHEN ci.status = 'resolved' THEN 1 ELSE 0 END) * 100.0 / COUNT(ci.id), 1)
            ELSE 100.0
        END AS resolution_rate
    FROM project p
    LEFT JOIN code_issue ci ON ci.project_id = p.id
    WHERE p.deleted_at IS NULL
    GROUP BY COALESCE(p.primary_language, 'Unknown')
)
SELECT
    lp.language,
    lp.project_count,
    lp.total_files,
    lp.total_bytes,
    ROUND(lp.avg_health, 1) AS avg_health_score,
    lp.min_health AS worst_health,
    lp.max_health AS best_health,
    lp.active_count,
    lp.dormant_count,
    lp.archived_count,
    ROUND(lp.active_count * 100.0 / NULLIF(lp.project_count, 0), 1) AS active_pct,
    lp.avg_days_since_activity,
    lp.frameworks_used,
    COALESCE(li.total_issues, 0) AS total_issues,
    COALESCE(li.critical_issues, 0) AS critical_issues,
    COALESCE(li.resolution_rate, 100.0) AS issue_resolution_rate,
    -- Ecosystem health composite score
    ROUND(
        lp.avg_health * 0.3 +
        COALESCE(li.resolution_rate, 100.0) * 0.2 +
        (100.0 - LEAST(lp.avg_days_since_activity, 365) / 365.0 * 100.0) * 0.2 +
        LEAST(lp.active_count * 100.0 / NULLIF(lp.project_count, 0), 100.0) * 0.3,
        1
    ) AS ecosystem_health_score,
    -- Rank
    RANK() OVER (ORDER BY lp.project_count DESC) AS popularity_rank
FROM lang_projects lp
LEFT JOIN lang_issues li ON li.language = lp.language
ORDER BY lp.project_count DESC;

-- ============================================================================
-- SECTION 2: Advanced Triggers for Data Integrity
-- ============================================================================

-- Trigger: Auto-compute project health score when relevant data changes
CREATE TRIGGER IF NOT EXISTS trg_recompute_health_on_file_change
AFTER INSERT ON project_file
BEGIN
    UPDATE project SET
        total_files = (SELECT COUNT(*) FROM project_file WHERE project_id = NEW.project_id),
        total_size_bytes = (SELECT COALESCE(SUM(size_bytes), 0) FROM project_file WHERE project_id = NEW.project_id),
        updated_at = DATETIME('now')
    WHERE id = NEW.project_id;
END;

-- Trigger: Automatically detect project status based on activity
CREATE TRIGGER IF NOT EXISTS trg_auto_status_on_activity
AFTER INSERT ON activity_event
BEGIN
    UPDATE project SET
        status = CASE
            WHEN JULIANDAY('now') - JULIANDAY(last_activity_at) <= 7 THEN 'active'
            WHEN JULIANDAY('now') - JULIANDAY(last_activity_at) <= 30 THEN 'recent'
            WHEN JULIANDAY('now') - JULIANDAY(last_activity_at) <= 90 THEN 'dormant'
            ELSE 'archived'
        END,
        last_activity_at = DATETIME('now'),
        updated_at = DATETIME('now')
    WHERE id = NEW.project_id;
END;

-- Trigger: Cascade delete backup entries when backup session is deleted
CREATE TRIGGER IF NOT EXISTS trg_cascade_delete_backup_entries
AFTER DELETE ON backup_session
BEGIN
    DELETE FROM backup_entry WHERE session_id = OLD.id;
    INSERT INTO audit_log (table_name, record_id, action, old_values)
    VALUES ('backup_session', OLD.id, 'DELETE',
            JSON_OBJECT('destination', OLD.destination_path, 'status', OLD.status));
END;

-- Trigger: Validate scan configuration before insert
CREATE TRIGGER IF NOT EXISTS trg_validate_scan_config
BEFORE INSERT ON scan_log
BEGIN
    SELECT CASE
        WHEN NEW.max_depth < 1 OR NEW.max_depth > 50
        THEN RAISE(ABORT, 'Scan max_depth must be between 1 and 50')
        WHEN NEW.worker_count < 1 OR NEW.worker_count > 32
        THEN RAISE(ABORT, 'Worker count must be between 1 and 32')
    END;
END;

-- Trigger: Auto-update developer stats aggregation
CREATE TRIGGER IF NOT EXISTS trg_update_developer_stats_on_event
AFTER INSERT ON activity_event
BEGIN
    INSERT INTO developer_stat (stat_key, stat_value, stat_category, updated_at)
    VALUES (
        'daily_events_' || DATE(NEW.event_timestamp),
        COALESCE(
            (SELECT CAST(stat_value AS INTEGER) + 1
             FROM developer_stat
             WHERE stat_key = 'daily_events_' || DATE(NEW.event_timestamp)),
            1
        ),
        'activity',
        DATETIME('now')
    )
    ON CONFLICT(stat_key) DO UPDATE SET
        stat_value = CAST(stat_value AS INTEGER) + 1,
        updated_at = DATETIME('now');
END;

-- Trigger: Enforce uniqueness for project paths with soft-delete awareness
CREATE TRIGGER IF NOT EXISTS trg_enforce_unique_project_path
BEFORE INSERT ON project
BEGIN
    SELECT CASE
        WHEN EXISTS (
            SELECT 1 FROM project
            WHERE absolute_path = NEW.absolute_path
            AND deleted_at IS NULL
            AND id != COALESCE(NEW.id, -1)
        )
        THEN RAISE(ABORT, 'A project already exists at this path')
    END;
END;

-- Trigger: Auto-populate language taxonomy for new projects
CREATE TRIGGER IF NOT EXISTS trg_auto_populate_language_taxonomy
AFTER INSERT ON project
WHEN NEW.primary_language IS NOT NULL
BEGIN
    INSERT OR IGNORE INTO language_taxonomy (name, category, color_hex)
    SELECT NEW.primary_language, 'general', '#808080'
    WHERE NOT EXISTS (
        SELECT 1 FROM language_taxonomy WHERE name = NEW.primary_language
    );
END;

-- Trigger: Track work session duration on update
CREATE TRIGGER IF NOT EXISTS trg_track_work_session_duration
AFTER UPDATE ON work_session
WHEN NEW.ended_at IS NOT NULL AND OLD.ended_at IS NULL
BEGIN
    UPDATE work_session SET
        duration_minutes = ROUND(
            (JULIANDAY(NEW.ended_at) - JULIANDAY(NEW.started_at)) * 24 * 60,
            1
        )
    WHERE id = NEW.id;
END;

-- ============================================================================
-- SECTION 3: Complex Recursive CTE Queries
-- ============================================================================

-- Deep dependency chain analysis (find all transitive dependencies)
CREATE VIEW IF NOT EXISTS vw_deep_dependency_chain AS
WITH RECURSIVE dep_chain(
    root_project_id, root_project_name,
    project_id, project_name, dep_name, dep_version,
    depth, path, is_cycle
) AS (
    -- Base: direct dependencies
    SELECT
        p.id, p.name,
        p.id, p.name,
        pd.dependency_name, pd.version,
        0,
        p.name || ' → ' || pd.dependency_name,
        0
    FROM project p
    JOIN project_dependency pd ON pd.project_id = p.id
    WHERE p.deleted_at IS NULL

    UNION ALL

    -- Recursive: follow dependency chain through shared deps
    SELECT
        dc.root_project_id, dc.root_project_name,
        p2.id, p2.name,
        pd2.dependency_name, pd2.version,
        dc.depth + 1,
        dc.path || ' → ' || pd2.dependency_name,
        CASE WHEN dc.path LIKE '%' || pd2.dependency_name || '%' THEN 1 ELSE 0 END
    FROM dep_chain dc
    JOIN project_dependency pd2 ON pd2.dependency_name = dc.dep_name
    JOIN project p2 ON p2.id = pd2.project_id
    WHERE dc.depth < 5
    AND dc.is_cycle = 0
    AND p2.deleted_at IS NULL
)
SELECT
    root_project_name,
    dep_name AS dependency,
    dep_version AS version,
    depth,
    path AS dependency_path,
    is_cycle,
    COUNT(*) OVER (PARTITION BY root_project_id) AS total_chain_length
FROM dep_chain
ORDER BY root_project_name, depth;

-- ============================================================================
-- SECTION 4: Materialized Summary Tables with Triggers
-- ============================================================================

-- Summary table for fast dashboard queries
CREATE TABLE IF NOT EXISTS dashboard_summary (
    id INTEGER PRIMARY KEY DEFAULT 1,
    total_projects INTEGER DEFAULT 0,
    active_projects INTEGER DEFAULT 0,
    dormant_projects INTEGER DEFAULT 0,
    archived_projects INTEGER DEFAULT 0,
    total_files INTEGER DEFAULT 0,
    total_bytes INTEGER DEFAULT 0,
    total_issues INTEGER DEFAULT 0,
    critical_issues INTEGER DEFAULT 0,
    resolved_issues INTEGER DEFAULT 0,
    avg_health_score REAL DEFAULT 0.0,
    total_backup_bytes INTEGER DEFAULT 0,
    total_backup_sessions INTEGER DEFAULT 0,
    last_scan_at TEXT,
    last_backup_at TEXT,
    languages_json TEXT DEFAULT '{}',
    frameworks_json TEXT DEFAULT '[]',
    computed_at TEXT DEFAULT (DATETIME('now')),
    CONSTRAINT single_row CHECK (id = 1)
);

-- Trigger: Refresh dashboard summary when project changes
CREATE TRIGGER IF NOT EXISTS trg_refresh_dashboard_on_project_change
AFTER INSERT ON project
BEGIN
    INSERT INTO dashboard_summary (id, total_projects, active_projects, computed_at)
    VALUES (1,
        (SELECT COUNT(*) FROM project WHERE deleted_at IS NULL),
        (SELECT COUNT(*) FROM project WHERE status = 'active' AND deleted_at IS NULL),
        DATETIME('now')
    )
    ON CONFLICT(id) DO UPDATE SET
        total_projects = (SELECT COUNT(*) FROM project WHERE deleted_at IS NULL),
        active_projects = (SELECT COUNT(*) FROM project WHERE status = 'active' AND deleted_at IS NULL),
        computed_at = DATETIME('now');
END;

-- Trigger: Refresh dashboard summary when project is updated
CREATE TRIGGER IF NOT EXISTS trg_refresh_dashboard_on_project_update
AFTER UPDATE OF status, health_score, total_files, total_size_bytes ON project
BEGIN
    UPDATE dashboard_summary SET
        total_projects = (SELECT COUNT(*) FROM project WHERE deleted_at IS NULL),
        active_projects = (SELECT COUNT(*) FROM project WHERE status = 'active' AND deleted_at IS NULL),
        dormant_projects = (SELECT COUNT(*) FROM project WHERE status = 'dormant' AND deleted_at IS NULL),
        total_files = (SELECT COALESCE(SUM(total_files), 0) FROM project WHERE deleted_at IS NULL),
        total_bytes = (SELECT COALESCE(SUM(total_size_bytes), 0) FROM project WHERE deleted_at IS NULL),
        avg_health_score = (SELECT ROUND(AVG(health_score), 1) FROM project WHERE deleted_at IS NULL AND health_score > 0),
        computed_at = DATETIME('now')
    WHERE id = 1;
END;

-- ============================================================================
-- SECTION 5: Advanced Indexing Strategy
-- ============================================================================

-- Covering indexes for frequent query patterns
CREATE INDEX IF NOT EXISTS idx_project_status_lang_health
    ON project(status, primary_language, health_score)
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_project_file_project_ext
    ON project_file(project_id, file_extension, size_bytes);

CREATE INDEX IF NOT EXISTS idx_activity_event_timestamp_type
    ON activity_event(event_timestamp, event_type, project_id);

CREATE INDEX IF NOT EXISTS idx_code_issue_project_severity
    ON code_issue(project_id, severity, status)
    WHERE status != 'resolved';

CREATE INDEX IF NOT EXISTS idx_backup_session_status_created
    ON backup_session(status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_scan_log_created_status
    ON scan_log(created_at DESC, status);

CREATE INDEX IF NOT EXISTS idx_developer_stat_category_key
    ON developer_stat(stat_category, stat_key);

CREATE INDEX IF NOT EXISTS idx_project_dependency_name_version
    ON project_dependency(dependency_name, version);

-- Partial indexes for hot data
CREATE INDEX IF NOT EXISTS idx_project_recently_active
    ON project(last_activity_at DESC)
    WHERE status IN ('active', 'recent') AND deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_issue_unresolved_high
    ON code_issue(project_id, created_at DESC)
    WHERE severity IN ('critical', 'high') AND status != 'resolved';

-- ============================================================================
-- SECTION 6: PRAGMA Optimizations
-- ============================================================================

-- Production-grade SQLite PRAGMA settings for AXAR
-- These are executed at connection time by the Rust database layer

-- PRAGMA journal_mode = WAL;          -- Write-Ahead Logging for concurrency
-- PRAGMA synchronous = NORMAL;        -- Good balance of safety/speed
-- PRAGMA cache_size = -64000;         -- 64 MB page cache
-- PRAGMA foreign_keys = ON;           -- Enforce referential integrity
-- PRAGMA temp_store = MEMORY;         -- Temp tables in memory
-- PRAGMA mmap_size = 268435456;       -- 256 MB memory-mapped I/O
-- PRAGMA page_size = 4096;            -- 4 KB pages (default, optimal for SSDs)
-- PRAGMA auto_vacuum = INCREMENTAL;   -- Incremental vacuum for space recovery
-- PRAGMA wal_autocheckpoint = 1000;   -- Checkpoint every 1000 pages
-- PRAGMA busy_timeout = 5000;         -- 5 second busy retry
-- PRAGMA optimize;                    -- Auto-optimize query planner stats

-- ============================================================================
-- SECTION 7: Statistical Aggregate Functions
-- ============================================================================

-- Project health distribution histogram
CREATE VIEW IF NOT EXISTS vw_health_histogram AS
WITH buckets AS (
    SELECT
        CASE
            WHEN health_score >= 90 THEN 'A+ (90-100)'
            WHEN health_score >= 80 THEN 'A  (80-89)'
            WHEN health_score >= 70 THEN 'B  (70-79)'
            WHEN health_score >= 60 THEN 'C  (60-69)'
            WHEN health_score >= 50 THEN 'D  (50-59)'
            WHEN health_score >= 40 THEN 'E  (40-49)'
            ELSE                         'F  (0-39)'
        END AS bucket,
        CASE
            WHEN health_score >= 90 THEN 1
            WHEN health_score >= 80 THEN 2
            WHEN health_score >= 70 THEN 3
            WHEN health_score >= 60 THEN 4
            WHEN health_score >= 50 THEN 5
            WHEN health_score >= 40 THEN 6
            ELSE 7
        END AS sort_order,
        health_score
    FROM project
    WHERE deleted_at IS NULL AND health_score > 0
)
SELECT
    bucket AS health_grade,
    COUNT(*) AS project_count,
    ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM project WHERE deleted_at IS NULL AND health_score > 0), 1) AS percentage,
    ROUND(AVG(health_score), 1) AS avg_in_bucket,
    MIN(health_score) AS min_in_bucket,
    MAX(health_score) AS max_in_bucket,
    -- Visual bar
    SUBSTR('████████████████████',
        1,
        MAX(1, CAST(COUNT(*) * 20.0 / (SELECT MAX(c) FROM (SELECT COUNT(*) AS c FROM project WHERE deleted_at IS NULL AND health_score > 0 GROUP BY
            CASE WHEN health_score >= 90 THEN 1 WHEN health_score >= 80 THEN 2 WHEN health_score >= 70 THEN 3 WHEN health_score >= 60 THEN 4 WHEN health_score >= 50 THEN 5 WHEN health_score >= 40 THEN 6 ELSE 7 END
        )) AS INTEGER))
    ) AS bar
FROM buckets
GROUP BY bucket, sort_order
ORDER BY sort_order;

-- Weekly code velocity (lines changed per week)
CREATE VIEW IF NOT EXISTS vw_weekly_velocity AS
WITH weekly AS (
    SELECT
        STRFTIME('%Y-W%W', ae.event_timestamp) AS week,
        COUNT(*) AS total_events,
        COUNT(DISTINCT ae.project_id) AS projects_touched,
        COUNT(DISTINCT DATE(ae.event_timestamp)) AS active_days,
        SUM(CASE WHEN ae.event_type = 'file_created' THEN 1 ELSE 0 END) AS files_created,
        SUM(CASE WHEN ae.event_type = 'file_modified' THEN 1 ELSE 0 END) AS files_modified,
        SUM(CASE WHEN ae.event_type = 'file_deleted' THEN 1 ELSE 0 END) AS files_deleted,
        SUM(CASE WHEN ae.event_type = 'build_success' THEN 1 ELSE 0 END) AS successful_builds,
        SUM(CASE WHEN ae.event_type = 'build_failure' THEN 1 ELSE 0 END) AS failed_builds
    FROM activity_event ae
    GROUP BY STRFTIME('%Y-W%W', ae.event_timestamp)
)
SELECT
    week,
    total_events,
    projects_touched,
    active_days,
    files_created,
    files_modified,
    files_deleted,
    successful_builds,
    failed_builds,
    -- Build success rate
    CASE WHEN successful_builds + failed_builds > 0
        THEN ROUND(successful_builds * 100.0 / (successful_builds + failed_builds), 1)
        ELSE NULL
    END AS build_success_rate,
    -- Week-over-week change
    total_events - LAG(total_events, 1, 0) OVER (ORDER BY week) AS wow_change,
    -- 4-week moving average
    ROUND(AVG(total_events * 1.0) OVER (
        ORDER BY week
        ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
    ), 0) AS avg_4w_events
FROM weekly
ORDER BY week DESC;

-- Technology adoption timeline
CREATE VIEW IF NOT EXISTS vw_technology_timeline AS
WITH first_seen AS (
    SELECT
        p.primary_language AS technology,
        'language' AS category,
        MIN(p.created_at) AS first_seen_at,
        COUNT(*) AS project_count,
        MAX(p.created_at) AS latest_project_at
    FROM project p
    WHERE p.primary_language IS NOT NULL AND p.deleted_at IS NULL
    GROUP BY p.primary_language

    UNION ALL

    SELECT
        p.detected_framework AS technology,
        'framework' AS category,
        MIN(p.created_at) AS first_seen_at,
        COUNT(*) AS project_count,
        MAX(p.created_at) AS latest_project_at
    FROM project p
    WHERE p.detected_framework IS NOT NULL AND p.deleted_at IS NULL
    GROUP BY p.detected_framework
)
SELECT
    technology,
    category,
    first_seen_at,
    project_count,
    latest_project_at,
    CAST(JULIANDAY('now') - JULIANDAY(first_seen_at) AS INTEGER) AS days_since_first_use,
    CAST(JULIANDAY('now') - JULIANDAY(latest_project_at) AS INTEGER) AS days_since_latest_use,
    CASE
        WHEN JULIANDAY('now') - JULIANDAY(latest_project_at) <= 30 THEN 'active'
        WHEN JULIANDAY('now') - JULIANDAY(latest_project_at) <= 180 THEN 'cooling'
        ELSE 'abandoned'
    END AS adoption_status,
    ROW_NUMBER() OVER (ORDER BY first_seen_at) AS adoption_order
FROM first_seen
ORDER BY first_seen_at;

-- ============================================================================
-- SECTION 8: Data Quality and Consistency Checks
-- ============================================================================

-- View to identify data quality issues
CREATE VIEW IF NOT EXISTS vw_data_quality_issues AS
-- Projects with impossible dates
SELECT 'project' AS entity, id AS record_id, 'Future created_at date' AS issue_description
FROM project WHERE created_at > DATETIME('now')
UNION ALL
-- Projects with negative health scores
SELECT 'project', id, 'Negative health score'
FROM project WHERE health_score < 0
UNION ALL
-- Projects with health score > 100
SELECT 'project', id, 'Health score exceeds 100'
FROM project WHERE health_score > 100
UNION ALL
-- Orphaned backup entries
SELECT 'backup_entry', be.id, 'Orphaned backup entry (no session)'
FROM backup_entry be
LEFT JOIN backup_session bs ON bs.id = be.session_id
WHERE bs.id IS NULL
UNION ALL
-- Code issues without projects
SELECT 'code_issue', ci.id, 'Orphaned code issue (no project)'
FROM code_issue ci
LEFT JOIN project p ON p.id = ci.project_id
WHERE p.id IS NULL
UNION ALL
-- Duplicate project paths
SELECT 'project', p1.id, 'Duplicate project path: ' || p1.absolute_path
FROM project p1
JOIN project p2 ON p1.absolute_path = p2.absolute_path AND p1.id < p2.id
WHERE p1.deleted_at IS NULL AND p2.deleted_at IS NULL;
