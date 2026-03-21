-- ============================================================================
-- AXAR SQL — Compliance & Governance Framework
-- From PRD.md: "Compliance tracking, policy enforcement, audit readiness"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Compliance Standard Registry
-- ============================================================================

CREATE TABLE IF NOT EXISTS compliance_standard (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    version TEXT NOT NULL DEFAULT '1.0',
    category TEXT NOT NULL CHECK (category IN (
        'security', 'privacy', 'quality', 'process', 'legal', 'industry'
    )),
    description TEXT DEFAULT '',
    authority TEXT DEFAULT '',
    url TEXT DEFAULT '',
    is_active INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

-- Seed compliance standards
INSERT OR IGNORE INTO compliance_standard (code, name, version, category, authority) VALUES
    ('SOC2', 'Service Organization Control 2', '2017', 'security', 'AICPA'),
    ('ISO27001', 'Information Security Management', '2022', 'security', 'ISO/IEC'),
    ('GDPR', 'General Data Protection Regulation', '2018', 'privacy', 'EU'),
    ('HIPAA', 'Health Insurance Portability Act', '1996', 'privacy', 'HHS'),
    ('PCI-DSS', 'Payment Card Industry Data Sec', '4.0', 'security', 'PCI SSC'),
    ('OWASP', 'Open Web Application Security', '2021', 'security', 'OWASP Foundation'),
    ('CIS', 'Center for Internet Security', '8.0', 'security', 'CIS'),
    ('NIST', 'NIST Cybersecurity Framework', '1.1', 'security', 'NIST'),
    ('CCPA', 'California Consumer Privacy Act', '2020', 'privacy', 'CA DOJ'),
    ('FERPA', 'Family Educational Rights Act', '1974', 'privacy', 'US DOE');

-- ============================================================================
-- 2. Control Catalog
-- ============================================================================

CREATE TABLE IF NOT EXISTS compliance_control (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    standard_id INTEGER NOT NULL,
    control_code TEXT NOT NULL,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    category TEXT NOT NULL CHECK (category IN (
        'access_control', 'data_protection', 'audit_logging',
        'encryption', 'incident_response', 'change_management',
        'backup_recovery', 'network_security', 'physical_security',
        'personnel_security', 'risk_management', 'vulnerability_management'
    )),
    severity TEXT NOT NULL DEFAULT 'medium' CHECK (severity IN (
        'critical', 'high', 'medium', 'low', 'informational'
    )),
    implementation TEXT DEFAULT 'manual' CHECK (implementation IN (
        'automated', 'manual', 'hybrid', 'not_applicable'
    )),
    evidence_required TEXT DEFAULT '',
    test_procedure TEXT DEFAULT '',
    remediation_guide TEXT DEFAULT '',
    is_active INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (standard_id) REFERENCES compliance_standard(id)
);

CREATE INDEX IF NOT EXISTS idx_control_standard ON compliance_control(standard_id);
CREATE INDEX IF NOT EXISTS idx_control_category ON compliance_control(category);

-- Seed controls for SOC2
INSERT OR IGNORE INTO compliance_control (standard_id, control_code, title, category, severity, implementation) VALUES
    (1, 'CC1.1', 'Security Commitment', 'risk_management', 'high', 'manual'),
    (1, 'CC1.2', 'Board Oversight', 'risk_management', 'high', 'manual'),
    (1, 'CC2.1', 'Information Communication', 'change_management', 'medium', 'hybrid'),
    (1, 'CC3.1', 'Risk Assessment Process', 'risk_management', 'critical', 'manual'),
    (1, 'CC4.1', 'Monitoring Controls', 'audit_logging', 'high', 'automated'),
    (1, 'CC5.1', 'Control Activity Design', 'access_control', 'high', 'automated'),
    (1, 'CC6.1', 'Logical Access Controls', 'access_control', 'critical', 'automated'),
    (1, 'CC6.2', 'Access Authentication', 'access_control', 'critical', 'automated'),
    (1, 'CC6.3', 'Access Authorization', 'access_control', 'critical', 'automated'),
    (1, 'CC7.1', 'System Operations Monitoring', 'audit_logging', 'high', 'automated'),
    (1, 'CC7.2', 'Security Event Detection', 'incident_response', 'critical', 'automated'),
    (1, 'CC8.1', 'Change Management Process', 'change_management', 'high', 'hybrid'),
    (1, 'CC9.1', 'Risk Mitigation', 'risk_management', 'high', 'manual');

-- ============================================================================
-- 3. Assessment Records
-- ============================================================================

CREATE TABLE IF NOT EXISTS compliance_assessment (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    control_id INTEGER NOT NULL,
    project_id INTEGER NOT NULL,
    assessor TEXT NOT NULL DEFAULT 'system',
    status TEXT NOT NULL DEFAULT 'not_assessed' CHECK (status IN (
        'not_assessed', 'compliant', 'partially_compliant',
        'non_compliant', 'not_applicable', 'remediation_planned'
    )),
    evidence TEXT DEFAULT '',
    findings TEXT DEFAULT '',
    risk_level TEXT DEFAULT 'medium' CHECK (risk_level IN (
        'critical', 'high', 'medium', 'low', 'none'
    )),
    remediation_plan TEXT DEFAULT '',
    remediation_deadline TEXT DEFAULT NULL,
    assessed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    next_review TEXT DEFAULT NULL,
    FOREIGN KEY (control_id) REFERENCES compliance_control(id),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_assessment_control ON compliance_assessment(control_id);
CREATE INDEX IF NOT EXISTS idx_assessment_project ON compliance_assessment(project_id);
CREATE INDEX IF NOT EXISTS idx_assessment_status ON compliance_assessment(status);

-- ============================================================================
-- 4. Evidence Repository
-- ============================================================================

CREATE TABLE IF NOT EXISTS compliance_evidence (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    assessment_id INTEGER NOT NULL,
    evidence_type TEXT NOT NULL CHECK (evidence_type IN (
        'screenshot', 'log_export', 'config_snapshot',
        'test_result', 'policy_document', 'training_record',
        'audit_report', 'scan_result', 'approval_record'
    )),
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    file_path TEXT DEFAULT '',
    file_hash TEXT DEFAULT '',
    collected_by TEXT DEFAULT 'system',
    collected_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT DEFAULT NULL,
    is_valid INTEGER DEFAULT 1,
    FOREIGN KEY (assessment_id) REFERENCES compliance_assessment(id)
);

-- ============================================================================
-- 5. Compliance Dashboard View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_compliance_dashboard AS
WITH status_counts AS (
    SELECT
        cs.code AS standard_code,
        cs.name AS standard_name,
        cs.category AS standard_category,
        ca.status,
        COUNT(*) AS count
    FROM compliance_control cc
    JOIN compliance_standard cs ON cc.standard_id = cs.id
    LEFT JOIN compliance_assessment ca ON cc.id = ca.control_id
    WHERE cs.is_active = 1 AND cc.is_active = 1
    GROUP BY cs.code, cs.name, cs.category, ca.status
),
standard_summary AS (
    SELECT
        standard_code,
        standard_name,
        standard_category,
        SUM(CASE WHEN status = 'compliant' THEN count ELSE 0 END) AS compliant,
        SUM(CASE WHEN status = 'partially_compliant' THEN count ELSE 0 END) AS partial,
        SUM(CASE WHEN status = 'non_compliant' THEN count ELSE 0 END) AS non_compliant,
        SUM(CASE WHEN status = 'not_assessed' OR status IS NULL THEN count ELSE 0 END) AS not_assessed,
        SUM(count) AS total_controls
    FROM status_counts
    GROUP BY standard_code, standard_name, standard_category
)
SELECT
    standard_code,
    standard_name,
    standard_category,
    compliant,
    partial,
    non_compliant,
    not_assessed,
    total_controls,
    CASE
        WHEN total_controls > 0
        THEN ROUND(CAST(compliant AS REAL) / total_controls * 100, 1)
        ELSE 0
    END AS compliance_pct,
    CASE
        WHEN total_controls > 0 AND CAST(compliant AS REAL) / total_controls >= 0.95 THEN '🟢 COMPLIANT'
        WHEN total_controls > 0 AND CAST(compliant AS REAL) / total_controls >= 0.80 THEN '🟡 MOSTLY'
        WHEN total_controls > 0 AND CAST(compliant AS REAL) / total_controls >= 0.50 THEN '🟠 PARTIAL'
        ELSE '🔴 NON-COMPLIANT'
    END AS compliance_status
FROM standard_summary
ORDER BY compliance_pct DESC;

-- ============================================================================
-- 6. Risk Heat Map View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_compliance_risk_heat AS
SELECT
    cc.control_code,
    cc.title,
    cc.category,
    cc.severity AS control_severity,
    ca.risk_level AS assessed_risk,
    ca.status,
    cs.code AS standard,
    CASE
        WHEN ca.status = 'non_compliant' AND cc.severity = 'critical' THEN 100
        WHEN ca.status = 'non_compliant' AND cc.severity = 'high' THEN 80
        WHEN ca.status = 'non_compliant' THEN 60
        WHEN ca.status = 'partially_compliant' AND cc.severity = 'critical' THEN 70
        WHEN ca.status = 'partially_compliant' AND cc.severity = 'high' THEN 50
        WHEN ca.status = 'partially_compliant' THEN 30
        WHEN ca.status = 'not_assessed' THEN 40
        ELSE 0
    END AS risk_score,
    CASE
        WHEN ca.remediation_deadline IS NOT NULL
             AND ca.remediation_deadline < DATE('now')
             AND ca.status IN ('non_compliant', 'partially_compliant')
        THEN '🔴 OVERDUE'
        WHEN ca.remediation_deadline IS NOT NULL
             AND ca.remediation_deadline < DATE('now', '+30 days')
        THEN '🟡 DUE SOON'
        ELSE '⚪ OK'
    END AS deadline_status
FROM compliance_control cc
JOIN compliance_standard cs ON cc.standard_id = cs.id
LEFT JOIN compliance_assessment ca ON cc.id = ca.control_id
WHERE cs.is_active = 1
ORDER BY risk_score DESC;

-- ============================================================================
-- 7. Gap Analysis View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_compliance_gaps AS
SELECT
    cs.code AS standard,
    cc.control_code,
    cc.title,
    cc.category,
    cc.severity,
    COALESCE(ca.status, 'not_assessed') AS current_status,
    ca.findings,
    ca.remediation_plan,
    ca.remediation_deadline,
    CASE
        WHEN ca.status IS NULL OR ca.status = 'not_assessed' THEN 'Assessment Required'
        WHEN ca.status = 'non_compliant' THEN 'Remediation Required'
        WHEN ca.status = 'partially_compliant' THEN 'Improvement Needed'
        ELSE 'No Action'
    END AS action_required,
    CASE
        WHEN cc.severity = 'critical' AND (ca.status IS NULL OR ca.status IN ('non_compliant', 'not_assessed'))
        THEN 1
        WHEN cc.severity = 'high' AND (ca.status IS NULL OR ca.status IN ('non_compliant', 'not_assessed'))
        THEN 2
        WHEN cc.severity = 'medium'
        THEN 3
        ELSE 4
    END AS priority_order
FROM compliance_control cc
JOIN compliance_standard cs ON cc.standard_id = cs.id
LEFT JOIN compliance_assessment ca ON cc.id = ca.control_id
WHERE cs.is_active = 1
  AND (ca.status IS NULL OR ca.status NOT IN ('compliant', 'not_applicable'))
ORDER BY priority_order, cc.severity;

-- ============================================================================
-- 8. Evidence Tracking View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_evidence_tracking AS
SELECT
    cs.code AS standard,
    cc.control_code,
    cc.title AS control_title,
    ce.evidence_type,
    ce.title AS evidence_title,
    ce.collected_by,
    ce.collected_at,
    ce.expires_at,
    ce.is_valid,
    CASE
        WHEN ce.id IS NULL THEN '🔴 MISSING'
        WHEN ce.expires_at IS NOT NULL AND ce.expires_at < DATE('now') THEN '🟡 EXPIRED'
        WHEN ce.is_valid = 0 THEN '🟠 INVALID'
        ELSE '🟢 VALID'
    END AS evidence_status,
    CASE
        WHEN ce.expires_at IS NOT NULL
        THEN CAST(JULIANDAY(ce.expires_at) - JULIANDAY('now') AS INTEGER)
        ELSE NULL
    END AS days_until_expiry
FROM compliance_control cc
JOIN compliance_standard cs ON cc.standard_id = cs.id
LEFT JOIN compliance_assessment ca ON cc.id = ca.control_id
LEFT JOIN compliance_evidence ce ON ca.id = ce.assessment_id
WHERE cs.is_active = 1
ORDER BY evidence_status, standard, cc.control_code;

-- ============================================================================
-- 9. Automated Compliance Triggers
-- ============================================================================

-- Auto-set next review date on assessment
CREATE TRIGGER IF NOT EXISTS trg_assessment_next_review
AFTER INSERT ON compliance_assessment
WHEN NEW.next_review IS NULL
BEGIN
    UPDATE compliance_assessment SET
        next_review = DATE(NEW.assessed_at, '+90 days')
    WHERE id = NEW.id;
END;

-- Log assessment changes to activity timeline
CREATE TRIGGER IF NOT EXISTS trg_assessment_activity
AFTER UPDATE ON compliance_assessment
WHEN OLD.status != NEW.status
BEGIN
    INSERT INTO activity_timeline (project_id, event_type, title, description, impact_score, tags)
    VALUES (
        NEW.project_id,
        'config_change',
        'Compliance Status Change: ' || (SELECT control_code FROM compliance_control WHERE id = NEW.control_id),
        'Status changed from ' || OLD.status || ' to ' || NEW.status,
        CASE NEW.status
            WHEN 'non_compliant' THEN 0.9
            WHEN 'partially_compliant' THEN 0.6
            WHEN 'compliant' THEN 0.3
            ELSE 0.5
        END,
        '["compliance", "governance"]'
    );
END;

-- Alert on non-compliance for critical controls
CREATE TRIGGER IF NOT EXISTS trg_critical_noncompliance
AFTER INSERT ON compliance_assessment
WHEN NEW.status = 'non_compliant'
AND (SELECT severity FROM compliance_control WHERE id = NEW.control_id) = 'critical'
BEGIN
    INSERT INTO activity_timeline (project_id, event_type, title, description, impact_score, tags)
    VALUES (
        NEW.project_id,
        'incident',
        'CRITICAL Non-Compliance: ' || (SELECT control_code FROM compliance_control WHERE id = NEW.control_id),
        'Critical control found non-compliant. Immediate remediation required. Findings: ' || COALESCE(NEW.findings, 'N/A'),
        1.0,
        '["compliance", "critical", "incident"]'
    );
END;

-- ============================================================================
-- 10. Compliance Report Summary
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_compliance_executive_summary AS
SELECT
    -- Overall metrics
    (SELECT COUNT(*) FROM compliance_standard WHERE is_active = 1) AS active_standards,
    (SELECT COUNT(*) FROM compliance_control WHERE is_active = 1) AS total_controls,
    (SELECT COUNT(*) FROM compliance_assessment WHERE status = 'compliant') AS compliant_controls,
    (SELECT COUNT(*) FROM compliance_assessment WHERE status = 'non_compliant') AS noncompliant_controls,
    (SELECT COUNT(*) FROM compliance_assessment WHERE status = 'partially_compliant') AS partial_controls,

    -- Compliance rate
    CASE
        WHEN (SELECT COUNT(*) FROM compliance_control WHERE is_active = 1) > 0
        THEN ROUND(
            CAST((SELECT COUNT(*) FROM compliance_assessment WHERE status = 'compliant') AS REAL) /
            (SELECT COUNT(*) FROM compliance_control WHERE is_active = 1) * 100, 1
        )
        ELSE 0
    END AS overall_compliance_pct,

    -- Risk metrics
    (SELECT COUNT(*) FROM compliance_assessment WHERE risk_level = 'critical') AS critical_risks,
    (SELECT COUNT(*) FROM compliance_assessment WHERE risk_level = 'high') AS high_risks,

    -- Evidence
    (SELECT COUNT(*) FROM compliance_evidence WHERE is_valid = 1) AS valid_evidence,
    (SELECT COUNT(*) FROM compliance_evidence WHERE expires_at < DATE('now')) AS expired_evidence,

    -- Overdue remediations
    (SELECT COUNT(*) FROM compliance_assessment
     WHERE remediation_deadline < DATE('now')
     AND status IN ('non_compliant', 'partially_compliant', 'remediation_planned')) AS overdue_remediations,

    -- Grade
    CASE
        WHEN (SELECT COUNT(*) FROM compliance_control WHERE is_active = 1) > 0 AND
             CAST((SELECT COUNT(*) FROM compliance_assessment WHERE status = 'compliant') AS REAL) /
             (SELECT COUNT(*) FROM compliance_control WHERE is_active = 1) >= 0.95
        THEN 'A - Excellent'
        WHEN CAST((SELECT COUNT(*) FROM compliance_assessment WHERE status = 'compliant') AS REAL) /
             MAX((SELECT COUNT(*) FROM compliance_control WHERE is_active = 1), 1) >= 0.80
        THEN 'B - Good'
        WHEN CAST((SELECT COUNT(*) FROM compliance_assessment WHERE status = 'compliant') AS REAL) /
             MAX((SELECT COUNT(*) FROM compliance_control WHERE is_active = 1), 1) >= 0.60
        THEN 'C - Fair'
        ELSE 'D - Needs Improvement'
    END AS compliance_grade;
