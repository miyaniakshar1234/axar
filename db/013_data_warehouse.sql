-- ============================================================================
-- AXAR SQL — Data Warehouse Views & Complex Analytics
-- From PRD.md: "Comprehensive analytics and developer intelligence"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Cross-Project Language Matrix (pivots language distribution)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_language_matrix AS
WITH lang_counts AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        pf.detected_language,
        COUNT(*) AS file_count,
        SUM(pf.line_count) AS total_lines,
        SUM(pf.size_bytes) AS total_bytes
    FROM project p
    JOIN project_file pf ON pf.project_id = p.id
    WHERE pf.detected_language IS NOT NULL
      AND pf.detected_language != ''
    GROUP BY p.id, p.name, pf.detected_language
),
ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY project_id
            ORDER BY total_lines DESC
        ) AS lang_rank,
        SUM(total_lines) OVER (PARTITION BY project_id) AS project_total_lines
    FROM lang_counts
)
SELECT
    project_name,
    detected_language,
    file_count,
    total_lines,
    total_bytes,
    lang_rank,
    ROUND(100.0 * total_lines / NULLIF(project_total_lines, 0), 1) AS pct_of_project,
    CASE
        WHEN lang_rank = 1 THEN 'PRIMARY'
        WHEN lang_rank = 2 THEN 'SECONDARY'
        WHEN lang_rank <= 5 THEN 'SUPPORTING'
        ELSE 'MINOR'
    END AS language_role
FROM ranked
ORDER BY project_name, lang_rank;

-- ============================================================================
-- 2. Project Health Trend Analysis (over time)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_health_trend AS
WITH daily_stats AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        DATE(ae.created_at) AS activity_date,
        COUNT(*) AS activities,
        SUM(CASE WHEN ae.event_type = 'file_modified' THEN 1 ELSE 0 END) AS modifications,
        SUM(CASE WHEN ae.event_type = 'file_created' THEN 1 ELSE 0 END) AS creations,
        SUM(CASE WHEN ae.event_type = 'file_deleted' THEN 1 ELSE 0 END) AS deletions
    FROM project p
    LEFT JOIN activity_event ae ON ae.project_id = p.id
    WHERE ae.created_at >= DATE('now', '-90 days')
    GROUP BY p.id, p.name, DATE(ae.created_at)
),
windowed AS (
    SELECT *,
        AVG(activities) OVER (
            PARTITION BY project_id
            ORDER BY activity_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS rolling_7d_avg,
        SUM(activities) OVER (
            PARTITION BY project_id
            ORDER BY activity_date
            ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
        ) AS rolling_30d_total,
        LAG(activities, 7) OVER (
            PARTITION BY project_id
            ORDER BY activity_date
        ) AS prev_week_activities,
        NTILE(4) OVER (
            PARTITION BY project_id
            ORDER BY activities
        ) AS activity_quartile
    FROM daily_stats
)
SELECT
    project_name,
    activity_date,
    activities,
    modifications,
    creations,
    deletions,
    ROUND(rolling_7d_avg, 1) AS rolling_7d_avg,
    rolling_30d_total,
    CASE
        WHEN prev_week_activities IS NOT NULL AND prev_week_activities > 0
        THEN ROUND(100.0 * (activities - prev_week_activities) / prev_week_activities, 1)
        ELSE NULL
    END AS wow_change_pct,
    CASE activity_quartile
        WHEN 4 THEN 'PEAK'
        WHEN 3 THEN 'ABOVE_AVG'
        WHEN 2 THEN 'BELOW_AVG'
        WHEN 1 THEN 'LOW'
    END AS activity_tier
FROM windowed
ORDER BY project_name, activity_date;

-- ============================================================================
-- 3. Developer Velocity Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_developer_velocity AS
WITH weekly_velocity AS (
    SELECT
        ds.developer_name,
        strftime('%Y-W%W', ds.stat_date) AS week_label,
        SUM(ds.lines_added) AS lines_added,
        SUM(ds.lines_removed) AS lines_removed,
        SUM(ds.lines_added - ds.lines_removed) AS net_lines,
        SUM(ds.commits) AS commits,
        COUNT(DISTINCT ds.stat_date) AS active_days,
        GROUP_CONCAT(DISTINCT ds.primary_language) AS languages_used
    FROM developer_stat ds
    GROUP BY ds.developer_name, strftime('%Y-W%W', ds.stat_date)
),
velocity_metrics AS (
    SELECT *,
        CASE WHEN active_days > 0
            THEN ROUND(1.0 * net_lines / active_days, 1)
            ELSE 0
        END AS lines_per_day,
        CASE WHEN commits > 0
            THEN ROUND(1.0 * (lines_added + lines_removed) / commits, 1)
            ELSE 0
        END AS churn_per_commit,
        LAG(net_lines) OVER (
            PARTITION BY developer_name
            ORDER BY week_label
        ) AS prev_week_net,
        AVG(net_lines) OVER (
            PARTITION BY developer_name
            ORDER BY week_label
            ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
        ) AS rolling_4w_avg,
        RANK() OVER (
            PARTITION BY week_label
            ORDER BY net_lines DESC
        ) AS weekly_rank
    FROM weekly_velocity
)
SELECT
    developer_name,
    week_label,
    lines_added,
    lines_removed,
    net_lines,
    commits,
    active_days,
    languages_used,
    lines_per_day,
    churn_per_commit,
    ROUND(rolling_4w_avg, 1) AS rolling_4w_avg,
    weekly_rank,
    CASE
        WHEN net_lines > COALESCE(prev_week_net, 0) * 1.5 THEN 'ACCELERATING'
        WHEN net_lines > COALESCE(prev_week_net, 0) THEN 'STEADY'
        WHEN net_lines > 0 THEN 'SLOWING'
        ELSE 'REGRESSING'
    END AS velocity_trend
FROM velocity_metrics
ORDER BY developer_name, week_label;

-- ============================================================================
-- 4. Code Debt & Complexity Scorecard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_code_debt_scorecard AS
WITH file_metrics AS (
    SELECT
        p.name AS project_name,
        pf.detected_language,
        COUNT(*) AS total_files,
        SUM(pf.line_count) AS total_lines,
        AVG(pf.line_count) AS avg_file_lines,
        MAX(pf.line_count) AS largest_file_lines,
        SUM(CASE WHEN pf.line_count > 500 THEN 1 ELSE 0 END) AS large_files,
        SUM(CASE WHEN pf.line_count > 1000 THEN 1 ELSE 0 END) AS very_large_files
    FROM project p
    JOIN project_file pf ON pf.project_id = p.id
    WHERE pf.detected_language IS NOT NULL
    GROUP BY p.name, pf.detected_language
),
issue_metrics AS (
    SELECT
        p.name AS project_name,
        ci.severity,
        COUNT(*) AS issue_count
    FROM project p
    JOIN code_issue ci ON ci.project_id = p.id
    GROUP BY p.name, ci.severity
),
issue_pivot AS (
    SELECT
        project_name,
        SUM(CASE WHEN severity = 'critical' THEN issue_count ELSE 0 END) AS critical_issues,
        SUM(CASE WHEN severity = 'high' THEN issue_count ELSE 0 END) AS high_issues,
        SUM(CASE WHEN severity = 'medium' THEN issue_count ELSE 0 END) AS medium_issues,
        SUM(CASE WHEN severity = 'low' THEN issue_count ELSE 0 END) AS low_issues,
        SUM(issue_count) AS total_issues
    FROM issue_metrics
    GROUP BY project_name
)
SELECT
    fm.project_name,
    fm.detected_language,
    fm.total_files,
    fm.total_lines,
    ROUND(fm.avg_file_lines, 0) AS avg_file_lines,
    fm.largest_file_lines,
    fm.large_files,
    fm.very_large_files,
    COALESCE(ip.critical_issues, 0) AS critical_issues,
    COALESCE(ip.high_issues, 0) AS high_issues,
    COALESCE(ip.medium_issues, 0) AS medium_issues,
    COALESCE(ip.low_issues, 0) AS low_issues,
    COALESCE(ip.total_issues, 0) AS total_issues,
    CASE
        WHEN COALESCE(ip.critical_issues, 0) > 0 THEN 'CRITICAL'
        WHEN COALESCE(ip.high_issues, 0) > 5 THEN 'HIGH'
        WHEN fm.very_large_files > 3 THEN 'MODERATE'
        WHEN fm.large_files > 10 THEN 'MODERATE'
        ELSE 'LOW'
    END AS debt_level,
    ROUND(100.0 * fm.large_files / NULLIF(fm.total_files, 0), 1) AS pct_large_files
FROM file_metrics fm
LEFT JOIN issue_pivot ip ON ip.project_name = fm.project_name
ORDER BY fm.project_name, fm.total_lines DESC;

-- ============================================================================
-- 5. Space Reclamation Analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_space_reclaim_analysis AS
WITH space_by_project AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        p.absolute_path,
        SUM(CASE WHEN si.is_restorable = 1 THEN si.size_bytes ELSE 0 END) AS restorable_bytes,
        SUM(CASE WHEN si.is_restorable = 0 THEN si.size_bytes ELSE 0 END) AS non_restorable_bytes,
        SUM(si.size_bytes) AS total_space_bytes,
        COUNT(*) AS space_item_count,
        GROUP_CONCAT(si.directory_name || ' (' ||
            CASE
                WHEN si.size_bytes >= 1073741824 THEN ROUND(si.size_bytes / 1073741824.0, 1) || ' GB'
                WHEN si.size_bytes >= 1048576 THEN ROUND(si.size_bytes / 1048576.0, 1) || ' MB'
                ELSE ROUND(si.size_bytes / 1024.0, 1) || ' KB'
            END || ')', ', ') AS space_items_detail
    FROM project p
    JOIN space_item si ON si.project_id = p.id
    GROUP BY p.id, p.name, p.absolute_path
),
ranked AS (
    SELECT *,
        RANK() OVER (ORDER BY restorable_bytes DESC) AS reclaim_rank,
        SUM(restorable_bytes) OVER () AS global_restorable_total,
        PERCENT_RANK() OVER (ORDER BY total_space_bytes) AS size_percentile
    FROM space_by_project
)
SELECT
    project_name,
    absolute_path,
    space_item_count,
    CASE
        WHEN total_space_bytes >= 1073741824 THEN ROUND(total_space_bytes / 1073741824.0, 2) || ' GB'
        WHEN total_space_bytes >= 1048576 THEN ROUND(total_space_bytes / 1048576.0, 1) || ' MB'
        ELSE ROUND(total_space_bytes / 1024.0, 1) || ' KB'
    END AS total_space_human,
    CASE
        WHEN restorable_bytes >= 1073741824 THEN ROUND(restorable_bytes / 1073741824.0, 2) || ' GB'
        WHEN restorable_bytes >= 1048576 THEN ROUND(restorable_bytes / 1048576.0, 1) || ' MB'
        ELSE ROUND(restorable_bytes / 1024.0, 1) || ' KB'
    END AS restorable_human,
    reclaim_rank,
    ROUND(100.0 * restorable_bytes / NULLIF(global_restorable_total, 0), 1) AS pct_of_total_reclaimable,
    ROUND(100.0 * size_percentile, 0) AS size_percentile,
    space_items_detail,
    CASE
        WHEN restorable_bytes >= 1073741824 THEN 'CRITICAL'
        WHEN restorable_bytes >= 524288000 THEN 'HIGH'
        WHEN restorable_bytes >= 104857600 THEN 'MODERATE'
        ELSE 'LOW'
    END AS cleanup_priority
FROM ranked
ORDER BY restorable_bytes DESC;

-- ============================================================================
-- 6. Runtime Version Matrix
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_runtime_version_matrix AS
SELECT
    r.runtime_name,
    r.version_string,
    r.binary_path,
    r.is_current,
    r.last_check_at,
    CASE
        WHEN r.is_current = 1 THEN 'CURRENT'
        WHEN r.is_current = 0 THEN 'OUTDATED'
        ELSE 'UNKNOWN'
    END AS version_status,
    COUNT(DISTINCT p.id) AS projects_using,
    GROUP_CONCAT(DISTINCT p.name, ', ') AS project_list,
    JULIANDAY('now') - JULIANDAY(r.last_check_at) AS days_since_check,
    CASE
        WHEN JULIANDAY('now') - JULIANDAY(r.last_check_at) > 30 THEN 'STALE'
        WHEN JULIANDAY('now') - JULIANDAY(r.last_check_at) > 7 THEN 'AGING'
        ELSE 'FRESH'
    END AS check_freshness
FROM runtime r
LEFT JOIN project p ON p.primary_language = r.runtime_name
    OR p.absolute_path LIKE '%' || r.runtime_name || '%'
GROUP BY r.id, r.runtime_name, r.version_string
ORDER BY r.runtime_name, r.version_string;

-- ============================================================================
-- 7. Backup Coverage Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_backup_coverage_dashboard AS
WITH project_backup_state AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        p.absolute_path,
        p.total_size_bytes,
        MAX(bs.started_at) AS last_backup_at,
        COUNT(bs.id) AS total_backups,
        SUM(CASE WHEN bs.status = 'completed' THEN 1 ELSE 0 END) AS successful_backups,
        SUM(CASE WHEN bs.status = 'failed' THEN 1 ELSE 0 END) AS failed_backups,
        SUM(be.file_size_bytes) AS total_backed_up_bytes,
        MAX(be.backed_up_at) AS latest_file_backup
    FROM project p
    LEFT JOIN backup_session bs ON bs.project_id = p.id
    LEFT JOIN backup_entry be ON be.session_id = bs.id
    GROUP BY p.id, p.name, p.absolute_path, p.total_size_bytes
)
SELECT
    project_name,
    absolute_path,
    CASE
        WHEN total_size_bytes >= 1073741824 THEN ROUND(total_size_bytes / 1073741824.0, 2) || ' GB'
        WHEN total_size_bytes >= 1048576 THEN ROUND(total_size_bytes / 1048576.0, 1) || ' MB'
        ELSE ROUND(total_size_bytes / 1024.0, 1) || ' KB'
    END AS project_size_human,
    total_backups,
    successful_backups,
    failed_backups,
    CASE WHEN total_backups > 0
        THEN ROUND(100.0 * successful_backups / total_backups, 1)
        ELSE 0
    END AS success_rate,
    last_backup_at,
    CASE
        WHEN last_backup_at IS NULL THEN 'NEVER'
        WHEN JULIANDAY('now') - JULIANDAY(last_backup_at) <= 1 THEN 'TODAY'
        WHEN JULIANDAY('now') - JULIANDAY(last_backup_at) <= 7 THEN 'THIS_WEEK'
        WHEN JULIANDAY('now') - JULIANDAY(last_backup_at) <= 30 THEN 'THIS_MONTH'
        ELSE 'OVERDUE'
    END AS backup_freshness,
    CASE
        WHEN last_backup_at IS NULL THEN 'UNPROTECTED'
        WHEN JULIANDAY('now') - JULIANDAY(last_backup_at) > 30 THEN 'AT_RISK'
        WHEN failed_backups > successful_backups THEN 'UNRELIABLE'
        WHEN total_backups > 0 AND successful_backups > 0 THEN 'PROTECTED'
        ELSE 'UNKNOWN'
    END AS protection_status,
    CASE
        WHEN total_size_bytes > 0 AND total_backed_up_bytes IS NOT NULL
        THEN ROUND(100.0 * total_backed_up_bytes / total_size_bytes, 1)
        ELSE 0
    END AS coverage_pct
FROM project_backup_state
ORDER BY
    CASE
        WHEN last_backup_at IS NULL THEN 0
        ELSE 1
    END,
    last_backup_at ASC;

-- ============================================================================
-- 8. Activity Heatmap Data
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_activity_heatmap AS
SELECT
    strftime('%w', ae.created_at) AS day_of_week,
    CAST(strftime('%H', ae.created_at) AS INTEGER) AS hour_of_day,
    COUNT(*) AS activity_count,
    COUNT(DISTINCT ae.project_id) AS unique_projects,
    GROUP_CONCAT(DISTINCT ae.event_type) AS event_types,
    CASE CAST(strftime('%w', ae.created_at) AS INTEGER)
        WHEN 0 THEN 'Sunday'
        WHEN 1 THEN 'Monday'
        WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday'
        WHEN 4 THEN 'Thursday'
        WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
    END AS day_name,
    CASE
        WHEN CAST(strftime('%H', ae.created_at) AS INTEGER) < 6 THEN 'NIGHT'
        WHEN CAST(strftime('%H', ae.created_at) AS INTEGER) < 12 THEN 'MORNING'
        WHEN CAST(strftime('%H', ae.created_at) AS INTEGER) < 18 THEN 'AFTERNOON'
        ELSE 'EVENING'
    END AS time_period,
    RANK() OVER (ORDER BY COUNT(*) DESC) AS intensity_rank,
    PERCENT_RANK() OVER (ORDER BY COUNT(*)) AS intensity_percentile
FROM activity_event ae
WHERE ae.created_at >= DATE('now', '-90 days')
GROUP BY strftime('%w', ae.created_at), CAST(strftime('%H', ae.created_at) AS INTEGER)
ORDER BY day_of_week, hour_of_day;

-- ============================================================================
-- 9. Technology Stack Diversity Index
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_tech_stack_diversity AS
WITH lang_distribution AS (
    SELECT
        detected_language,
        COUNT(*) AS file_count,
        SUM(line_count) AS total_lines,
        COUNT(DISTINCT project_id) AS across_projects
    FROM project_file
    WHERE detected_language IS NOT NULL
    GROUP BY detected_language
),
total_stats AS (
    SELECT
        SUM(file_count) AS total_files,
        SUM(total_lines) AS grand_total_lines,
        COUNT(*) AS language_count
    FROM lang_distribution
),
enriched AS (
    SELECT
        ld.*,
        ts.total_files,
        ts.grand_total_lines,
        ts.language_count,
        ROUND(100.0 * ld.file_count / NULLIF(ts.total_files, 0), 2) AS pct_files,
        ROUND(100.0 * ld.total_lines / NULLIF(ts.grand_total_lines, 0), 2) AS pct_lines,
        -- Shannon entropy component: -p * log2(p)
        CASE WHEN ld.total_lines > 0 AND ts.grand_total_lines > 0
            THEN -(1.0 * ld.total_lines / ts.grand_total_lines) *
                 (LOG(1.0 * ld.total_lines / ts.grand_total_lines) / LOG(2))
            ELSE 0
        END AS entropy_component
    FROM lang_distribution ld
    CROSS JOIN total_stats ts
)
SELECT
    detected_language,
    file_count,
    total_lines,
    across_projects,
    pct_files,
    pct_lines,
    ROUND(entropy_component, 4) AS entropy_contribution,
    (SELECT ROUND(SUM(e2.entropy_component), 4)
     FROM enriched e2) AS shannon_index,
    CASE WHEN (SELECT COUNT(*) FROM enriched) > 1
        THEN ROUND(
            (SELECT SUM(e3.entropy_component) FROM enriched e3) /
            (LOG((SELECT COUNT(*) FROM enriched)) / LOG(2)) * 100, 1
        )
        ELSE 100
    END AS normalized_diversity_pct,
    CASE
        WHEN pct_lines >= 50 THEN 'DOMINANT'
        WHEN pct_lines >= 20 THEN 'MAJOR'
        WHEN pct_lines >= 5 THEN 'SIGNIFICANT'
        WHEN pct_lines >= 1 THEN 'MINOR'
        ELSE 'TRACE'
    END AS language_role,
    RANK() OVER (ORDER BY total_lines DESC) AS lines_rank
FROM enriched
ORDER BY total_lines DESC;

-- ============================================================================
-- 10. Project Similarity Matrix
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_project_similarity AS
WITH project_langs AS (
    SELECT
        p.id AS project_id,
        p.name AS project_name,
        GROUP_CONCAT(pf.detected_language, ',') AS lang_list,
        COUNT(DISTINCT pf.detected_language) AS lang_count,
        SUM(pf.line_count) AS total_lines
    FROM project p
    JOIN project_file pf ON pf.project_id = p.id
    WHERE pf.detected_language IS NOT NULL
    GROUP BY p.id, p.name
),
pairs AS (
    SELECT
        a.project_id AS project_a_id,
        a.project_name AS project_a_name,
        b.project_id AS project_b_id,
        b.project_name AS project_b_name,
        a.lang_count AS a_lang_count,
        b.lang_count AS b_lang_count,
        a.total_lines AS a_total_lines,
        b.total_lines AS b_total_lines
    FROM project_langs a
    JOIN project_langs b ON a.project_id < b.project_id
),
shared AS (
    SELECT
        pa.project_a_id,
        pa.project_a_name,
        pa.project_b_id,
        pa.project_b_name,
        pa.a_lang_count,
        pa.b_lang_count,
        COUNT(DISTINCT pf_a.detected_language) AS shared_languages
    FROM pairs pa
    JOIN project_file pf_a ON pf_a.project_id = pa.project_a_id
    JOIN project_file pf_b ON pf_b.project_id = pa.project_b_id
        AND pf_b.detected_language = pf_a.detected_language
    WHERE pf_a.detected_language IS NOT NULL
    GROUP BY pa.project_a_id, pa.project_a_name,
             pa.project_b_id, pa.project_b_name,
             pa.a_lang_count, pa.b_lang_count
)
SELECT
    project_a_name,
    project_b_name,
    shared_languages,
    a_lang_count,
    b_lang_count,
    -- Jaccard similarity coefficient
    ROUND(100.0 * shared_languages /
        (a_lang_count + b_lang_count - shared_languages), 1) AS jaccard_similarity,
    CASE
        WHEN shared_languages >= 3 THEN 'HIGH'
        WHEN shared_languages >= 2 THEN 'MODERATE'
        WHEN shared_languages >= 1 THEN 'LOW'
        ELSE 'NONE'
    END AS similarity_level
FROM shared
ORDER BY jaccard_similarity DESC;

-- ============================================================================
-- 11. Materialized Progress Tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS materialized_progress (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    snapshot_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    metric_name TEXT NOT NULL,
    metric_value REAL NOT NULL,
    metric_unit TEXT DEFAULT '',
    metadata TEXT DEFAULT '{}',
    UNIQUE(snapshot_at, metric_name)
);

CREATE INDEX IF NOT EXISTS idx_progress_metric ON materialized_progress(metric_name, snapshot_at);
CREATE INDEX IF NOT EXISTS idx_progress_date ON materialized_progress(snapshot_at);

-- Progress over time view
CREATE VIEW IF NOT EXISTS vw_progress_over_time AS
SELECT
    metric_name,
    snapshot_at,
    metric_value,
    metric_unit,
    LAG(metric_value) OVER (
        PARTITION BY metric_name ORDER BY snapshot_at
    ) AS prev_value,
    CASE WHEN LAG(metric_value) OVER (PARTITION BY metric_name ORDER BY snapshot_at) > 0
        THEN ROUND(100.0 * (metric_value - LAG(metric_value) OVER (PARTITION BY metric_name ORDER BY snapshot_at))
             / LAG(metric_value) OVER (PARTITION BY metric_name ORDER BY snapshot_at), 2)
        ELSE NULL
    END AS change_pct,
    FIRST_VALUE(metric_value) OVER (
        PARTITION BY metric_name ORDER BY snapshot_at
    ) AS initial_value,
    LAST_VALUE(metric_value) OVER (
        PARTITION BY metric_name ORDER BY snapshot_at
        ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS latest_value
FROM materialized_progress
ORDER BY metric_name, snapshot_at;

-- ============================================================================
-- 12. Comprehensive Dashboard Summary
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dashboard_summary AS
SELECT
    'projects' AS category,
    'Total Projects' AS label,
    CAST(COUNT(*) AS TEXT) AS value,
    '' AS detail
FROM project

UNION ALL
SELECT
    'projects',
    'Active Projects',
    CAST(SUM(CASE WHEN p.status = 'active' THEN 1 ELSE 0 END) AS TEXT),
    ''
FROM project p

UNION ALL
SELECT
    'files',
    'Total Files',
    CAST(COUNT(*) AS TEXT),
    ''
FROM project_file

UNION ALL
SELECT
    'files',
    'Total Lines of Code',
    CASE
        WHEN SUM(pf.line_count) >= 1000000 THEN
            ROUND(SUM(pf.line_count) / 1000000.0, 1) || 'M'
        WHEN SUM(pf.line_count) >= 1000 THEN
            ROUND(SUM(pf.line_count) / 1000.0, 1) || 'K'
        ELSE CAST(SUM(pf.line_count) AS TEXT)
    END,
    ''
FROM project_file pf

UNION ALL
SELECT
    'languages',
    'Languages Detected',
    CAST(COUNT(DISTINCT pf.detected_language) AS TEXT),
    GROUP_CONCAT(DISTINCT pf.detected_language, ', ')
FROM project_file pf
WHERE pf.detected_language IS NOT NULL

UNION ALL
SELECT
    'runtimes',
    'Runtimes Tracked',
    CAST(COUNT(*) AS TEXT),
    GROUP_CONCAT(r.runtime_name || ' ' || r.version_string, ', ')
FROM runtime r

UNION ALL
SELECT
    'space',
    'Total Reclaimable Space',
    CASE
        WHEN SUM(si.size_bytes) >= 1073741824 THEN
            ROUND(SUM(si.size_bytes) / 1073741824.0, 2) || ' GB'
        WHEN SUM(si.size_bytes) >= 1048576 THEN
            ROUND(SUM(si.size_bytes) / 1048576.0, 1) || ' MB'
        ELSE ROUND(SUM(si.size_bytes) / 1024.0, 1) || ' KB'
    END,
    ''
FROM space_item si
WHERE si.is_restorable = 1

UNION ALL
SELECT
    'issues',
    'Open Issues',
    CAST(COUNT(*) AS TEXT),
    ''
FROM code_issue ci
WHERE ci.resolution_status = 'open'

UNION ALL
SELECT
    'backups',
    'Successful Backups',
    CAST(SUM(CASE WHEN bs.status = 'completed' THEN 1 ELSE 0 END) AS TEXT),
    ''
FROM backup_session bs;
