-- ============================================================================
-- AXAR SQL — Notification & Alerting System
-- From PRD.md: "Multi-channel notification delivery and management"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Notification Channels
CREATE TABLE IF NOT EXISTS notification_channels (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    channel_type TEXT NOT NULL CHECK (channel_type IN (
        'email', 'slack', 'webhook', 'sms', 'push', 'in_app',
        'pagerduty', 'teams', 'discord'
    )),
    config TEXT DEFAULT '{}',
    is_enabled INTEGER DEFAULT 1,
    rate_limit INTEGER DEFAULT 100,
    retry_policy TEXT DEFAULT '{"max": 3, "backoff": "exponential"}',
    priority INTEGER DEFAULT 5,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO notification_channels (name, channel_type, rate_limit, priority) VALUES
    ('primary_email', 'email', 50, 5),
    ('engineering_slack', 'slack', 200, 7),
    ('ops_pagerduty', 'pagerduty', 10, 10),
    ('status_webhook', 'webhook', 100, 3),
    ('user_push', 'push', 500, 4),
    ('app_notifications', 'in_app', 1000, 2),
    ('sms_alerts', 'sms', 20, 8),
    ('team_channel', 'teams', 150, 6),
    ('dev_discord', 'discord', 200, 3);

-- 2. Notification Templates
CREATE TABLE IF NOT EXISTS notification_templates (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    event_type TEXT NOT NULL CHECK (event_type IN (
        'alert', 'info', 'warning', 'error', 'success',
        'reminder', 'escalation', 'digest', 'welcome', 'report'
    )),
    subject_template TEXT DEFAULT '',
    body_template TEXT DEFAULT '',
    format TEXT DEFAULT 'text' CHECK (format IN ('text','html','markdown','json')),
    variables TEXT DEFAULT '[]',
    is_active INTEGER DEFAULT 1,
    version INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO notification_templates (name, event_type, subject_template, body_template, format) VALUES
    ('scan_complete', 'success', 'Scan Complete: {{project}}', 'Scan of {{project}} completed with {{issues}} issues found.', 'text'),
    ('scan_failed', 'error', 'Scan Failed: {{project}}', 'Scan of {{project}} failed: {{error_message}}', 'text'),
    ('high_severity', 'alert', '🔴 High Severity: {{project}}', 'Critical issues detected in {{project}}: {{details}}', 'markdown'),
    ('daily_digest', 'digest', 'Daily Scan Digest - {{date}}', '## Scan Summary\n- Projects: {{project_count}}\n- Issues: {{issue_count}}\n- Critical: {{critical_count}}', 'markdown'),
    ('welcome_user', 'welcome', 'Welcome to AXAR', 'Hello {{name}},\nWelcome to AXAR!', 'html'),
    ('sla_breach', 'escalation', '⚠️ SLA Breach: {{service}}', 'SLA breach detected for {{service}}: uptime dropped to {{uptime}}%', 'text'),
    ('weekly_report', 'report', 'Weekly Report - {{week}}', 'Weekly summary: {{summary}}', 'markdown'),
    ('reminder_overdue', 'reminder', 'Overdue: {{item}}', 'Task {{item}} is overdue by {{days}} days.', 'text');

-- 3. Notification Rules (routing)
CREATE TABLE IF NOT EXISTS notification_rules (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    event_type TEXT NOT NULL,
    channel_id INTEGER NOT NULL,
    template_id INTEGER,
    condition TEXT DEFAULT '{}',
    priority_override INTEGER DEFAULT NULL,
    is_enabled INTEGER DEFAULT 1,
    cool_down_minutes INTEGER DEFAULT 5,
    last_triggered TEXT DEFAULT NULL,
    trigger_count INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (channel_id) REFERENCES notification_channels(id),
    FOREIGN KEY (template_id) REFERENCES notification_templates(id)
);

INSERT OR IGNORE INTO notification_rules (name, event_type, channel_id, template_id, cool_down_minutes) VALUES
    ('Critical to PagerDuty', 'alert', 3, 3, 15),
    ('Errors to Slack', 'error', 2, 2, 5),
    ('Digest to Email', 'digest', 1, 4, 1440),
    ('Success to App', 'success', 6, 1, 0),
    ('SLA to Ops', 'escalation', 3, 6, 30),
    ('Reports to Email', 'report', 1, 7, 10080),
    ('Reminders to Push', 'reminder', 5, 8, 60),
    ('Info to Discord', 'info', 9, NULL, 10);

-- 4. Notification Log
CREATE TABLE IF NOT EXISTS notification_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    rule_id INTEGER,
    channel_id INTEGER NOT NULL,
    template_id INTEGER,
    recipient TEXT NOT NULL,
    subject TEXT DEFAULT '',
    body TEXT DEFAULT '',
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN (
        'pending', 'sent', 'delivered', 'failed', 'bounced',
        'read', 'clicked', 'unsubscribed'
    )),
    attempt_count INTEGER DEFAULT 0,
    max_attempts INTEGER DEFAULT 3,
    error_message TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    scheduled_at TEXT DEFAULT NULL,
    sent_at TEXT DEFAULT NULL,
    delivered_at TEXT DEFAULT NULL,
    read_at TEXT DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (rule_id) REFERENCES notification_rules(id),
    FOREIGN KEY (channel_id) REFERENCES notification_channels(id)
);

CREATE INDEX IF NOT EXISTS idx_nl_status ON notification_log(status);
CREATE INDEX IF NOT EXISTS idx_nl_channel ON notification_log(channel_id);
CREATE INDEX IF NOT EXISTS idx_nl_recipient ON notification_log(recipient);

-- 5. Notification Preferences
CREATE TABLE IF NOT EXISTS notification_preferences (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_email TEXT NOT NULL,
    channel_type TEXT NOT NULL,
    event_type TEXT NOT NULL,
    is_enabled INTEGER DEFAULT 1,
    quiet_start TEXT DEFAULT NULL,
    quiet_end TEXT DEFAULT NULL,
    frequency TEXT DEFAULT 'immediate' CHECK (frequency IN (
        'immediate', 'hourly', 'daily', 'weekly', 'never'
    )),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(user_email, channel_type, event_type)
);

-- 6. Notification Dashboard View
CREATE VIEW IF NOT EXISTS vw_notification_dashboard AS
SELECT
    (SELECT COUNT(*) FROM notification_channels WHERE is_enabled = 1) AS active_channels,
    (SELECT COUNT(*) FROM notification_templates WHERE is_active = 1) AS active_templates,
    (SELECT COUNT(*) FROM notification_rules WHERE is_enabled = 1) AS active_rules,
    (SELECT COUNT(*) FROM notification_log WHERE status = 'pending') AS pending,
    (SELECT COUNT(*) FROM notification_log WHERE status = 'sent'
     AND sent_at > DATETIME('now', '-24 hours')) AS sent_24h,
    (SELECT COUNT(*) FROM notification_log WHERE status = 'delivered'
     AND delivered_at > DATETIME('now', '-24 hours')) AS delivered_24h,
    (SELECT COUNT(*) FROM notification_log WHERE status = 'failed'
     AND created_at > DATETIME('now', '-24 hours')) AS failed_24h,
    (SELECT COUNT(*) FROM notification_log WHERE status = 'read'
     AND read_at > DATETIME('now', '-24 hours')) AS read_24h,
    CASE
        WHEN (SELECT COUNT(*) FROM notification_log WHERE status='failed'
              AND created_at > DATETIME('now','-1 hour')) > 5
        THEN '🔴 High Failure Rate'
        WHEN (SELECT COUNT(*) FROM notification_log WHERE status='pending') > 100
        THEN '🟡 Queue Backlog'
        ELSE '🟢 Healthy'
    END AS system_health;

-- 7. Channel Performance View
CREATE VIEW IF NOT EXISTS vw_channel_performance AS
SELECT
    nc.name,
    nc.channel_type,
    COUNT(nl.id) AS total_sent,
    COUNT(CASE WHEN nl.status = 'delivered' THEN 1 END) AS delivered,
    COUNT(CASE WHEN nl.status = 'failed' THEN 1 END) AS failed,
    COUNT(CASE WHEN nl.status = 'read' THEN 1 END) AS read_count,
    ROUND(CAST(COUNT(CASE WHEN nl.status = 'delivered' THEN 1 END) AS REAL) /
          NULLIF(COUNT(nl.id), 0) * 100, 1) AS delivery_rate,
    ROUND(CAST(COUNT(CASE WHEN nl.status = 'read' THEN 1 END) AS REAL) /
          NULLIF(COUNT(CASE WHEN nl.status = 'delivered' THEN 1 END), 0) * 100, 1) AS open_rate,
    CASE
        WHEN COUNT(CASE WHEN nl.status='delivered' THEN 1 END)*100/
             NULLIF(COUNT(nl.id),0) >= 95
        THEN '🟢 Reliable'
        WHEN COUNT(CASE WHEN nl.status='delivered' THEN 1 END)*100/
             NULLIF(COUNT(nl.id),0) >= 80
        THEN '🟡 Acceptable'
        ELSE '🔴 Unreliable'
    END AS reliability,
    nc.rate_limit,
    nc.is_enabled
FROM notification_channels nc
LEFT JOIN notification_log nl ON nl.channel_id = nc.id
GROUP BY nc.id
ORDER BY total_sent DESC;

-- 8. Rule Activity View
CREATE VIEW IF NOT EXISTS vw_rule_activity AS
SELECT
    nr.name AS rule_name,
    nr.event_type,
    nc.name AS channel,
    nc.channel_type,
    nt.name AS template,
    nr.cool_down_minutes,
    nr.trigger_count,
    nr.last_triggered,
    CASE
        WHEN nr.cool_down_minutes > 0 AND nr.last_triggered IS NOT NULL
             AND DATETIME(nr.last_triggered, '+' || nr.cool_down_minutes || ' minutes') > DATETIME('now')
        THEN '⏸️ Cooling Down'
        WHEN nr.is_enabled = 1 THEN '🟢 Active'
        ELSE '⚪ Disabled'
    END AS status,
    nr.is_enabled
FROM notification_rules nr
JOIN notification_channels nc ON nc.id = nr.channel_id
LEFT JOIN notification_templates nt ON nt.id = nr.template_id
ORDER BY nr.trigger_count DESC;
