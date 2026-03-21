-- ============================================================================
-- AXAR SQL — Multi-Tenant Management System
-- From PRD.md: "Tenant isolation and resource management"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Tenants
CREATE TABLE IF NOT EXISTS tenants (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    slug TEXT NOT NULL UNIQUE,
    tier TEXT NOT NULL DEFAULT 'free' CHECK (tier IN (
        'free', 'starter', 'professional', 'enterprise', 'custom'
    )),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN (
        'active', 'suspended', 'trial', 'cancelled', 'provisioning', 'decommissioned'
    )),
    domain TEXT DEFAULT NULL,
    admin_email TEXT NOT NULL,
    max_users INTEGER DEFAULT 5,
    max_projects INTEGER DEFAULT 3,
    max_storage_mb INTEGER DEFAULT 500,
    max_api_calls_per_day INTEGER DEFAULT 1000,
    features TEXT DEFAULT '[]',
    settings TEXT DEFAULT '{}',
    trial_ends_at TEXT DEFAULT NULL,
    billing_cycle TEXT DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly','quarterly','annual')),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO tenants (name, display_name, slug, tier, admin_email, max_users, max_projects, max_storage_mb, max_api_calls_per_day) VALUES
    ('acme', 'Acme Corporation', 'acme', 'enterprise', 'admin@acme.com', 100, 50, 50000, 100000),
    ('startup_io', 'Startup.io', 'startup-io', 'starter', 'cto@startup.io', 10, 5, 2000, 10000),
    ('dev_team', 'Dev Team', 'dev-team', 'professional', 'lead@devteam.com', 25, 15, 10000, 50000),
    ('solo_dev', 'Solo Developer', 'solo-dev', 'free', 'solo@dev.com', 1, 1, 500, 1000),
    ('trial_co', 'Trial Company', 'trial-co', 'starter', 'test@trial.co', 5, 3, 1000, 5000);

-- 2. Tenant Users
CREATE TABLE IF NOT EXISTS tenant_users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    tenant_id INTEGER NOT NULL,
    username TEXT NOT NULL,
    email TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'member' CHECK (role IN (
        'owner', 'admin', 'manager', 'member', 'viewer', 'api_only'
    )),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN (
        'active', 'invited', 'suspended', 'deactivated'
    )),
    last_login TEXT DEFAULT NULL,
    login_count INTEGER DEFAULT 0,
    api_key TEXT DEFAULT NULL,
    permissions TEXT DEFAULT '[]',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (tenant_id) REFERENCES tenants(id),
    UNIQUE(tenant_id, email)
);

CREATE INDEX IF NOT EXISTS idx_tu_tenant ON tenant_users(tenant_id);

INSERT OR IGNORE INTO tenant_users (tenant_id, username, email, role) VALUES
    (1, 'john_admin', 'john@acme.com', 'owner'),
    (1, 'jane_dev', 'jane@acme.com', 'admin'),
    (1, 'bob_viewer', 'bob@acme.com', 'viewer'),
    (2, 'alice_cto', 'alice@startup.io', 'owner'),
    (2, 'charlie_dev', 'charlie@startup.io', 'member'),
    (3, 'dave_lead', 'dave@devteam.com', 'owner'),
    (4, 'solo_user', 'solo@dev.com', 'owner'),
    (5, 'trial_user', 'test@trial.co', 'owner');

-- 3. Tenant Resource Usage
CREATE TABLE IF NOT EXISTS tenant_usage (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    tenant_id INTEGER NOT NULL,
    period TEXT NOT NULL,
    users_count INTEGER DEFAULT 0,
    projects_count INTEGER DEFAULT 0,
    storage_used_mb INTEGER DEFAULT 0,
    api_calls INTEGER DEFAULT 0,
    scans_run INTEGER DEFAULT 0,
    builds_triggered INTEGER DEFAULT 0,
    bandwidth_mb INTEGER DEFAULT 0,
    compute_minutes INTEGER DEFAULT 0,
    recorded_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (tenant_id) REFERENCES tenants(id)
);

CREATE INDEX IF NOT EXISTS idx_tusage_tenant ON tenant_usage(tenant_id);
CREATE INDEX IF NOT EXISTS idx_tusage_period ON tenant_usage(period);

-- 4. Tenant Billing
CREATE TABLE IF NOT EXISTS tenant_billing (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    tenant_id INTEGER NOT NULL,
    period TEXT NOT NULL,
    amount_cents INTEGER DEFAULT 0,
    currency TEXT DEFAULT 'USD',
    status TEXT DEFAULT 'pending' CHECK (status IN (
        'pending', 'paid', 'overdue', 'refunded', 'waived'
    )),
    invoice_number TEXT DEFAULT NULL,
    payment_method TEXT DEFAULT NULL,
    paid_at TEXT DEFAULT NULL,
    due_at TEXT DEFAULT NULL,
    line_items TEXT DEFAULT '[]',
    notes TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (tenant_id) REFERENCES tenants(id)
);

-- 5. Tenant Dashboard View
CREATE VIEW IF NOT EXISTS vw_tenant_dashboard AS
SELECT
    t.name,
    t.display_name,
    t.tier,
    CASE t.status
        WHEN 'active' THEN '🟢 Active'
        WHEN 'suspended' THEN '🔴 Suspended'
        WHEN 'trial' THEN '🟡 Trial'
        WHEN 'cancelled' THEN '⚫ Cancelled'
        ELSE '⚪ ' || t.status
    END AS status_display,
    (SELECT COUNT(*) FROM tenant_users tu WHERE tu.tenant_id = t.id AND tu.status = 'active') AS active_users,
    t.max_users,
    ROUND(CAST((SELECT COUNT(*) FROM tenant_users tu WHERE tu.tenant_id = t.id AND tu.status='active') AS REAL) /
          NULLIF(t.max_users, 0) * 100, 1) AS user_utilization,
    t.max_projects,
    t.max_storage_mb,
    t.max_api_calls_per_day,
    t.billing_cycle,
    t.admin_email,
    CASE
        WHEN t.tier = 'enterprise' THEN '💎'
        WHEN t.tier = 'professional' THEN '🥇'
        WHEN t.tier = 'starter' THEN '🥈'
        WHEN t.tier = 'free' THEN '🆓'
        ELSE '⭐'
    END AS tier_icon,
    t.created_at
FROM tenants t
ORDER BY
    CASE t.tier WHEN 'enterprise' THEN 0 WHEN 'professional' THEN 1 WHEN 'starter' THEN 2 ELSE 3 END;

-- 6. Usage Analytics View
CREATE VIEW IF NOT EXISTS vw_tenant_usage_analytics AS
SELECT
    t.name AS tenant,
    t.tier,
    tu.period,
    tu.api_calls,
    t.max_api_calls_per_day,
    ROUND(CAST(tu.api_calls AS REAL) / NULLIF(t.max_api_calls_per_day, 0) * 100, 1) AS api_utilization,
    tu.storage_used_mb,
    t.max_storage_mb,
    ROUND(CAST(tu.storage_used_mb AS REAL) / NULLIF(t.max_storage_mb, 0) * 100, 1) AS storage_utilization,
    tu.scans_run,
    tu.builds_triggered,
    CASE
        WHEN CAST(tu.api_calls AS REAL) / NULLIF(t.max_api_calls_per_day, 0) > 0.9
        THEN '🔴 Near Limit'
        WHEN CAST(tu.api_calls AS REAL) / NULLIF(t.max_api_calls_per_day, 0) > 0.7
        THEN '🟡 High Usage'
        ELSE '🟢 Normal'
    END AS api_status,
    CASE
        WHEN CAST(tu.storage_used_mb AS REAL) / NULLIF(t.max_storage_mb, 0) > 0.9
        THEN '🔴 Near Limit'
        WHEN CAST(tu.storage_used_mb AS REAL) / NULLIF(t.max_storage_mb, 0) > 0.7
        THEN '🟡 High Usage'
        ELSE '🟢 Normal'
    END AS storage_status
FROM tenant_usage tu
JOIN tenants t ON t.id = tu.tenant_id
ORDER BY tu.period DESC, t.name;

-- 7. Billing Summary View
CREATE VIEW IF NOT EXISTS vw_tenant_billing_summary AS
SELECT
    t.name AS tenant,
    t.tier,
    t.billing_cycle,
    COUNT(tb.id) AS total_invoices,
    COUNT(CASE WHEN tb.status = 'paid' THEN 1 END) AS paid,
    COUNT(CASE WHEN tb.status = 'overdue' THEN 1 END) AS overdue,
    SUM(CASE WHEN tb.status = 'paid' THEN tb.amount_cents ELSE 0 END) / 100.0 AS total_revenue,
    CASE
        WHEN COUNT(CASE WHEN tb.status='overdue' THEN 1 END) > 0 THEN '🔴 Overdue'
        WHEN COUNT(CASE WHEN tb.status='pending' THEN 1 END) > 0 THEN '🟡 Pending'
        ELSE '🟢 Current'
    END AS billing_status
FROM tenants t
LEFT JOIN tenant_billing tb ON tb.tenant_id = t.id
GROUP BY t.id
ORDER BY total_revenue DESC;

-- 8. Tier Comparison View
CREATE VIEW IF NOT EXISTS vw_tier_comparison AS
SELECT
    t.tier,
    COUNT(*) AS tenant_count,
    AVG(t.max_users) AS avg_max_users,
    AVG(t.max_projects) AS avg_max_projects,
    AVG(t.max_storage_mb) AS avg_storage_mb,
    AVG(t.max_api_calls_per_day) AS avg_api_calls,
    CASE t.tier
        WHEN 'enterprise' THEN '💎'
        WHEN 'professional' THEN '🥇'
        WHEN 'starter' THEN '🥈'
        WHEN 'free' THEN '🆓'
        ELSE '⭐'
    END AS icon
FROM tenants t
GROUP BY t.tier
ORDER BY CASE t.tier WHEN 'enterprise' THEN 0 WHEN 'professional' THEN 1 WHEN 'starter' THEN 2 ELSE 3 END;
