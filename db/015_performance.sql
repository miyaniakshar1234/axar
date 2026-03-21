-- ============================================================================
-- AXAR SQL — Performance Analytics and Query Optimization
-- From CompleteStack.md: "SQLite performance dashboards, query profiling"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Query Performance Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS query_profile (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    query_hash TEXT NOT NULL,
    query_text TEXT NOT NULL,
    execution_time_ms REAL NOT NULL,
    rows_examined INTEGER DEFAULT 0,
    rows_returned INTEGER DEFAULT 0,
    index_used TEXT DEFAULT '',
    plan_type TEXT DEFAULT '', -- scan, seek, covering
    called_from TEXT DEFAULT '',
    executed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    parameters TEXT DEFAULT '{}' -- JSON
);

CREATE INDEX IF NOT EXISTS idx_qp_hash ON query_profile(query_hash);
CREATE INDEX IF NOT EXISTS idx_qp_time ON query_profile(execution_time_ms);
CREATE INDEX IF NOT EXISTS idx_qp_date ON query_profile(executed_at);

-- Slow query detection view
CREATE VIEW IF NOT EXISTS vw_slow_queries AS
SELECT
    query_hash,
    SUBSTR(query_text, 1, 80) || CASE WHEN LENGTH(query_text) > 80 THEN '...' ELSE '' END AS query_preview,
    COUNT(*) AS execution_count,
    ROUND(AVG(execution_time_ms), 2) AS avg_time_ms,
    ROUND(MIN(execution_time_ms), 2) AS min_time_ms,
    ROUND(MAX(execution_time_ms), 2) AS max_time_ms,
    ROUND(SUM(execution_time_ms), 2) AS total_time_ms,
    SUM(rows_examined) AS total_rows_examined,
    SUM(rows_returned) AS total_rows_returned,
    ROUND(1.0 * SUM(rows_examined) / NULLIF(SUM(rows_returned), 0), 1) AS scan_ratio,
    MAX(executed_at) AS last_executed,
    CASE
        WHEN AVG(execution_time_ms) > 100 THEN 'CRITICAL'
        WHEN AVG(execution_time_ms) > 50 THEN 'SLOW'
        WHEN AVG(execution_time_ms) > 10 THEN 'MODERATE'
        ELSE 'FAST'
    END AS performance_tier,
    CASE
        WHEN 1.0 * SUM(rows_examined) / NULLIF(SUM(rows_returned), 0) > 100 THEN 'INDEX_MISSING'
        WHEN AVG(execution_time_ms) > 50 AND COUNT(*) > 10 THEN 'OPTIMIZE_QUERY'
        ELSE 'OK'
    END AS recommendation
FROM query_profile
GROUP BY query_hash
ORDER BY total_time_ms DESC;

-- ============================================================================
-- 2. Table Size Analytics
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_table_sizes AS
WITH table_stats AS (
    SELECT 'project' AS table_name, COUNT(*) AS row_count FROM project
    UNION ALL SELECT 'project_file', COUNT(*) FROM project_file
    UNION ALL SELECT 'space_item', COUNT(*) FROM space_item
    UNION ALL SELECT 'code_issue', COUNT(*) FROM code_issue
    UNION ALL SELECT 'runtime', COUNT(*) FROM runtime
    UNION ALL SELECT 'backup_session', COUNT(*) FROM backup_session
    UNION ALL SELECT 'backup_entry', COUNT(*) FROM backup_entry
    UNION ALL SELECT 'activity_event', COUNT(*) FROM activity_event
    UNION ALL SELECT 'work_session', COUNT(*) FROM work_session
    UNION ALL SELECT 'config_store', COUNT(*) FROM config_store
    UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log
    UNION ALL SELECT 'developer_stat', COUNT(*) FROM developer_stat
    UNION ALL SELECT 'project_dependency', COUNT(*) FROM project_dependency
    UNION ALL SELECT 'next_step', COUNT(*) FROM next_step
    UNION ALL SELECT 'telemetry_metrics', COUNT(*) FROM telemetry_metrics
    UNION ALL SELECT 'reclamation_log', COUNT(*) FROM reclamation_log
    UNION ALL SELECT 'issue_lifecycle', COUNT(*) FROM issue_lifecycle
    UNION ALL SELECT 'query_profile', COUNT(*) FROM query_profile
),
ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (ORDER BY row_count DESC) AS size_rank,
        ROUND(100.0 * row_count / NULLIF(SUM(row_count) OVER (), 0), 2) AS pct_of_total,
        SUM(row_count) OVER () AS grand_total
    FROM table_stats
)
SELECT
    table_name,
    row_count,
    size_rank,
    pct_of_total,
    grand_total,
    CASE
        WHEN pct_of_total > 30 THEN 'DOMINANT'
        WHEN pct_of_total > 10 THEN 'LARGE'
        WHEN pct_of_total > 1 THEN 'MEDIUM'
        ELSE 'SMALL'
    END AS size_category,
    CASE
        WHEN row_count > 100000 THEN 'Consider partitioning or archiving'
        WHEN row_count > 10000 THEN 'Monitor growth rate'
        ELSE 'Healthy'
    END AS growth_advisory
FROM ranked
ORDER BY row_count DESC;

-- ============================================================================
-- 3. Index Effectiveness Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_index_analysis AS
WITH index_info AS (
    SELECT
        sm.name AS index_name,
        sm.tbl_name AS table_name,
        sm.sql AS create_sql,
        CASE
            WHEN sm.sql LIKE '%UNIQUE%' THEN 'UNIQUE'
            ELSE 'NON-UNIQUE'
        END AS index_type,
        (SELECT COUNT(*) FROM query_profile qp
         WHERE qp.index_used = sm.name) AS usage_count,
        (SELECT AVG(execution_time_ms) FROM query_profile qp
         WHERE qp.index_used = sm.name) AS avg_query_time
    FROM sqlite_master sm
    WHERE sm.type = 'index'
      AND sm.name NOT LIKE 'sqlite_%'
)
SELECT
    index_name,
    table_name,
    index_type,
    usage_count,
    ROUND(COALESCE(avg_query_time, 0), 2) AS avg_query_time_ms,
    CASE
        WHEN usage_count = 0 THEN 'UNUSED - Consider dropping'
        WHEN usage_count < 5 THEN 'RARELY USED'
        WHEN avg_query_time > 50 THEN 'USED BUT SLOW - Check query plans'
        ELSE 'EFFECTIVE'
    END AS effectiveness,
    SUBSTR(COALESCE(create_sql, 'auto'), 1, 100) AS definition_preview
FROM index_info
ORDER BY
    CASE WHEN usage_count = 0 THEN 0 ELSE 1 END,
    usage_count DESC;

-- ============================================================================
-- 4. Growth Trend Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_growth_trends AS
WITH daily_activity AS (
    SELECT
        DATE(created_at) AS activity_date,
        COUNT(*) AS events,
        COUNT(DISTINCT project_id) AS active_projects
    FROM activity_event
    WHERE created_at >= DATE('now', '-90 days')
    GROUP BY DATE(created_at)
),
with_trends AS (
    SELECT *,
        AVG(events) OVER (ORDER BY activity_date ROWS BETWEEN 6 PRECEDING AND CURRENT ROW) AS ma_7d,
        AVG(events) OVER (ORDER BY activity_date ROWS BETWEEN 29 PRECEDING AND CURRENT ROW) AS ma_30d,
        events - LAG(events, 1) OVER (ORDER BY activity_date) AS daily_change,
        events - LAG(events, 7) OVER (ORDER BY activity_date) AS weekly_change,
        SUM(events) OVER (ORDER BY activity_date) AS cumulative_events,
        NTILE(4) OVER (ORDER BY events) AS activity_quartile
    FROM daily_activity
)
SELECT
    activity_date,
    events,
    active_projects,
    ROUND(ma_7d, 1) AS moving_avg_7d,
    ROUND(ma_30d, 1) AS moving_avg_30d,
    daily_change,
    weekly_change,
    cumulative_events,
    CASE activity_quartile
        WHEN 1 THEN 'LOW'
        WHEN 2 THEN 'MODERATE'
        WHEN 3 THEN 'HIGH'
        WHEN 4 THEN 'PEAK'
    END AS activity_level,
    CASE
        WHEN daily_change > 0 AND weekly_change > 0 THEN 'ACCELERATING'
        WHEN daily_change > 0 THEN 'GROWING'
        WHEN daily_change < 0 AND weekly_change < 0 THEN 'DECLINING'
        WHEN daily_change < 0 THEN 'DIP'
        ELSE 'STABLE'
    END AS trend_direction
FROM with_trends
ORDER BY activity_date DESC;

-- ============================================================================
-- 5. Data Retention Policy Management
-- ============================================================================

CREATE TABLE IF NOT EXISTS retention_policy (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    table_name TEXT NOT NULL UNIQUE,
    retention_days INTEGER NOT NULL DEFAULT 365,
    archive_before_delete INTEGER NOT NULL DEFAULT 1, -- boolean
    last_cleanup TEXT DEFAULT NULL,
    rows_deleted_total INTEGER NOT NULL DEFAULT 0,
    is_enabled INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Default retention policies
INSERT OR IGNORE INTO retention_policy (table_name, retention_days, archive_before_delete) VALUES
    ('audit_log', 365, 1),
    ('activity_event', 180, 1),
    ('query_profile', 30, 0),
    ('telemetry_metrics', 90, 0),
    ('reclamation_log', 365, 1),
    ('issue_lifecycle', 365, 1),
    ('work_session', 365, 1);

-- Retention status view
CREATE VIEW IF NOT EXISTS vw_retention_status AS
SELECT
    rp.table_name,
    rp.retention_days,
    rp.is_enabled,
    rp.last_cleanup,
    rp.rows_deleted_total,
    ROUND(JULIANDAY('now') - JULIANDAY(COALESCE(rp.last_cleanup, '2000-01-01'))) AS days_since_cleanup,
    CASE
        WHEN rp.is_enabled = 0 THEN 'DISABLED'
        WHEN rp.last_cleanup IS NULL THEN 'NEVER_RUN'
        WHEN JULIANDAY('now') - JULIANDAY(rp.last_cleanup) > 30 THEN 'OVERDUE'
        ELSE 'CURRENT'
    END AS cleanup_status
FROM retention_policy rp
ORDER BY cleanup_status, table_name;

-- ============================================================================
-- 6. Cross-Table Correlation Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_cross_table_correlations AS
WITH project_metrics AS (
    SELECT
        p.id AS project_id,
        p.name,
        p.health_score,
        (SELECT COUNT(*) FROM project_file pf WHERE pf.project_id = p.id) AS file_count,
        (SELECT COALESCE(SUM(pf.line_count), 0) FROM project_file pf WHERE pf.project_id = p.id) AS line_count,
        (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.resolution_status = 'open') AS open_issues,
        (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'critical') AS critical_issues,
        (SELECT COUNT(*) FROM backup_session bs WHERE bs.project_id = p.id) AS backup_count,
        (SELECT COUNT(*) FROM activity_event ae WHERE ae.project_id = p.id
         AND ae.created_at >= DATE('now', '-30 days')) AS recent_activity,
        (SELECT COUNT(DISTINCT pd.dependency_name) FROM project_dependency pd WHERE pd.project_id = p.id) AS dep_count,
        (SELECT COUNT(*) FROM space_item si WHERE si.project_id = p.id) AS space_items
    FROM project p
),
correlations AS (
    SELECT *,
        CASE
            WHEN line_count > 0 THEN ROUND(1.0 * open_issues / (line_count / 1000.0), 2)
            ELSE 0
        END AS issues_per_kloc,
        CASE
            WHEN file_count > 0 THEN ROUND(1.0 * line_count / file_count, 0)
            ELSE 0
        END AS avg_lines_per_file,
        CASE
            WHEN recent_activity > 20 THEN 'HIGHLY_ACTIVE'
            WHEN recent_activity > 5 THEN 'ACTIVE'
            WHEN recent_activity > 0 THEN 'LOW_ACTIVITY'
            ELSE 'INACTIVE'
        END AS activity_tier,
        CASE
            WHEN backup_count = 0 THEN 'NO_BACKUPS'
            WHEN backup_count < 3 THEN 'MINIMAL'
            ELSE 'GOOD_COVERAGE'
        END AS backup_tier,
        CASE
            WHEN critical_issues > 0 THEN 'CRITICAL'
            WHEN open_issues > 10 THEN 'NEEDS_ATTENTION'
            WHEN open_issues > 0 THEN 'MINOR_ISSUES'
            ELSE 'CLEAN'
        END AS issue_tier
    FROM project_metrics
)
SELECT
    name,
    health_score,
    file_count,
    line_count,
    open_issues,
    issues_per_kloc,
    avg_lines_per_file,
    dep_count,
    space_items,
    activity_tier,
    backup_tier,
    issue_tier,
    -- Overall risk score
    CASE
        WHEN critical_issues > 0 AND backup_count = 0 THEN 'VERY HIGH RISK'
        WHEN open_issues > 10 AND backup_count = 0 THEN 'HIGH RISK'
        WHEN issues_per_kloc > 5 THEN 'ELEVATED RISK'
        WHEN health_score < 50 THEN 'MODERATE RISK'
        ELSE 'LOW RISK'
    END AS risk_assessment
FROM correlations
ORDER BY
    CASE
        WHEN critical_issues > 0 AND backup_count = 0 THEN 0
        WHEN open_issues > 10 AND backup_count = 0 THEN 1
        WHEN issues_per_kloc > 5 THEN 2
        ELSE 3
    END,
    health_score ASC;

-- ============================================================================
-- 7. Time-Series Bucketing for Dashboard Charts
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_hourly_activity_buckets AS
WITH RECURSIVE hours(h) AS (
    SELECT 0
    UNION ALL SELECT h + 1 FROM hours WHERE h < 23
),
daily_hours AS (
    SELECT
        DATE('now', '-' || d || ' days') AS bucket_date,
        h AS bucket_hour
    FROM hours
    CROSS JOIN (
        SELECT 0 AS d UNION ALL SELECT 1 UNION ALL SELECT 2
        UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6
    )
),
activity_counts AS (
    SELECT
        DATE(created_at) AS act_date,
        CAST(strftime('%H', created_at) AS INTEGER) AS act_hour,
        COUNT(*) AS event_count
    FROM activity_event
    WHERE created_at >= DATE('now', '-7 days')
    GROUP BY DATE(created_at), CAST(strftime('%H', created_at) AS INTEGER)
)
SELECT
    dh.bucket_date,
    dh.bucket_hour,
    COALESCE(ac.event_count, 0) AS events,
    CASE
        WHEN COALESCE(ac.event_count, 0) = 0 THEN '░'
        WHEN ac.event_count < 5 THEN '▒'
        WHEN ac.event_count < 15 THEN '▓'
        ELSE '█'
    END AS heat_indicator,
    strftime('%w', dh.bucket_date) AS day_of_week
FROM daily_hours dh
LEFT JOIN activity_counts ac ON ac.act_date = dh.bucket_date AND ac.act_hour = dh.bucket_hour
ORDER BY dh.bucket_date DESC, dh.bucket_hour;

-- ============================================================================
-- 8. Database Schema Documentation View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_schema_documentation AS
SELECT
    sm.type AS object_type,
    sm.name AS object_name,
    sm.tbl_name AS parent_table,
    CASE sm.type
        WHEN 'table' THEN 'Data storage'
        WHEN 'view' THEN 'Query abstraction'
        WHEN 'trigger' THEN 'Event handler'
        WHEN 'index' THEN 'Performance optimization'
    END AS category,
    CASE
        WHEN sm.name LIKE 'vw_%' THEN 'Dashboard/Analytics view'
        WHEN sm.name LIKE 'trg_%' THEN 'Data integrity trigger'
        WHEN sm.name LIKE 'idx_%' THEN 'Query performance index'
        WHEN sm.name LIKE 'fts_%' THEN 'Full-text search'
        ELSE 'Core schema'
    END AS sub_category,
    LENGTH(sm.sql) AS definition_length,
    SUBSTR(COALESCE(sm.sql, ''), 1, 150) AS definition_preview
FROM sqlite_master sm
WHERE sm.type IN ('table', 'view', 'trigger', 'index')
  AND sm.name NOT LIKE 'sqlite_%'
ORDER BY
    CASE sm.type
        WHEN 'table' THEN 1
        WHEN 'index' THEN 2
        WHEN 'view' THEN 3
        WHEN 'trigger' THEN 4
    END,
    sm.name;

-- ============================================================================
-- 9. Anomaly Detection Views
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_anomaly_detection AS
WITH daily_stats AS (
    SELECT
        DATE(created_at) AS stat_date,
        COUNT(*) AS daily_events,
        COUNT(DISTINCT project_id) AS unique_projects
    FROM activity_event
    WHERE created_at >= DATE('now', '-60 days')
    GROUP BY DATE(created_at)
),
with_stats AS (
    SELECT *,
        AVG(daily_events) OVER (ORDER BY stat_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW) AS mean_14d,
        -- Standard deviation approximation using MAD
        ABS(daily_events - AVG(daily_events) OVER (ORDER BY stat_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW))
            AS deviation_from_mean
    FROM daily_stats
),
with_threshold AS (
    SELECT *,
        AVG(deviation_from_mean) OVER (ORDER BY stat_date ROWS BETWEEN 13 PRECEDING AND CURRENT ROW) * 2.5
            AS anomaly_threshold
    FROM with_stats
)
SELECT
    stat_date,
    daily_events,
    unique_projects,
    ROUND(mean_14d, 1) AS mean_14d,
    ROUND(deviation_from_mean, 1) AS deviation,
    ROUND(anomaly_threshold, 1) AS threshold,
    CASE
        WHEN deviation_from_mean > anomaly_threshold AND daily_events > mean_14d THEN 'SPIKE'
        WHEN deviation_from_mean > anomaly_threshold AND daily_events < mean_14d THEN 'DROP'
        WHEN deviation_from_mean > anomaly_threshold * 0.7 THEN 'UNUSUAL'
        ELSE 'NORMAL'
    END AS anomaly_status,
    CASE
        WHEN daily_events = 0 AND unique_projects = 0 THEN 'POSSIBLE_OUTAGE'
        WHEN daily_events > mean_14d * 3 THEN 'BULK_OPERATION'
        ELSE ''
    END AS note
FROM with_threshold
ORDER BY stat_date DESC;

-- ============================================================================
-- 10. Composite Dashboard Summary
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_executive_dashboard AS
SELECT
    -- Project health
    (SELECT COUNT(*) FROM project) AS total_projects,
    (SELECT COUNT(*) FROM project WHERE health_score >= 80) AS healthy_projects,
    (SELECT COUNT(*) FROM project WHERE health_score < 50) AS at_risk_projects,
    (SELECT ROUND(AVG(health_score), 1) FROM project) AS avg_health_score,

    -- Code metrics
    (SELECT COUNT(*) FROM project_file) AS total_files,
    (SELECT COALESCE(SUM(line_count), 0) FROM project_file) AS total_lines,
    (SELECT COUNT(DISTINCT detected_language) FROM project_file WHERE detected_language IS NOT NULL) AS languages_used,

    -- Issues
    (SELECT COUNT(*) FROM code_issue WHERE resolution_status = 'open') AS open_issues,
    (SELECT COUNT(*) FROM code_issue WHERE severity = 'critical' AND resolution_status = 'open') AS critical_issues,

    -- Storage
    (SELECT COALESCE(SUM(size_bytes), 0) FROM space_item) AS reclaimable_bytes,

    -- Activity
    (SELECT COUNT(*) FROM activity_event WHERE created_at >= DATE('now', '-7 days')) AS events_7d,
    (SELECT COUNT(*) FROM activity_event WHERE created_at >= DATE('now', '-30 days')) AS events_30d,

    -- Backups
    (SELECT COUNT(*) FROM backup_session WHERE status = 'completed') AS successful_backups,
    (SELECT MAX(completed_at) FROM backup_session WHERE status = 'completed') AS last_backup_time,

    -- Performance
    (SELECT ROUND(AVG(execution_time_ms), 2) FROM query_profile) AS avg_query_time_ms,
    (SELECT COUNT(*) FROM query_profile WHERE execution_time_ms > 100) AS slow_queries,

    -- Schema
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%') AS table_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'view') AS view_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger') AS trigger_count,
    (SELECT COUNT(*) FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%') AS index_count;
