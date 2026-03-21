-- ============================================================================
-- AXAR SQL — Project Timeline Analytics & Activity Intelligence
-- From PRD.md: "Activity tracking, timeline analysis, trend detection"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Activity Timeline
-- ============================================================================

CREATE TABLE IF NOT EXISTS activity_timeline (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    event_type TEXT NOT NULL CHECK (event_type IN (
        'file_created', 'file_modified', 'file_deleted',
        'commit', 'branch_created', 'branch_merged',
        'build_start', 'build_success', 'build_failure',
        'deploy', 'rollback', 'incident',
        'scan_complete', 'backup_complete', 'test_run',
        'dependency_update', 'config_change', 'permission_change'
    )),
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    actor TEXT DEFAULT 'system',
    details TEXT DEFAULT '{}',
    impact_score REAL DEFAULT 0.0,
    tags TEXT DEFAULT '[]',
    related_files TEXT DEFAULT '[]',
    parent_event_id INTEGER DEFAULT NULL,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    duration_ms INTEGER DEFAULT 0,
    FOREIGN KEY (project_id) REFERENCES projects(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_timeline_project ON activity_timeline(project_id, created_at);
CREATE INDEX IF NOT EXISTS idx_timeline_type ON activity_timeline(event_type);
CREATE INDEX IF NOT EXISTS idx_timeline_actor ON activity_timeline(actor);
CREATE INDEX IF NOT EXISTS idx_timeline_impact ON activity_timeline(impact_score);

-- ============================================================================
-- 2. Code Velocity Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS code_velocity (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    period_start TEXT NOT NULL,
    period_end TEXT NOT NULL,
    period_type TEXT NOT NULL CHECK (period_type IN ('hourly', 'daily', 'weekly', 'monthly')),
    lines_added INTEGER DEFAULT 0,
    lines_removed INTEGER DEFAULT 0,
    lines_modified INTEGER DEFAULT 0,
    files_changed INTEGER DEFAULT 0,
    commits INTEGER DEFAULT 0,
    authors INTEGER DEFAULT 0,
    churn_rate REAL DEFAULT 0.0,
    productivity_score REAL DEFAULT 0.0,
    complexity_delta REAL DEFAULT 0.0,
    test_coverage_delta REAL DEFAULT 0.0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_velocity_project ON code_velocity(project_id, period_start);
CREATE INDEX IF NOT EXISTS idx_velocity_period ON code_velocity(period_type);

-- ============================================================================
-- 3. Developer Contribution Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS developer_contribution (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    developer_name TEXT NOT NULL,
    period_date TEXT NOT NULL,
    commits INTEGER DEFAULT 0,
    lines_added INTEGER DEFAULT 0,
    lines_removed INTEGER DEFAULT 0,
    files_touched INTEGER DEFAULT 0,
    reviews_done INTEGER DEFAULT 0,
    issues_closed INTEGER DEFAULT 0,
    bugs_introduced INTEGER DEFAULT 0,
    bugs_fixed INTEGER DEFAULT 0,
    primary_language TEXT DEFAULT '',
    expertise_areas TEXT DEFAULT '[]',
    contribution_score REAL DEFAULT 0.0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_contrib_developer ON developer_contribution(developer_name);
CREATE INDEX IF NOT EXISTS idx_contrib_period ON developer_contribution(period_date);

-- ============================================================================
-- 4. Trend Analysis Views
-- ============================================================================

-- Daily activity summary with trend indicators
CREATE VIEW IF NOT EXISTS vw_daily_activity_summary AS
WITH daily_counts AS (
    SELECT
        DATE(created_at) AS activity_date,
        event_type,
        COUNT(*) AS event_count,
        AVG(impact_score) AS avg_impact,
        SUM(duration_ms) AS total_duration_ms
    FROM activity_timeline
    WHERE created_at >= DATE('now', '-90 days')
    GROUP BY DATE(created_at), event_type
),
daily_totals AS (
    SELECT
        activity_date,
        SUM(event_count) AS total_events,
        AVG(avg_impact) AS daily_avg_impact,
        SUM(total_duration_ms) AS daily_total_ms
    FROM daily_counts
    GROUP BY activity_date
),
with_lag AS (
    SELECT
        *,
        LAG(total_events, 1) OVER (ORDER BY activity_date) AS prev_day_events,
        LAG(total_events, 7) OVER (ORDER BY activity_date) AS prev_week_events,
        AVG(total_events) OVER (
            ORDER BY activity_date 
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS moving_avg_7d
    FROM daily_totals
)
SELECT
    activity_date,
    total_events,
    daily_avg_impact,
    daily_total_ms,
    moving_avg_7d,
    CASE
        WHEN prev_day_events IS NOT NULL AND prev_day_events > 0
        THEN ROUND((CAST(total_events - prev_day_events AS REAL) / prev_day_events) * 100, 1)
        ELSE 0
    END AS day_over_day_pct,
    CASE
        WHEN prev_week_events IS NOT NULL AND prev_week_events > 0
        THEN ROUND((CAST(total_events - prev_week_events AS REAL) / prev_week_events) * 100, 1)
        ELSE 0
    END AS week_over_week_pct,
    CASE
        WHEN total_events > moving_avg_7d * 1.5 THEN '📈 SPIKE'
        WHEN total_events < moving_avg_7d * 0.5 THEN '📉 DROP'
        WHEN total_events > moving_avg_7d * 1.1 THEN '↗️ RISING'
        WHEN total_events < moving_avg_7d * 0.9 THEN '↘️ FALLING'
        ELSE '➡️ STABLE'
    END AS trend
FROM with_lag
ORDER BY activity_date DESC;

-- ============================================================================
-- 5. Velocity Heat Map
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_velocity_heatmap AS
WITH hourly_activity AS (
    SELECT
        CAST(STRFTIME('%w', created_at) AS INTEGER) AS day_of_week,
        CAST(STRFTIME('%H', created_at) AS INTEGER) AS hour_of_day,
        COUNT(*) AS activity_count,
        AVG(impact_score) AS avg_impact
    FROM activity_timeline
    WHERE created_at >= DATE('now', '-30 days')
    GROUP BY day_of_week, hour_of_day
),
max_activity AS (
    SELECT MAX(activity_count) AS max_count FROM hourly_activity
)
SELECT
    CASE day_of_week
        WHEN 0 THEN 'Sunday'
        WHEN 1 THEN 'Monday'
        WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday'
        WHEN 4 THEN 'Thursday'
        WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
    END AS day_name,
    hour_of_day,
    activity_count,
    avg_impact,
    CASE
        WHEN activity_count >= (SELECT max_count FROM max_activity) * 0.8 THEN '🟥'
        WHEN activity_count >= (SELECT max_count FROM max_activity) * 0.6 THEN '🟧'
        WHEN activity_count >= (SELECT max_count FROM max_activity) * 0.4 THEN '🟨'
        WHEN activity_count >= (SELECT max_count FROM max_activity) * 0.2 THEN '🟩'
        ELSE '⬜'
    END AS heat_level
FROM hourly_activity
ORDER BY day_of_week, hour_of_day;

-- ============================================================================
-- 6. Productivity Scoring
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_productivity_scores AS
WITH weekly_stats AS (
    SELECT
        project_id,
        STRFTIME('%Y-W%W', period_start) AS week,
        SUM(lines_added) AS total_added,
        SUM(lines_removed) AS total_removed,
        SUM(commits) AS total_commits,
        AVG(churn_rate) AS avg_churn,
        AVG(complexity_delta) AS avg_complexity,
        AVG(test_coverage_delta) AS avg_test_delta
    FROM code_velocity
    WHERE period_type = 'daily'
    GROUP BY project_id, STRFTIME('%Y-W%W', period_start)
),
scored AS (
    SELECT
        *,
        -- Net productivity: additions minus churn
        total_added - (total_removed * 0.3) AS net_productivity,
        -- Quality score: test coverage improvement and low complexity
        CASE
            WHEN avg_test_delta > 0 AND avg_complexity < 0 THEN 90
            WHEN avg_test_delta > 0 THEN 75
            WHEN avg_complexity < 0 THEN 65
            WHEN avg_churn < 0.3 THEN 55
            ELSE 40
        END AS quality_score,
        -- Volume tier
        CASE
            WHEN total_commits > 50 THEN 'HIGH VOLUME'
            WHEN total_commits > 20 THEN 'MODERATE'
            WHEN total_commits > 5 THEN 'NORMAL'
            ELSE 'LOW'
        END AS volume_tier
    FROM weekly_stats
)
SELECT
    project_id,
    week,
    total_added,
    total_removed,
    total_commits,
    ROUND(avg_churn, 2) AS avg_churn,
    ROUND(net_productivity, 0) AS net_productivity,
    quality_score,
    volume_tier,
    ROUND((net_productivity * 0.4 + quality_score * 0.6), 1) AS overall_score
FROM scored
ORDER BY week DESC, project_id;

-- ============================================================================
-- 7. Automated Velocity Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_update_daily_velocity
AFTER INSERT ON activity_timeline
WHEN NEW.event_type IN ('file_created', 'file_modified', 'file_deleted', 'commit')
BEGIN
    INSERT INTO code_velocity (
        project_id, period_start, period_end, period_type,
        lines_added, lines_modified, files_changed, commits
    )
    VALUES (
        NEW.project_id,
        DATE(NEW.created_at),
        DATE(NEW.created_at, '+1 day'),
        'daily',
        CASE WHEN NEW.event_type = 'file_created' THEN
            CAST(JSON_EXTRACT(NEW.details, '$.lines') AS INTEGER)
        ELSE 0 END,
        CASE WHEN NEW.event_type = 'file_modified' THEN
            CAST(JSON_EXTRACT(NEW.details, '$.lines_changed') AS INTEGER)
        ELSE 0 END,
        1,
        CASE WHEN NEW.event_type = 'commit' THEN 1 ELSE 0 END
    )
    ON CONFLICT DO NOTHING;
END;

-- ============================================================================
-- 8. Project Health Timeline
-- ============================================================================

CREATE TABLE IF NOT EXISTS project_health_snapshot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    health_score REAL NOT NULL,
    code_quality REAL DEFAULT 0.0,
    test_coverage REAL DEFAULT 0.0,
    dependency_health REAL DEFAULT 0.0,
    security_score REAL DEFAULT 0.0,
    documentation_score REAL DEFAULT 0.0,
    build_stability REAL DEFAULT 0.0,
    details TEXT DEFAULT '{}',
    snapshot_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_health_snap ON project_health_snapshot(project_id, snapshot_at);

-- Health trend analysis
CREATE VIEW IF NOT EXISTS vw_health_trends AS
WITH ranked AS (
    SELECT
        project_id,
        health_score,
        code_quality,
        test_coverage,
        security_score,
        snapshot_at,
        ROW_NUMBER() OVER (PARTITION BY project_id ORDER BY snapshot_at DESC) AS rn,
        LAG(health_score) OVER (PARTITION BY project_id ORDER BY snapshot_at) AS prev_score,
        AVG(health_score) OVER (
            PARTITION BY project_id
            ORDER BY snapshot_at
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS moving_avg
    FROM project_health_snapshot
)
SELECT
    project_id,
    health_score AS current_score,
    prev_score,
    ROUND(moving_avg, 1) AS avg_7_snapshots,
    CASE
        WHEN prev_score IS NULL THEN 'NEW'
        WHEN health_score > prev_score + 5 THEN '📈 IMPROVING'
        WHEN health_score < prev_score - 5 THEN '📉 DECLINING'
        ELSE '➡️ STABLE'
    END AS trend,
    CASE
        WHEN health_score >= 90 THEN 'A'
        WHEN health_score >= 80 THEN 'B'
        WHEN health_score >= 70 THEN 'C'
        WHEN health_score >= 60 THEN 'D'
        ELSE 'F'
    END AS grade,
    code_quality,
    test_coverage,
    security_score,
    snapshot_at
FROM ranked
WHERE rn = 1
ORDER BY health_score DESC;

-- ============================================================================
-- 9. Milestone Tracker
-- ============================================================================

CREATE TABLE IF NOT EXISTS project_milestone (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    milestone_type TEXT NOT NULL DEFAULT 'feature' CHECK (milestone_type IN (
        'feature', 'release', 'sprint', 'deadline', 'review', 'launch'
    )),
    status TEXT NOT NULL DEFAULT 'planned' CHECK (status IN (
        'planned', 'in_progress', 'completed', 'delayed', 'cancelled'
    )),
    target_date TEXT DEFAULT NULL,
    completed_date TEXT DEFAULT NULL,
    progress_pct REAL DEFAULT 0.0,
    blockers TEXT DEFAULT '[]',
    dependencies TEXT DEFAULT '[]',
    assigned_to TEXT DEFAULT '',
    priority INTEGER DEFAULT 3 CHECK (priority BETWEEN 1 AND 5),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_milestone_project ON project_milestone(project_id);
CREATE INDEX IF NOT EXISTS idx_milestone_status ON project_milestone(status);

-- Milestone dashboard
CREATE VIEW IF NOT EXISTS vw_milestone_dashboard AS
SELECT
    pm.project_id,
    pm.title,
    pm.milestone_type,
    pm.status,
    pm.progress_pct,
    pm.target_date,
    pm.completed_date,
    pm.priority,
    CASE pm.status
        WHEN 'completed' THEN '✅'
        WHEN 'in_progress' THEN '🔵'
        WHEN 'planned' THEN '⚪'
        WHEN 'delayed' THEN '🟡'
        WHEN 'cancelled' THEN '🔴'
    END AS status_icon,
    CASE
        WHEN pm.status = 'completed' THEN 'DONE'
        WHEN pm.target_date IS NULL THEN 'NO DATE'
        WHEN pm.target_date < DATE('now') AND pm.status != 'completed' THEN '🔴 OVERDUE'
        WHEN pm.target_date < DATE('now', '+7 days') THEN '🟡 DUE SOON'
        ELSE '🟢 ON TRACK'
    END AS urgency,
    CASE
        WHEN pm.target_date IS NOT NULL AND pm.status != 'completed'
        THEN CAST(JULIANDAY(pm.target_date) - JULIANDAY('now') AS INTEGER)
        ELSE NULL
    END AS days_remaining
FROM project_milestone pm
ORDER BY
    CASE pm.status
        WHEN 'in_progress' THEN 0
        WHEN 'delayed' THEN 1
        WHEN 'planned' THEN 2
        WHEN 'completed' THEN 3
        WHEN 'cancelled' THEN 4
    END,
    pm.priority,
    pm.target_date;

-- ============================================================================
-- 10. Comprehensive Activity Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_activity_dashboard AS
SELECT
    -- Timeline metrics
    (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-24 hours')) AS events_24h,
    (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-7 days')) AS events_7d,
    (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-30 days')) AS events_30d,

    -- Event type breakdown (24h)
    (SELECT COUNT(*) FROM activity_timeline WHERE event_type IN ('file_created', 'file_modified', 'file_deleted') AND created_at >= DATE('now', '-24 hours')) AS file_ops_24h,
    (SELECT COUNT(*) FROM activity_timeline WHERE event_type = 'commit' AND created_at >= DATE('now', '-24 hours')) AS commits_24h,
    (SELECT COUNT(*) FROM activity_timeline WHERE event_type IN ('build_start', 'build_success', 'build_failure') AND created_at >= DATE('now', '-24 hours')) AS builds_24h,

    -- Velocity metrics
    (SELECT SUM(lines_added) FROM code_velocity WHERE period_start >= DATE('now', '-7 days')) AS lines_added_7d,
    (SELECT SUM(lines_removed) FROM code_velocity WHERE period_start >= DATE('now', '-7 days')) AS lines_removed_7d,
    (SELECT SUM(commits) FROM code_velocity WHERE period_start >= DATE('now', '-7 days')) AS commits_7d,

    -- Health metrics
    (SELECT ROUND(AVG(health_score), 1) FROM project_health_snapshot WHERE snapshot_at >= DATE('now', '-24 hours')) AS avg_health_24h,

    -- Milestone metrics
    (SELECT COUNT(*) FROM project_milestone WHERE status = 'in_progress') AS active_milestones,
    (SELECT COUNT(*) FROM project_milestone WHERE status != 'completed' AND target_date < DATE('now')) AS overdue_milestones,
    (SELECT COUNT(*) FROM project_milestone WHERE status = 'completed' AND completed_date >= DATE('now', '-30 days')) AS completed_30d,

    -- Contributor metrics (30d)
    (SELECT COUNT(DISTINCT developer_name) FROM developer_contribution WHERE period_date >= DATE('now', '-30 days')) AS active_devs_30d,
    (SELECT SUM(commits) FROM developer_contribution WHERE period_date >= DATE('now', '-30 days')) AS total_commits_30d,

    -- Overall activity grade
    CASE
        WHEN (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-24 hours')) > 100 THEN 'A - Very Active'
        WHEN (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-24 hours')) > 50 THEN 'B - Active'
        WHEN (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-24 hours')) > 20 THEN 'C - Moderate'
        WHEN (SELECT COUNT(*) FROM activity_timeline WHERE created_at >= DATE('now', '-24 hours')) > 5 THEN 'D - Low'
        ELSE 'F - Inactive'
    END AS activity_grade;
