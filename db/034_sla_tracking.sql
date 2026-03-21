-- ============================================================================
-- AXAR SQL — SLA Tracking & Service Level Management
-- From PRD.md: "Service level agreement monitoring and enforcement"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Service Level Agreements
CREATE TABLE IF NOT EXISTS sla_agreements (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    service_name TEXT NOT NULL,
    tier TEXT NOT NULL CHECK (tier IN (
        'platinum', 'gold', 'silver', 'bronze', 'basic'
    )),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN (
        'active', 'draft', 'expired', 'suspended', 'terminated'
    )),
    uptime_target REAL DEFAULT 99.9,
    response_time_ms INTEGER DEFAULT 1000,
    resolution_time_hours INTEGER DEFAULT 24,
    support_hours TEXT DEFAULT '24/7',
    max_downtime_minutes INTEGER DEFAULT 43,
    penalty_type TEXT DEFAULT 'credit' CHECK (penalty_type IN (
        'credit', 'rebate', 'escalation', 'notification', 'none'
    )),
    penalty_percentage REAL DEFAULT 10.0,
    review_period TEXT DEFAULT 'monthly',
    effective_from TEXT DEFAULT (DATE('now')),
    effective_until TEXT DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO sla_agreements (name, service_name, tier, uptime_target, response_time_ms, resolution_time_hours, max_downtime_minutes) VALUES
    ('API Platinum', 'api-gateway', 'platinum', 99.99, 200, 4, 4),
    ('API Gold', 'api-gateway', 'gold', 99.95, 500, 8, 22),
    ('API Silver', 'api-gateway', 'silver', 99.9, 1000, 24, 43),
    ('Scanner Gold', 'scanner-engine', 'gold', 99.95, 1000, 12, 22),
    ('Scanner Silver', 'scanner-engine', 'silver', 99.5, 2000, 48, 219),
    ('Telemetry Gold', 'telemetry-server', 'gold', 99.9, 500, 8, 43),
    ('Storage Platinum', 'storage-service', 'platinum', 99.999, 100, 2, 0),
    ('Auth Gold', 'auth-service', 'gold', 99.95, 300, 4, 22);

-- 2. SLA Metrics
CREATE TABLE IF NOT EXISTS sla_metrics (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    agreement_id INTEGER NOT NULL,
    period TEXT NOT NULL,
    uptime_actual REAL DEFAULT 100.0,
    downtime_minutes REAL DEFAULT 0,
    avg_response_ms REAL DEFAULT 0,
    p95_response_ms REAL DEFAULT 0,
    p99_response_ms REAL DEFAULT 0,
    total_requests INTEGER DEFAULT 0,
    failed_requests INTEGER DEFAULT 0,
    incidents INTEGER DEFAULT 0,
    critical_incidents INTEGER DEFAULT 0,
    error_rate REAL DEFAULT 0.0,
    measured_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (agreement_id) REFERENCES sla_agreements(id)
);

CREATE INDEX IF NOT EXISTS idx_sm_agreement ON sla_metrics(agreement_id);
CREATE INDEX IF NOT EXISTS idx_sm_period ON sla_metrics(period);

-- 3. SLA Violations
CREATE TABLE IF NOT EXISTS sla_violations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    agreement_id INTEGER NOT NULL,
    violation_type TEXT NOT NULL CHECK (violation_type IN (
        'uptime', 'response_time', 'resolution_time', 'error_rate',
        'availability', 'throughput', 'data_loss'
    )),
    severity TEXT DEFAULT 'warning' CHECK (severity IN (
        'critical', 'major', 'minor', 'warning'
    )),
    description TEXT DEFAULT '',
    actual_value REAL DEFAULT 0,
    target_value REAL DEFAULT 0,
    deviation_pct REAL DEFAULT 0,
    impact TEXT DEFAULT '',
    root_cause TEXT DEFAULT '',
    corrective_action TEXT DEFAULT '',
    penalty_applied INTEGER DEFAULT 0,
    penalty_amount REAL DEFAULT 0,
    status TEXT DEFAULT 'open' CHECK (status IN (
        'open', 'acknowledged', 'investigating', 'resolved', 'disputed'
    )),
    detected_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    resolved_at TEXT DEFAULT NULL,
    FOREIGN KEY (agreement_id) REFERENCES sla_agreements(id)
);

CREATE INDEX IF NOT EXISTS idx_sv_agreement ON sla_violations(agreement_id);
CREATE INDEX IF NOT EXISTS idx_sv_status ON sla_violations(status);
CREATE INDEX IF NOT EXISTS idx_sv_severity ON sla_violations(severity);

-- 4. SLA Escalations
CREATE TABLE IF NOT EXISTS sla_escalations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    violation_id INTEGER NOT NULL,
    level INTEGER DEFAULT 1 CHECK (level BETWEEN 1 AND 5),
    escalated_to TEXT NOT NULL,
    channel TEXT DEFAULT 'email' CHECK (channel IN (
        'email', 'slack', 'pager', 'sms', 'phone', 'ticket'
    )),
    message TEXT DEFAULT '',
    acknowledged INTEGER DEFAULT 0,
    acknowledged_by TEXT DEFAULT NULL,
    acknowledged_at TEXT DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (violation_id) REFERENCES sla_violations(id)
);

-- 5. SLA Dashboard View
CREATE VIEW IF NOT EXISTS vw_sla_dashboard AS
SELECT
    sa.name,
    sa.service_name,
    sa.tier,
    sa.uptime_target,
    COALESCE(sm.uptime_actual, 100.0) AS current_uptime,
    sa.response_time_ms AS target_response_ms,
    COALESCE(sm.avg_response_ms, 0) AS actual_response_ms,
    CASE
        WHEN COALESCE(sm.uptime_actual, 100) >= sa.uptime_target AND
             COALESCE(sm.avg_response_ms, 0) <= sa.response_time_ms
        THEN '🟢 Meeting SLA'
        WHEN COALESCE(sm.uptime_actual, 100) >= sa.uptime_target * 0.999
        THEN '🟡 At Risk'
        ELSE '🔴 Breaching SLA'
    END AS sla_status,
    (SELECT COUNT(*) FROM sla_violations sv WHERE sv.agreement_id = sa.id AND sv.status = 'open') AS open_violations,
    CASE sa.tier
        WHEN 'platinum' THEN '💎'
        WHEN 'gold' THEN '🥇'
        WHEN 'silver' THEN '🥈'
        WHEN 'bronze' THEN '🥉'
        ELSE '📋'
    END AS tier_icon,
    sa.penalty_type,
    sa.review_period,
    sa.status
FROM sla_agreements sa
LEFT JOIN sla_metrics sm ON sm.agreement_id = sa.id
    AND sm.period = (SELECT MAX(period) FROM sla_metrics WHERE agreement_id = sa.id)
WHERE sa.status = 'active'
ORDER BY
    CASE sa.tier WHEN 'platinum' THEN 0 WHEN 'gold' THEN 1 WHEN 'silver' THEN 2 ELSE 3 END;

-- 6. Violation Tracker View
CREATE VIEW IF NOT EXISTS vw_sla_violations_tracker AS
SELECT
    sa.name AS agreement,
    sa.service_name,
    sv.violation_type,
    sv.severity,
    CASE sv.severity
        WHEN 'critical' THEN '🔴' WHEN 'major' THEN '🟠'
        WHEN 'minor' THEN '🟡' ELSE '🔵'
    END AS severity_icon,
    sv.actual_value,
    sv.target_value,
    ROUND(sv.deviation_pct, 2) AS deviation_pct,
    sv.status,
    CASE sv.status
        WHEN 'open' THEN '⚠️' WHEN 'acknowledged' THEN '👁️'
        WHEN 'investigating' THEN '🔍' WHEN 'resolved' THEN '✅'
        WHEN 'disputed' THEN '⚖️'
    END AS status_icon,
    sv.penalty_applied,
    sv.penalty_amount,
    sv.detected_at,
    CASE
        WHEN sv.resolved_at IS NOT NULL
        THEN ROUND((JULIANDAY(sv.resolved_at) - JULIANDAY(sv.detected_at)) * 24, 1) || 'h'
        ELSE ROUND((JULIANDAY('now') - JULIANDAY(sv.detected_at)) * 24, 1) || 'h (open)'
    END AS duration,
    (SELECT COUNT(*) FROM sla_escalations se WHERE se.violation_id = sv.id) AS escalation_count
FROM sla_violations sv
JOIN sla_agreements sa ON sa.id = sv.agreement_id
ORDER BY
    CASE sv.severity WHEN 'critical' THEN 0 WHEN 'major' THEN 1 WHEN 'minor' THEN 2 ELSE 3 END,
    sv.detected_at DESC;

-- 7. Service Health View
CREATE VIEW IF NOT EXISTS vw_sla_service_health AS
SELECT
    sa.service_name,
    COUNT(DISTINCT sa.id) AS agreements,
    ROUND(AVG(COALESCE(sm.uptime_actual, 100)), 3) AS avg_uptime,
    ROUND(AVG(COALESCE(sm.avg_response_ms, 0)), 0) AS avg_response_ms,
    SUM(COALESCE(sm.total_requests, 0)) AS total_requests,
    SUM(COALESCE(sm.failed_requests, 0)) AS failed_requests,
    COUNT(DISTINCT CASE WHEN sv.status = 'open' THEN sv.id END) AS open_violations,
    CASE
        WHEN AVG(COALESCE(sm.uptime_actual, 100)) >= 99.99 THEN '🟢 Excellent'
        WHEN AVG(COALESCE(sm.uptime_actual, 100)) >= 99.9 THEN '🟢 Good'
        WHEN AVG(COALESCE(sm.uptime_actual, 100)) >= 99.5 THEN '🟡 Acceptable'
        WHEN AVG(COALESCE(sm.uptime_actual, 100)) >= 99.0 THEN '🟠 Degraded'
        ELSE '🔴 Critical'
    END AS health_status
FROM sla_agreements sa
LEFT JOIN sla_metrics sm ON sm.agreement_id = sa.id
    AND sm.period = (SELECT MAX(period) FROM sla_metrics WHERE agreement_id = sa.id)
LEFT JOIN sla_violations sv ON sv.agreement_id = sa.id
WHERE sa.status = 'active'
GROUP BY sa.service_name
ORDER BY avg_uptime;

-- 8. Penalty Summary View
CREATE VIEW IF NOT EXISTS vw_sla_penalty_summary AS
SELECT
    sa.name AS agreement,
    sa.service_name,
    sa.tier,
    sa.penalty_type,
    sa.penalty_percentage,
    COUNT(sv.id) AS total_violations,
    COUNT(CASE WHEN sv.penalty_applied = 1 THEN 1 END) AS penalties_applied,
    SUM(CASE WHEN sv.penalty_applied = 1 THEN sv.penalty_amount ELSE 0 END) AS total_penalty,
    CASE
        WHEN COUNT(CASE WHEN sv.penalty_applied=1 THEN 1 END) = 0 THEN '🟢 No Penalties'
        WHEN SUM(sv.penalty_amount) < 1000 THEN '🟡 Minor Penalties'
        ELSE '🔴 Significant Penalties'
    END AS penalty_status
FROM sla_agreements sa
LEFT JOIN sla_violations sv ON sv.agreement_id = sa.id
GROUP BY sa.id
ORDER BY total_penalty DESC;
