-- ============================================================================
-- AXAR SQL — Compliance & Regulatory Framework
-- From PRD.md: "Regulatory compliance tracking and enforcement"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Compliance Frameworks
CREATE TABLE IF NOT EXISTS compliance_frameworks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    full_name TEXT NOT NULL,
    version TEXT DEFAULT '1.0',
    description TEXT DEFAULT '',
    framework_type TEXT NOT NULL CHECK (framework_type IN (
        'security', 'privacy', 'industry', 'internal', 'audit', 'governance'
    )),
    is_mandatory INTEGER DEFAULT 1,
    effective_date TEXT DEFAULT (DATE('now')),
    review_date TEXT DEFAULT NULL,
    owner TEXT DEFAULT 'compliance',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO compliance_frameworks (name, full_name, framework_type, version, description) VALUES
    ('GDPR', 'General Data Protection Regulation', 'privacy', '2016', 'EU data protection and privacy regulation'),
    ('SOC2', 'Service Organization Control 2', 'security', 'Type II', 'Security, availability, and confidentiality controls'),
    ('ISO27001', 'ISO/IEC 27001', 'security', '2022', 'Information security management system standard'),
    ('HIPAA', 'Health Insurance Portability and Accountability Act', 'privacy', '1996', 'US healthcare data protection'),
    ('PCI-DSS', 'Payment Card Industry Data Security Standard', 'industry', 'v4.0', 'Payment card data security'),
    ('OWASP', 'Open Web Application Security Project', 'security', 'Top 10', 'Web application security guidelines'),
    ('INTERNAL', 'Internal Security Policy', 'internal', '3.0', 'Organization-specific security requirements'),
    ('NIST', 'NIST Cybersecurity Framework', 'governance', '2.0', 'Cybersecurity risk management framework');

-- 2. Compliance Controls
CREATE TABLE IF NOT EXISTS compliance_controls (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    framework_id INTEGER NOT NULL,
    control_id TEXT NOT NULL,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    category TEXT NOT NULL CHECK (category IN (
        'access_control', 'data_protection', 'encryption', 'monitoring',
        'incident_response', 'change_management', 'backup_recovery',
        'vendor_management', 'training', 'physical_security', 'network_security',
        'application_security'
    )),
    priority TEXT DEFAULT 'medium' CHECK (priority IN ('critical','high','medium','low')),
    automation_status TEXT DEFAULT 'manual' CHECK (automation_status IN (
        'automated', 'semi_automated', 'manual', 'not_applicable'
    )),
    test_frequency TEXT DEFAULT 'quarterly' CHECK (test_frequency IN (
        'continuous', 'daily', 'weekly', 'monthly', 'quarterly', 'annually'
    )),
    is_active INTEGER DEFAULT 1,
    evidence_required TEXT DEFAULT '[]',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (framework_id) REFERENCES compliance_frameworks(id),
    UNIQUE(framework_id, control_id)
);

INSERT OR IGNORE INTO compliance_controls (framework_id, control_id, title, category, priority, automation_status) VALUES
    (1, 'GDPR-1', 'Data Subject Access Requests', 'data_protection', 'high', 'semi_automated'),
    (1, 'GDPR-2', 'Right to Erasure', 'data_protection', 'high', 'semi_automated'),
    (1, 'GDPR-3', 'Data Processing Records', 'monitoring', 'medium', 'automated'),
    (1, 'GDPR-4', 'Consent Management', 'data_protection', 'critical', 'automated'),
    (2, 'SOC2-CC1', 'Control Environment', 'access_control', 'high', 'semi_automated'),
    (2, 'SOC2-CC6', 'Logical Access Controls', 'access_control', 'critical', 'automated'),
    (2, 'SOC2-CC7', 'System Operations', 'monitoring', 'high', 'automated'),
    (2, 'SOC2-CC8', 'Change Management', 'change_management', 'high', 'semi_automated'),
    (3, 'ISO-A5', 'Information Security Policies', 'access_control', 'high', 'manual'),
    (3, 'ISO-A8', 'Asset Management', 'data_protection', 'medium', 'semi_automated'),
    (3, 'ISO-A9', 'Access Control', 'access_control', 'critical', 'automated'),
    (3, 'ISO-A12', 'Operations Security', 'monitoring', 'high', 'automated');

-- 3. Compliance Assessments
CREATE TABLE IF NOT EXISTS compliance_assessments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    control_id INTEGER NOT NULL,
    status TEXT NOT NULL CHECK (status IN (
        'compliant', 'non_compliant', 'partially_compliant',
        'not_assessed', 'not_applicable', 'remediation'
    )),
    assessor TEXT DEFAULT 'system',
    evidence_ref TEXT DEFAULT '',
    findings TEXT DEFAULT '',
    risk_level TEXT DEFAULT 'low' CHECK (risk_level IN ('critical','high','medium','low','none')),
    remediation_plan TEXT DEFAULT '',
    due_date TEXT DEFAULT NULL,
    completed_date TEXT DEFAULT NULL,
    assessed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    next_assessment TEXT DEFAULT NULL,
    FOREIGN KEY (control_id) REFERENCES compliance_controls(id)
);

CREATE INDEX IF NOT EXISTS idx_ca_control ON compliance_assessments(control_id);
CREATE INDEX IF NOT EXISTS idx_ca_status ON compliance_assessments(status);

-- 4. Compliance Evidence
CREATE TABLE IF NOT EXISTS compliance_evidence (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    assessment_id INTEGER NOT NULL,
    evidence_type TEXT NOT NULL CHECK (evidence_type IN (
        'screenshot', 'log', 'config', 'report', 'attestation',
        'scan_result', 'policy_document', 'training_record', 'test_result'
    )),
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    file_path TEXT DEFAULT '',
    hash TEXT DEFAULT '',
    collected_by TEXT DEFAULT 'system',
    collected_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    valid_until TEXT DEFAULT NULL,
    is_verified INTEGER DEFAULT 0,
    FOREIGN KEY (assessment_id) REFERENCES compliance_assessments(id)
);

-- 5. Compliance Dashboard View
CREATE VIEW IF NOT EXISTS vw_compliance_dashboard AS
SELECT
    cf.name AS framework,
    cf.framework_type,
    COUNT(DISTINCT cc.id) AS total_controls,
    COUNT(DISTINCT CASE WHEN ca.status = 'compliant' THEN cc.id END) AS compliant,
    COUNT(DISTINCT CASE WHEN ca.status = 'non_compliant' THEN cc.id END) AS non_compliant,
    COUNT(DISTINCT CASE WHEN ca.status = 'partially_compliant' THEN cc.id END) AS partial,
    COUNT(DISTINCT CASE WHEN ca.status = 'not_assessed' THEN cc.id END) AS not_assessed,
    ROUND(CAST(COUNT(DISTINCT CASE WHEN ca.status = 'compliant' THEN cc.id END) AS REAL) /
          NULLIF(COUNT(DISTINCT cc.id), 0) * 100, 1) AS compliance_rate,
    CASE
        WHEN COUNT(DISTINCT CASE WHEN ca.status='compliant' THEN cc.id END)*100/
             NULLIF(COUNT(DISTINCT cc.id),0) >= 95
        THEN '🟢 Compliant'
        WHEN COUNT(DISTINCT CASE WHEN ca.status='compliant' THEN cc.id END)*100/
             NULLIF(COUNT(DISTINCT cc.id),0) >= 80
        THEN '🟡 Mostly Compliant'
        WHEN COUNT(DISTINCT CASE WHEN ca.status='non_compliant' THEN cc.id END) > 0
        THEN '🔴 Non-Compliant'
        ELSE '⚪ Not Assessed'
    END AS posture,
    cf.is_mandatory
FROM compliance_frameworks cf
LEFT JOIN compliance_controls cc ON cc.framework_id = cf.id AND cc.is_active = 1
LEFT JOIN compliance_assessments ca ON ca.control_id = cc.id
GROUP BY cf.id
ORDER BY cf.is_mandatory DESC, compliance_rate;

-- 6. Risk Heatmap View
CREATE VIEW IF NOT EXISTS vw_compliance_risks AS
SELECT
    cf.name AS framework,
    cc.control_id,
    cc.title,
    cc.category,
    cc.priority,
    ca.status AS assessment_status,
    ca.risk_level,
    ca.due_date,
    CASE
        WHEN ca.risk_level = 'critical' THEN '🔴 Critical'
        WHEN ca.risk_level = 'high' THEN '🟠 High'
        WHEN ca.risk_level = 'medium' THEN '🟡 Medium'
        WHEN ca.risk_level = 'low' THEN '🟢 Low'
        ELSE '⚪ None'
    END AS risk_indicator,
    CASE
        WHEN ca.due_date IS NOT NULL AND ca.due_date < DATE('now')
        THEN '⏰ OVERDUE'
        WHEN ca.due_date IS NOT NULL AND ca.due_date < DATE('now', '+7 days')
        THEN '⚠️ Due Soon'
        ELSE ''
    END AS urgency,
    ca.remediation_plan
FROM compliance_controls cc
JOIN compliance_frameworks cf ON cf.id = cc.framework_id
LEFT JOIN compliance_assessments ca ON ca.control_id = cc.id
WHERE cc.is_active = 1
ORDER BY
    CASE ca.risk_level WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END,
    cf.name;

-- 7. Control Coverage View
CREATE VIEW IF NOT EXISTS vw_control_coverage AS
SELECT
    cc.category,
    COUNT(*) AS total_controls,
    COUNT(CASE WHEN cc.automation_status = 'automated' THEN 1 END) AS automated,
    COUNT(CASE WHEN cc.automation_status = 'semi_automated' THEN 1 END) AS semi_auto,
    COUNT(CASE WHEN cc.automation_status = 'manual' THEN 1 END) AS manual,
    ROUND(CAST(COUNT(CASE WHEN cc.automation_status='automated' THEN 1 END) AS REAL) /
          NULLIF(COUNT(*),0) * 100, 1) AS automation_rate,
    CASE
        WHEN COUNT(CASE WHEN cc.automation_status='automated' THEN 1 END)*100/
             NULLIF(COUNT(*),0) >= 80
        THEN '🟢 Well Automated'
        WHEN COUNT(CASE WHEN cc.automation_status='automated' THEN 1 END)*100/
             NULLIF(COUNT(*),0) >= 50
        THEN '🟡 Partially Automated'
        ELSE '🔴 Needs Automation'
    END AS automation_maturity
FROM compliance_controls cc
WHERE cc.is_active = 1
GROUP BY cc.category
ORDER BY automation_rate DESC;

-- 8. Evidence Summary View
CREATE VIEW IF NOT EXISTS vw_evidence_summary AS
SELECT
    cf.name AS framework,
    cc.control_id,
    cc.title AS control,
    COUNT(ce.id) AS evidence_count,
    COUNT(CASE WHEN ce.is_verified = 1 THEN 1 END) AS verified,
    COUNT(CASE WHEN ce.valid_until IS NOT NULL AND ce.valid_until < DATE('now') THEN 1 END) AS expired,
    CASE
        WHEN COUNT(ce.id) = 0 THEN '🔴 No Evidence'
        WHEN COUNT(CASE WHEN ce.is_verified=1 THEN 1 END) = COUNT(ce.id) THEN '🟢 All Verified'
        WHEN COUNT(CASE WHEN ce.valid_until IS NOT NULL AND ce.valid_until < DATE('now') THEN 1 END) > 0
        THEN '🟡 Expired Evidence'
        ELSE '🟠 Pending Verification'
    END AS evidence_status
FROM compliance_controls cc
JOIN compliance_frameworks cf ON cf.id = cc.framework_id
LEFT JOIN compliance_assessments ca ON ca.control_id = cc.id
LEFT JOIN compliance_evidence ce ON ce.assessment_id = ca.id
WHERE cc.is_active = 1
GROUP BY cc.id
ORDER BY evidence_count;
