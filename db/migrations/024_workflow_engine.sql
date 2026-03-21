-- ============================================================================
-- AXAR SQL — Workflow Engine & Process Orchestration
-- From PRD.md: "Automated workflow management with state tracking"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Workflow Definitions
-- ============================================================================

CREATE TABLE IF NOT EXISTS workflow_definitions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    version INTEGER DEFAULT 1,
    description TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL CHECK (category IN (
        'build', 'deploy', 'test', 'review', 'release',
        'maintenance', 'security', 'data', 'custom'
    )),
    initial_state TEXT NOT NULL DEFAULT 'pending',
    max_retries INTEGER DEFAULT 3,
    timeout_minutes INTEGER DEFAULT 60,
    is_active INTEGER DEFAULT 1,
    schedule TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO workflow_definitions (name, description, category, initial_state) VALUES
    ('ci_pipeline', 'Continuous integration pipeline', 'build', 'checkout'),
    ('deployment', 'Production deployment workflow', 'deploy', 'approval'),
    ('code_review', 'Code review and approval workflow', 'review', 'submitted'),
    ('security_scan', 'Automated security vulnerability scan', 'security', 'scheduled'),
    ('data_migration', 'Database migration workflow', 'data', 'validation'),
    ('release', 'Version release workflow', 'release', 'planning'),
    ('hotfix', 'Emergency hotfix deployment', 'deploy', 'triage'),
    ('backup', 'Scheduled backup workflow', 'maintenance', 'scheduled');

-- ============================================================================
-- 2. Workflow States
-- ============================================================================

CREATE TABLE IF NOT EXISTS workflow_states (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workflow_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    display_name TEXT DEFAULT '',
    is_initial INTEGER DEFAULT 0,
    is_final INTEGER DEFAULT 0,
    is_error INTEGER DEFAULT 0,
    on_enter_action TEXT DEFAULT NULL,
    on_exit_action TEXT DEFAULT NULL,
    timeout_minutes INTEGER DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    FOREIGN KEY (workflow_id) REFERENCES workflow_definitions(id),
    UNIQUE(workflow_id, name)
);

-- CI Pipeline states
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_initial) VALUES
    (1, 'checkout', 'Code Checkout', 1);
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name) VALUES
    (1, 'build', 'Building'),
    (1, 'test', 'Running Tests'),
    (1, 'lint', 'Linting'),
    (1, 'security_check', 'Security Check'),
    (1, 'publish', 'Publishing Artifacts');
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_final) VALUES
    (1, 'success', 'Pipeline Passed', 1);
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_error) VALUES
    (1, 'failed', 'Pipeline Failed', 1);

-- Deployment states
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_initial) VALUES
    (2, 'approval', 'Awaiting Approval', 1);
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name) VALUES
    (2, 'staging', 'Deploy to Staging'),
    (2, 'testing', 'Smoke Tests'),
    (2, 'canary', 'Canary Release'),
    (2, 'rollout', 'Full Rollout');
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_final) VALUES
    (2, 'deployed', 'Successfully Deployed', 1);
INSERT OR IGNORE INTO workflow_states (workflow_id, name, display_name, is_error) VALUES
    (2, 'rollback', 'Rolled Back', 1);

-- ============================================================================
-- 3. Workflow Transitions
-- ============================================================================

CREATE TABLE IF NOT EXISTS workflow_transitions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workflow_id INTEGER NOT NULL,
    from_state TEXT NOT NULL,
    to_state TEXT NOT NULL,
    event TEXT NOT NULL,
    guard_condition TEXT DEFAULT NULL,
    action TEXT DEFAULT NULL,
    priority INTEGER DEFAULT 0,
    auto_trigger INTEGER DEFAULT 0,
    FOREIGN KEY (workflow_id) REFERENCES workflow_definitions(id),
    UNIQUE(workflow_id, from_state, event)
);

-- CI Pipeline transitions
INSERT OR IGNORE INTO workflow_transitions (workflow_id, from_state, to_state, event, auto_trigger) VALUES
    (1, 'checkout', 'build', 'code_fetched', 1),
    (1, 'build', 'test', 'build_success', 1),
    (1, 'build', 'failed', 'build_error', 1),
    (1, 'test', 'lint', 'tests_passed', 1),
    (1, 'test', 'failed', 'tests_failed', 1),
    (1, 'lint', 'security_check', 'lint_passed', 1),
    (1, 'lint', 'failed', 'lint_failed', 0),
    (1, 'security_check', 'publish', 'secure', 1),
    (1, 'security_check', 'failed', 'vulnerability_found', 1),
    (1, 'publish', 'success', 'published', 1);

-- Deployment transitions
INSERT OR IGNORE INTO workflow_transitions (workflow_id, from_state, to_state, event) VALUES
    (2, 'approval', 'staging', 'approved'),
    (2, 'approval', 'rollback', 'rejected'),
    (2, 'staging', 'testing', 'deploy_success'),
    (2, 'staging', 'rollback', 'deploy_failed'),
    (2, 'testing', 'canary', 'tests_passed'),
    (2, 'testing', 'rollback', 'tests_failed'),
    (2, 'canary', 'rollout', 'canary_healthy'),
    (2, 'canary', 'rollback', 'canary_failed'),
    (2, 'rollout', 'deployed', 'rollout_complete');

-- ============================================================================
-- 4. Workflow Instances — Running workflow executions
-- ============================================================================

CREATE TABLE IF NOT EXISTS workflow_instances (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    workflow_id INTEGER NOT NULL,
    current_state TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN (
        'active', 'completed', 'failed', 'cancelled', 'paused', 'timeout'
    )),
    triggered_by TEXT DEFAULT 'system',
    trigger_data TEXT DEFAULT '{}',
    context TEXT DEFAULT '{}',
    retries INTEGER DEFAULT 0,
    error_message TEXT DEFAULT NULL,
    parent_instance_id INTEGER DEFAULT NULL,
    started_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    completed_at TEXT DEFAULT NULL,
    FOREIGN KEY (workflow_id) REFERENCES workflow_definitions(id)
);

CREATE INDEX IF NOT EXISTS idx_wf_inst_workflow ON workflow_instances(workflow_id);
CREATE INDEX IF NOT EXISTS idx_wf_inst_status ON workflow_instances(status);
CREATE INDEX IF NOT EXISTS idx_wf_inst_state ON workflow_instances(current_state);

-- ============================================================================
-- 5. Workflow Step Log — Track every transition
-- ============================================================================

CREATE TABLE IF NOT EXISTS workflow_step_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    instance_id INTEGER NOT NULL,
    from_state TEXT NOT NULL,
    to_state TEXT NOT NULL,
    event TEXT NOT NULL,
    action_taken TEXT DEFAULT NULL,
    duration_ms INTEGER DEFAULT 0,
    error TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (instance_id) REFERENCES workflow_instances(id)
);

CREATE INDEX IF NOT EXISTS idx_wf_step_instance ON workflow_step_log(instance_id);

-- ============================================================================
-- 6. Active Workflows View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_active_workflows AS
SELECT
    wi.id AS instance_id,
    wd.name AS workflow,
    wd.category,
    wi.current_state,
    ws.display_name AS state_display,
    wi.status,
    wi.triggered_by,
    wi.retries,
    wi.started_at,
    ROUND((JULIANDAY('now') - JULIANDAY(wi.started_at)) * 24 * 60, 1) AS elapsed_minutes,
    wd.timeout_minutes,
    CASE
        WHEN (JULIANDAY('now') - JULIANDAY(wi.started_at)) * 24 * 60 > wd.timeout_minutes
        THEN '🔴 TIMEOUT'
        WHEN (JULIANDAY('now') - JULIANDAY(wi.started_at)) * 24 * 60 > wd.timeout_minutes * 0.8
        THEN '🟡 NEARING TIMEOUT'
        ELSE '🟢 ON TRACK'
    END AS time_status,
    (SELECT COUNT(*) FROM workflow_step_log wsl WHERE wsl.instance_id = wi.id) AS steps_taken,
    COALESCE(ws.is_final, 0) AS is_final_state,
    COALESCE(ws.is_error, 0) AS is_error_state
FROM workflow_instances wi
JOIN workflow_definitions wd ON wi.workflow_id = wd.id
LEFT JOIN workflow_states ws ON ws.workflow_id = wd.id AND ws.name = wi.current_state
WHERE wi.status = 'active'
ORDER BY wi.started_at;

-- ============================================================================
-- 7. Workflow Performance View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_workflow_performance AS
SELECT
    wd.name AS workflow,
    wd.category,
    COUNT(*) AS total_runs,
    COUNT(CASE WHEN wi.status = 'completed' THEN 1 END) AS completed,
    COUNT(CASE WHEN wi.status = 'failed' THEN 1 END) AS failed,
    COUNT(CASE WHEN wi.status = 'cancelled' THEN 1 END) AS cancelled,
    COUNT(CASE WHEN wi.status = 'active' THEN 1 END) AS active,
    ROUND(
        CAST(COUNT(CASE WHEN wi.status = 'completed' THEN 1 END) AS REAL) /
        NULLIF(COUNT(CASE WHEN wi.status IN ('completed', 'failed') THEN 1 END), 0) * 100,
        1
    ) AS success_rate,
    ROUND(AVG(
        CASE WHEN wi.completed_at IS NOT NULL
        THEN (JULIANDAY(wi.completed_at) - JULIANDAY(wi.started_at)) * 24 * 60
        END
    ), 1) AS avg_duration_min,
    ROUND(AVG(wi.retries), 1) AS avg_retries,
    CASE
        WHEN COUNT(CASE WHEN wi.status = 'completed' THEN 1 END) * 100 /
             NULLIF(COUNT(CASE WHEN wi.status IN ('completed','failed') THEN 1 END), 0) >= 95
        THEN '🟢 Excellent'
        WHEN COUNT(CASE WHEN wi.status = 'completed' THEN 1 END) * 100 /
             NULLIF(COUNT(CASE WHEN wi.status IN ('completed','failed') THEN 1 END), 0) >= 80
        THEN '🟡 Good'
        ELSE '🔴 Needs Improvement'
    END AS health
FROM workflow_instances wi
JOIN workflow_definitions wd ON wi.workflow_id = wd.id
GROUP BY wd.name
ORDER BY total_runs DESC;

-- ============================================================================
-- 8. Step Duration Analysis View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_step_duration_analysis AS
SELECT
    wd.name AS workflow,
    wsl.from_state,
    wsl.to_state,
    wsl.event,
    COUNT(*) AS occurrences,
    ROUND(AVG(wsl.duration_ms), 1) AS avg_ms,
    MIN(wsl.duration_ms) AS min_ms,
    MAX(wsl.duration_ms) AS max_ms,
    ROUND(AVG(wsl.duration_ms) / 1000.0, 2) AS avg_seconds,
    COUNT(CASE WHEN wsl.error IS NOT NULL THEN 1 END) AS error_count,
    CASE
        WHEN AVG(wsl.duration_ms) > 60000 THEN '🔴 Slow'
        WHEN AVG(wsl.duration_ms) > 10000 THEN '🟡 Moderate'
        ELSE '🟢 Fast'
    END AS speed_grade
FROM workflow_step_log wsl
JOIN workflow_instances wi ON wsl.instance_id = wi.id
JOIN workflow_definitions wd ON wi.workflow_id = wd.id
GROUP BY wd.name, wsl.from_state, wsl.to_state
ORDER BY avg_ms DESC;

-- ============================================================================
-- 9. Auto-complete Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_workflow_auto_complete
AFTER UPDATE ON workflow_instances
WHEN NEW.status = 'active'
AND EXISTS (
    SELECT 1 FROM workflow_states
    WHERE workflow_id = NEW.workflow_id
    AND name = NEW.current_state
    AND is_final = 1
)
BEGIN
    UPDATE workflow_instances
    SET status = 'completed',
        completed_at = DATETIME('now'),
        updated_at = DATETIME('now')
    WHERE id = NEW.id;
END;

-- ============================================================================
-- 10. Auto-fail on Error State Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_workflow_auto_fail
AFTER UPDATE ON workflow_instances
WHEN NEW.status = 'active'
AND EXISTS (
    SELECT 1 FROM workflow_states
    WHERE workflow_id = NEW.workflow_id
    AND name = NEW.current_state
    AND is_error = 1
)
BEGIN
    UPDATE workflow_instances
    SET status = 'failed',
        error_message = 'Entered error state: ' || NEW.current_state,
        completed_at = DATETIME('now'),
        updated_at = DATETIME('now')
    WHERE id = NEW.id;
END;

-- ============================================================================
-- 11. Workflow Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_workflow_dashboard AS
SELECT
    (SELECT COUNT(*) FROM workflow_definitions WHERE is_active = 1) AS active_definitions,
    (SELECT COUNT(*) FROM workflow_instances WHERE status = 'active') AS running_instances,
    (SELECT COUNT(*) FROM workflow_instances WHERE status = 'completed') AS completed_instances,
    (SELECT COUNT(*) FROM workflow_instances WHERE status = 'failed') AS failed_instances,
    (SELECT COUNT(*) FROM workflow_instances WHERE status = 'paused') AS paused_instances,
    (SELECT COUNT(*) FROM workflow_step_log) AS total_steps,
    (SELECT ROUND(AVG(duration_ms), 1) FROM workflow_step_log) AS avg_step_ms,
    (SELECT COUNT(DISTINCT workflow_id) FROM workflow_instances) AS workflows_used,

    -- Overall health
    CASE
        WHEN (SELECT COUNT(*) FROM workflow_instances WHERE status = 'failed' AND started_at > DATETIME('now', '-24 hours')) = 0
        THEN 'A — Healthy'
        WHEN (SELECT COUNT(*) FROM workflow_instances WHERE status = 'failed' AND started_at > DATETIME('now', '-24 hours')) < 3
        THEN 'B — Minor Issues'
        WHEN (SELECT COUNT(*) FROM workflow_instances WHERE status = 'failed' AND started_at > DATETIME('now', '-24 hours')) < 10
        THEN 'C — Degraded'
        ELSE 'D — Critical'
    END AS system_health;
