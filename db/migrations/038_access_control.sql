-- ============================================================================
-- AXAR SQL — Access Control & RBAC Schema
-- From PRD.md: "Role-based access control for multi-tenant security"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Core RBAC Tables
-- ============================================================================

CREATE TABLE IF NOT EXISTS acl_roles (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    role_key TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    description TEXT DEFAULT '',
    tier TEXT DEFAULT 'standard' CHECK (tier IN ('system', 'admin', 'standard', 'custom')),
    is_system INTEGER DEFAULT 0,
    is_active INTEGER DEFAULT 1,
    max_users INTEGER DEFAULT NULL,
    parent_role_id INTEGER REFERENCES acl_roles(id),
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE TABLE IF NOT EXISTS acl_permissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    perm_key TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    description TEXT DEFAULT '',
    resource TEXT NOT NULL,
    action TEXT NOT NULL CHECK (action IN (
        'create', 'read', 'update', 'delete', 'list',
        'execute', 'approve', 'export', 'admin'
    )),
    category TEXT DEFAULT 'general',
    is_sensitive INTEGER DEFAULT 0,
    requires_mfa INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_ap_resource ON acl_permissions(resource);
CREATE INDEX IF NOT EXISTS idx_ap_action ON acl_permissions(action);
CREATE INDEX IF NOT EXISTS idx_ap_category ON acl_permissions(category);

CREATE TABLE IF NOT EXISTS acl_role_permissions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    role_id INTEGER NOT NULL REFERENCES acl_roles(id),
    permission_id INTEGER NOT NULL REFERENCES acl_permissions(id),
    granted INTEGER DEFAULT 1,
    conditions TEXT DEFAULT '{}',
    granted_by TEXT,
    granted_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(role_id, permission_id)
);

CREATE INDEX IF NOT EXISTS idx_arp_role ON acl_role_permissions(role_id);
CREATE INDEX IF NOT EXISTS idx_arp_perm ON acl_role_permissions(permission_id);

-- 2. User Assignments
-- ============================================================================

CREATE TABLE IF NOT EXISTS acl_user_roles (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    role_id INTEGER NOT NULL REFERENCES acl_roles(id),
    tenant_id INTEGER,
    scope TEXT DEFAULT 'global' CHECK (scope IN ('global', 'tenant', 'project', 'team')),
    scope_id TEXT,
    is_active INTEGER DEFAULT 1,
    expires_at TEXT,
    assigned_by TEXT,
    assigned_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(user_id, role_id, tenant_id, scope, scope_id)
);

CREATE INDEX IF NOT EXISTS idx_aur_user ON acl_user_roles(user_id);
CREATE INDEX IF NOT EXISTS idx_aur_role ON acl_user_roles(role_id);
CREATE INDEX IF NOT EXISTS idx_aur_tenant ON acl_user_roles(tenant_id);

CREATE TABLE IF NOT EXISTS acl_user_direct_perms (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    permission_id INTEGER NOT NULL REFERENCES acl_permissions(id),
    tenant_id INTEGER,
    granted INTEGER DEFAULT 1,
    reason TEXT DEFAULT '',
    expires_at TEXT,
    granted_by TEXT,
    granted_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(user_id, permission_id, tenant_id)
);

CREATE INDEX IF NOT EXISTS idx_audp_user ON acl_user_direct_perms(user_id);
CREATE INDEX IF NOT EXISTS idx_audp_perm ON acl_user_direct_perms(permission_id);

-- 3. API Keys & Tokens
-- ============================================================================

CREATE TABLE IF NOT EXISTS acl_api_keys (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key_hash TEXT NOT NULL UNIQUE,
    key_prefix TEXT NOT NULL,
    user_id TEXT NOT NULL,
    tenant_id INTEGER,
    name TEXT NOT NULL,
    description TEXT DEFAULT '',
    scopes TEXT DEFAULT '[]',
    rate_limit INTEGER DEFAULT 1000,
    is_active INTEGER DEFAULT 1,
    last_used_at TEXT,
    expires_at TEXT,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_aak_user ON acl_api_keys(user_id);
CREATE INDEX IF NOT EXISTS idx_aak_prefix ON acl_api_keys(key_prefix);

CREATE TABLE IF NOT EXISTS acl_sessions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_token TEXT NOT NULL UNIQUE,
    user_id TEXT NOT NULL,
    tenant_id INTEGER,
    ip_address TEXT,
    user_agent TEXT,
    mfa_verified INTEGER DEFAULT 0,
    is_active INTEGER DEFAULT 1,
    last_activity_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_as_user ON acl_sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_as_token ON acl_sessions(session_token);

-- 4. Audit Trail
-- ============================================================================

CREATE TABLE IF NOT EXISTS acl_audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_type TEXT NOT NULL CHECK (event_type IN (
        'permission_check', 'role_assigned', 'role_revoked',
        'permission_granted', 'permission_denied', 'login',
        'logout', 'mfa_challenge', 'api_key_created', 'api_key_revoked',
        'session_created', 'session_expired', 'policy_violation'
    )),
    user_id TEXT,
    target_user_id TEXT,
    resource TEXT,
    action TEXT,
    result TEXT CHECK (result IN ('allowed', 'denied', 'error')),
    ip_address TEXT,
    reason TEXT DEFAULT '',
    metadata TEXT DEFAULT '{}',
    timestamp TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_aal_user ON acl_audit_log(user_id);
CREATE INDEX IF NOT EXISTS idx_aal_type ON acl_audit_log(event_type);
CREATE INDEX IF NOT EXISTS idx_aal_ts ON acl_audit_log(timestamp);
CREATE INDEX IF NOT EXISTS idx_aal_result ON acl_audit_log(result);

-- 5. Policies
-- ============================================================================

CREATE TABLE IF NOT EXISTS acl_policies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    policy_key TEXT NOT NULL UNIQUE,
    display_name TEXT NOT NULL,
    description TEXT DEFAULT '',
    policy_type TEXT DEFAULT 'abac' CHECK (policy_type IN ('rbac', 'abac', 'pbac')),
    conditions TEXT NOT NULL DEFAULT '{}',
    effect TEXT DEFAULT 'allow' CHECK (effect IN ('allow', 'deny')),
    priority INTEGER DEFAULT 100,
    is_active INTEGER DEFAULT 1,
    created_by TEXT,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE TABLE IF NOT EXISTS acl_policy_bindings (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    policy_id INTEGER NOT NULL REFERENCES acl_policies(id),
    role_id INTEGER REFERENCES acl_roles(id),
    permission_id INTEGER REFERENCES acl_permissions(id),
    tenant_id INTEGER,
    is_active INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_apb_policy ON acl_policy_bindings(policy_id);
CREATE INDEX IF NOT EXISTS idx_apb_role ON acl_policy_bindings(role_id);

-- 6. Views
-- ============================================================================

-- User Effective Permissions
CREATE VIEW IF NOT EXISTS vw_acl_user_perms AS
SELECT
    ur.user_id,
    ur.tenant_id,
    r.role_key,
    r.display_name AS role_name,
    p.perm_key,
    p.display_name AS perm_name,
    p.resource,
    p.action,
    rp.granted,
    ur.scope,
    ur.scope_id,
    CASE
        WHEN ur.expires_at IS NOT NULL AND ur.expires_at < DATETIME('now')
        THEN '🔴 Expired'
        WHEN ur.is_active = 0
        THEN '⚪ Inactive'
        WHEN rp.granted = 0
        THEN '🔴 Denied'
        ELSE '🟢 Active'
    END AS status
FROM acl_user_roles ur
JOIN acl_roles r ON ur.role_id = r.id
JOIN acl_role_permissions rp ON r.id = rp.role_id
JOIN acl_permissions p ON rp.permission_id = p.id
WHERE ur.is_active = 1 AND r.is_active = 1
UNION ALL
SELECT
    udp.user_id,
    udp.tenant_id,
    'direct' AS role_key,
    'Direct Permission' AS role_name,
    p.perm_key,
    p.display_name AS perm_name,
    p.resource,
    p.action,
    udp.granted,
    'direct' AS scope,
    NULL AS scope_id,
    CASE
        WHEN udp.expires_at IS NOT NULL AND udp.expires_at < DATETIME('now')
        THEN '🔴 Expired'
        WHEN udp.granted = 0
        THEN '🔴 Denied'
        ELSE '🟢 Active'
    END AS status
FROM acl_user_direct_perms udp
JOIN acl_permissions p ON udp.permission_id = p.id;

-- Role Summary Dashboard
CREATE VIEW IF NOT EXISTS vw_acl_role_summary AS
SELECT
    r.role_key,
    r.display_name,
    r.tier,
    COUNT(DISTINCT rp.permission_id) AS permission_count,
    COUNT(DISTINCT ur.user_id) AS user_count,
    CASE r.tier
        WHEN 'system' THEN '🔒'
        WHEN 'admin' THEN '👑'
        WHEN 'standard' THEN '👤'
        WHEN 'custom' THEN '🎨'
    END AS tier_icon,
    CASE
        WHEN r.is_active = 0 THEN '⚪ Disabled'
        WHEN COUNT(DISTINCT ur.user_id) = 0 THEN '🟡 No Users'
        ELSE '🟢 Active'
    END AS status
FROM acl_roles r
LEFT JOIN acl_role_permissions rp ON r.id = rp.role_id AND rp.granted = 1
LEFT JOIN acl_user_roles ur ON r.id = ur.role_id AND ur.is_active = 1
WHERE r.is_active = 1
GROUP BY r.id, r.role_key, r.display_name, r.tier;

-- Security Audit Dashboard
CREATE VIEW IF NOT EXISTS vw_acl_security_audit AS
SELECT
    DATE(timestamp) AS audit_date,
    event_type,
    result,
    COUNT(*) AS event_count,
    COUNT(DISTINCT user_id) AS unique_users,
    CASE result
        WHEN 'allowed' THEN '🟢'
        WHEN 'denied' THEN '🔴'
        WHEN 'error' THEN '🟡'
    END AS result_icon,
    CASE
        WHEN event_type = 'policy_violation' THEN '🚨 Policy Violation'
        WHEN result = 'denied' AND COUNT(*) > 10 THEN '⚠️ Suspicious'
        ELSE '✅ Normal'
    END AS alert_level
FROM acl_audit_log
WHERE timestamp >= DATE('now', '-30 days')
GROUP BY DATE(timestamp), event_type, result
ORDER BY audit_date DESC, event_count DESC;

-- API Key Status
CREATE VIEW IF NOT EXISTS vw_acl_api_key_status AS
SELECT
    ak.key_prefix,
    ak.name,
    ak.user_id,
    ak.rate_limit,
    CASE
        WHEN ak.is_active = 0 THEN '🔴 Revoked'
        WHEN ak.expires_at IS NOT NULL AND ak.expires_at < DATETIME('now')
        THEN '🔴 Expired'
        WHEN ak.last_used_at IS NULL THEN '🟡 Never Used'
        WHEN ak.last_used_at < DATETIME('now', '-30 days') THEN '🟡 Stale'
        ELSE '🟢 Active'
    END AS key_status,
    ak.last_used_at,
    ak.created_at
FROM acl_api_keys ak;

-- Session Overview
CREATE VIEW IF NOT EXISTS vw_acl_sessions AS
SELECT
    s.user_id,
    s.ip_address,
    s.mfa_verified,
    CASE
        WHEN s.is_active = 0 THEN '⚪ Ended'
        WHEN s.expires_at < DATETIME('now') THEN '🔴 Expired'
        WHEN s.last_activity_at < DATETIME('now', '-30 minutes') THEN '🟡 Idle'
        ELSE '🟢 Active'
    END AS session_status,
    s.last_activity_at,
    s.created_at
FROM acl_sessions s
ORDER BY s.last_activity_at DESC;

-- Sensitive Permissions Report
CREATE VIEW IF NOT EXISTS vw_acl_sensitive_perms AS
SELECT
    p.perm_key,
    p.display_name,
    p.resource,
    p.action,
    p.requires_mfa,
    COUNT(DISTINCT ur.user_id) AS users_with_access,
    CASE
        WHEN p.requires_mfa = 1 THEN '🔐 MFA Required'
        WHEN p.is_sensitive = 1 THEN '⚠️ Sensitive'
        ELSE '📋 Standard'
    END AS sensitivity_level
FROM acl_permissions p
LEFT JOIN acl_role_permissions rp ON p.id = rp.permission_id AND rp.granted = 1
LEFT JOIN acl_user_roles ur ON rp.role_id = ur.role_id AND ur.is_active = 1
WHERE p.is_sensitive = 1 OR p.requires_mfa = 1
GROUP BY p.id, p.perm_key, p.display_name, p.resource, p.action, p.requires_mfa
ORDER BY users_with_access DESC;
