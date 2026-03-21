-- ============================================================================
-- AXAR SQL — Reporting Engine & Analytics Materialization
-- From PRD.md: "Automated report generation with precomputed aggregates"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Report Definitions
CREATE TABLE IF NOT EXISTS report_definitions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    report_type TEXT NOT NULL CHECK (report_type IN (
        'dashboard', 'summary', 'detail', 'trend', 'comparison', 'audit', 'forecast'
    )),
    schedule TEXT DEFAULT NULL,
    is_enabled INTEGER DEFAULT 1,
    owner TEXT DEFAULT 'system',
    recipients TEXT DEFAULT '[]',
    format TEXT DEFAULT 'table' CHECK (format IN ('table','chart','csv','json','pdf')),
    retention_days INTEGER DEFAULT 90,
    last_generated TEXT DEFAULT NULL,
    generation_count INTEGER DEFAULT 0,
    avg_duration_ms INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO report_definitions (name, title, report_type, schedule, format, description) VALUES
    ('daily_health', 'Daily System Health', 'dashboard', '0 8 * * *', 'chart', 'Overall system health metrics'),
    ('weekly_quality', 'Weekly Code Quality', 'summary', '0 9 * * 1', 'table', 'Code quality trends across projects'),
    ('monthly_productivity', 'Monthly Productivity', 'trend', '0 10 1 * *', 'chart', 'Team productivity and velocity metrics'),
    ('security_audit', 'Security Audit Trail', 'audit', '0 6 * * *', 'pdf', 'Security events and access patterns'),
    ('deploy_summary', 'Deployment Summary', 'comparison', '0 7 * * *', 'table', 'Deployment frequency and success rates'),
    ('scan_details', 'Scan Analysis Detail', 'detail', NULL, 'csv', 'Detailed scan results for investigation'),
    ('capacity_forecast', 'Capacity Forecast', 'forecast', '0 8 * * 1', 'chart', 'Resource utilization and growth projections'),
    ('team_metrics', 'Team Performance', 'summary', '0 9 1 * *', 'table', 'Individual and team contribution metrics');

-- 2. Report Instances (generated reports)
CREATE TABLE IF NOT EXISTS report_instances (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    definition_id INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'generating', 'completed', 'failed', 'archived'
    )),
    parameters TEXT DEFAULT '{}',
    result_data TEXT DEFAULT NULL,
    row_count INTEGER DEFAULT 0,
    duration_ms INTEGER DEFAULT 0,
    error_message TEXT DEFAULT NULL,
    generated_by TEXT DEFAULT 'scheduler',
    generated_at TEXT DEFAULT NULL,
    expires_at TEXT DEFAULT NULL,
    file_path TEXT DEFAULT NULL,
    file_size_bytes INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (definition_id) REFERENCES report_definitions(id)
);

CREATE INDEX IF NOT EXISTS idx_ri_definition ON report_instances(definition_id);
CREATE INDEX IF NOT EXISTS idx_ri_status ON report_instances(status);
CREATE INDEX IF NOT EXISTS idx_ri_generated ON report_instances(generated_at);

-- 3. Report Widgets (dashboard components)
CREATE TABLE IF NOT EXISTS report_widgets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    report_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    widget_type TEXT NOT NULL CHECK (widget_type IN (
        'counter', 'gauge', 'sparkline', 'table', 'bar_chart',
        'line_chart', 'pie_chart', 'heatmap', 'text', 'status'
    )),
    data_source TEXT NOT NULL,
    position_x INTEGER DEFAULT 0,
    position_y INTEGER DEFAULT 0,
    width INTEGER DEFAULT 1,
    height INTEGER DEFAULT 1,
    config TEXT DEFAULT '{}',
    refresh_interval_sec INTEGER DEFAULT 60,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (report_id) REFERENCES report_definitions(id)
);

INSERT OR IGNORE INTO report_widgets (report_id, name, widget_type, data_source, position_x, position_y, width, height) VALUES
    (1, 'Active Projects', 'counter', 'SELECT COUNT(*) FROM dim_projects WHERE status=''active''', 0, 0, 1, 1),
    (1, 'Build Success Rate', 'gauge', 'SELECT success_rate FROM vw_build_trends LIMIT 1', 1, 0, 1, 1),
    (1, 'Scan Issues Today', 'counter', 'SELECT COALESCE(total_issues,0) FROM vw_daily_scan_summary LIMIT 1', 2, 0, 1, 1),
    (1, 'System Health', 'status', 'SELECT system_health FROM vw_scheduler_dashboard', 3, 0, 1, 1),
    (1, 'Build Trend', 'sparkline', 'SELECT total_builds FROM vw_build_trends ORDER BY build_date LIMIT 7', 0, 1, 2, 1),
    (1, 'Language Quality', 'bar_chart', 'SELECT language, issues_per_kloc FROM vw_language_analytics', 2, 1, 2, 1),
    (1, 'Security Posture', 'status', 'SELECT security_posture FROM vw_security_dashboard', 0, 2, 1, 1),
    (1, 'Job Health', 'status', 'SELECT system_health FROM vw_scheduler_dashboard', 1, 2, 1, 1);

-- 4. Materialized Report Cache
CREATE TABLE IF NOT EXISTS report_cache (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    cache_key TEXT NOT NULL UNIQUE,
    report_type TEXT NOT NULL,
    data TEXT NOT NULL,
    row_count INTEGER DEFAULT 0,
    computed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT NOT NULL,
    is_stale INTEGER DEFAULT 0,
    access_count INTEGER DEFAULT 0,
    last_accessed TEXT DEFAULT NULL
);

CREATE INDEX IF NOT EXISTS idx_rc_key ON report_cache(cache_key);
CREATE INDEX IF NOT EXISTS idx_rc_expires ON report_cache(expires_at);

-- 5. Report Schedule View
CREATE VIEW IF NOT EXISTS vw_report_schedule AS
SELECT
    rd.name,
    rd.title,
    rd.report_type,
    rd.schedule,
    rd.format,
    CASE WHEN rd.is_enabled = 1 THEN '🟢 Active' ELSE '⚫ Disabled' END AS status,
    rd.last_generated,
    rd.generation_count AS runs,
    CASE
        WHEN rd.avg_duration_ms < 1000 THEN rd.avg_duration_ms || 'ms'
        ELSE ROUND(rd.avg_duration_ms / 1000.0, 1) || 's'
    END AS avg_time,
    rd.owner,
    CASE
        WHEN rd.schedule IS NULL THEN 'On-demand'
        WHEN rd.schedule LIKE '0 % * * *' THEN 'Daily'
        WHEN rd.schedule LIKE '0 % * * 1' THEN 'Weekly'
        WHEN rd.schedule LIKE '0 % 1 * *' THEN 'Monthly'
        ELSE 'Custom'
    END AS frequency
FROM report_definitions rd
ORDER BY rd.is_enabled DESC, rd.name;

-- 6. Report Performance View
CREATE VIEW IF NOT EXISTS vw_report_performance AS
SELECT
    rd.name,
    rd.report_type,
    COUNT(ri.id) AS total_runs,
    COUNT(CASE WHEN ri.status = 'completed' THEN 1 END) AS successful,
    COUNT(CASE WHEN ri.status = 'failed' THEN 1 END) AS failed,
    ROUND(CAST(COUNT(CASE WHEN ri.status = 'completed' THEN 1 END) AS REAL) /
          NULLIF(COUNT(ri.id), 0) * 100, 1) AS success_rate,
    ROUND(AVG(ri.duration_ms), 0) AS avg_ms,
    MAX(ri.duration_ms) AS max_ms,
    ROUND(AVG(ri.row_count), 0) AS avg_rows,
    SUM(ri.file_size_bytes) AS total_bytes,
    CASE
        WHEN COUNT(CASE WHEN ri.status='completed' THEN 1 END)*100/NULLIF(COUNT(ri.id),0) >= 98
        THEN '🟢 Reliable'
        WHEN COUNT(CASE WHEN ri.status='completed' THEN 1 END)*100/NULLIF(COUNT(ri.id),0) >= 90
        THEN '🟡 Mostly OK'
        ELSE '🔴 Unreliable'
    END AS reliability
FROM report_definitions rd
LEFT JOIN report_instances ri ON ri.definition_id = rd.id
GROUP BY rd.id
ORDER BY total_runs DESC;

-- 7. Dashboard Overview
CREATE VIEW IF NOT EXISTS vw_report_dashboard AS
SELECT
    (SELECT COUNT(*) FROM report_definitions WHERE is_enabled = 1) AS active_reports,
    (SELECT COUNT(*) FROM report_instances
     WHERE status = 'generating') AS currently_running,
    (SELECT COUNT(*) FROM report_instances
     WHERE status = 'completed' AND generated_at > DATETIME('now', '-24 hours')) AS completed_24h,
    (SELECT COUNT(*) FROM report_instances
     WHERE status = 'failed' AND created_at > DATETIME('now', '-24 hours')) AS failed_24h,
    (SELECT COUNT(*) FROM report_cache
     WHERE expires_at > DATETIME('now') AND is_stale = 0) AS cached_reports,
    (SELECT COUNT(*) FROM report_cache
     WHERE expires_at <= DATETIME('now') OR is_stale = 1) AS stale_cache,
    (SELECT SUM(file_size_bytes) FROM report_instances
     WHERE status = 'completed' AND expires_at > DATETIME('now')) AS storage_bytes,
    CASE
        WHEN (SELECT COUNT(*) FROM report_instances
              WHERE status='failed' AND created_at > DATETIME('now','-1 hour')) > 0
        THEN '🔴 Recent Failures'
        WHEN (SELECT COUNT(*) FROM report_instances
              WHERE status='generating') > 3
        THEN '🟡 Heavy Load'
        ELSE '🟢 Operational'
    END AS engine_status;

-- 8. Cache Cleanup Trigger
CREATE TRIGGER IF NOT EXISTS trg_report_cache_cleanup
AFTER INSERT ON report_cache
WHEN (SELECT COUNT(*) FROM report_cache WHERE expires_at <= DATETIME('now')) > 50
BEGIN
    DELETE FROM report_cache WHERE expires_at <= DATETIME('now');
END;

-- 9. Widget Performance Summary
CREATE VIEW IF NOT EXISTS vw_widget_summary AS
SELECT
    rd.title AS report,
    rw.name AS widget,
    rw.widget_type,
    rw.width || 'x' || rw.height AS size,
    rw.refresh_interval_sec || 's' AS refresh,
    rw.data_source
FROM report_widgets rw
JOIN report_definitions rd ON rd.id = rw.report_id
WHERE rd.is_enabled = 1
ORDER BY rd.name, rw.position_y, rw.position_x;
