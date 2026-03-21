-- ============================================================================
-- AXAR SQL — Notification & Alert Management System
-- From PRD.md: "Real-time notification delivery and preference management"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Notification Channels
CREATE TABLE IF NOT EXISTS notification_channels (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    channel_type TEXT NOT NULL CHECK (channel_type IN (
        'email', 'webhook', 'slack', 'sms', 'push', 'in_app', 'pager', 'teams'
    )),
    config TEXT DEFAULT '{}',
    is_active INTEGER DEFAULT 1,
    rate_limit_per_hour INTEGER DEFAULT 100,
    retry_count INTEGER DEFAULT 3,
    retry_delay_seconds INTEGER DEFAULT 60,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO notification_channels (name, channel_type, rate_limit_per_hour) VALUES
    ('primary_email', 'email', 50),
    ('ops_slack', 'slack', 200),
    ('pagerduty', 'pager', 20),
    ('app_push', 'push', 500),
    ('system_webhook', 'webhook', 100),
    ('in_app', 'in_app', 1000),
    ('sms_critical', 'sms', 10),
    ('teams_dev', 'teams', 200);

-- 2. Notification Templates
CREATE TABLE IF NOT EXISTS notification_templates (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    category TEXT NOT NULL CHECK (category IN (
        'alert', 'info', 'security', 'system', 'deploy', 'review', 'digest', 'custom'
    )),
    subject_template TEXT NOT NULL DEFAULT '',
    body_template TEXT NOT NULL DEFAULT '',
    priority TEXT DEFAULT 'normal' CHECK (priority IN ('low','normal','high','critical','emergency')),
    channels TEXT DEFAULT '["in_app"]',
    variables TEXT DEFAULT '[]',
    cooldown_minutes INTEGER DEFAULT 0,
    is_active INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO notification_templates (name, category, subject_template, body_template, priority, channels) VALUES
    ('build_success', 'info', 'Build {{build_id}} Passed', 'Build {{build_id}} completed in {{duration}}s.', 'low', '["in_app","slack"]'),
    ('build_failure', 'alert', 'Build {{build_id}} Failed', 'Build {{build_id}} failed: {{error}}.', 'high', '["in_app","slack","email"]'),
    ('deploy_started', 'deploy', 'Deployment Started', '{{user}} started deployment to {{env}}.', 'normal', '["in_app","slack"]'),
    ('deploy_success', 'deploy', 'Deployment Successful', 'Deployed {{version}} to {{env}} successfully.', 'normal', '["in_app","slack","email"]'),
    ('deploy_rollback', 'alert', 'Deployment Rolled Back', 'Deployment to {{env}} rolled back: {{reason}}.', 'critical', '["in_app","slack","email","pager"]'),
    ('security_alert', 'security', 'Security Alert: {{type}}', '{{description}} detected by {{scanner}}.', 'emergency', '["in_app","email","pager","sms"]'),
    ('review_request', 'review', 'Review Requested', '{{author}} requested review on {{title}}.', 'normal', '["in_app","email"]'),
    ('daily_digest', 'digest', 'Daily Summary', 'Activity summary for {{date}}: {{summary}}.', 'low', '["email"]'),
    ('system_health', 'system', 'System Health: {{status}}', 'System health changed to {{status}}. Details: {{details}}.', 'high', '["in_app","slack","pager"]'),
    ('cert_expiry', 'security', 'Certificate Expiring', 'Certificate {{cert_name}} expires in {{days}} days.', 'high', '["email","slack"]');

-- 3. Notification Queue
CREATE TABLE IF NOT EXISTS notification_queue (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    template_id INTEGER,
    channel_id INTEGER,
    recipient TEXT NOT NULL,
    subject TEXT DEFAULT '',
    body TEXT DEFAULT '',
    priority TEXT DEFAULT 'normal',
    status TEXT DEFAULT 'pending' CHECK (status IN (
        'pending', 'sending', 'sent', 'failed', 'cancelled', 'expired'
    )),
    attempt_count INTEGER DEFAULT 0,
    max_attempts INTEGER DEFAULT 3,
    last_error TEXT DEFAULT NULL,
    scheduled_at TEXT DEFAULT (DATETIME('now')),
    sent_at TEXT DEFAULT NULL,
    expires_at TEXT DEFAULT NULL,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (template_id) REFERENCES notification_templates(id),
    FOREIGN KEY (channel_id) REFERENCES notification_channels(id)
);

CREATE INDEX IF NOT EXISTS idx_notif_queue_status ON notification_queue(status);
CREATE INDEX IF NOT EXISTS idx_notif_queue_priority ON notification_queue(priority);
CREATE INDEX IF NOT EXISTS idx_notif_queue_scheduled ON notification_queue(scheduled_at);
CREATE INDEX IF NOT EXISTS idx_notif_queue_recipient ON notification_queue(recipient);

-- 4. Notification Preferences
CREATE TABLE IF NOT EXISTS notification_preferences (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    template_name TEXT NOT NULL,
    channel_type TEXT NOT NULL,
    enabled INTEGER DEFAULT 1,
    quiet_start TEXT DEFAULT NULL,
    quiet_end TEXT DEFAULT NULL,
    frequency TEXT DEFAULT 'immediate' CHECK (frequency IN (
        'immediate', 'hourly', 'daily', 'weekly', 'never'
    )),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(user_id, template_name, channel_type)
);

-- 5. Delivery Log
CREATE TABLE IF NOT EXISTS notification_delivery_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    queue_id INTEGER NOT NULL,
    channel_type TEXT NOT NULL,
    recipient TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('delivered', 'bounced', 'failed', 'read', 'clicked')),
    response_code INTEGER DEFAULT 0,
    response_body TEXT DEFAULT '',
    delivered_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    read_at TEXT DEFAULT NULL,
    FOREIGN KEY (queue_id) REFERENCES notification_queue(id)
);

CREATE INDEX IF NOT EXISTS idx_delivery_queue ON notification_delivery_log(queue_id);
CREATE INDEX IF NOT EXISTS idx_delivery_status ON notification_delivery_log(status);

-- 6. Pending Queue View
CREATE VIEW IF NOT EXISTS vw_pending_notifications AS
SELECT
    nq.id, nq.recipient, nq.subject, nq.priority, nq.status,
    nq.attempt_count, nq.max_attempts,
    nt.name AS template, nt.category,
    nc.name AS channel, nc.channel_type,
    nq.scheduled_at,
    CASE
        WHEN nq.priority = 'emergency' THEN '🚨'
        WHEN nq.priority = 'critical' THEN '🔴'
        WHEN nq.priority = 'high' THEN '🟠'
        WHEN nq.priority = 'normal' THEN '🟡'
        ELSE '🟢'
    END AS priority_icon,
    CASE
        WHEN nq.expires_at IS NOT NULL AND DATETIME('now') > nq.expires_at THEN 'EXPIRED'
        WHEN nq.attempt_count >= nq.max_attempts THEN 'MAX RETRIES'
        ELSE 'READY'
    END AS queue_status
FROM notification_queue nq
LEFT JOIN notification_templates nt ON nq.template_id = nt.id
LEFT JOIN notification_channels nc ON nq.channel_id = nc.id
WHERE nq.status IN ('pending', 'sending')
ORDER BY
    CASE nq.priority
        WHEN 'emergency' THEN 0 WHEN 'critical' THEN 1
        WHEN 'high' THEN 2 WHEN 'normal' THEN 3 ELSE 4
    END,
    nq.scheduled_at;

-- 7. Delivery Performance View
CREATE VIEW IF NOT EXISTS vw_notification_performance AS
SELECT
    nc.name AS channel, nc.channel_type,
    COUNT(ndl.id) AS total_sent,
    COUNT(CASE WHEN ndl.status = 'delivered' THEN 1 END) AS delivered,
    COUNT(CASE WHEN ndl.status = 'bounced' THEN 1 END) AS bounced,
    COUNT(CASE WHEN ndl.status = 'failed' THEN 1 END) AS failed,
    COUNT(CASE WHEN ndl.status = 'read' THEN 1 END) AS read_count,
    COUNT(CASE WHEN ndl.status = 'clicked' THEN 1 END) AS clicked,
    ROUND(CAST(COUNT(CASE WHEN ndl.status = 'delivered' THEN 1 END) AS REAL) /
          NULLIF(COUNT(ndl.id), 0) * 100, 1) AS delivery_rate,
    ROUND(CAST(COUNT(CASE WHEN ndl.status = 'read' THEN 1 END) AS REAL) /
          NULLIF(COUNT(CASE WHEN ndl.status = 'delivered' THEN 1 END), 0) * 100, 1) AS open_rate,
    CASE
        WHEN COUNT(CASE WHEN ndl.status='delivered' THEN 1 END)*100/NULLIF(COUNT(ndl.id),0) >= 95
        THEN '🟢 Excellent'
        WHEN COUNT(CASE WHEN ndl.status='delivered' THEN 1 END)*100/NULLIF(COUNT(ndl.id),0) >= 80
        THEN '🟡 Good'
        ELSE '🔴 Poor'
    END AS health
FROM notification_channels nc
LEFT JOIN notification_queue nq ON nq.channel_id = nc.id
LEFT JOIN notification_delivery_log ndl ON ndl.queue_id = nq.id
GROUP BY nc.name
ORDER BY total_sent DESC;

-- 8. Auto-expire Trigger
CREATE TRIGGER IF NOT EXISTS trg_notif_auto_expire
BEFORE UPDATE ON notification_queue
WHEN NEW.status = 'pending'
AND NEW.expires_at IS NOT NULL
AND DATETIME('now') > NEW.expires_at
BEGIN
    UPDATE notification_queue SET status = 'expired' WHERE id = NEW.id;
END;

-- 9. Notification Dashboard
CREATE VIEW IF NOT EXISTS vw_notification_dashboard AS
SELECT
    (SELECT COUNT(*) FROM notification_queue WHERE status = 'pending') AS pending,
    (SELECT COUNT(*) FROM notification_queue WHERE status = 'sending') AS sending,
    (SELECT COUNT(*) FROM notification_queue WHERE status = 'sent') AS sent,
    (SELECT COUNT(*) FROM notification_queue WHERE status = 'failed') AS failed,
    (SELECT COUNT(*) FROM notification_queue WHERE status = 'expired') AS expired,
    (SELECT COUNT(*) FROM notification_channels WHERE is_active = 1) AS active_channels,
    (SELECT COUNT(*) FROM notification_templates WHERE is_active = 1) AS active_templates,
    (SELECT COUNT(DISTINCT recipient) FROM notification_queue) AS unique_recipients,
    (SELECT COUNT(*) FROM notification_delivery_log WHERE status = 'delivered'
     AND delivered_at > DATETIME('now', '-24 hours')) AS delivered_24h,
    CASE
        WHEN (SELECT COUNT(*) FROM notification_queue WHERE status='failed'
              AND created_at > DATETIME('now','-1 hour')) = 0
        THEN 'A — Healthy'
        WHEN (SELECT COUNT(*) FROM notification_queue WHERE status='failed'
              AND created_at > DATETIME('now','-1 hour')) < 5
        THEN 'B — Minor Issues'
        ELSE 'C — Degraded'
    END AS system_health;
