-- ============================================================================
-- AXAR SQL — Data Warehouse & Analytics Schema
-- From PRD.md: "Analytical data store for reporting and business intelligence"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Fact Tables
-- ============================================================================

-- Scan Fact Table
CREATE TABLE IF NOT EXISTS fact_scans (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    scan_key TEXT NOT NULL UNIQUE,
    project_id INTEGER NOT NULL,
    scanner_id INTEGER,
    tenant_id INTEGER,
    scan_date TEXT NOT NULL,
    scan_hour INTEGER DEFAULT 0,
    scan_day_of_week INTEGER DEFAULT 0,
    scan_month INTEGER DEFAULT 0,
    scan_quarter INTEGER DEFAULT 0,
    scan_year INTEGER DEFAULT 0,
    duration_seconds REAL DEFAULT 0,
    files_scanned INTEGER DEFAULT 0,
    lines_scanned INTEGER DEFAULT 0,
    issues_found INTEGER DEFAULT 0,
    critical_issues INTEGER DEFAULT 0,
    high_issues INTEGER DEFAULT 0,
    medium_issues INTEGER DEFAULT 0,
    low_issues INTEGER DEFAULT 0,
    info_issues INTEGER DEFAULT 0,
    false_positives INTEGER DEFAULT 0,
    suppressed INTEGER DEFAULT 0,
    new_issues INTEGER DEFAULT 0,
    fixed_issues INTEGER DEFAULT 0,
    scan_status TEXT DEFAULT 'completed',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fs_project ON fact_scans(project_id);
CREATE INDEX IF NOT EXISTS idx_fs_date ON fact_scans(scan_date);
CREATE INDEX IF NOT EXISTS idx_fs_tenant ON fact_scans(tenant_id);
CREATE INDEX IF NOT EXISTS idx_fs_year ON fact_scans(scan_year);

-- API Usage Fact Table
CREATE TABLE IF NOT EXISTS fact_api_usage (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    usage_key TEXT NOT NULL UNIQUE,
    tenant_id INTEGER,
    endpoint TEXT NOT NULL,
    method TEXT NOT NULL,
    usage_date TEXT NOT NULL,
    usage_hour INTEGER DEFAULT 0,
    total_requests INTEGER DEFAULT 0,
    successful_requests INTEGER DEFAULT 0,
    failed_requests INTEGER DEFAULT 0,
    avg_latency_ms REAL DEFAULT 0,
    p95_latency_ms REAL DEFAULT 0,
    p99_latency_ms REAL DEFAULT 0,
    total_bytes_in INTEGER DEFAULT 0,
    total_bytes_out INTEGER DEFAULT 0,
    unique_users INTEGER DEFAULT 0,
    rate_limited INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fau_date ON fact_api_usage(usage_date);
CREATE INDEX IF NOT EXISTS idx_fau_endpoint ON fact_api_usage(endpoint);
CREATE INDEX IF NOT EXISTS idx_fau_tenant ON fact_api_usage(tenant_id);

-- User Activity Fact Table
CREATE TABLE IF NOT EXISTS fact_user_activity (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    activity_key TEXT NOT NULL UNIQUE,
    user_id TEXT NOT NULL,
    tenant_id INTEGER,
    activity_type TEXT NOT NULL CHECK (activity_type IN (
        'login', 'scan_triggered', 'report_viewed', 'issue_resolved',
        'config_changed', 'api_call', 'export', 'search', 'project_created'
    )),
    activity_date TEXT NOT NULL,
    activity_hour INTEGER DEFAULT 0,
    event_count INTEGER DEFAULT 1,
    duration_seconds REAL DEFAULT 0,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fua_user ON fact_user_activity(user_id);
CREATE INDEX IF NOT EXISTS idx_fua_date ON fact_user_activity(activity_date);
CREATE INDEX IF NOT EXISTS idx_fua_type ON fact_user_activity(activity_type);

-- Revenue Fact Table
CREATE TABLE IF NOT EXISTS fact_revenue (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    revenue_key TEXT NOT NULL UNIQUE,
    tenant_id INTEGER NOT NULL,
    period TEXT NOT NULL,
    revenue_type TEXT DEFAULT 'subscription' CHECK (revenue_type IN (
        'subscription', 'overage', 'addon', 'professional_services', 'refund'
    )),
    amount_cents INTEGER DEFAULT 0,
    currency TEXT DEFAULT 'USD',
    mrr_cents INTEGER DEFAULT 0,
    arr_cents INTEGER DEFAULT 0,
    tier TEXT DEFAULT 'starter',
    is_expansion INTEGER DEFAULT 0,
    is_contraction INTEGER DEFAULT 0,
    is_churn INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_fr_tenant ON fact_revenue(tenant_id);
CREATE INDEX IF NOT EXISTS idx_fr_period ON fact_revenue(period);

-- 2. Dimension Tables
-- ============================================================================

-- Date Dimension
CREATE TABLE IF NOT EXISTS dim_date (
    date_key TEXT PRIMARY KEY,
    full_date TEXT NOT NULL,
    day_of_week INTEGER,
    day_of_month INTEGER,
    day_of_year INTEGER,
    week_of_year INTEGER,
    month INTEGER,
    month_name TEXT,
    quarter INTEGER,
    quarter_name TEXT,
    year INTEGER,
    is_weekend INTEGER DEFAULT 0,
    is_holiday INTEGER DEFAULT 0,
    fiscal_year INTEGER,
    fiscal_quarter INTEGER
);

-- Project Dimension
CREATE TABLE IF NOT EXISTS dim_project (
    project_key INTEGER PRIMARY KEY,
    project_name TEXT NOT NULL,
    language TEXT DEFAULT '',
    framework TEXT DEFAULT '',
    team TEXT DEFAULT '',
    department TEXT DEFAULT '',
    risk_level TEXT DEFAULT 'medium',
    tier TEXT DEFAULT 'standard',
    created_date TEXT,
    is_active INTEGER DEFAULT 1
);

-- Scanner Dimension
CREATE TABLE IF NOT EXISTS dim_scanner (
    scanner_key INTEGER PRIMARY KEY,
    scanner_name TEXT NOT NULL,
    scanner_type TEXT DEFAULT '',
    version TEXT DEFAULT '',
    capabilities TEXT DEFAULT '[]',
    is_active INTEGER DEFAULT 1
);

-- 3. Analytics Views
-- ============================================================================

-- Scan Trends Dashboard
CREATE VIEW IF NOT EXISTS vw_dw_scan_trends AS
SELECT
    fs.scan_year,
    fs.scan_month,
    COUNT(*) AS total_scans,
    SUM(fs.files_scanned) AS total_files,
    SUM(fs.lines_scanned) AS total_lines,
    SUM(fs.issues_found) AS total_issues,
    SUM(fs.critical_issues) AS total_critical,
    ROUND(AVG(fs.duration_seconds), 2) AS avg_duration,
    ROUND(CAST(SUM(fs.issues_found) AS REAL) / NULLIF(SUM(fs.lines_scanned), 0) * 1000, 4) AS issues_per_kloc,
    CASE
        WHEN CAST(SUM(fs.critical_issues) AS REAL) / NULLIF(SUM(fs.issues_found), 0) > 0.1
        THEN '🔴 Critical Rate High'
        WHEN SUM(fs.issues_found) > SUM(fs.fixed_issues)
        THEN '🟡 Growing Backlog'
        ELSE '🟢 Healthy'
    END AS trend_status
FROM fact_scans fs
GROUP BY fs.scan_year, fs.scan_month
ORDER BY fs.scan_year DESC, fs.scan_month DESC;

-- API Performance Dashboard
CREATE VIEW IF NOT EXISTS vw_dw_api_performance AS
SELECT
    fau.endpoint,
    fau.method,
    SUM(fau.total_requests) AS requests,
    SUM(fau.successful_requests) AS successes,
    SUM(fau.failed_requests) AS failures,
    ROUND(CAST(SUM(fau.successful_requests) AS REAL) /
          NULLIF(SUM(fau.total_requests), 0) * 100, 2) AS success_rate,
    ROUND(AVG(fau.avg_latency_ms), 1) AS avg_latency,
    ROUND(AVG(fau.p95_latency_ms), 1) AS p95_latency,
    ROUND(AVG(fau.p99_latency_ms), 1) AS p99_latency,
    SUM(fau.rate_limited) AS rate_limited,
    CASE
        WHEN AVG(fau.p99_latency_ms) > 5000 THEN '🔴 Slow'
        WHEN AVG(fau.p99_latency_ms) > 2000 THEN '🟡 Moderate'
        ELSE '🟢 Fast'
    END AS performance_tier,
    CASE
        WHEN CAST(SUM(fau.failed_requests) AS REAL) /
             NULLIF(SUM(fau.total_requests), 0) > 0.05
        THEN '🔴 High Errors'
        WHEN CAST(SUM(fau.failed_requests) AS REAL) /
             NULLIF(SUM(fau.total_requests), 0) > 0.01
        THEN '🟡 Elevated'
        ELSE '🟢 Normal'
    END AS error_status
FROM fact_api_usage fau
GROUP BY fau.endpoint, fau.method
ORDER BY requests DESC;

-- User Engagement Dashboard
CREATE VIEW IF NOT EXISTS vw_dw_user_engagement AS
SELECT
    fua.activity_type,
    COUNT(DISTINCT fua.user_id) AS unique_users,
    SUM(fua.event_count) AS total_events,
    ROUND(SUM(fua.event_count) * 1.0 / NULLIF(COUNT(DISTINCT fua.user_id), 0), 1) AS events_per_user,
    ROUND(AVG(fua.duration_seconds), 1) AS avg_duration_sec,
    CASE fua.activity_type
        WHEN 'login' THEN '🔑'
        WHEN 'scan_triggered' THEN '🔍'
        WHEN 'report_viewed' THEN '📊'
        WHEN 'issue_resolved' THEN '✅'
        WHEN 'config_changed' THEN '⚙️'
        WHEN 'api_call' THEN '🔗'
        WHEN 'export' THEN '📤'
        WHEN 'search' THEN '🔎'
        WHEN 'project_created' THEN '📁'
        ELSE '📝'
    END AS icon
FROM fact_user_activity fua
WHERE fua.activity_date >= DATE('now', '-30 days')
GROUP BY fua.activity_type
ORDER BY total_events DESC;

-- Revenue Analytics Dashboard
CREATE VIEW IF NOT EXISTS vw_dw_revenue_analytics AS
SELECT
    fr.period,
    fr.tier,
    COUNT(DISTINCT fr.tenant_id) AS tenants,
    SUM(fr.amount_cents) / 100.0 AS total_revenue,
    SUM(fr.mrr_cents) / 100.0 AS total_mrr,
    SUM(fr.arr_cents) / 100.0 AS total_arr,
    SUM(CASE WHEN fr.is_expansion = 1 THEN fr.amount_cents ELSE 0 END) / 100.0 AS expansion_revenue,
    SUM(CASE WHEN fr.is_contraction = 1 THEN fr.amount_cents ELSE 0 END) / 100.0 AS contraction_revenue,
    SUM(CASE WHEN fr.is_churn = 1 THEN 1 ELSE 0 END) AS churned,
    CASE
        WHEN SUM(CASE WHEN fr.is_churn = 1 THEN 1 ELSE 0 END) * 100.0 /
             NULLIF(COUNT(DISTINCT fr.tenant_id), 0) > 5
        THEN '🔴 High Churn'
        WHEN SUM(CASE WHEN fr.is_expansion = 1 THEN 1 ELSE 0 END) >
             SUM(CASE WHEN fr.is_contraction = 1 THEN 1 ELSE 0 END)
        THEN '🟢 Net Expansion'
        ELSE '🟡 Flat'
    END AS revenue_health
FROM fact_revenue fr
GROUP BY fr.period, fr.tier
ORDER BY fr.period DESC, total_revenue DESC;

-- Executive Summary View
CREATE VIEW IF NOT EXISTS vw_dw_executive_summary AS
SELECT
    (SELECT COUNT(*) FROM fact_scans) AS total_scans,
    (SELECT SUM(issues_found) FROM fact_scans) AS total_issues_found,
    (SELECT SUM(fixed_issues) FROM fact_scans) AS total_issues_fixed,
    (SELECT SUM(total_requests) FROM fact_api_usage) AS total_api_calls,
    (SELECT COUNT(DISTINCT user_id) FROM fact_user_activity) AS total_users,
    (SELECT SUM(amount_cents) / 100.0 FROM fact_revenue) AS total_revenue,
    (SELECT SUM(mrr_cents) / 100.0 FROM fact_revenue
     WHERE period = (SELECT MAX(period) FROM fact_revenue)) AS current_mrr,
    (SELECT COUNT(DISTINCT tenant_id) FROM fact_revenue
     WHERE period = (SELECT MAX(period) FROM fact_revenue)) AS active_tenants,
    CASE
        WHEN (SELECT SUM(critical_issues) FROM fact_scans
              WHERE scan_date >= DATE('now', '-7 days')) > 0
        THEN '🔴 Critical Issues Active'
        ELSE '🟢 No Critical Issues'
    END AS security_posture;

-- Data Freshness View
CREATE VIEW IF NOT EXISTS vw_dw_data_freshness AS
SELECT
    'fact_scans' AS table_name,
    (SELECT COUNT(*) FROM fact_scans) AS row_count,
    (SELECT MAX(created_at) FROM fact_scans) AS last_updated,
    CASE
        WHEN (SELECT MAX(created_at) FROM fact_scans) > DATETIME('now', '-1 hour')
        THEN '🟢 Fresh'
        WHEN (SELECT MAX(created_at) FROM fact_scans) > DATETIME('now', '-24 hours')
        THEN '🟡 Stale'
        ELSE '🔴 Outdated'
    END AS freshness
UNION ALL
SELECT 'fact_api_usage',
    (SELECT COUNT(*) FROM fact_api_usage),
    (SELECT MAX(created_at) FROM fact_api_usage),
    CASE
        WHEN (SELECT MAX(created_at) FROM fact_api_usage) > DATETIME('now', '-1 hour')
        THEN '🟢 Fresh'
        WHEN (SELECT MAX(created_at) FROM fact_api_usage) > DATETIME('now', '-24 hours')
        THEN '🟡 Stale'
        ELSE '🔴 Outdated'
    END
UNION ALL
SELECT 'fact_user_activity',
    (SELECT COUNT(*) FROM fact_user_activity),
    (SELECT MAX(created_at) FROM fact_user_activity),
    CASE
        WHEN (SELECT MAX(created_at) FROM fact_user_activity) > DATETIME('now', '-1 hour')
        THEN '🟢 Fresh'
        ELSE '🔴 Outdated'
    END
UNION ALL
SELECT 'fact_revenue',
    (SELECT COUNT(*) FROM fact_revenue),
    (SELECT MAX(created_at) FROM fact_revenue),
    CASE
        WHEN (SELECT MAX(created_at) FROM fact_revenue) > DATETIME('now', '-24 hours')
        THEN '🟢 Fresh'
        ELSE '🔴 Outdated'
    END;
