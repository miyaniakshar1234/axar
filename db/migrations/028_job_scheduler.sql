-- ============================================================================
-- AXAR SQL — Job Scheduler & Background Task Management
-- From PRD.md: "Asynchronous task processing with scheduling and retries"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Job Definitions
CREATE TABLE IF NOT EXISTS job_definitions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    job_type TEXT NOT NULL CHECK (job_type IN (
        'cron', 'interval', 'one_shot', 'event_driven', 'chain', 'batch'
    )),
    handler TEXT NOT NULL,
    schedule TEXT DEFAULT NULL,
    interval_seconds INTEGER DEFAULT NULL,
    priority INTEGER DEFAULT 5 CHECK (priority BETWEEN 1 AND 10),
    max_retries INTEGER DEFAULT 3,
    retry_delay_seconds INTEGER DEFAULT 60,
    timeout_seconds INTEGER DEFAULT 300,
    concurrency_limit INTEGER DEFAULT 1,
    is_enabled INTEGER DEFAULT 1,
    config TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO job_definitions (name, job_type, handler, schedule, priority, timeout_seconds) VALUES
    ('scan_codebase', 'cron', 'scanner.full_scan', '0 */6 * * *', 8, 600),
    ('cleanup_artifacts', 'cron', 'cleanup.artifacts', '0 3 * * *', 3, 120),
    ('sync_metrics', 'interval', 'telemetry.sync', NULL, 6, 30),
    ('backup_database', 'cron', 'backup.database', '0 2 * * *', 9, 900),
    ('process_webhooks', 'event_driven', 'webhook.process', NULL, 7, 60),
    ('generate_report', 'cron', 'report.daily', '0 8 * * *', 5, 180),
    ('prune_logs', 'cron', 'logs.prune', '0 4 * * 0', 2, 300),
    ('health_check', 'interval', 'health.check_all', NULL, 10, 15),
    ('deploy_pipeline', 'chain', 'deploy.pipeline', NULL, 9, 1800),
    ('batch_import', 'batch', 'data.import', NULL, 4, 3600),
    ('cert_renewal', 'cron', 'security.renew_certs', '0 0 1 * *', 8, 120),
    ('index_rebuild', 'cron', 'search.reindex', '0 5 * * 0', 6, 900);

-- 2. Job Instances (executions)
CREATE TABLE IF NOT EXISTS job_instances (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    definition_id INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN (
        'queued', 'running', 'success', 'failed', 'cancelled',
        'retrying', 'timeout', 'skipped'
    )),
    attempt INTEGER DEFAULT 1,
    started_at TEXT DEFAULT NULL,
    completed_at TEXT DEFAULT NULL,
    duration_ms INTEGER DEFAULT 0,
    result TEXT DEFAULT NULL,
    error_message TEXT DEFAULT NULL,
    progress_pct INTEGER DEFAULT 0 CHECK (progress_pct BETWEEN 0 AND 100),
    worker_id TEXT DEFAULT NULL,
    triggered_by TEXT DEFAULT 'scheduler',
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (definition_id) REFERENCES job_definitions(id)
);

CREATE INDEX IF NOT EXISTS idx_job_inst_status ON job_instances(status);
CREATE INDEX IF NOT EXISTS idx_job_inst_def ON job_instances(definition_id);
CREATE INDEX IF NOT EXISTS idx_job_inst_started ON job_instances(started_at);

-- 3. Job Dependencies (for chain jobs)
CREATE TABLE IF NOT EXISTS job_dependencies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    job_id INTEGER NOT NULL,
    depends_on_job_id INTEGER NOT NULL,
    condition TEXT DEFAULT 'success' CHECK (condition IN ('success','any','failure')),
    FOREIGN KEY (job_id) REFERENCES job_definitions(id),
    FOREIGN KEY (depends_on_job_id) REFERENCES job_definitions(id),
    UNIQUE(job_id, depends_on_job_id)
);

-- 4. Dead Letter Queue (for permanently failed jobs)
CREATE TABLE IF NOT EXISTS job_dead_letter (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    instance_id INTEGER NOT NULL,
    definition_name TEXT NOT NULL,
    final_error TEXT DEFAULT '',
    attempts INTEGER DEFAULT 0,
    first_failure TEXT DEFAULT (DATETIME('now')),
    last_failure TEXT DEFAULT (DATETIME('now')),
    payload TEXT DEFAULT '{}',
    acknowledged INTEGER DEFAULT 0,
    acknowledged_by TEXT DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (instance_id) REFERENCES job_instances(id)
);

-- 5. Active Queue View
CREATE VIEW IF NOT EXISTS vw_job_queue AS
SELECT
    ji.id AS instance_id,
    jd.name AS job_name,
    jd.job_type,
    ji.status,
    ji.attempt || '/' || jd.max_retries AS attempts,
    ji.progress_pct || '%' AS progress,
    CASE ji.status
        WHEN 'queued' THEN '⏳'
        WHEN 'running' THEN '🔄'
        WHEN 'success' THEN '✅'
        WHEN 'failed' THEN '❌'
        WHEN 'cancelled' THEN '🚫'
        WHEN 'retrying' THEN '🔁'
        WHEN 'timeout' THEN '⏰'
        WHEN 'skipped' THEN '⏭️'
    END AS status_icon,
    jd.priority,
    ji.worker_id,
    ji.triggered_by,
    ji.started_at,
    CASE
        WHEN ji.duration_ms > 0 THEN (ji.duration_ms / 1000) || 's'
        WHEN ji.started_at IS NOT NULL
        THEN CAST((JULIANDAY('now') - JULIANDAY(ji.started_at)) * 86400 AS INTEGER) || 's (running)'
        ELSE 'pending'
    END AS duration
FROM job_instances ji
JOIN job_definitions jd ON ji.definition_id = jd.id
ORDER BY
    CASE ji.status WHEN 'running' THEN 0 WHEN 'queued' THEN 1 ELSE 2 END,
    jd.priority DESC,
    ji.created_at;

-- 6. Job Performance View
CREATE VIEW IF NOT EXISTS vw_job_performance AS
SELECT
    jd.name,
    jd.job_type,
    jd.schedule,
    COUNT(ji.id) AS total_runs,
    COUNT(CASE WHEN ji.status = 'success' THEN 1 END) AS successes,
    COUNT(CASE WHEN ji.status = 'failed' THEN 1 END) AS failures,
    COUNT(CASE WHEN ji.status = 'timeout' THEN 1 END) AS timeouts,
    ROUND(CAST(COUNT(CASE WHEN ji.status = 'success' THEN 1 END) AS REAL) /
          NULLIF(COUNT(ji.id), 0) * 100, 1) AS success_rate,
    ROUND(AVG(ji.duration_ms) / 1000.0, 2) AS avg_duration_sec,
    ROUND(MAX(ji.duration_ms) / 1000.0, 2) AS max_duration_sec,
    CASE
        WHEN COUNT(CASE WHEN ji.status='success' THEN 1 END)*100/NULLIF(COUNT(ji.id),0) >= 95
        THEN '🟢 Reliable'
        WHEN COUNT(CASE WHEN ji.status='success' THEN 1 END)*100/NULLIF(COUNT(ji.id),0) >= 80
        THEN '🟡 Flaky'
        ELSE '🔴 Unstable'
    END AS reliability,
    jd.is_enabled
FROM job_definitions jd
LEFT JOIN job_instances ji ON ji.definition_id = jd.id
GROUP BY jd.name
ORDER BY total_runs DESC;

-- 7. Dead Letter Dashboard
CREATE VIEW IF NOT EXISTS vw_dead_letter_dashboard AS
SELECT
    jdl.definition_name AS job,
    jdl.attempts,
    jdl.final_error,
    jdl.first_failure,
    jdl.last_failure,
    CASE WHEN jdl.acknowledged = 1 THEN '✅ Ack by ' || jdl.acknowledged_by
         ELSE '⚠️ Unacknowledged'
    END AS ack_status,
    ROUND(JULIANDAY('now') - JULIANDAY(jdl.last_failure), 1) || ' days ago' AS age
FROM job_dead_letter jdl
WHERE jdl.acknowledged = 0
ORDER BY jdl.last_failure DESC;

-- 8. Scheduler Dashboard
CREATE VIEW IF NOT EXISTS vw_scheduler_dashboard AS
SELECT
    (SELECT COUNT(*) FROM job_definitions WHERE is_enabled = 1) AS active_jobs,
    (SELECT COUNT(*) FROM job_instances WHERE status = 'running') AS running_now,
    (SELECT COUNT(*) FROM job_instances WHERE status = 'queued') AS queued,
    (SELECT COUNT(*) FROM job_instances WHERE status = 'failed'
     AND created_at > DATETIME('now', '-24 hours')) AS failed_24h,
    (SELECT COUNT(*) FROM job_instances WHERE status = 'success'
     AND created_at > DATETIME('now', '-24 hours')) AS success_24h,
    (SELECT COUNT(*) FROM job_dead_letter WHERE acknowledged = 0) AS dead_letters,
    CASE
        WHEN (SELECT COUNT(*) FROM job_instances WHERE status='running') >
             (SELECT SUM(concurrency_limit) FROM job_definitions WHERE is_enabled=1)
        THEN '🔴 Over Capacity'
        WHEN (SELECT COUNT(*) FROM job_dead_letter WHERE acknowledged = 0) > 10
        THEN '🟠 Dead Letters'
        WHEN (SELECT COUNT(*) FROM job_instances WHERE status='failed'
              AND created_at > DATETIME('now','-1 hour')) > 0
        THEN '🟡 Recent Failures'
        ELSE '🟢 Healthy'
    END AS system_health;

-- 9. Auto-timeout trigger
CREATE TRIGGER IF NOT EXISTS trg_job_auto_timeout
AFTER UPDATE ON job_instances
WHEN NEW.status = 'running'
AND NEW.started_at IS NOT NULL
AND (JULIANDAY('now') - JULIANDAY(NEW.started_at)) * 86400 >
    (SELECT timeout_seconds FROM job_definitions WHERE id = NEW.definition_id)
BEGIN
    UPDATE job_instances SET status = 'timeout', completed_at = DATETIME('now')
    WHERE id = NEW.id;
END;
