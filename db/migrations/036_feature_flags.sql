-- ============================================================================
-- AXAR SQL — Feature Flag & Toggle System
-- From PRD.md: "Feature gating for progressive rollout and experimentation"
-- the character of your code. the character of you.
-- ============================================================================

-- 1. Feature Flags
CREATE TABLE IF NOT EXISTS feature_flags (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    description TEXT DEFAULT '',
    flag_type TEXT NOT NULL DEFAULT 'boolean' CHECK (flag_type IN (
        'boolean', 'percentage', 'user_list', 'segment', 'time_based',
        'environment', 'variant'
    )),
    status TEXT NOT NULL DEFAULT 'disabled' CHECK (status IN (
        'enabled', 'disabled', 'scheduled', 'gradual', 'archived'
    )),
    default_value TEXT DEFAULT 'false',
    rollout_percentage INTEGER DEFAULT 0 CHECK (rollout_percentage BETWEEN 0 AND 100),
    target_users TEXT DEFAULT '[]',
    target_segments TEXT DEFAULT '[]',
    environments TEXT DEFAULT '["development"]',
    start_date TEXT DEFAULT NULL,
    end_date TEXT DEFAULT NULL,
    owner TEXT DEFAULT '',
    tags TEXT DEFAULT '[]',
    metadata TEXT DEFAULT '{}',
    version INTEGER DEFAULT 1,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now'))
);

INSERT OR IGNORE INTO feature_flags (key, name, flag_type, status, rollout_percentage, owner, tags) VALUES
    ('dark_mode', 'Dark Mode UI', 'boolean', 'enabled', 100, 'ui_team', '["ui","theme"]'),
    ('new_scanner', 'New Scanner Engine', 'percentage', 'gradual', 25, 'scanner_team', '["scanner","beta"]'),
    ('ai_suggestions', 'AI Code Suggestions', 'segment', 'enabled', 100, 'ai_team', '["ai","premium"]'),
    ('v2_api', 'API v2 Gateway', 'environment', 'enabled', 100, 'api_team', '["api","migration"]'),
    ('export_csv', 'CSV Export Feature', 'boolean', 'enabled', 100, 'data_team', '["export","data"]'),
    ('ab_test_pricing', 'A/B Test Pricing Page', 'variant', 'enabled', 50, 'growth_team', '["experiment","pricing"]'),
    ('maintenance_mode', 'Maintenance Mode', 'boolean', 'disabled', 0, 'ops_team', '["ops","emergency"]'),
    ('beta_dashboard', 'Beta Dashboard', 'user_list', 'enabled', 100, 'ui_team', '["ui","beta"]'),
    ('rate_limit_v2', 'Rate Limiting v2', 'time_based', 'scheduled', 0, 'platform_team', '["platform","security"]'),
    ('telemetry_v3', 'Telemetry v3 Pipeline', 'percentage', 'gradual', 10, 'telemetry_team', '["telemetry","infra"]');

-- 2. Feature Flag Variants
CREATE TABLE IF NOT EXISTS flag_variants (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_id INTEGER NOT NULL,
    variant_key TEXT NOT NULL,
    variant_name TEXT NOT NULL,
    weight INTEGER DEFAULT 50,
    payload TEXT DEFAULT '{}',
    is_control INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (flag_id) REFERENCES feature_flags(id),
    UNIQUE(flag_id, variant_key)
);

INSERT OR IGNORE INTO flag_variants (flag_id, variant_key, variant_name, weight, is_control) VALUES
    (6, 'control', 'Original Pricing', 50, 1),
    (6, 'variant_a', 'Tiered Pricing', 25, 0),
    (6, 'variant_b', 'Flat Pricing', 25, 0);

-- 3. Feature Flag Evaluations (audit)
CREATE TABLE IF NOT EXISTS flag_evaluations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_id INTEGER NOT NULL,
    user_id TEXT NOT NULL,
    environment TEXT DEFAULT 'production',
    result TEXT NOT NULL,
    variant_key TEXT DEFAULT NULL,
    reason TEXT DEFAULT 'default',
    evaluated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (flag_id) REFERENCES feature_flags(id)
);

CREATE INDEX IF NOT EXISTS idx_fe_flag ON flag_evaluations(flag_id);
CREATE INDEX IF NOT EXISTS idx_fe_user ON flag_evaluations(user_id);
CREATE INDEX IF NOT EXISTS idx_fe_at ON flag_evaluations(evaluated_at);

-- 4. Feature Flag History (changes)
CREATE TABLE IF NOT EXISTS flag_history (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    flag_id INTEGER NOT NULL,
    changed_by TEXT NOT NULL,
    change_type TEXT NOT NULL CHECK (change_type IN (
        'created', 'enabled', 'disabled', 'rollout_changed', 'archived',
        'target_updated', 'variant_added', 'variant_removed', 'settings_changed'
    )),
    old_value TEXT DEFAULT '',
    new_value TEXT DEFAULT '',
    reason TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (flag_id) REFERENCES feature_flags(id)
);

-- 5. Feature Flag Dashboard View
CREATE VIEW IF NOT EXISTS vw_feature_flag_dashboard AS
SELECT
    ff.key,
    ff.name,
    ff.flag_type,
    CASE ff.status
        WHEN 'enabled' THEN '🟢 Enabled'
        WHEN 'disabled' THEN '⚪ Disabled'
        WHEN 'scheduled' THEN '📅 Scheduled'
        WHEN 'gradual' THEN '📈 Gradual (' || ff.rollout_percentage || '%)'
        WHEN 'archived' THEN '📦 Archived'
    END AS status_display,
    ff.rollout_percentage || '%' AS rollout,
    ff.owner,
    ff.environments,
    (SELECT COUNT(*) FROM flag_evaluations fe
     WHERE fe.flag_id = ff.id AND fe.evaluated_at > DATETIME('now', '-24 hours')) AS evals_24h,
    (SELECT COUNT(*) FROM flag_variants fv WHERE fv.flag_id = ff.id) AS variant_count,
    (SELECT COUNT(*) FROM flag_history fh WHERE fh.flag_id = ff.id) AS change_count,
    ff.version,
    ff.updated_at
FROM feature_flags ff
WHERE ff.status != 'archived'
ORDER BY
    CASE ff.status WHEN 'enabled' THEN 0 WHEN 'gradual' THEN 1
         WHEN 'scheduled' THEN 2 WHEN 'disabled' THEN 3 ELSE 4 END;

-- 6. Rollout Progress View
CREATE VIEW IF NOT EXISTS vw_rollout_progress AS
SELECT
    ff.key,
    ff.name,
    ff.rollout_percentage,
    COUNT(DISTINCT fe.user_id) AS unique_users_exposed,
    COUNT(fe.id) AS total_evaluations,
    COUNT(CASE WHEN fe.result = 'true' THEN 1 END) AS enabled_evaluations,
    COUNT(CASE WHEN fe.result = 'false' THEN 1 END) AS disabled_evaluations,
    CASE
        WHEN ff.rollout_percentage = 100 THEN '🟢 Full Rollout'
        WHEN ff.rollout_percentage >= 75 THEN '🟡 Final Stage'
        WHEN ff.rollout_percentage >= 50 THEN '🔵 Expanding'
        WHEN ff.rollout_percentage >= 25 THEN '🟠 Early Stage'
        WHEN ff.rollout_percentage > 0 THEN '🔴 Canary'
        ELSE '⚪ Not Started'
    END AS stage,
    ff.owner,
    ff.updated_at
FROM feature_flags ff
LEFT JOIN flag_evaluations fe ON fe.flag_id = ff.id
WHERE ff.flag_type IN ('percentage', 'variant') AND ff.status IN ('enabled', 'gradual')
GROUP BY ff.id
ORDER BY ff.rollout_percentage;

-- 7. Experiment Results View
CREATE VIEW IF NOT EXISTS vw_experiment_results AS
SELECT
    ff.key AS experiment,
    ff.name,
    fv.variant_key,
    fv.variant_name,
    fv.weight || '%' AS weight,
    fv.is_control,
    COUNT(fe.id) AS evaluations,
    COUNT(DISTINCT fe.user_id) AS unique_users,
    CASE fv.is_control
        WHEN 1 THEN '🎯 Control'
        ELSE '🧪 Variant'
    END AS variant_type
FROM feature_flags ff
JOIN flag_variants fv ON fv.flag_id = ff.id
LEFT JOIN flag_evaluations fe ON fe.flag_id = ff.id AND fe.variant_key = fv.variant_key
WHERE ff.flag_type = 'variant'
GROUP BY ff.id, fv.id
ORDER BY ff.key, fv.is_control DESC, fv.weight DESC;

-- 8. Flag Change Timeline View
CREATE VIEW IF NOT EXISTS vw_flag_change_timeline AS
SELECT
    ff.key,
    ff.name,
    fh.change_type,
    CASE fh.change_type
        WHEN 'created' THEN '🆕'
        WHEN 'enabled' THEN '🟢'
        WHEN 'disabled' THEN '⚪'
        WHEN 'rollout_changed' THEN '📈'
        WHEN 'archived' THEN '📦'
        WHEN 'target_updated' THEN '🎯'
        WHEN 'variant_added' THEN '🧪'
        WHEN 'settings_changed' THEN '⚙️'
        ELSE '📝'
    END AS change_icon,
    fh.changed_by,
    fh.old_value,
    fh.new_value,
    fh.reason,
    fh.created_at AS changed_at
FROM flag_history fh
JOIN feature_flags ff ON ff.id = fh.flag_id
ORDER BY fh.created_at DESC;
