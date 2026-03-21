-- ============================================================================
-- AXAR SQL — Time Series & Metrics Store
-- From PRD.md: "Time-series data for telemetry and performance metrics"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Metric Series Tables
-- ============================================================================

-- Metric Definitions
CREATE TABLE IF NOT EXISTS ts_metric_defs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    metric_key TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    description TEXT DEFAULT '',
    unit TEXT DEFAULT '' CHECK (unit IN (
        '', 'ms', 'seconds', 'bytes', 'kilobytes', 'megabytes',
        'count', 'percent', 'requests', 'errors', 'ops'
    )),
    aggregation TEXT DEFAULT 'avg' CHECK (aggregation IN (
        'avg', 'sum', 'min', 'max', 'count', 'p50', 'p95', 'p99', 'last'
    )),
    retention_days INTEGER DEFAULT 90,
    is_active INTEGER DEFAULT 1,
    tags TEXT DEFAULT '[]',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_tmd_key ON ts_metric_defs(metric_key);

-- Raw Data Points (high-resolution, short retention)
CREATE TABLE IF NOT EXISTS ts_data_points (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    metric_id INTEGER NOT NULL REFERENCES ts_metric_defs(id),
    timestamp TEXT NOT NULL,
    value REAL NOT NULL,
    tenant_id INTEGER,
    source TEXT DEFAULT '',
    labels TEXT DEFAULT '{}',
    quality TEXT DEFAULT 'good' CHECK (quality IN ('good', 'uncertain', 'bad', 'missing'))
);

CREATE INDEX IF NOT EXISTS idx_tdp_metric ON ts_data_points(metric_id);
CREATE INDEX IF NOT EXISTS idx_tdp_ts ON ts_data_points(timestamp);
CREATE INDEX IF NOT EXISTS idx_tdp_tenant ON ts_data_points(tenant_id);
CREATE INDEX IF NOT EXISTS idx_tdp_metric_ts ON ts_data_points(metric_id, timestamp);

-- Hourly Aggregates
CREATE TABLE IF NOT EXISTS ts_hourly_agg (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    metric_id INTEGER NOT NULL REFERENCES ts_metric_defs(id),
    hour_bucket TEXT NOT NULL,
    tenant_id INTEGER,
    min_value REAL,
    max_value REAL,
    avg_value REAL,
    sum_value REAL,
    count_value INTEGER DEFAULT 0,
    p50_value REAL,
    p95_value REAL,
    p99_value REAL,
    stddev_value REAL,
    first_value REAL,
    last_value REAL,
    good_count INTEGER DEFAULT 0,
    bad_count INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(metric_id, hour_bucket, tenant_id)
);

CREATE INDEX IF NOT EXISTS idx_tha_metric ON ts_hourly_agg(metric_id);
CREATE INDEX IF NOT EXISTS idx_tha_bucket ON ts_hourly_agg(hour_bucket);

-- Daily Aggregates
CREATE TABLE IF NOT EXISTS ts_daily_agg (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    metric_id INTEGER NOT NULL REFERENCES ts_metric_defs(id),
    day_bucket TEXT NOT NULL,
    tenant_id INTEGER,
    min_value REAL,
    max_value REAL,
    avg_value REAL,
    sum_value REAL,
    count_value INTEGER DEFAULT 0,
    p50_value REAL,
    p95_value REAL,
    p99_value REAL,
    stddev_value REAL,
    first_value REAL,
    last_value REAL,
    good_count INTEGER DEFAULT 0,
    bad_count INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(metric_id, day_bucket, tenant_id)
);

CREATE INDEX IF NOT EXISTS idx_tda_metric ON ts_daily_agg(metric_id);
CREATE INDEX IF NOT EXISTS idx_tda_bucket ON ts_daily_agg(day_bucket);

-- 2. Alerting
-- ============================================================================

CREATE TABLE IF NOT EXISTS ts_alert_rules (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rule_key TEXT NOT NULL UNIQUE,
    metric_id INTEGER NOT NULL REFERENCES ts_metric_defs(id),
    display_name TEXT NOT NULL,
    condition_type TEXT NOT NULL CHECK (condition_type IN (
        'above', 'below', 'equals', 'change_pct',
        'anomaly', 'missing', 'rate_of_change'
    )),
    threshold REAL NOT NULL,
    duration_minutes INTEGER DEFAULT 5,
    severity TEXT DEFAULT 'warning' CHECK (severity IN (
        'info', 'warning', 'critical', 'emergency'
    )),
    cooldown_minutes INTEGER DEFAULT 30,
    is_active INTEGER DEFAULT 1,
    notification_channel TEXT DEFAULT 'default',
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_tar_metric ON ts_alert_rules(metric_id);

CREATE TABLE IF NOT EXISTS ts_alert_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rule_id INTEGER NOT NULL REFERENCES ts_alert_rules(id),
    metric_id INTEGER NOT NULL REFERENCES ts_metric_defs(id),
    status TEXT DEFAULT 'firing' CHECK (status IN (
        'firing', 'resolved', 'acknowledged', 'silenced'
    )),
    triggered_value REAL,
    threshold REAL,
    severity TEXT,
    message TEXT DEFAULT '',
    triggered_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    resolved_at TEXT,
    acknowledged_by TEXT,
    acknowledged_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_tae_rule ON ts_alert_events(rule_id);
CREATE INDEX IF NOT EXISTS idx_tae_status ON ts_alert_events(status);
CREATE INDEX IF NOT EXISTS idx_tae_triggered ON ts_alert_events(triggered_at);

-- 3. Dashboards
-- ============================================================================

CREATE TABLE IF NOT EXISTS ts_dashboards (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    dash_key TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    layout TEXT DEFAULT 'grid',
    refresh_seconds INTEGER DEFAULT 30,
    time_range TEXT DEFAULT '1h',
    is_default INTEGER DEFAULT 0,
    owner TEXT,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE TABLE IF NOT EXISTS ts_dashboard_panels (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    dashboard_id INTEGER NOT NULL REFERENCES ts_dashboards(id),
    title TEXT NOT NULL,
    panel_type TEXT DEFAULT 'line' CHECK (panel_type IN (
        'line', 'bar', 'gauge', 'stat', 'table', 'heatmap', 'pie'
    )),
    metric_ids TEXT DEFAULT '[]',
    query TEXT DEFAULT '',
    position_x INTEGER DEFAULT 0,
    position_y INTEGER DEFAULT 0,
    width INTEGER DEFAULT 6,
    height INTEGER DEFAULT 4,
    options TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_tdp_dash ON ts_dashboard_panels(dashboard_id);

-- 4. Views
-- ============================================================================

-- Real-time Metric Snapshot
CREATE VIEW IF NOT EXISTS vw_ts_metric_snapshot AS
SELECT
    md.metric_key,
    md.display_name,
    md.unit,
    dp.value AS latest_value,
    dp.timestamp AS latest_ts,
    dp.quality,
    CASE
        WHEN dp.quality = 'bad' THEN '🔴'
        WHEN dp.quality = 'uncertain' THEN '🟡'
        WHEN dp.quality = 'good' THEN '🟢'
        ELSE '⚪'
    END AS quality_icon,
    dp.source
FROM ts_metric_defs md
LEFT JOIN ts_data_points dp ON md.id = dp.metric_id
    AND dp.timestamp = (
        SELECT MAX(dp2.timestamp)
        FROM ts_data_points dp2
        WHERE dp2.metric_id = md.id
    )
WHERE md.is_active = 1;

-- Hourly Trends
CREATE VIEW IF NOT EXISTS vw_ts_hourly_trends AS
SELECT
    md.metric_key,
    md.display_name,
    ha.hour_bucket,
    ha.avg_value,
    ha.min_value,
    ha.max_value,
    ha.count_value,
    ha.p95_value,
    CASE
        WHEN ha.avg_value > ha.p95_value * 1.5 THEN '🔴 Spike'
        WHEN ha.count_value < 10 THEN '🟡 Low Data'
        ELSE '🟢 Normal'
    END AS trend_status
FROM ts_hourly_agg ha
JOIN ts_metric_defs md ON ha.metric_id = md.id
WHERE ha.hour_bucket >= DATETIME('now', '-24 hours')
ORDER BY md.metric_key, ha.hour_bucket DESC;

-- Alert Dashboard
CREATE VIEW IF NOT EXISTS vw_ts_alert_dashboard AS
SELECT
    ar.rule_key,
    ar.display_name AS rule_name,
    md.metric_key,
    ar.condition_type,
    ar.threshold,
    ar.severity,
    ae.status AS alert_status,
    ae.triggered_value,
    ae.triggered_at,
    ae.resolved_at,
    CASE ar.severity
        WHEN 'emergency' THEN '🚨'
        WHEN 'critical' THEN '🔴'
        WHEN 'warning' THEN '🟡'
        WHEN 'info' THEN '🔵'
    END AS severity_icon,
    CASE ae.status
        WHEN 'firing' THEN '🔥 FIRING'
        WHEN 'acknowledged' THEN '👀 ACK'
        WHEN 'resolved' THEN '✅ RESOLVED'
        WHEN 'silenced' THEN '🔇 SILENCED'
    END AS status_display
FROM ts_alert_rules ar
JOIN ts_metric_defs md ON ar.metric_id = md.id
LEFT JOIN ts_alert_events ae ON ar.id = ae.rule_id
    AND ae.triggered_at = (
        SELECT MAX(ae2.triggered_at)
        FROM ts_alert_events ae2
        WHERE ae2.rule_id = ar.id
    )
WHERE ar.is_active = 1
ORDER BY
    CASE ar.severity
        WHEN 'emergency' THEN 0
        WHEN 'critical' THEN 1
        WHEN 'warning' THEN 2
        WHEN 'info' THEN 3
    END,
    ae.triggered_at DESC;

-- Data Quality Report
CREATE VIEW IF NOT EXISTS vw_ts_data_quality AS
SELECT
    md.metric_key,
    md.display_name,
    COUNT(*) AS total_points,
    SUM(CASE WHEN dp.quality = 'good' THEN 1 ELSE 0 END) AS good_points,
    SUM(CASE WHEN dp.quality = 'bad' THEN 1 ELSE 0 END) AS bad_points,
    SUM(CASE WHEN dp.quality = 'missing' THEN 1 ELSE 0 END) AS missing_points,
    ROUND(CAST(SUM(CASE WHEN dp.quality = 'good' THEN 1 ELSE 0 END) AS REAL) /
          NULLIF(COUNT(*), 0) * 100, 1) AS quality_pct,
    CASE
        WHEN CAST(SUM(CASE WHEN dp.quality = 'good' THEN 1 ELSE 0 END) AS REAL) /
             NULLIF(COUNT(*), 0) > 0.99
        THEN '🟢 Excellent'
        WHEN CAST(SUM(CASE WHEN dp.quality = 'good' THEN 1 ELSE 0 END) AS REAL) /
             NULLIF(COUNT(*), 0) > 0.95
        THEN '🟡 Good'
        ELSE '🔴 Poor'
    END AS quality_grade
FROM ts_metric_defs md
LEFT JOIN ts_data_points dp ON md.id = dp.metric_id
    AND dp.timestamp >= DATE('now', '-7 days')
WHERE md.is_active = 1
GROUP BY md.id, md.metric_key, md.display_name;

-- Retention Status
CREATE VIEW IF NOT EXISTS vw_ts_retention_status AS
SELECT
    md.metric_key,
    md.display_name,
    md.retention_days,
    (SELECT COUNT(*) FROM ts_data_points dp WHERE dp.metric_id = md.id) AS raw_points,
    (SELECT COUNT(*) FROM ts_hourly_agg ha WHERE ha.metric_id = md.id) AS hourly_rows,
    (SELECT COUNT(*) FROM ts_daily_agg da WHERE da.metric_id = md.id) AS daily_rows,
    (SELECT MIN(dp.timestamp) FROM ts_data_points dp WHERE dp.metric_id = md.id) AS oldest_raw,
    (SELECT MAX(dp.timestamp) FROM ts_data_points dp WHERE dp.metric_id = md.id) AS newest_raw,
    CASE
        WHEN (SELECT COUNT(*) FROM ts_data_points dp WHERE dp.metric_id = md.id) = 0
        THEN '⚪ No Data'
        WHEN JULIANDAY('now') - JULIANDAY(
            (SELECT MIN(dp.timestamp) FROM ts_data_points dp WHERE dp.metric_id = md.id)
        ) > md.retention_days
        THEN '🔴 Needs Purge'
        ELSE '🟢 OK'
    END AS retention_status
FROM ts_metric_defs md
WHERE md.is_active = 1;
