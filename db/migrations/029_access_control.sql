-- ============================================================================
-- AXAR SQL — Access Control & Security Policies
-- From PRD.md: "Granular access management for multi-tenant environments"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Security Policies
CREATE TABLE IF NOT EXISTS security_policies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    policy_type TEXT NOT NULL CHECK (policy_type IN (
        'rbac', 'abac', 'mandatory', 'discretionary', 'network', 'data_classification'
    )),
    enforcement TEXT NOT NULL DEFAULT 'strict' CHECK (enforcement IN ('strict','advisory','audit_only')),
    priority INTEGER DEFAULT 5 CHECK (priority BETWEEN 1 AND 10),
    is_enabled INTEGER DEFAULT 1,
    conditions TEXT DEFAULT '{}',
    created_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO security_policies (name, policy_type, enforcement, priority, description) VALUES
    ('admin_full_access', 'rbac', 'strict', 10, 'Administrators have unrestricted access to all resources'),
    ('viewer_readonly', 'rbac', 'strict', 5, 'Viewers can only read data, no write operations'),
    ('data_classification', 'data_classification', 'strict', 8, 'Enforce data sensitivity labels on all resources'),
    ('network_restrict', 'network', 'advisory', 3, 'Restrict access from untrusted networks'),
    ('audit_all_writes', 'mandatory', 'audit_only', 7, 'Log all write operations for compliance'),
    ('tenant_isolation', 'mandatory', 'strict', 9, 'Ensure strict tenant data isolation'),
    ('pii_protection', 'data_classification', 'strict', 9, 'Protect personally identifiable information'),
    ('ip_whitelist', 'network', 'strict', 6, 'Only allow access from whitelisted IP ranges');

-- 2. Access Control Lists
CREATE TABLE IF NOT EXISTS access_control_entries (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    policy_id INTEGER NOT NULL,
    subject_type TEXT NOT NULL CHECK (subject_type IN ('user','role','group','service','api_key')),
    subject_id TEXT NOT NULL,
    resource_type TEXT NOT NULL CHECK (resource_type IN (
        'table', 'view', 'function', 'api', 'file', 'config', 'secret', 'report'
    )),
    resource_id TEXT NOT NULL,
    permission TEXT NOT NULL CHECK (permission IN (
        'read', 'write', 'execute', 'delete', 'admin', 'export', 'share', 'audit'
    )),
    effect TEXT NOT NULL DEFAULT 'allow' CHECK (effect IN ('allow','deny')),
    conditions TEXT DEFAULT '{}',
    valid_from TEXT DEFAULT (DATETIME('now')),
    valid_until TEXT DEFAULT NULL,
    granted_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (policy_id) REFERENCES security_policies(id)
);

CREATE INDEX IF NOT EXISTS idx_ace_subject ON access_control_entries(subject_type, subject_id);
CREATE INDEX IF NOT EXISTS idx_ace_resource ON access_control_entries(resource_type, resource_id);
CREATE INDEX IF NOT EXISTS idx_ace_permission ON access_control_entries(permission);
CREATE INDEX IF NOT EXISTS idx_ace_effect ON access_control_entries(effect);

-- 3. Data Classification Labels
CREATE TABLE IF NOT EXISTS data_classifications (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    resource_type TEXT NOT NULL,
    resource_id TEXT NOT NULL,
    classification TEXT NOT NULL CHECK (classification IN (
        'public', 'internal', 'confidential', 'restricted', 'top_secret'
    )),
    sensitivity_score INTEGER DEFAULT 1 CHECK (sensitivity_score BETWEEN 1 AND 10),
    handling_instructions TEXT DEFAULT '',
    retention_days INTEGER DEFAULT 365,
    encryption_required INTEGER DEFAULT 0,
    pii_fields TEXT DEFAULT '[]',
    classified_by TEXT DEFAULT 'system',
    classified_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(resource_type, resource_id)
);

INSERT OR IGNORE INTO data_classifications (resource_type, resource_id, classification, sensitivity_score, encryption_required, handling_instructions) VALUES
    ('table', 'users', 'confidential', 7, 1, 'Contains PII. Encrypt at rest and in transit.'),
    ('table', 'sessions', 'restricted', 8, 1, 'Contains auth tokens. Auto-expire after 24h.'),
    ('table', 'audit_log', 'internal', 5, 0, 'Immutable audit trail. Do not delete.'),
    ('table', 'projects', 'internal', 3, 0, 'Project metadata. Team-visible.'),
    ('table', 'api_keys', 'top_secret', 10, 1, 'API secrets. Never log. Hash before storage.'),
    ('config', 'database_url', 'restricted', 9, 1, 'Database connection string. Vault-managed.'),
    ('config', 'app_settings', 'internal', 2, 0, 'Application configuration. Version controlled.'),
    ('report', 'user_analytics', 'confidential', 6, 0, 'Aggregated user data. No individual PII.');

-- 4. Access Audit Log
CREATE TABLE IF NOT EXISTS access_audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    subject_type TEXT NOT NULL,
    subject_id TEXT NOT NULL,
    action TEXT NOT NULL CHECK (action IN (
        'access_granted', 'access_denied', 'policy_violation',
        'escalation_attempt', 'suspicious_activity', 'data_export',
        'config_change', 'permission_change'
    )),
    resource_type TEXT DEFAULT '',
    resource_id TEXT DEFAULT '',
    permission_requested TEXT DEFAULT '',
    policy_evaluated TEXT DEFAULT '',
    decision TEXT NOT NULL CHECK (decision IN ('allow','deny','escalate','audit')),
    reason TEXT DEFAULT '',
    ip_address TEXT DEFAULT '',
    user_agent TEXT DEFAULT '',
    session_id TEXT DEFAULT '',
    risk_score INTEGER DEFAULT 0 CHECK (risk_score BETWEEN 0 AND 100),
    metadata TEXT DEFAULT '{}',
    occurred_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_aal_subject ON access_audit_log(subject_id);
CREATE INDEX IF NOT EXISTS idx_aal_action ON access_audit_log(action);
CREATE INDEX IF NOT EXISTS idx_aal_decision ON access_audit_log(decision);
CREATE INDEX IF NOT EXISTS idx_aal_time ON access_audit_log(occurred_at);
CREATE INDEX IF NOT EXISTS idx_aal_risk ON access_audit_log(risk_score);

-- 5. IP Whitelist
CREATE TABLE IF NOT EXISTS ip_whitelist (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    cidr TEXT NOT NULL,
    description TEXT DEFAULT '',
    environment TEXT DEFAULT 'all' CHECK (environment IN ('all','production','staging','dev')),
    is_active INTEGER DEFAULT 1,
    added_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT DEFAULT NULL
);

INSERT OR IGNORE INTO ip_whitelist (cidr, description, environment) VALUES
    ('10.0.0.0/8', 'Internal network', 'all'),
    ('172.16.0.0/12', 'Docker network', 'dev'),
    ('192.168.0.0/16', 'Local network', 'dev'),
    ('100.64.0.0/10', 'VPN range', 'production');

-- 6. Effective Permissions View
CREATE VIEW IF NOT EXISTS vw_effective_permissions AS
SELECT
    ace.subject_type,
    ace.subject_id,
    ace.resource_type,
    ace.resource_id,
    ace.permission,
    ace.effect,
    sp.name AS policy_name,
    sp.enforcement,
    sp.priority AS policy_priority,
    dc.classification AS data_classification,
    dc.sensitivity_score,
    CASE
        WHEN ace.effect = 'deny' THEN '🔴 DENIED'
        WHEN dc.classification IN ('top_secret', 'restricted') AND ace.permission IN ('write','delete','export')
        THEN '🟡 RESTRICTED'
        WHEN ace.valid_until IS NOT NULL AND ace.valid_until < DATETIME('now')
        THEN '⚫ EXPIRED'
        ELSE '🟢 ALLOWED'
    END AS effective_status,
    ace.valid_from,
    ace.valid_until
FROM access_control_entries ace
JOIN security_policies sp ON sp.id = ace.policy_id
LEFT JOIN data_classifications dc ON dc.resource_type = ace.resource_type
    AND dc.resource_id = ace.resource_id
WHERE sp.is_enabled = 1
ORDER BY sp.priority DESC, ace.effect DESC;

-- 7. Security Dashboard
CREATE VIEW IF NOT EXISTS vw_security_dashboard AS
SELECT
    (SELECT COUNT(*) FROM security_policies WHERE is_enabled = 1) AS active_policies,
    (SELECT COUNT(*) FROM access_control_entries
     WHERE valid_until IS NULL OR valid_until > DATETIME('now')) AS active_acls,
    (SELECT COUNT(*) FROM data_classifications
     WHERE classification IN ('restricted', 'top_secret')) AS high_sensitivity_resources,
    (SELECT COUNT(*) FROM access_audit_log
     WHERE decision = 'deny' AND occurred_at > DATETIME('now', '-24 hours')) AS denials_24h,
    (SELECT COUNT(*) FROM access_audit_log
     WHERE action = 'policy_violation' AND occurred_at > DATETIME('now', '-24 hours')) AS violations_24h,
    (SELECT COUNT(*) FROM access_audit_log
     WHERE risk_score >= 70 AND occurred_at > DATETIME('now', '-24 hours')) AS high_risk_24h,
    (SELECT COUNT(*) FROM ip_whitelist WHERE is_active = 1) AS whitelisted_ranges,
    CASE
        WHEN (SELECT COUNT(*) FROM access_audit_log
              WHERE action = 'policy_violation'
              AND occurred_at > DATETIME('now', '-1 hour')) > 0
        THEN '🔴 Active Violations'
        WHEN (SELECT COUNT(*) FROM access_audit_log
              WHERE risk_score >= 70
              AND occurred_at > DATETIME('now', '-6 hours')) > 3
        THEN '🟠 Elevated Risk'
        WHEN (SELECT COUNT(*) FROM access_audit_log
              WHERE decision = 'deny'
              AND occurred_at > DATETIME('now', '-1 hour')) > 10
        THEN '🟡 High Denial Rate'
        ELSE '🟢 Secure'
    END AS security_posture;

-- 8. Threat Analysis View
CREATE VIEW IF NOT EXISTS vw_threat_analysis AS
SELECT
    subject_id,
    subject_type,
    COUNT(*) AS total_events,
    COUNT(CASE WHEN decision = 'deny' THEN 1 END) AS denials,
    COUNT(CASE WHEN action = 'escalation_attempt' THEN 1 END) AS escalations,
    COUNT(CASE WHEN action = 'suspicious_activity' THEN 1 END) AS suspicious,
    MAX(risk_score) AS max_risk,
    ROUND(AVG(risk_score), 1) AS avg_risk,
    MIN(occurred_at) AS first_seen,
    MAX(occurred_at) AS last_seen,
    CASE
        WHEN COUNT(CASE WHEN action = 'escalation_attempt' THEN 1 END) > 3 THEN '🔴 Threat Actor'
        WHEN COUNT(CASE WHEN action = 'suspicious_activity' THEN 1 END) > 5 THEN '🟠 Suspicious'
        WHEN MAX(risk_score) >= 80 THEN '🟡 High Risk'
        WHEN COUNT(CASE WHEN decision = 'deny' THEN 1 END) > 10 THEN '🟡 Elevated'
        ELSE '🟢 Normal'
    END AS threat_level
FROM access_audit_log
WHERE occurred_at > DATETIME('now', '-7 days')
GROUP BY subject_id, subject_type
HAVING total_events > 0
ORDER BY max_risk DESC, denials DESC;

-- 9. Compliance Report View
CREATE VIEW IF NOT EXISTS vw_compliance_report AS
SELECT
    sp.name AS policy,
    sp.policy_type,
    sp.enforcement,
    COUNT(DISTINCT ace.id) AS acl_entries,
    COUNT(DISTINCT CASE WHEN ace.effect = 'deny' THEN ace.id END) AS deny_rules,
    CASE
        WHEN sp.enforcement = 'strict'
             AND (SELECT COUNT(*) FROM access_audit_log
                  WHERE policy_evaluated = sp.name AND decision = 'deny'
                  AND occurred_at > DATETIME('now', '-30 days')) = 0
        THEN '✅ Compliant'
        WHEN sp.enforcement = 'audit_only'
        THEN '📋 Audit Mode'
        WHEN sp.enforcement = 'advisory'
        THEN '💡 Advisory'
        ELSE '⚠️ Review Needed'
    END AS compliance_status
FROM security_policies sp
LEFT JOIN access_control_entries ace ON ace.policy_id = sp.id
WHERE sp.is_enabled = 1
GROUP BY sp.id
ORDER BY sp.priority DESC;
