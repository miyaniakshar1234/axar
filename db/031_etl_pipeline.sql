-- ============================================================================
-- AXAR SQL — ETL Pipeline & Data Transformation
-- From PRD.md: "Extract-Transform-Load for analytics and warehousing"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Pipeline Definitions
CREATE TABLE IF NOT EXISTS etl_pipelines (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    pipeline_type TEXT NOT NULL CHECK (pipeline_type IN (
        'batch', 'streaming', 'incremental', 'full_refresh', 'cdc', 'micro_batch'
    )),
    source_type TEXT NOT NULL CHECK (source_type IN (
        'database', 'api', 'file', 'stream', 'queue', 'webhook'
    )),
    destination_type TEXT NOT NULL CHECK (destination_type IN (
        'warehouse', 'lake', 'database', 'api', 'file', 'cache'
    )),
    schedule TEXT DEFAULT NULL,
    priority INTEGER DEFAULT 5 CHECK (priority BETWEEN 1 AND 10),
    is_enabled INTEGER DEFAULT 1,
    retry_policy TEXT DEFAULT '{"max_retries": 3, "backoff": "exponential"}',
    watermark_column TEXT DEFAULT NULL,
    last_watermark TEXT DEFAULT NULL,
    parallelism INTEGER DEFAULT 1,
    batch_size INTEGER DEFAULT 1000,
    created_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO etl_pipelines (name, pipeline_type, source_type, destination_type, schedule, priority, description) VALUES
    ('scan_to_warehouse', 'incremental', 'database', 'warehouse', '*/15 * * * *', 8, 'Load scan results into analytics warehouse'),
    ('metrics_aggregation', 'micro_batch', 'stream', 'database', '*/5 * * * *', 7, 'Aggregate raw metrics into summary tables'),
    ('user_activity_sync', 'cdc', 'database', 'warehouse', '*/10 * * * *', 6, 'Change data capture for user activity'),
    ('log_archival', 'batch', 'database', 'lake', '0 2 * * *', 3, 'Archive old logs to data lake'),
    ('api_import', 'full_refresh', 'api', 'database', '0 */6 * * *', 5, 'Import external API data'),
    ('report_generation', 'batch', 'warehouse', 'file', '0 8 * * *', 4, 'Generate daily report files'),
    ('event_replay', 'batch', 'file', 'database', NULL, 2, 'Replay events from backup files'),
    ('realtime_alerts', 'streaming', 'queue', 'api', NULL, 9, 'Process alert events in real-time');

-- 2. Pipeline Stages (transform steps)
CREATE TABLE IF NOT EXISTS etl_stages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    pipeline_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    stage_order INTEGER NOT NULL,
    stage_type TEXT NOT NULL CHECK (stage_type IN (
        'extract', 'validate', 'transform', 'enrich', 'deduplicate',
        'aggregate', 'filter', 'map', 'join', 'load', 'notify'
    )),
    config TEXT DEFAULT '{}',
    timeout_seconds INTEGER DEFAULT 120,
    is_enabled INTEGER DEFAULT 1,
    retry_on_failure INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (pipeline_id) REFERENCES etl_pipelines(id)
);

CREATE INDEX IF NOT EXISTS idx_es_pipeline ON etl_stages(pipeline_id);

INSERT OR IGNORE INTO etl_stages (pipeline_id, name, stage_order, stage_type, config) VALUES
    -- scan_to_warehouse pipeline
    (1, 'Extract Scan Data', 1, 'extract', '{"query": "SELECT * FROM scan_events WHERE ts > :watermark"}'),
    (1, 'Validate Schema', 2, 'validate', '{"schema": "scan_event_v2", "strict": true}'),
    (1, 'Transform Fields', 3, 'transform', '{"rename": {"ts": "event_timestamp"}, "cast": {"severity": "integer"}}'),
    (1, 'Deduplicate', 4, 'deduplicate', '{"key": ["scan_id", "file_path"], "strategy": "latest"}'),
    (1, 'Enrich Language', 5, 'enrich', '{"lookup": "dim_languages", "join_key": "extension"}'),
    (1, 'Aggregate Metrics', 6, 'aggregate', '{"group_by": ["project","language"], "measures": ["count","sum(issues)"]}'),
    (1, 'Load to Warehouse', 7, 'load', '{"target": "fact_scan_events", "mode": "append"}'),
    (1, 'Notify Completion', 8, 'notify', '{"channel": "etl-alerts", "on": "success"}'),
    -- metrics_aggregation pipeline
    (2, 'Extract Raw Metrics', 1, 'extract', '{"source": "metrics_stream", "window": "5m"}'),
    (2, 'Filter Outliers', 2, 'filter', '{"condition": "value BETWEEN p5 AND p95"}'),
    (2, 'Aggregate Windows', 3, 'aggregate', '{"window": "5m", "measures": ["avg","min","max","p99"]}'),
    (2, 'Load Summaries', 4, 'load', '{"target": "metric_summaries", "mode": "upsert"}');

-- 3. Pipeline Runs
CREATE TABLE IF NOT EXISTS etl_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    pipeline_id INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'running', 'success', 'failed', 'partial', 'cancelled', 'retrying'
    )),
    trigger_type TEXT DEFAULT 'schedule' CHECK (trigger_type IN (
        'schedule', 'manual', 'api', 'dependency', 'event', 'retry'
    )),
    started_at TEXT DEFAULT NULL,
    completed_at TEXT DEFAULT NULL,
    duration_ms INTEGER DEFAULT 0,
    rows_extracted INTEGER DEFAULT 0,
    rows_transformed INTEGER DEFAULT 0,
    rows_loaded INTEGER DEFAULT 0,
    rows_rejected INTEGER DEFAULT 0,
    bytes_processed INTEGER DEFAULT 0,
    error_message TEXT DEFAULT NULL,
    current_stage TEXT DEFAULT NULL,
    watermark_value TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (pipeline_id) REFERENCES etl_pipelines(id)
);

CREATE INDEX IF NOT EXISTS idx_er_pipeline ON etl_runs(pipeline_id);
CREATE INDEX IF NOT EXISTS idx_er_status ON etl_runs(status);
CREATE INDEX IF NOT EXISTS idx_er_started ON etl_runs(started_at);

-- 4. Stage Executions
CREATE TABLE IF NOT EXISTS etl_stage_runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    run_id INTEGER NOT NULL,
    stage_id INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'running', 'success', 'failed', 'skipped'
    )),
    started_at TEXT DEFAULT NULL,
    completed_at TEXT DEFAULT NULL,
    duration_ms INTEGER DEFAULT 0,
    rows_in INTEGER DEFAULT 0,
    rows_out INTEGER DEFAULT 0,
    rows_error INTEGER DEFAULT 0,
    error_message TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (run_id) REFERENCES etl_runs(id),
    FOREIGN KEY (stage_id) REFERENCES etl_stages(id)
);

-- 5. Data Quality Rules
CREATE TABLE IF NOT EXISTS etl_quality_rules (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    pipeline_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    rule_type TEXT NOT NULL CHECK (rule_type IN (
        'not_null', 'unique', 'range', 'format', 'referential',
        'completeness', 'freshness', 'custom'
    )),
    field_name TEXT NOT NULL,
    config TEXT DEFAULT '{}',
    severity TEXT DEFAULT 'error' CHECK (severity IN ('error','warning','info')),
    is_blocking INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (pipeline_id) REFERENCES etl_pipelines(id)
);

INSERT OR IGNORE INTO etl_quality_rules (pipeline_id, name, rule_type, field_name, config, severity) VALUES
    (1, 'scan_id_not_null', 'not_null', 'scan_id', '{}', 'error'),
    (1, 'scan_id_unique', 'unique', 'scan_id', '{}', 'error'),
    (1, 'severity_range', 'range', 'severity', '{"min": 1, "max": 10}', 'warning'),
    (1, 'timestamp_freshness', 'freshness', 'event_timestamp', '{"max_age_hours": 24}', 'warning'),
    (2, 'metric_value_range', 'range', 'value', '{"min": 0}', 'error'),
    (2, 'metric_name_format', 'format', 'metric_name', '{"pattern": "^[a-z][a-z0-9_.]+$"}', 'error');

-- 6. Pipeline Performance View
CREATE VIEW IF NOT EXISTS vw_etl_performance AS
SELECT
    ep.name,
    ep.pipeline_type,
    ep.source_type || ' → ' || ep.destination_type AS flow,
    COUNT(er.id) AS total_runs,
    COUNT(CASE WHEN er.status = 'success' THEN 1 END) AS successes,
    COUNT(CASE WHEN er.status = 'failed' THEN 1 END) AS failures,
    ROUND(CAST(COUNT(CASE WHEN er.status = 'success' THEN 1 END) AS REAL) /
          NULLIF(COUNT(er.id), 0) * 100, 1) AS success_rate,
    ROUND(AVG(er.duration_ms) / 1000.0, 2) AS avg_sec,
    ROUND(AVG(er.rows_loaded), 0) AS avg_rows,
    SUM(er.bytes_processed) AS total_bytes,
    CASE
        WHEN COUNT(CASE WHEN er.status='success' THEN 1 END)*100/NULLIF(COUNT(er.id),0) >= 95
        THEN '🟢 Reliable'
        WHEN COUNT(CASE WHEN er.status='success' THEN 1 END)*100/NULLIF(COUNT(er.id),0) >= 80
        THEN '🟡 Degraded'
        ELSE '🔴 Failing'
    END AS health,
    ep.is_enabled
FROM etl_pipelines ep
LEFT JOIN etl_runs er ON er.pipeline_id = ep.id
GROUP BY ep.id
ORDER BY total_runs DESC;

-- 7. Data Quality Dashboard
CREATE VIEW IF NOT EXISTS vw_etl_quality AS
SELECT
    ep.name AS pipeline,
    eq.name AS rule,
    eq.rule_type,
    eq.field_name,
    eq.severity,
    CASE eq.is_blocking WHEN 1 THEN '🛑 Blocking' ELSE '⚠️ Non-blocking' END AS impact,
    CASE eq.severity
        WHEN 'error' THEN '🔴' WHEN 'warning' THEN '🟡' ELSE '🔵'
    END AS icon
FROM etl_quality_rules eq
JOIN etl_pipelines ep ON ep.id = eq.pipeline_id
ORDER BY ep.name, eq.severity;

-- 8. ETL Dashboard
CREATE VIEW IF NOT EXISTS vw_etl_dashboard AS
SELECT
    (SELECT COUNT(*) FROM etl_pipelines WHERE is_enabled = 1) AS active_pipelines,
    (SELECT COUNT(*) FROM etl_runs WHERE status = 'running') AS running_now,
    (SELECT COUNT(*) FROM etl_runs WHERE status = 'success'
     AND completed_at > DATETIME('now', '-24 hours')) AS completed_24h,
    (SELECT COUNT(*) FROM etl_runs WHERE status = 'failed'
     AND created_at > DATETIME('now', '-24 hours')) AS failed_24h,
    (SELECT SUM(rows_loaded) FROM etl_runs
     WHERE status = 'success' AND completed_at > DATETIME('now', '-24 hours')) AS rows_loaded_24h,
    (SELECT SUM(bytes_processed) FROM etl_runs
     WHERE status = 'success' AND completed_at > DATETIME('now', '-24 hours')) AS bytes_24h,
    (SELECT COUNT(*) FROM etl_quality_rules WHERE is_blocking = 1) AS blocking_rules,
    CASE
        WHEN (SELECT COUNT(*) FROM etl_runs
              WHERE status='failed' AND created_at > DATETIME('now','-1 hour')) > 0
        THEN '🔴 Failures Detected'
        WHEN (SELECT COUNT(*) FROM etl_runs
              WHERE status='running' AND started_at < DATETIME('now','-1 hour')) > 0
        THEN '🟡 Long Running'
        ELSE '🟢 Healthy'
    END AS system_status;

-- 9. Stage Performance Detail
CREATE VIEW IF NOT EXISTS vw_stage_performance AS
SELECT
    ep.name AS pipeline,
    es.name AS stage,
    es.stage_type,
    es.stage_order,
    COUNT(esr.id) AS executions,
    ROUND(AVG(esr.duration_ms), 0) AS avg_ms,
    ROUND(AVG(esr.rows_out), 0) AS avg_rows_out,
    SUM(esr.rows_error) AS total_errors,
    CASE
        WHEN SUM(esr.rows_error) = 0 THEN '🟢'
        WHEN SUM(esr.rows_error) < 10 THEN '🟡'
        ELSE '🔴'
    END AS quality
FROM etl_stages es
JOIN etl_pipelines ep ON ep.id = es.pipeline_id
LEFT JOIN etl_stage_runs esr ON esr.stage_id = es.id
GROUP BY es.id
ORDER BY ep.name, es.stage_order;
