-- ============================================================================
-- AXAR Security Tables — v2.0
-- Secret detection, vulnerability tracking, CVE database
-- ============================================================================

-- ============================================================================
-- SECRET_PATTERN — Patterns for detecting secrets in projects
-- ============================================================================

CREATE TABLE IF NOT EXISTS secret_pattern (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    name            TEXT NOT NULL UNIQUE,
    pattern         TEXT NOT NULL,          -- Regex pattern
    pattern_type    TEXT NOT NULL CHECK (pattern_type IN ('regex', 'filename', 'content', 'env_var')),
    severity        TEXT NOT NULL DEFAULT 'high' CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    description     TEXT NOT NULL,
    false_positive_hint TEXT,
    remediation     TEXT,
    is_enabled      INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- Seed common secret detection patterns
INSERT OR IGNORE INTO secret_pattern (name, pattern, pattern_type, severity, description, remediation) VALUES
    ('aws_access_key',      'AKIA[0-9A-Z]{16}',                             'regex',    'critical', 'AWS Access Key ID',           'Rotate key immediately, use IAM roles'),
    ('aws_secret_key',      '(?i)aws(.{0,20})?(?-i)[''"][0-9a-zA-Z/+]{40}[''"]', 'regex', 'critical', 'AWS Secret Access Key',    'Rotate key, use environment variables'),
    ('github_token',        'gh[ps]_[0-9a-zA-Z]{36}',                       'regex',    'critical', 'GitHub Personal Access Token', 'Revoke token, use fine-grained PATs'),
    ('github_oauth',        'gho_[0-9a-zA-Z]{36}',                          'regex',    'high',     'GitHub OAuth Token',          'Revoke and regenerate'),
    ('slack_token',         'xox[baprs]-[0-9]{10,13}-[0-9a-zA-Z-]{24}',     'regex',    'high',     'Slack API Token',             'Revoke in Slack admin'),
    ('stripe_live_key',     'sk_live_[0-9a-zA-Z]{24,}',                     'regex',    'critical', 'Stripe Live Secret Key',      'Rotate key in Stripe dashboard'),
    ('stripe_test_key',     'sk_test_[0-9a-zA-Z]{24,}',                     'regex',    'low',      'Stripe Test Key',             'No action needed for test keys'),
    ('generic_api_key',     '(?i)(api[_-]?key|apikey|api_secret)[''"\s:=]+[0-9a-zA-Z]{20,}', 'regex', 'medium', 'Generic API Key pattern', 'Review and rotate if sensitive'),
    ('private_key_file',    '-----BEGIN (RSA |DSA |EC |OPENSSH )?PRIVATE KEY-----', 'content', 'critical', 'Private key in source', 'Remove from VCS, add to .gitignore'),
    ('jwt_token',           'eyJ[A-Za-z0-9-_=]+\.eyJ[A-Za-z0-9-_=]+\.[A-Za-z0-9-_.+/=]+', 'regex', 'medium', 'JWT Token', 'Check if token is expired or test'),
    ('password_in_code',    '(?i)(password|passwd|pwd)[''"\s:=]+[^\s]{8,}',   'regex',   'high',     'Hardcoded password',          'Use environment variables or vault'),
    ('connection_string',   '(?i)(mongodb|postgres|mysql|redis)://[^\s]+',    'regex',   'high',     'Database connection string',   'Use environment variables'),
    ('env_file',            '.env',                                           'filename', 'high',    'Environment variables file',   'Add to .gitignore'),
    ('env_local',           '.env.local',                                     'filename', 'high',    'Local env overrides',         'Add to .gitignore'),
    ('id_rsa',              'id_rsa',                                         'filename', 'critical', 'SSH private key',            'Never commit SSH keys'),
    ('id_ed25519',          'id_ed25519',                                     'filename', 'critical', 'SSH private key (ed25519)',   'Never commit SSH keys'),
    ('google_api_key',      'AIza[0-9A-Za-z\\-_]{35}',                      'regex',    'high',     'Google API Key',              'Restrict key in Google Cloud Console'),
    ('heroku_api_key',      '(?i)heroku(.{0,20})?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', 'regex', 'high', 'Heroku API Key', 'Regenerate via Heroku CLI'),
    ('twilio_api_key',      'SK[0-9a-fA-F]{32}',                            'regex',    'high',     'Twilio API Key',              'Rotate in Twilio console'),
    ('sendgrid_api_key',    'SG\.[0-9A-Za-z\\-_]{22}\.[0-9A-Za-z\\-_]{43}', 'regex',    'high',     'SendGrid API Key',            'Regenerate in SendGrid dashboard'),
    ('npm_token',           '(?i)//registry\.npmjs\.org/:_authToken=[^\s]+',  'regex',    'high',     'NPM auth token',              'npm token revoke'),
    ('pypi_api_token',      'pypi-[A-Za-z0-9-_]{100,}',                     'regex',    'high',     'PyPI API Token',              'Revoke in PyPI account settings'),
    ('docker_config',       '.dockerconfigjson',                              'filename', 'high',    'Docker registry credentials', 'Use credential helpers');

-- ============================================================================
-- SECRET_FINDING — Detected secrets in projects
-- ============================================================================

CREATE TABLE IF NOT EXISTS secret_finding (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    pattern_id      INTEGER NOT NULL REFERENCES secret_pattern(id),
    file_path       TEXT NOT NULL,
    line_number     INTEGER,
    match_preview   TEXT,                  -- Redacted preview: "AKIA****XXXX"
    severity        TEXT NOT NULL,
    is_false_positive INTEGER NOT NULL DEFAULT 0 CHECK (is_false_positive IN (0, 1)),
    is_resolved     INTEGER NOT NULL DEFAULT 0 CHECK (is_resolved IN (0, 1)),
    resolved_at     TEXT,
    resolution_type TEXT CHECK (resolution_type IS NULL OR resolution_type IN ('removed', 'rotated', 'gitignored', 'false_positive', 'encrypted')),
    notes           TEXT,
    first_detected  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    last_seen       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_sf_project ON secret_finding(project_id);
CREATE INDEX IF NOT EXISTS idx_sf_pattern ON secret_finding(pattern_id);
CREATE INDEX IF NOT EXISTS idx_sf_severity ON secret_finding(severity);
CREATE INDEX IF NOT EXISTS idx_sf_resolved ON secret_finding(is_resolved);
CREATE INDEX IF NOT EXISTS idx_sf_fp ON secret_finding(is_false_positive);

-- ============================================================================
-- VULNERABILITY_RECORD — Known CVEs in dependencies
-- ============================================================================

CREATE TABLE IF NOT EXISTS vulnerability_record (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    dependency_id   TEXT NOT NULL REFERENCES project_dependency(id) ON DELETE CASCADE,
    cve_id          TEXT,
    ghsa_id         TEXT,
    title           TEXT NOT NULL,
    description     TEXT,
    severity        TEXT NOT NULL CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    cvss_score      REAL CHECK (cvss_score IS NULL OR (cvss_score >= 0.0 AND cvss_score <= 10.0)),
    affected_versions TEXT,
    patched_version TEXT,
    advisory_url    TEXT,
    is_exploitable  INTEGER DEFAULT NULL CHECK (is_exploitable IS NULL OR is_exploitable IN (0, 1)),
    is_patched      INTEGER NOT NULL DEFAULT 0 CHECK (is_patched IN (0, 1)),
    patched_at      TEXT,
    discovered_at   TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_vr_dep ON vulnerability_record(dependency_id);
CREATE INDEX IF NOT EXISTS idx_vr_cve ON vulnerability_record(cve_id);
CREATE INDEX IF NOT EXISTS idx_vr_severity ON vulnerability_record(severity);
CREATE INDEX IF NOT EXISTS idx_vr_patched ON vulnerability_record(is_patched);

-- ============================================================================
-- SECURITY VIEWS
-- ============================================================================

-- Security dashboard overview
CREATE VIEW IF NOT EXISTS vw_security_dashboard AS
SELECT
    (SELECT COUNT(*) FROM secret_finding WHERE is_resolved = 0 AND is_false_positive = 0) AS active_secrets,
    (SELECT COUNT(*) FROM secret_finding WHERE severity = 'critical' AND is_resolved = 0) AS critical_secrets,
    (SELECT COUNT(*) FROM vulnerability_record WHERE is_patched = 0) AS unpatched_vulns,
    (SELECT COUNT(*) FROM vulnerability_record WHERE severity = 'critical' AND is_patched = 0) AS critical_vulns,
    (SELECT COUNT(DISTINCT project_id) FROM secret_finding WHERE is_resolved = 0) AS projects_with_secrets,
    (SELECT COUNT(DISTINCT pd.project_id) FROM project_dependency pd WHERE pd.has_vulnerability = 1) AS projects_with_vulns,
    (SELECT ROUND(AVG(security_score), 1) FROM project WHERE security_score IS NOT NULL) AS avg_security_score;

-- Per-project security posture
CREATE VIEW IF NOT EXISTS vw_project_security AS
SELECT
    p.id,
    p.name,
    p.primary_language,
    p.security_score,
    (SELECT COUNT(*) FROM secret_finding sf WHERE sf.project_id = p.id AND sf.is_resolved = 0 AND sf.is_false_positive = 0) AS active_secrets,
    (SELECT COUNT(*) FROM secret_finding sf WHERE sf.project_id = p.id AND sf.severity = 'critical' AND sf.is_resolved = 0) AS critical_secrets,
    (SELECT COUNT(*) FROM project_dependency pd JOIN vulnerability_record vr ON vr.dependency_id = pd.id WHERE pd.project_id = p.id AND vr.is_patched = 0) AS unpatched_vulns,
    p.has_env_file,
    CASE
        WHEN p.security_score >= 80 THEN 'secure'
        WHEN p.security_score >= 60 THEN 'attention_needed'
        WHEN p.security_score >= 40 THEN 'at_risk'
        ELSE 'critical_risk'
    END AS security_status
FROM project p
ORDER BY p.security_score ASC NULLS FIRST;

-- ============================================================================
-- SECURITY TRIGGERS
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_sf_updated_at
AFTER UPDATE ON secret_finding
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE secret_finding SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_sf_resolve_timestamp
AFTER UPDATE OF is_resolved ON secret_finding
FOR EACH ROW
WHEN OLD.is_resolved = 0 AND NEW.is_resolved = 1
BEGIN
    UPDATE secret_finding SET resolved_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_vr_updated_at
AFTER UPDATE ON vulnerability_record
FOR EACH ROW
WHEN OLD.updated_at = NEW.updated_at
BEGIN
    UPDATE vulnerability_record SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_vr_patch_timestamp
AFTER UPDATE OF is_patched ON vulnerability_record
FOR EACH ROW
WHEN OLD.is_patched = 0 AND NEW.is_patched = 1
BEGIN
    UPDATE vulnerability_record SET patched_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Audit secret detection
CREATE TRIGGER IF NOT EXISTS trg_sf_audit_detect
AFTER INSERT ON secret_finding
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('secret_finding', NEW.id, 'INSERT', json_object(
        'project_id', NEW.project_id, 'severity', NEW.severity,
        'file_path', NEW.file_path, 'match_preview', '***REDACTED***'
    ));
END;

-- Audit vulnerability detection
CREATE TRIGGER IF NOT EXISTS trg_vr_audit_detect
AFTER INSERT ON vulnerability_record
FOR EACH ROW
BEGIN
    INSERT INTO audit_log (table_name, record_id, operation, new_values)
    VALUES ('vulnerability_record', NEW.id, 'INSERT', json_object(
        'cve_id', NEW.cve_id, 'severity', NEW.severity,
        'title', NEW.title, 'patched_version', NEW.patched_version
    ));
END;

-- ============================================================================
-- End of Security Tables v2.0
-- ============================================================================
