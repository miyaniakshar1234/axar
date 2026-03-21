-- ============================================================================
-- AXAR SQL — Data Warehouse & Analytics System
-- From PRD.md: "Project analytics with historical data aggregation"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Fact Tables — Core analytics events
CREATE TABLE IF NOT EXISTS fact_scan_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    scan_id TEXT NOT NULL,
    project_id TEXT NOT NULL,
    scanner_name TEXT NOT NULL,
    language TEXT NOT NULL,
    files_scanned INTEGER DEFAULT 0,
    lines_scanned INTEGER DEFAULT 0,
    issues_found INTEGER DEFAULT 0,
    duration_ms INTEGER DEFAULT 0,
    severity_critical INTEGER DEFAULT 0,
    severity_high INTEGER DEFAULT 0,
    severity_medium INTEGER DEFAULT 0,
    severity_low INTEGER DEFAULT 0,
    scan_date TEXT NOT NULL DEFAULT (DATE('now')),
    scan_hour INTEGER DEFAULT (CAST(STRFTIME('%H','now') AS INTEGER)),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fact_scan_date ON fact_scan_events(scan_date);
CREATE INDEX IF NOT EXISTS idx_fact_scan_project ON fact_scan_events(project_id);
CREATE INDEX IF NOT EXISTS idx_fact_scan_lang ON fact_scan_events(language);

CREATE TABLE IF NOT EXISTS fact_build_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    build_id TEXT NOT NULL,
    project_id TEXT NOT NULL,
    build_type TEXT NOT NULL CHECK (build_type IN ('full','incremental','ci','cd','test','lint')),
    status TEXT NOT NULL CHECK (status IN ('success','failure','cancelled','timeout')),
    duration_ms INTEGER DEFAULT 0,
    tests_run INTEGER DEFAULT 0,
    tests_passed INTEGER DEFAULT 0,
    tests_failed INTEGER DEFAULT 0,
    coverage_pct REAL DEFAULT 0,
    artifact_size_bytes INTEGER DEFAULT 0,
    triggered_by TEXT DEFAULT 'manual',
    branch TEXT DEFAULT 'main',
    commit_hash TEXT DEFAULT '',
    build_date TEXT NOT NULL DEFAULT (DATE('now')),
    build_hour INTEGER DEFAULT (CAST(STRFTIME('%H','now') AS INTEGER)),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fact_build_date ON fact_build_events(build_date);
CREATE INDEX IF NOT EXISTS idx_fact_build_project ON fact_build_events(project_id);
CREATE INDEX IF NOT EXISTS idx_fact_build_status ON fact_build_events(status);

CREATE TABLE IF NOT EXISTS fact_deploy_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    deploy_id TEXT NOT NULL,
    project_id TEXT NOT NULL,
    environment TEXT NOT NULL CHECK (environment IN ('dev','staging','production','canary')),
    status TEXT NOT NULL CHECK (status IN ('success','failure','rollback','in_progress')),
    version TEXT NOT NULL,
    strategy TEXT DEFAULT 'rolling' CHECK (strategy IN ('rolling','blue_green','canary','recreate')),
    duration_ms INTEGER DEFAULT 0,
    instances INTEGER DEFAULT 1,
    deployed_by TEXT DEFAULT 'system',
    deploy_date TEXT NOT NULL DEFAULT (DATE('now')),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fact_deploy_date ON fact_deploy_events(deploy_date);
CREATE INDEX IF NOT EXISTS idx_fact_deploy_env ON fact_deploy_events(environment);

-- 2. Dimension Tables
CREATE TABLE IF NOT EXISTS dim_projects (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    team TEXT DEFAULT '',
    language_primary TEXT DEFAULT '',
    repository TEXT DEFAULT '',
    status TEXT DEFAULT 'active' CHECK (status IN ('active','archived','deprecated')),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO dim_projects (id, name, team, language_primary) VALUES
    ('proj-001', 'axar-core', 'platform', 'rust'),
    ('proj-002', 'axar-telemetry', 'observability', 'go'),
    ('proj-003', 'axar-plugins', 'ecosystem', 'lua'),
    ('proj-004', 'axar-cli', 'tools', 'zig'),
    ('proj-005', 'axar-api', 'backend', 'python');

CREATE TABLE IF NOT EXISTS dim_time (
    date TEXT PRIMARY KEY,
    year INTEGER, month INTEGER, day INTEGER,
    quarter INTEGER, week INTEGER, day_of_week INTEGER,
    is_weekend INTEGER DEFAULT 0,
    fiscal_quarter TEXT DEFAULT ''
);

-- 3. Daily Scan Aggregation
CREATE VIEW IF NOT EXISTS vw_daily_scan_summary AS
SELECT
    scan_date,
    COUNT(*) AS total_scans,
    SUM(files_scanned) AS total_files,
    SUM(lines_scanned) AS total_lines,
    SUM(issues_found) AS total_issues,
    SUM(severity_critical) AS critical_issues,
    SUM(severity_high) AS high_issues,
    ROUND(AVG(duration_ms), 0) AS avg_duration_ms,
    ROUND(AVG(CAST(issues_found AS REAL) / NULLIF(files_scanned, 0)), 4) AS avg_issue_density,
    CASE
        WHEN SUM(severity_critical) > 0 THEN '🔴 Critical'
        WHEN SUM(severity_high) > 5 THEN '🟠 Warning'
        WHEN SUM(issues_found) > 0 THEN '🟡 Info'
        ELSE '🟢 Clean'
    END AS quality_status
FROM fact_scan_events
GROUP BY scan_date
ORDER BY scan_date DESC;

-- 4. Language Analysis
CREATE VIEW IF NOT EXISTS vw_language_analytics AS
SELECT
    language,
    COUNT(*) AS scan_count,
    SUM(files_scanned) AS total_files,
    SUM(lines_scanned) AS total_lines,
    SUM(issues_found) AS total_issues,
    ROUND(AVG(CAST(issues_found AS REAL) / NULLIF(lines_scanned, 0)) * 1000, 2) AS issues_per_kloc,
    ROUND(AVG(duration_ms), 0) AS avg_scan_ms,
    SUM(severity_critical) + SUM(severity_high) AS high_severity,
    CASE
        WHEN AVG(CAST(issues_found AS REAL) / NULLIF(lines_scanned, 0)) * 1000 < 1 THEN 'A — Excellent'
        WHEN AVG(CAST(issues_found AS REAL) / NULLIF(lines_scanned, 0)) * 1000 < 5 THEN 'B — Good'
        WHEN AVG(CAST(issues_found AS REAL) / NULLIF(lines_scanned, 0)) * 1000 < 10 THEN 'C — Fair'
        ELSE 'D — Needs Attention'
    END AS quality_grade
FROM fact_scan_events
GROUP BY language
ORDER BY total_lines DESC;

-- 5. Build Success Trends
CREATE VIEW IF NOT EXISTS vw_build_trends AS
SELECT
    build_date,
    COUNT(*) AS total_builds,
    COUNT(CASE WHEN status = 'success' THEN 1 END) AS successes,
    COUNT(CASE WHEN status = 'failure' THEN 1 END) AS failures,
    ROUND(CAST(COUNT(CASE WHEN status = 'success' THEN 1 END) AS REAL) /
          NULLIF(COUNT(*), 0) * 100, 1) AS success_rate,
    ROUND(AVG(duration_ms) / 1000.0, 1) AS avg_duration_sec,
    ROUND(AVG(CASE WHEN tests_run > 0 THEN coverage_pct END), 1) AS avg_coverage,
    SUM(tests_run) AS total_tests,
    SUM(tests_failed) AS total_failures,
    CASE
        WHEN COUNT(CASE WHEN status='success' THEN 1 END)*100/NULLIF(COUNT(*),0) >= 95
        THEN '🟢 Stable'
        WHEN COUNT(CASE WHEN status='success' THEN 1 END)*100/NULLIF(COUNT(*),0) >= 80
        THEN '🟡 Flaky'
        ELSE '🔴 Broken'
    END AS pipeline_health
FROM fact_build_events
GROUP BY build_date
ORDER BY build_date DESC;

-- 6. Deployment Frequency
CREATE VIEW IF NOT EXISTS vw_deployment_frequency AS
SELECT
    environment,
    COUNT(*) AS total_deploys,
    COUNT(CASE WHEN status = 'success' THEN 1 END) AS successful,
    COUNT(CASE WHEN status = 'rollback' THEN 1 END) AS rollbacks,
    ROUND(CAST(COUNT(CASE WHEN status = 'success' THEN 1 END) AS REAL) /
          NULLIF(COUNT(*), 0) * 100, 1) AS success_rate,
    ROUND(AVG(duration_ms) / 1000.0, 1) AS avg_deploy_sec,
    CASE
        WHEN COUNT(*) >= 30 THEN 'Elite — Daily+'
        WHEN COUNT(*) >= 7 THEN 'High — Weekly'
        WHEN COUNT(*) >= 1 THEN 'Medium — Monthly'
        ELSE 'Low — Infrequent'
    END AS deployment_cadence
FROM fact_deploy_events
WHERE deploy_date > DATE('now', '-30 days')
GROUP BY environment
ORDER BY total_deploys DESC;

-- 7. Project Health Dashboard
CREATE VIEW IF NOT EXISTS vw_project_health AS
SELECT
    dp.name AS project,
    dp.team,
    dp.language_primary AS language,
    COALESCE(s.recent_scans, 0) AS scans_7d,
    COALESCE(s.critical_7d, 0) AS critical_7d,
    COALESCE(b.builds_7d, 0) AS builds_7d,
    COALESCE(b.success_rate_7d, 0) AS build_success_pct,
    COALESCE(d.deploys_7d, 0) AS deploys_7d,
    CASE
        WHEN COALESCE(s.critical_7d, 0) > 0 THEN '🔴 Critical Issues'
        WHEN COALESCE(b.success_rate_7d, 0) < 80 THEN '🟠 Unstable Pipeline'
        WHEN COALESCE(b.builds_7d, 0) = 0 THEN '⚪ Inactive'
        ELSE '🟢 Healthy'
    END AS health_status
FROM dim_projects dp
LEFT JOIN (
    SELECT project_id, COUNT(*) AS recent_scans,
           SUM(severity_critical) AS critical_7d
    FROM fact_scan_events WHERE scan_date > DATE('now', '-7 days')
    GROUP BY project_id
) s ON s.project_id = dp.id
LEFT JOIN (
    SELECT project_id, COUNT(*) AS builds_7d,
           ROUND(CAST(COUNT(CASE WHEN status='success' THEN 1 END) AS REAL)/NULLIF(COUNT(*),0)*100,1) AS success_rate_7d
    FROM fact_build_events WHERE build_date > DATE('now', '-7 days')
    GROUP BY project_id
) b ON b.project_id = dp.id
LEFT JOIN (
    SELECT project_id, COUNT(*) AS deploys_7d
    FROM fact_deploy_events WHERE deploy_date > DATE('now', '-7 days')
    GROUP BY project_id
) d ON d.project_id = dp.id
ORDER BY health_status, dp.name;

-- 8. DORA Metrics View
CREATE VIEW IF NOT EXISTS vw_dora_metrics AS
SELECT
    'Deployment Frequency' AS metric,
    CASE
        WHEN (SELECT COUNT(*) FROM fact_deploy_events
              WHERE deploy_date > DATE('now', '-30 days') AND environment = 'production') >= 30
        THEN 'Elite'
        WHEN (SELECT COUNT(*) FROM fact_deploy_events
              WHERE deploy_date > DATE('now', '-30 days') AND environment = 'production') >= 7
        THEN 'High'
        WHEN (SELECT COUNT(*) FROM fact_deploy_events
              WHERE deploy_date > DATE('now', '-30 days') AND environment = 'production') >= 1
        THEN 'Medium'
        ELSE 'Low'
    END AS classification,
    (SELECT COUNT(*) FROM fact_deploy_events
     WHERE deploy_date > DATE('now', '-30 days') AND environment = 'production') AS value_30d
UNION ALL
SELECT
    'Change Failure Rate',
    CASE
        WHEN (SELECT CAST(COUNT(CASE WHEN status IN ('failure','rollback') THEN 1 END) AS REAL)
              / NULLIF(COUNT(*), 0) * 100
              FROM fact_deploy_events WHERE deploy_date > DATE('now', '-30 days')) <= 15
        THEN 'Elite'
        WHEN (SELECT CAST(COUNT(CASE WHEN status IN ('failure','rollback') THEN 1 END) AS REAL)
              / NULLIF(COUNT(*), 0) * 100
              FROM fact_deploy_events WHERE deploy_date > DATE('now', '-30 days')) <= 30
        THEN 'High'
        ELSE 'Low'
    END,
    ROUND((SELECT CAST(COUNT(CASE WHEN status IN ('failure','rollback') THEN 1 END) AS REAL)
           / NULLIF(COUNT(*), 0) * 100
           FROM fact_deploy_events WHERE deploy_date > DATE('now', '-30 days')), 1)
UNION ALL
SELECT
    'Build Success Rate',
    CASE
        WHEN (SELECT CAST(COUNT(CASE WHEN status = 'success' THEN 1 END) AS REAL)
              / NULLIF(COUNT(*), 0) * 100
              FROM fact_build_events WHERE build_date > DATE('now', '-30 days')) >= 95
        THEN 'Elite'
        WHEN (SELECT CAST(COUNT(CASE WHEN status = 'success' THEN 1 END) AS REAL)
              / NULLIF(COUNT(*), 0) * 100
              FROM fact_build_events WHERE build_date > DATE('now', '-30 days')) >= 80
        THEN 'High'
        ELSE 'Low'
    END,
    ROUND((SELECT CAST(COUNT(CASE WHEN status = 'success' THEN 1 END) AS REAL)
           / NULLIF(COUNT(*), 0) * 100
           FROM fact_build_events WHERE build_date > DATE('now', '-30 days')), 1);
