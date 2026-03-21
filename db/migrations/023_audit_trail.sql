-- ============================================================================
-- AXAR SQL — Audit Trail & Security Logging Framework
-- From PRD.md: "Comprehensive security audit trail for compliance"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Audit Event Types
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_event_types (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL CHECK (category IN (
        'authentication', 'authorization', 'data_access', 'data_mutation',
        'configuration', 'system', 'security', 'compliance', 'api',
        'user_action', 'admin_action', 'integration'
    )),
    event_code TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL,
    severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN (
        'debug', 'info', 'warning', 'error', 'critical', 'emergency'
    )),
    retention_days INTEGER DEFAULT 365,
    alertable INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Seed common event types
INSERT OR IGNORE INTO audit_event_types (category, event_code, description, severity, alertable) VALUES
    ('authentication', 'AUTH_LOGIN', 'User login attempt', 'info', 0),
    ('authentication', 'AUTH_LOGOUT', 'User logout', 'info', 0),
    ('authentication', 'AUTH_FAILED', 'Failed login attempt', 'warning', 1),
    ('authentication', 'AUTH_LOCKED', 'Account locked due to failed attempts', 'error', 1),
    ('authentication', 'AUTH_MFA', 'Multi-factor authentication event', 'info', 0),
    ('authentication', 'AUTH_TOKEN_ISSUED', 'API token issued', 'info', 0),
    ('authentication', 'AUTH_TOKEN_REVOKED', 'API token revoked', 'warning', 1),
    ('authorization', 'AUTHZ_GRANTED', 'Access granted', 'debug', 0),
    ('authorization', 'AUTHZ_DENIED', 'Access denied', 'warning', 1),
    ('authorization', 'AUTHZ_ELEVATED', 'Privilege escalation', 'critical', 1),
    ('authorization', 'AUTHZ_ROLE_CHANGED', 'User role modified', 'warning', 1),
    ('data_access', 'DATA_READ', 'Data read operation', 'debug', 0),
    ('data_access', 'DATA_EXPORT', 'Data exported', 'warning', 1),
    ('data_access', 'DATA_BULK_READ', 'Bulk data access', 'warning', 1),
    ('data_mutation', 'DATA_CREATE', 'Record created', 'info', 0),
    ('data_mutation', 'DATA_UPDATE', 'Record updated', 'info', 0),
    ('data_mutation', 'DATA_DELETE', 'Record deleted', 'warning', 1),
    ('data_mutation', 'DATA_BULK_DELETE', 'Bulk delete operation', 'critical', 1),
    ('configuration', 'CONFIG_CHANGED', 'Configuration modified', 'warning', 1),
    ('configuration', 'CONFIG_RESET', 'Configuration reset to defaults', 'error', 1),
    ('system', 'SYS_STARTUP', 'System started', 'info', 0),
    ('system', 'SYS_SHUTDOWN', 'System shutdown initiated', 'warning', 0),
    ('system', 'SYS_ERROR', 'System error occurred', 'error', 1),
    ('system', 'SYS_BACKUP', 'System backup completed', 'info', 0),
    ('security', 'SEC_BREACH_ATTEMPT', 'Security breach attempt detected', 'emergency', 1),
    ('security', 'SEC_VULN_DETECTED', 'Vulnerability detected', 'critical', 1),
    ('security', 'SEC_SCAN_COMPLETE', 'Security scan completed', 'info', 0),
    ('security', 'SEC_CERT_EXPIRY', 'Certificate approaching expiry', 'warning', 1),
    ('api', 'API_RATE_LIMITED', 'API rate limit exceeded', 'warning', 1),
    ('api', 'API_KEY_CREATED', 'New API key created', 'info', 1),
    ('api', 'API_DEPRECATED', 'Deprecated API endpoint used', 'warning', 0);

-- ============================================================================
-- 2. Audit Log — Core audit trail table
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_code TEXT NOT NULL,
    actor_id TEXT DEFAULT 'system',
    actor_type TEXT DEFAULT 'system' CHECK (actor_type IN (
        'user', 'admin', 'system', 'service', 'api_key', 'automation'
    )),
    actor_ip TEXT DEFAULT '',
    resource_type TEXT DEFAULT '',
    resource_id TEXT DEFAULT '',
    action TEXT NOT NULL,
    outcome TEXT DEFAULT 'success' CHECK (outcome IN (
        'success', 'failure', 'partial', 'denied', 'error'
    )),
    details TEXT DEFAULT '{}',
    context TEXT DEFAULT '{}',
    session_id TEXT DEFAULT '',
    correlation_id TEXT DEFAULT '',
    duration_ms INTEGER DEFAULT 0,
    geo_country TEXT DEFAULT '',
    geo_region TEXT DEFAULT '',
    user_agent TEXT DEFAULT '',
    risk_score REAL DEFAULT 0.0 CHECK (risk_score >= 0 AND risk_score <= 1.0),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_audit_log_event ON audit_log(event_code);
CREATE INDEX IF NOT EXISTS idx_audit_log_actor ON audit_log(actor_id, actor_type);
CREATE INDEX IF NOT EXISTS idx_audit_log_resource ON audit_log(resource_type, resource_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_time ON audit_log(created_at);
CREATE INDEX IF NOT EXISTS idx_audit_log_outcome ON audit_log(outcome);
CREATE INDEX IF NOT EXISTS idx_audit_log_risk ON audit_log(risk_score);
CREATE INDEX IF NOT EXISTS idx_audit_log_session ON audit_log(session_id);

-- ============================================================================
-- 3. Retention Policy
-- ============================================================================

CREATE TABLE IF NOT EXISTS audit_retention_policy (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL,
    min_severity TEXT NOT NULL DEFAULT 'info',
    retention_days INTEGER NOT NULL DEFAULT 365,
    archive_after_days INTEGER DEFAULT 90,
    compress_after_days INTEGER DEFAULT 30,
    active INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(category, min_severity)
);

INSERT OR IGNORE INTO audit_retention_policy (category, min_severity, retention_days, archive_after_days) VALUES
    ('authentication', 'info', 365, 90),
    ('authorization', 'warning', 730, 180),
    ('data_access', 'debug', 180, 60),
    ('data_mutation', 'info', 730, 180),
    ('security', 'info', 1825, 365),
    ('system', 'info', 365, 90),
    ('configuration', 'info', 730, 180),
    ('api', 'info', 365, 90);

-- ============================================================================
-- 4. Security Timeline View — Recent security events
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_security_timeline AS
SELECT
    al.id,
    al.event_code,
    aet.description AS event_description,
    aet.category,
    aet.severity,
    al.actor_id,
    al.actor_type,
    al.actor_ip,
    al.action,
    al.outcome,
    al.resource_type || ':' || al.resource_id AS resource,
    al.risk_score,
    al.duration_ms,
    al.created_at,
    CASE
        WHEN aet.severity = 'emergency' THEN '🚨'
        WHEN aet.severity = 'critical' THEN '🔴'
        WHEN aet.severity = 'error' THEN '🟠'
        WHEN aet.severity = 'warning' THEN '🟡'
        WHEN aet.severity = 'info' THEN '🟢'
        ELSE '⚪'
    END AS severity_icon,
    CASE
        WHEN al.risk_score >= 0.8 THEN '🔴 HIGH RISK'
        WHEN al.risk_score >= 0.5 THEN '🟡 ELEVATED'
        WHEN al.risk_score >= 0.2 THEN '🟢 NORMAL'
        ELSE '⚪ LOW'
    END AS risk_level
FROM audit_log al
JOIN audit_event_types aet ON al.event_code = aet.event_code
ORDER BY al.created_at DESC;

-- ============================================================================
-- 5. Failed Authentication View — Detect brute force
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_failed_auth_monitor AS
SELECT
    actor_id,
    actor_ip,
    COUNT(*) AS failed_attempts,
    MIN(created_at) AS first_attempt,
    MAX(created_at) AS last_attempt,
    ROUND(
        JULIANDAY(MAX(created_at)) - JULIANDAY(MIN(created_at)),
        4
    ) * 24 * 60 AS span_minutes,
    CASE
        WHEN COUNT(*) >= 10 THEN '🔴 BRUTE FORCE DETECTED'
        WHEN COUNT(*) >= 5 THEN '🟠 SUSPICIOUS'
        WHEN COUNT(*) >= 3 THEN '🟡 ATTENTION'
        ELSE '🟢 NORMAL'
    END AS threat_level,
    CASE
        WHEN COUNT(*) >= 10 THEN 'Lock account and investigate'
        WHEN COUNT(*) >= 5 THEN 'Enable additional MFA verification'
        WHEN COUNT(*) >= 3 THEN 'Monitor closely'
        ELSE 'No action required'
    END AS recommended_action
FROM audit_log
WHERE event_code = 'AUTH_FAILED'
AND created_at > DATETIME('now', '-24 hours')
GROUP BY actor_id, actor_ip
HAVING COUNT(*) >= 3
ORDER BY failed_attempts DESC;

-- ============================================================================
-- 6. Actor Activity Profile View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_actor_activity_profile AS
SELECT
    al.actor_id,
    al.actor_type,
    COUNT(*) AS total_actions,
    COUNT(DISTINCT al.event_code) AS unique_events,
    COUNT(DISTINCT al.resource_type) AS resource_types,
    COUNT(CASE WHEN al.outcome = 'success' THEN 1 END) AS successes,
    COUNT(CASE WHEN al.outcome = 'failure' THEN 1 END) AS failures,
    COUNT(CASE WHEN al.outcome = 'denied' THEN 1 END) AS denials,
    ROUND(
        CAST(COUNT(CASE WHEN al.outcome = 'denied' THEN 1 END) AS REAL) /
        NULLIF(COUNT(*), 0) * 100, 1
    ) AS denial_rate,
    ROUND(AVG(al.risk_score), 3) AS avg_risk,
    MAX(al.risk_score) AS max_risk,
    ROUND(AVG(al.duration_ms), 1) AS avg_duration_ms,
    MIN(al.created_at) AS first_seen,
    MAX(al.created_at) AS last_seen,
    CASE
        WHEN ROUND(AVG(al.risk_score), 3) > 0.7 THEN '🔴 HIGH RISK ACTOR'
        WHEN COUNT(CASE WHEN al.outcome = 'denied' THEN 1 END) > 10 THEN '🟠 FREQUENT DENIALS'
        WHEN COUNT(*) > 1000 THEN '🟡 HIGH VOLUME'
        ELSE '🟢 NORMAL'
    END AS actor_risk_profile
FROM audit_log al
GROUP BY al.actor_id, al.actor_type
ORDER BY total_actions DESC;

-- ============================================================================
-- 7. Data Access Heatmap View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_data_access_heatmap AS
SELECT
    resource_type,
    resource_id,
    COUNT(*) AS access_count,
    COUNT(DISTINCT actor_id) AS unique_actors,
    COUNT(CASE WHEN event_code LIKE 'DATA_READ%' OR event_code = 'DATA_EXPORT' THEN 1 END) AS reads,
    COUNT(CASE WHEN event_code LIKE 'DATA_%' AND event_code NOT LIKE 'DATA_READ%' AND event_code != 'DATA_EXPORT' THEN 1 END) AS writes,
    ROUND(
        CAST(COUNT(CASE WHEN event_code LIKE 'DATA_READ%' THEN 1 END) AS REAL) /
        NULLIF(COUNT(*), 0) * 100, 1
    ) AS read_pct,
    CASE
        WHEN COUNT(*) > 100 THEN '🔥'
        WHEN COUNT(*) > 50 THEN '🌡️'
        WHEN COUNT(*) > 10 THEN '❄️'
        ELSE '🧊'
    END AS access_temp,
    MAX(created_at) AS last_accessed,
    CASE
        WHEN COUNT(DISTINCT actor_id) > 10 AND COUNT(*) > 50 THEN '⚠️ Widely accessed'
        WHEN COUNT(CASE WHEN event_code = 'DATA_EXPORT' THEN 1 END) > 5 THEN '⚠️ Frequently exported'
        ELSE '✅ Normal'
    END AS access_pattern
FROM audit_log
WHERE event_code LIKE 'DATA_%'
GROUP BY resource_type, resource_id
HAVING access_count > 1
ORDER BY access_count DESC;

-- ============================================================================
-- 8. Auto-alert Trigger — Severity escalation
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_audit_severity_alert
AFTER INSERT ON audit_log
WHEN (SELECT severity FROM audit_event_types WHERE event_code = NEW.event_code) IN ('critical', 'emergency')
BEGIN
    INSERT INTO activity_timeline (project_id, event_type, title, description, impact_score, tags)
    VALUES (
        1,
        'security',
        '🚨 ' || (SELECT description FROM audit_event_types WHERE event_code = NEW.event_code),
        'Actor: ' || NEW.actor_id || ' (' || NEW.actor_type || ') | ' ||
        'IP: ' || COALESCE(NEW.actor_ip, 'unknown') || ' | ' ||
        'Action: ' || NEW.action || ' | ' ||
        'Outcome: ' || NEW.outcome || ' | ' ||
        'Risk: ' || CAST(NEW.risk_score AS TEXT),
        NEW.risk_score,
        '["security", "audit", "alert"]'
    );
END;

-- ============================================================================
-- 9. Risk Score Auto-calculation Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_audit_risk_auto
BEFORE INSERT ON audit_log
WHEN NEW.risk_score = 0
BEGIN
    UPDATE audit_log SET risk_score = (
        SELECT CASE
            WHEN NEW.outcome = 'denied' AND NEW.event_code LIKE 'AUTHZ_%' THEN 0.6
            WHEN NEW.outcome = 'failure' AND NEW.event_code LIKE 'AUTH_%' THEN 0.4
            WHEN NEW.event_code LIKE 'SEC_%' THEN 0.7
            WHEN NEW.event_code = 'DATA_BULK_DELETE' THEN 0.9
            WHEN NEW.event_code = 'DATA_EXPORT' THEN 0.5
            WHEN NEW.event_code = 'CONFIG_RESET' THEN 0.6
            WHEN NEW.event_code = 'AUTHZ_ELEVATED' THEN 0.8
            ELSE 0.1
        END
    ) WHERE id = NEW.id;
END;

-- ============================================================================
-- 10. Audit Dashboard View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_audit_dashboard AS
SELECT
    (SELECT COUNT(*) FROM audit_log) AS total_events,
    (SELECT COUNT(*) FROM audit_log WHERE created_at > DATETIME('now', '-24 hours')) AS events_24h,
    (SELECT COUNT(*) FROM audit_log WHERE created_at > DATETIME('now', '-1 hour')) AS events_1h,
    (SELECT COUNT(*) FROM audit_log WHERE outcome = 'denied') AS total_denials,
    (SELECT COUNT(*) FROM audit_log WHERE outcome = 'failure') AS total_failures,
    (SELECT COUNT(DISTINCT actor_id) FROM audit_log) AS unique_actors,
    (SELECT ROUND(AVG(risk_score), 3) FROM audit_log) AS avg_risk_score,
    (SELECT COUNT(*) FROM audit_log WHERE risk_score > 0.7) AS high_risk_events,
    (SELECT COUNT(*) FROM audit_event_types WHERE alertable = 1) AS alertable_event_types,
    (SELECT COUNT(*) FROM audit_retention_policy WHERE active = 1) AS active_policies,

    -- Latest critical
    (SELECT event_code || ' by ' || actor_id || ' at ' || created_at
     FROM audit_log
     WHERE event_code IN (SELECT event_code FROM audit_event_types WHERE severity IN ('critical','emergency'))
     ORDER BY created_at DESC LIMIT 1
    ) AS latest_critical,

    -- Overall grade
    CASE
        WHEN (SELECT COUNT(*) FROM audit_log WHERE risk_score > 0.7 AND created_at > DATETIME('now', '-24 hours')) = 0
             AND (SELECT COUNT(*) FROM vw_failed_auth_monitor WHERE failed_attempts >= 10) = 0
        THEN 'A — Secure'
        WHEN (SELECT COUNT(*) FROM audit_log WHERE risk_score > 0.7 AND created_at > DATETIME('now', '-24 hours')) < 5
        THEN 'B — Mostly Secure'
        WHEN (SELECT COUNT(*) FROM audit_log WHERE risk_score > 0.7 AND created_at > DATETIME('now', '-24 hours')) < 20
        THEN 'C — Needs Attention'
        ELSE 'D — At Risk'
    END AS security_grade;
