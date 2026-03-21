-- ============================================================================
-- AXAR SQL — Security Audit and Access Control Framework
-- From PRD.md: "Security auditing, access control, encryption"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Security Audit Log
-- ============================================================================

CREATE TABLE IF NOT EXISTS security_audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_type TEXT NOT NULL CHECK (event_type IN (
        'access', 'auth', 'config_change', 'data_export',
        'schema_change', 'permission_change', 'secret_access',
        'backup_access', 'deletion', 'escalation', 'anomaly',
        'scan_start', 'scan_complete', 'plugin_load', 'error'
    )),
    severity TEXT NOT NULL DEFAULT 'info' CHECK (severity IN (
        'debug', 'info', 'warning', 'error', 'critical'
    )),
    actor TEXT NOT NULL DEFAULT 'system',
    resource TEXT DEFAULT '',
    action TEXT NOT NULL,
    details TEXT DEFAULT '{}',
    ip_address TEXT DEFAULT '',
    user_agent TEXT DEFAULT '',
    session_id TEXT DEFAULT '',
    success INTEGER NOT NULL DEFAULT 1,
    risk_score REAL DEFAULT 0.0, -- 0.0-10.0
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    metadata TEXT DEFAULT '{}'
);

CREATE INDEX IF NOT EXISTS idx_audit_type ON security_audit_log(event_type);
CREATE INDEX IF NOT EXISTS idx_audit_severity ON security_audit_log(severity);
CREATE INDEX IF NOT EXISTS idx_audit_actor ON security_audit_log(actor);
CREATE INDEX IF NOT EXISTS idx_audit_created ON security_audit_log(created_at);
CREATE INDEX IF NOT EXISTS idx_audit_risk ON security_audit_log(risk_score);

-- ============================================================================
-- 2. Access Control Lists (ACL)
-- ============================================================================

CREATE TABLE IF NOT EXISTS security_role (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    is_system INTEGER NOT NULL DEFAULT 0,
    can_read INTEGER NOT NULL DEFAULT 1,
    can_write INTEGER NOT NULL DEFAULT 0,
    can_delete INTEGER NOT NULL DEFAULT 0,
    can_admin INTEGER NOT NULL DEFAULT 0,
    can_export INTEGER NOT NULL DEFAULT 0,
    can_audit INTEGER NOT NULL DEFAULT 0,
    max_api_calls_per_hour INTEGER DEFAULT 1000,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Default roles
INSERT OR IGNORE INTO security_role (name, description, is_system, can_read, can_write, can_delete, can_admin, can_export, can_audit)
VALUES
    ('admin', 'Full system access', 1, 1, 1, 1, 1, 1, 1),
    ('developer', 'Read/write project access', 1, 1, 1, 0, 0, 1, 0),
    ('viewer', 'Read-only access', 1, 1, 0, 0, 0, 0, 0),
    ('auditor', 'Audit log access', 1, 1, 0, 0, 0, 1, 1),
    ('backup_operator', 'Backup management', 1, 1, 1, 0, 0, 1, 0),
    ('service_account', 'Automated service access', 1, 1, 1, 0, 0, 0, 0);

-- ============================================================================
-- 3. API Key Management
-- ============================================================================

CREATE TABLE IF NOT EXISTS api_key (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key_hash TEXT NOT NULL UNIQUE, -- SHA-256 hash, never store plaintext
    key_prefix TEXT NOT NULL, -- First 8 chars for identification
    name TEXT NOT NULL,
    role_id INTEGER NOT NULL,
    scopes TEXT DEFAULT '[]', -- JSON array of allowed scopes
    rate_limit INTEGER DEFAULT 100, -- requests per minute
    expires_at TEXT DEFAULT NULL,
    last_used_at TEXT DEFAULT NULL,
    use_count INTEGER DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    revoked_at TEXT DEFAULT NULL,
    FOREIGN KEY (role_id) REFERENCES security_role(id)
);

CREATE INDEX IF NOT EXISTS idx_api_key_hash ON api_key(key_hash);
CREATE INDEX IF NOT EXISTS idx_api_key_prefix ON api_key(key_prefix);
CREATE INDEX IF NOT EXISTS idx_api_key_active ON api_key(is_active);

-- ============================================================================
-- 4. Secret Store (Encrypted at rest)
-- ============================================================================

CREATE TABLE IF NOT EXISTS secret_store (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    encrypted_value TEXT NOT NULL, -- AES-256-GCM encrypted
    category TEXT DEFAULT 'general' CHECK (category IN (
        'api_key', 'token', 'password', 'certificate', 'ssh_key',
        'webhook', 'database', 'encryption', 'general'
    )),
    rotation_days INTEGER DEFAULT 90,
    last_rotated_at TEXT DEFAULT NULL,
    next_rotation_at TEXT DEFAULT NULL,
    access_count INTEGER DEFAULT 0,
    last_accessed_at TEXT DEFAULT NULL,
    created_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    metadata TEXT DEFAULT '{}'
);

CREATE INDEX IF NOT EXISTS idx_secret_category ON secret_store(category);
CREATE INDEX IF NOT EXISTS idx_secret_rotation ON secret_store(next_rotation_at);

-- ============================================================================
-- 5. Security Policies
-- ============================================================================

CREATE TABLE IF NOT EXISTS security_policy (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    policy_type TEXT NOT NULL CHECK (policy_type IN (
        'password', 'session', 'rate_limit', 'data_retention',
        'encryption', 'backup', 'access', 'scanning', 'export'
    )),
    rules TEXT NOT NULL DEFAULT '{}', -- JSON policy rules
    is_active INTEGER NOT NULL DEFAULT 1,
    enforcement TEXT NOT NULL DEFAULT 'enforce' CHECK (enforcement IN (
        'enforce', 'warn', 'audit', 'disabled'
    )),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Default security policies
INSERT OR IGNORE INTO security_policy (name, policy_type, rules) VALUES
    ('default_session', 'session', '{"max_duration_hours": 24, "idle_timeout_minutes": 60, "max_concurrent": 5}'),
    ('default_rate_limit', 'rate_limit', '{"requests_per_minute": 60, "burst": 100, "cooldown_seconds": 300}'),
    ('default_password', 'password', '{"min_length": 12, "require_uppercase": true, "require_digits": true, "require_special": true, "max_age_days": 90}'),
    ('default_data_retention', 'data_retention', '{"audit_logs_days": 365, "scan_results_days": 180, "temp_data_days": 7}'),
    ('default_encryption', 'encryption', '{"algorithm": "AES-256-GCM", "key_rotation_days": 90, "min_key_length": 256}'),
    ('default_backup', 'backup', '{"frequency_hours": 24, "retention_count": 30, "require_encryption": true, "verify_checksum": true}'),
    ('default_scanning', 'scanning', '{"secret_detection": true, "vulnerability_scan": true, "license_check": true, "max_file_size_mb": 100}'),
    ('default_export', 'export', '{"require_approval": false, "log_all_exports": true, "max_export_size_mb": 500, "allowed_formats": ["json", "csv", "markdown"]}');

-- ============================================================================
-- 6. Audit Triggers — Automated Security Logging
-- ============================================================================

-- Log all role changes
CREATE TRIGGER IF NOT EXISTS trg_audit_role_change
AFTER UPDATE ON security_role
BEGIN
    INSERT INTO security_audit_log (event_type, severity, actor, resource, action, details)
    VALUES (
        'permission_change',
        'warning',
        'system',
        'role:' || NEW.name,
        'role_updated',
        JSON_OBJECT(
            'role_id', NEW.id,
            'role_name', NEW.name,
            'can_read', NEW.can_read,
            'can_write', NEW.can_write,
            'can_delete', NEW.can_delete,
            'can_admin', NEW.can_admin
        )
    );
END;

-- Log API key creation
CREATE TRIGGER IF NOT EXISTS trg_audit_api_key_create
AFTER INSERT ON api_key
BEGIN
    INSERT INTO security_audit_log (event_type, severity, actor, resource, action, details)
    VALUES (
        'auth',
        'info',
        NEW.created_by,
        'api_key:' || NEW.key_prefix,
        'api_key_created',
        JSON_OBJECT('name', NEW.name, 'role_id', NEW.role_id)
    );
END;

-- Log API key revocation
CREATE TRIGGER IF NOT EXISTS trg_audit_api_key_revoke
AFTER UPDATE ON api_key
WHEN OLD.is_active = 1 AND NEW.is_active = 0
BEGIN
    INSERT INTO security_audit_log (event_type, severity, actor, resource, action, details, risk_score)
    VALUES (
        'auth',
        'warning',
        'system',
        'api_key:' || NEW.key_prefix,
        'api_key_revoked',
        JSON_OBJECT('name', NEW.name, 'use_count', NEW.use_count),
        3.0
    );
END;

-- Log secret access
CREATE TRIGGER IF NOT EXISTS trg_audit_secret_access
AFTER UPDATE ON secret_store
WHEN NEW.access_count > OLD.access_count
BEGIN
    INSERT INTO security_audit_log (event_type, severity, actor, resource, action, details)
    VALUES (
        'secret_access',
        'info',
        'system',
        'secret:' || NEW.name,
        'secret_accessed',
        JSON_OBJECT('category', NEW.category, 'access_count', NEW.access_count)
    );
END;

-- ============================================================================
-- 7. Security Analysis Views
-- ============================================================================

-- Recent security events
CREATE VIEW IF NOT EXISTS vw_recent_security_events AS
SELECT
    event_type,
    severity,
    actor,
    action,
    resource,
    risk_score,
    success,
    created_at,
    CASE severity
        WHEN 'critical' THEN '🔴'
        WHEN 'error' THEN '🟠'
        WHEN 'warning' THEN '🟡'
        WHEN 'info' THEN '🟢'
        ELSE '⚪'
    END AS severity_icon,
    CASE
        WHEN risk_score >= 8.0 THEN 'CRITICAL RISK'
        WHEN risk_score >= 6.0 THEN 'HIGH RISK'
        WHEN risk_score >= 4.0 THEN 'MEDIUM RISK'
        WHEN risk_score >= 2.0 THEN 'LOW RISK'
        ELSE 'MINIMAL'
    END AS risk_level
FROM security_audit_log
ORDER BY created_at DESC
LIMIT 100;

-- API key health
CREATE VIEW IF NOT EXISTS vw_api_key_health AS
SELECT
    ak.key_prefix,
    ak.name,
    sr.name AS role_name,
    ak.is_active,
    ak.use_count,
    ak.last_used_at,
    ak.expires_at,
    CASE
        WHEN ak.is_active = 0 THEN '🔴 REVOKED'
        WHEN ak.expires_at IS NOT NULL AND ak.expires_at < DATETIME('now') THEN '🟠 EXPIRED'
        WHEN ak.last_used_at IS NULL THEN '🟡 UNUSED'
        WHEN JULIANDAY('now') - JULIANDAY(ak.last_used_at) > 90 THEN '🟡 STALE'
        ELSE '🟢 ACTIVE'
    END AS key_status,
    ak.rate_limit,
    ak.scopes
FROM api_key ak
LEFT JOIN security_role sr ON ak.role_id = sr.id
ORDER BY ak.created_at DESC;

-- Secret rotation status
CREATE VIEW IF NOT EXISTS vw_secret_rotation_status AS
SELECT
    name,
    category,
    rotation_days,
    last_rotated_at,
    next_rotation_at,
    access_count,
    CASE
        WHEN next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now') THEN '🔴 OVERDUE'
        WHEN next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now', '+7 days') THEN '🟡 DUE SOON'
        WHEN last_rotated_at IS NULL THEN '🟠 NEVER ROTATED'
        ELSE '🟢 OK'
    END AS rotation_status,
    CASE
        WHEN last_rotated_at IS NOT NULL
        THEN CAST(JULIANDAY('now') - JULIANDAY(last_rotated_at) AS INTEGER)
        ELSE NULL
    END AS days_since_rotation
FROM secret_store
ORDER BY
    CASE
        WHEN next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now') THEN 0
        WHEN next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now', '+7 days') THEN 1
        ELSE 2
    END, name;

-- ============================================================================
-- 8. Security Scoring and Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_security_dashboard AS
SELECT
    -- Audit log metrics
    (SELECT COUNT(*) FROM security_audit_log WHERE created_at >= DATE('now', '-24 hours')) AS events_24h,
    (SELECT COUNT(*) FROM security_audit_log WHERE severity IN ('error', 'critical') AND created_at >= DATE('now', '-24 hours')) AS critical_events_24h,
    (SELECT COUNT(*) FROM security_audit_log WHERE success = 0 AND created_at >= DATE('now', '-24 hours')) AS failed_events_24h,
    (SELECT ROUND(AVG(risk_score), 1) FROM security_audit_log WHERE created_at >= DATE('now', '-24 hours')) AS avg_risk_24h,

    -- API key metrics
    (SELECT COUNT(*) FROM api_key WHERE is_active = 1) AS active_api_keys,
    (SELECT COUNT(*) FROM api_key WHERE is_active = 1 AND expires_at IS NOT NULL AND expires_at < DATETIME('now')) AS expired_api_keys,
    (SELECT COUNT(*) FROM api_key WHERE is_active = 1 AND last_used_at IS NULL) AS unused_api_keys,

    -- Secret metrics
    (SELECT COUNT(*) FROM secret_store) AS total_secrets,
    (SELECT COUNT(*) FROM secret_store WHERE next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now')) AS overdue_rotations,

    -- Role metrics
    (SELECT COUNT(*) FROM security_role) AS total_roles,
    (SELECT COUNT(*) FROM security_role WHERE can_admin = 1) AS admin_roles,

    -- Policy metrics
    (SELECT COUNT(*) FROM security_policy WHERE is_active = 1) AS active_policies,
    (SELECT COUNT(*) FROM security_policy WHERE enforcement = 'enforce') AS enforcing_policies,

    -- Overall score
    CASE
        WHEN (SELECT COUNT(*) FROM security_audit_log WHERE severity = 'critical' AND created_at >= DATE('now', '-24 hours')) > 0 THEN 'CRITICAL'
        WHEN (SELECT COUNT(*) FROM api_key WHERE is_active = 1 AND expires_at IS NOT NULL AND expires_at < DATETIME('now')) > 0 THEN 'WARNING'
        WHEN (SELECT COUNT(*) FROM secret_store WHERE next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now')) > 0 THEN 'WARNING'
        ELSE 'HEALTHY'
    END AS overall_status;

-- ============================================================================
-- 9. Threat Detection Rules
-- ============================================================================

CREATE TABLE IF NOT EXISTS threat_rule (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    description TEXT DEFAULT '',
    pattern_type TEXT NOT NULL CHECK (pattern_type IN (
        'frequency', 'sequence', 'anomaly', 'blacklist', 'whitelist', 'geo', 'time_based'
    )),
    pattern_config TEXT NOT NULL DEFAULT '{}', -- JSON configuration
    severity TEXT NOT NULL DEFAULT 'warning',
    response_action TEXT NOT NULL DEFAULT 'log' CHECK (response_action IN (
        'log', 'alert', 'block', 'rate_limit', 'quarantine', 'escalate'
    )),
    is_active INTEGER NOT NULL DEFAULT 1,
    trigger_count INTEGER DEFAULT 0,
    last_triggered_at TEXT DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Default threat detection rules
INSERT OR IGNORE INTO threat_rule (name, description, pattern_type, pattern_config, severity, response_action) VALUES
    ('brute_force', 'Detect brute force attempts', 'frequency', '{"event_type": "auth", "max_failures": 5, "window_minutes": 15}', 'critical', 'block'),
    ('data_exfiltration', 'Large data exports', 'frequency', '{"event_type": "data_export", "max_size_mb": 100, "window_hours": 1}', 'critical', 'escalate'),
    ('privilege_escalation', 'Unauthorized privilege changes', 'sequence', '{"events": ["auth", "permission_change"], "window_minutes": 5}', 'critical', 'block'),
    ('off_hours_access', 'Access outside business hours', 'time_based', '{"start_hour": 22, "end_hour": 6, "days": [0, 6]}', 'warning', 'alert'),
    ('rapid_config_changes', 'Too many config changes', 'frequency', '{"event_type": "config_change", "max_count": 10, "window_minutes": 5}', 'warning', 'rate_limit'),
    ('secret_bulk_access', 'Multiple secret accesses', 'frequency', '{"event_type": "secret_access", "max_count": 5, "window_minutes": 1}', 'critical', 'alert'),
    ('unused_key_access', 'Access from unused API key', 'anomaly', '{"inactive_days": 90}', 'error', 'alert'),
    ('scan_anomaly', 'Unusual scan patterns', 'anomaly', '{"max_scans_per_hour": 20}', 'warning', 'rate_limit');

-- ============================================================================
-- 10. Compliance Reporting
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_compliance_report AS
SELECT
    'Audit Logging' AS control_name,
    'SEC-001' AS control_id,
    CASE WHEN (SELECT COUNT(*) FROM security_audit_log) > 0
        THEN '✅ COMPLIANT' ELSE '❌ NON-COMPLIANT' END AS status,
    'All security events are logged' AS description

UNION ALL SELECT
    'Secret Rotation', 'SEC-002',
    CASE WHEN (SELECT COUNT(*) FROM secret_store WHERE next_rotation_at IS NOT NULL AND next_rotation_at < DATETIME('now')) = 0
        THEN '✅ COMPLIANT' ELSE '⚠️ ACTION NEEDED' END,
    'All secrets are rotated on schedule'

UNION ALL SELECT
    'Access Control', 'SEC-003',
    CASE WHEN (SELECT COUNT(*) FROM security_role WHERE is_system = 1) >= 3
        THEN '✅ COMPLIANT' ELSE '⚠️ NEEDS REVIEW' END,
    'Role-based access control is configured'

UNION ALL SELECT
    'API Key Management', 'SEC-004',
    CASE WHEN (SELECT COUNT(*) FROM api_key WHERE is_active = 1 AND expires_at IS NOT NULL AND expires_at < DATETIME('now')) = 0
        THEN '✅ COMPLIANT' ELSE '⚠️ EXPIRED KEYS' END,
    'No expired API keys in use'

UNION ALL SELECT
    'Security Policies', 'SEC-005',
    CASE WHEN (SELECT COUNT(*) FROM security_policy WHERE is_active = 1) >= 5
        THEN '✅ COMPLIANT' ELSE '⚠️ NEEDS POLICIES' END,
    'Security policies are defined and active'

UNION ALL SELECT
    'Threat Detection', 'SEC-006',
    CASE WHEN (SELECT COUNT(*) FROM threat_rule WHERE is_active = 1) >= 5
        THEN '✅ COMPLIANT' ELSE '⚠️ NEEDS RULES' END,
    'Threat detection rules are active'

UNION ALL SELECT
    'Encryption', 'SEC-007',
    CASE WHEN EXISTS (SELECT 1 FROM security_policy WHERE policy_type = 'encryption' AND is_active = 1)
        THEN '✅ COMPLIANT' ELSE '❌ NON-COMPLIANT' END,
    'Encryption policy is active and enforced'

UNION ALL SELECT
    'Backup Security', 'SEC-008',
    CASE WHEN EXISTS (SELECT 1 FROM security_policy WHERE policy_type = 'backup' AND is_active = 1)
        THEN '✅ COMPLIANT' ELSE '⚠️ NEEDS REVIEW' END,
    'Backup security policy is configured';
