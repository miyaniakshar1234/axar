-- ============================================================================
-- AXAR SQL — Feature Flags & Progressive Rollout System
-- From PRD.md: "Controlled feature deployment with gradual rollout"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Feature Flag Definitions
CREATE TABLE IF NOT EXISTS feature_flags (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL DEFAULT '',
    description TEXT DEFAULT '',
    category TEXT NOT NULL DEFAULT 'general' CHECK (category IN (
        'general', 'ui', 'api', 'security', 'performance',
        'experiment', 'beta', 'internal', 'deprecated'
    )),
    flag_type TEXT NOT NULL DEFAULT 'boolean' CHECK (flag_type IN (
        'boolean', 'percentage', 'user_list', 'group', 'time_based', 'variant'
    )),
    default_value TEXT DEFAULT 'false',
    is_enabled INTEGER DEFAULT 0,
    rollout_percentage INTEGER DEFAULT 0 CHECK (rollout_percentage BETWEEN 0 AND 100),
    owner TEXT DEFAULT '',
    jira_ticket TEXT DEFAULT '',
    stale_after_days INTEGER DEFAULT 90,
    metadata TEXT DEFAULT '{}',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT DEFAULT NULL
);

INSERT OR IGNORE INTO feature_flags (key, name, category, flag_type, is_enabled, rollout_percentage) VALUES
    ('dark_mode', 'Dark Mode Theme', 'ui', 'boolean', 1, 100),
    ('new_dashboard', 'Redesigned Dashboard', 'ui', 'percentage', 1, 25),
    ('api_v2', 'API Version 2', 'api', 'percentage', 1, 50),
    ('enhanced_security', 'Enhanced Security Checks', 'security', 'boolean', 1, 100),
    ('perf_cache', 'Performance Cache Layer', 'performance', 'boolean', 0, 0),
    ('ab_checkout', 'A/B Checkout Flow', 'experiment', 'variant', 1, 30),
    ('beta_scanner', 'Beta Scanner Engine', 'beta', 'user_list', 1, 0),
    ('legacy_api', 'Legacy API Endpoints', 'deprecated', 'boolean', 1, 100),
    ('rate_limiting_v2', 'Advanced Rate Limiting', 'api', 'percentage', 1, 10),
    ('auto_backup', 'Automated Backup System', 'general', 'time_based', 1, 100),
    ('tui_animations', 'TUI Micro-Animations', 'ui', 'boolean', 0, 0),
    ('plugin_sandbox', 'Plugin Sandbox Mode', 'security', 'boolean', 1, 100);

-- 2. Feature Flag Variants (for A/B testing)
CREATE TABLE IF NOT EXISTS flag_variants (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_id INTEGER NOT NULL,
    variant_key TEXT NOT NULL,
    variant_name TEXT DEFAULT '',
    weight INTEGER DEFAULT 1,
    payload TEXT DEFAULT '{}',
    is_control INTEGER DEFAULT 0,
    FOREIGN KEY (flag_id) REFERENCES feature_flags(id),
    UNIQUE(flag_id, variant_key)
);

INSERT OR IGNORE INTO flag_variants (flag_id, variant_key, variant_name, weight, is_control) VALUES
    (6, 'control', 'Original Checkout', 50, 1),
    (6, 'variant_a', 'Single-Page Checkout', 25, 0),
    (6, 'variant_b', 'Express Checkout', 25, 0);

-- 3. User Flag Overrides
CREATE TABLE IF NOT EXISTS flag_user_overrides (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_id INTEGER NOT NULL,
    user_id TEXT NOT NULL,
    override_value TEXT NOT NULL,
    reason TEXT DEFAULT '',
    created_by TEXT DEFAULT 'system',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    expires_at TEXT DEFAULT NULL,
    FOREIGN KEY (flag_id) REFERENCES feature_flags(id),
    UNIQUE(flag_id, user_id)
);

-- 4. Flag Evaluation Log
CREATE TABLE IF NOT EXISTS flag_evaluations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_key TEXT NOT NULL,
    user_id TEXT DEFAULT '',
    evaluated_value TEXT NOT NULL,
    variant_key TEXT DEFAULT NULL,
    source TEXT DEFAULT 'rule' CHECK (source IN ('default','override','rule','percentage','variant','time')),
    context TEXT DEFAULT '{}',
    evaluated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_flag_eval_key ON flag_evaluations(flag_key);
CREATE INDEX IF NOT EXISTS idx_flag_eval_user ON flag_evaluations(user_id);
CREATE INDEX IF NOT EXISTS idx_flag_eval_time ON flag_evaluations(evaluated_at);

-- 5. Flag Change History
CREATE TABLE IF NOT EXISTS flag_change_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_key TEXT NOT NULL,
    field_changed TEXT NOT NULL,
    old_value TEXT,
    new_value TEXT,
    changed_by TEXT DEFAULT 'system',
    reason TEXT DEFAULT '',
    changed_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

CREATE INDEX IF NOT EXISTS idx_flag_history_key ON flag_change_history(flag_key);

-- 6. Active Flags Dashboard View
CREATE VIEW IF NOT EXISTS vw_feature_flags_dashboard AS
SELECT
    ff.key,
    ff.name,
    ff.category,
    ff.flag_type,
    CASE WHEN ff.is_enabled = 1 THEN '🟢 ON' ELSE '🔴 OFF' END AS status,
    ff.rollout_percentage || '%' AS rollout,
    ff.owner,
    (SELECT COUNT(*) FROM flag_user_overrides fuo WHERE fuo.flag_id = ff.id)
        AS override_count,
    (SELECT COUNT(*) FROM flag_evaluations fe
     WHERE fe.flag_key = ff.key AND fe.evaluated_at > DATETIME('now', '-24 hours'))
        AS evals_24h,
    (SELECT COUNT(DISTINCT fe2.user_id) FROM flag_evaluations fe2
     WHERE fe2.flag_key = ff.key AND fe2.evaluated_at > DATETIME('now', '-7 days'))
        AS unique_users_7d,
    CASE
        WHEN ff.expires_at IS NOT NULL AND DATETIME('now') > ff.expires_at
        THEN '⚠️ EXPIRED'
        WHEN ff.category = 'deprecated' THEN '🗑️ DEPRECATED'
        WHEN JULIANDAY('now') - JULIANDAY(ff.updated_at) > ff.stale_after_days
        THEN '🟡 STALE'
        ELSE '✅ ACTIVE'
    END AS health,
    ROUND(JULIANDAY('now') - JULIANDAY(ff.created_at), 0) || ' days' AS age,
    (SELECT COUNT(*) FROM flag_variants fv WHERE fv.flag_id = ff.id) AS variants
FROM feature_flags ff
ORDER BY
    CASE ff.category
        WHEN 'security' THEN 0 WHEN 'api' THEN 1
        WHEN 'performance' THEN 2 WHEN 'ui' THEN 3
        ELSE 4
    END,
    ff.key;

-- 7. Rollout Progress View
CREATE VIEW IF NOT EXISTS vw_rollout_progress AS
SELECT
    ff.key,
    ff.name,
    ff.rollout_percentage AS current_pct,
    CASE
        WHEN ff.rollout_percentage = 0 THEN '⬜⬜⬜⬜⬜ 0%'
        WHEN ff.rollout_percentage <= 25 THEN '🟩⬜⬜⬜⬜ ' || ff.rollout_percentage || '%'
        WHEN ff.rollout_percentage <= 50 THEN '🟩🟩⬜⬜⬜ ' || ff.rollout_percentage || '%'
        WHEN ff.rollout_percentage <= 75 THEN '🟩🟩🟩⬜⬜ ' || ff.rollout_percentage || '%'
        WHEN ff.rollout_percentage < 100 THEN '🟩🟩🟩🟩⬜ ' || ff.rollout_percentage || '%'
        ELSE '🟩🟩🟩🟩🟩 100%'
    END AS progress_bar,
    (SELECT COUNT(*) FROM flag_change_history fch
     WHERE fch.flag_key = ff.key AND fch.field_changed = 'rollout_percentage')
        AS rollout_changes,
    CASE
        WHEN ff.rollout_percentage = 100 THEN 'Full rollout — consider cleanup'
        WHEN ff.rollout_percentage >= 75 THEN 'Nearly complete — monitor metrics'
        WHEN ff.rollout_percentage >= 25 THEN 'In progress — watch for issues'
        WHEN ff.rollout_percentage > 0 THEN 'Early rollout — canary phase'
        ELSE 'Not started'
    END AS recommendation
FROM feature_flags ff
WHERE ff.flag_type IN ('percentage', 'variant')
ORDER BY ff.rollout_percentage DESC;

-- 8. Experiment Results View
CREATE VIEW IF NOT EXISTS vw_experiment_results AS
SELECT
    ff.key AS experiment,
    fv.variant_key,
    fv.variant_name,
    fv.weight AS target_weight,
    fv.is_control,
    COUNT(fe.id) AS evaluations,
    ROUND(
        CAST(COUNT(fe.id) AS REAL) /
        NULLIF((SELECT COUNT(*) FROM flag_evaluations fe2 WHERE fe2.flag_key = ff.key), 0) * 100,
        1
    ) AS actual_pct,
    CASE WHEN fv.is_control = 1 THEN '📊 Control' ELSE '🔬 Variant' END AS type_label
FROM feature_flags ff
JOIN flag_variants fv ON fv.flag_id = ff.id
LEFT JOIN flag_evaluations fe ON fe.flag_key = ff.key AND fe.variant_key = fv.variant_key
WHERE ff.flag_type = 'variant'
GROUP BY ff.key, fv.variant_key
ORDER BY ff.key, fv.is_control DESC, fv.variant_key;

-- 9. Stale Flags Alert View
CREATE VIEW IF NOT EXISTS vw_stale_flags AS
SELECT
    ff.key, ff.name, ff.category, ff.owner,
    ROUND(JULIANDAY('now') - JULIANDAY(ff.updated_at), 0) AS days_since_update,
    ff.stale_after_days AS threshold,
    CASE
        WHEN ff.category = 'deprecated' THEN '🗑️ Remove deprecated flag'
        WHEN ff.rollout_percentage = 100 THEN '✂️ Fully rolled out — clean up flag'
        WHEN ff.rollout_percentage = 0 AND ff.is_enabled = 0 THEN '🧹 Disabled and unused — delete'
        ELSE '📋 Review and decide'
    END AS action
FROM feature_flags ff
WHERE JULIANDAY('now') - JULIANDAY(ff.updated_at) > ff.stale_after_days
   OR ff.category = 'deprecated'
   OR (ff.expires_at IS NOT NULL AND DATETIME('now') > ff.expires_at)
ORDER BY days_since_update DESC;

-- 10. Auto-update timestamp trigger
CREATE TRIGGER IF NOT EXISTS trg_flag_updated
AFTER UPDATE ON feature_flags
BEGIN
    UPDATE feature_flags SET updated_at = DATETIME('now') WHERE id = NEW.id;
END;
