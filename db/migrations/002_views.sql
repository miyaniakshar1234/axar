-- ============================================================================
-- AXAR Comprehensive Views — v2.0
-- Materialized query logic for dashboard, analytics, and reporting
-- ============================================================================

-- ============================================================================
-- ACTIVE PROJECTS — Projects with recent activity (within 30 days)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_active_projects AS
SELECT
    p.id,
    p.name,
    p.path,
    p.primary_language,
    p.framework,
    p.project_type,
    p.status,
    p.health_score,
    p.quality_score,
    p.total_lines,
    p.total_files,
    p.size_bytes,
    p.days_since_activity,
    p.git_branch,
    p.git_total_commits,
    p.run_command,
    p.last_modified,
    p.created_at,
    CASE
        WHEN p.days_since_activity <= 1 THEN 'today'
        WHEN p.days_since_activity <= 7 THEN 'this_week'
        WHEN p.days_since_activity <= 30 THEN 'this_month'
        ELSE 'older'
    END AS activity_bucket,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.is_resolved = 0) AS open_issues,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'critical' AND ci.is_resolved = 0) AS critical_issues,
    (SELECT COUNT(*) FROM project_dependency pd WHERE pd.project_id = p.id AND pd.has_vulnerability = 1) AS vulnerable_deps,
    (SELECT COUNT(*) FROM next_step ns WHERE ns.project_id = p.id AND ns.is_completed = 0) AS pending_steps
FROM project p
WHERE p.status = 'active'
    AND p.days_since_activity IS NOT NULL
    AND p.days_since_activity <= 30
ORDER BY p.last_modified DESC;

-- ============================================================================
-- DORMANT PROJECTS — No activity for 30-180 days
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dormant_projects AS
SELECT
    p.id,
    p.name,
    p.path,
    p.primary_language,
    p.project_type,
    p.size_bytes,
    p.dep_size_bytes,
    p.days_since_activity,
    p.quality_score,
    p.total_lines,
    p.git_total_commits,
    ROUND(CAST(p.dep_size_bytes AS REAL) / (1024 * 1024 * 1024), 2) AS dep_size_gb,
    CASE
        WHEN p.days_since_activity BETWEEN 30 AND 90 THEN 'recently_dormant'
        WHEN p.days_since_activity BETWEEN 91 AND 180 THEN 'dormant'
        ELSE 'long_dormant'
    END AS dormancy_level
FROM project p
WHERE p.days_since_activity > 30
ORDER BY p.days_since_activity DESC;

-- ============================================================================
-- LANGUAGE DISTRIBUTION — Weighted language usage across all projects
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_language_distribution AS
SELECT
    pf.language,
    COUNT(DISTINCT pf.project_id) AS project_count,
    SUM(pf.line_count) AS total_lines,
    SUM(pf.code_lines) AS total_code_lines,
    SUM(pf.byte_size) AS total_bytes,
    COUNT(*) AS file_count,
    ROUND(
        CAST(SUM(pf.line_count) AS REAL) /
        NULLIF((SELECT SUM(line_count) FROM project_file WHERE language IS NOT NULL), 0) * 100,
    2) AS line_percentage,
    ROUND(
        CAST(COUNT(DISTINCT pf.project_id) AS REAL) /
        NULLIF((SELECT COUNT(DISTINCT id) FROM project), 0) * 100,
    2) AS project_percentage,
    ROUND(AVG(pf.complexity_avg), 2) AS avg_complexity,
    MAX(pf.last_modified) AS last_used
FROM project_file pf
WHERE pf.language IS NOT NULL
GROUP BY pf.language
ORDER BY total_lines DESC;

-- ============================================================================
-- SPACE BREAKDOWN — Categorized disk usage analysis
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_space_breakdown AS
SELECT
    si.item_type,
    COUNT(*) AS item_count,
    SUM(si.size_bytes) AS total_bytes,
    ROUND(CAST(SUM(si.size_bytes) AS REAL) / (1024 * 1024 * 1024), 2) AS total_gb,
    SUM(si.file_count) AS total_files,
    SUM(CASE WHEN si.is_restorable = 1 THEN si.size_bytes ELSE 0 END) AS restorable_bytes,
    ROUND(
        CAST(SUM(CASE WHEN si.is_restorable = 1 THEN si.size_bytes ELSE 0 END) AS REAL)
        / (1024 * 1024 * 1024), 2
    ) AS restorable_gb,
    AVG(si.age_days) AS avg_age_days,
    MIN(si.last_accessed) AS oldest_access,
    MAX(si.last_accessed) AS newest_access,
    SUM(CASE WHEN si.is_cleaned = 1 THEN si.cleaned_size_bytes ELSE 0 END) AS already_cleaned_bytes,
    SUM(CASE WHEN si.safety_level = 'safe' THEN si.size_bytes ELSE 0 END) AS safe_to_clean_bytes,
    ROUND(
        CAST(SUM(si.size_bytes) AS REAL) /
        NULLIF((SELECT SUM(size_bytes) FROM space_item), 0) * 100,
    2) AS pct_of_total
FROM space_item si
GROUP BY si.item_type
ORDER BY total_bytes DESC;

-- ============================================================================
-- HEALTH DASHBOARD — Project health overview with scoring breakdown
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_health_dashboard AS
SELECT
    p.id,
    p.name,
    p.primary_language,
    p.project_type,
    p.health_score,
    p.quality_score,
    p.security_score,
    p.completeness_score,
    p.test_coverage_pct,
    CASE
        WHEN p.health_score >= 80 THEN 'healthy'
        WHEN p.health_score >= 60 THEN 'attention'
        WHEN p.health_score >= 40 THEN 'warning'
        WHEN p.health_score >= 20 THEN 'critical'
        ELSE 'emergency'
    END AS health_status,
    CASE
        WHEN p.quality_score >= 80 THEN '#00E676'
        WHEN p.quality_score >= 60 THEN '#00D4FF'
        WHEN p.quality_score >= 40 THEN '#FFD93D'
        WHEN p.quality_score >= 20 THEN '#FF8C42'
        ELSE '#FF4D6D'
    END AS quality_color,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'critical' AND ci.is_resolved = 0) AS critical_count,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'error' AND ci.is_resolved = 0) AS error_count,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'warning' AND ci.is_resolved = 0) AS warning_count,
    (SELECT COUNT(*) FROM code_issue ci WHERE ci.project_id = p.id AND ci.severity = 'info' AND ci.is_resolved = 0) AS info_count,
    p.has_tests,
    p.has_ci,
    p.has_readme,
    p.has_license,
    p.has_docker,
    p.total_lines,
    p.days_since_activity
FROM project p
WHERE p.health_score IS NOT NULL
ORDER BY p.health_score ASC;

-- ============================================================================
-- RUNTIME STATUS — Comprehensive runtime overview
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_runtime_status AS
SELECT
    r.id,
    r.name,
    r.display_name,
    r.category,
    r.current_version,
    r.latest_version,
    r.is_outdated,
    r.install_method,
    r.version_manager,
    r.last_used,
    r.usage_frequency,
    r.projects_using,
    r.update_command,
    r.homepage_url,
    CASE
        WHEN r.is_outdated = 1 THEN '#FF8C42'
        WHEN r.last_used IS NULL THEN '#4A5680'
        ELSE '#00E676'
    END AS status_color,
    CASE
        WHEN r.is_outdated = 1 AND r.projects_using > 0 THEN 'update_recommended'
        WHEN r.is_outdated = 1 AND r.projects_using = 0 THEN 'update_optional'
        WHEN r.usage_frequency = 'never' THEN 'unused'
        ELSE 'current'
    END AS action_status,
    (SELECT COUNT(*) FROM project_runtime pr WHERE pr.runtime_id = r.id AND pr.is_compatible = 0) AS incompatible_projects
FROM runtime r
ORDER BY
    r.is_outdated DESC,
    r.projects_using DESC,
    r.name ASC;

-- ============================================================================
-- BACKUP HISTORY — Chronological backup summary
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_backup_history AS
SELECT
    bs.id,
    bs.session_type,
    bs.destination,
    bs.status,
    bs.started_at,
    bs.completed_at,
    bs.duration_secs,
    CASE
        WHEN bs.duration_secs < 60 THEN ROUND(bs.duration_secs, 0) || 's'
        WHEN bs.duration_secs < 3600 THEN ROUND(bs.duration_secs / 60.0, 1) || 'm'
        ELSE ROUND(bs.duration_secs / 3600.0, 1) || 'h'
    END AS duration_human,
    bs.projects_backed_up,
    bs.projects_failed,
    ROUND(CAST(bs.total_size_bytes AS REAL) / (1024 * 1024 * 1024), 2) AS total_gb,
    ROUND(CAST(bs.copied_size_bytes AS REAL) / (1024 * 1024 * 1024), 2) AS copied_gb,
    ROUND(CAST(bs.excluded_size_bytes AS REAL) / (1024 * 1024 * 1024), 2) AS saved_gb,
    bs.saved_pct,
    bs.files_copied,
    bs.files_failed,
    ROUND(CAST(bs.speed_bytes_per_sec AS REAL) / (1024 * 1024), 1) AS speed_mbps,
    bs.checksum_verified,
    bs.worker_count,
    bs.error_message
FROM backup_session bs
ORDER BY bs.started_at DESC;

-- ============================================================================
-- PRODUCTIVITY FINGERPRINT — Per-hour, per-day activity intensity
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_productivity_heatmap AS
SELECT
    ae.hour_of_day,
    ae.day_of_week,
    COUNT(*) AS event_count,
    SUM(ae.lines_changed) AS total_lines_changed,
    COUNT(DISTINCT ae.project_id) AS projects_touched,
    COUNT(DISTINCT ae.session_id) AS sessions,
    ROUND(
        CAST(COUNT(*) AS REAL) /
        NULLIF((SELECT MAX(c) FROM (SELECT COUNT(*) AS c FROM activity_event GROUP BY hour_of_day, day_of_week)), 0) * 100,
    1) AS intensity_pct,
    CASE ae.day_of_week
        WHEN 0 THEN 'Sun' WHEN 1 THEN 'Mon' WHEN 2 THEN 'Tue' WHEN 3 THEN 'Wed'
        WHEN 4 THEN 'Thu' WHEN 5 THEN 'Fri' WHEN 6 THEN 'Sat'
    END AS day_name
FROM activity_event ae
GROUP BY ae.hour_of_day, ae.day_of_week
ORDER BY ae.day_of_week, ae.hour_of_day;

-- ============================================================================
-- MONTHLY TREND — Time-series for timeline sparkline
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_monthly_trend AS
SELECT
    strftime('%Y-%m', ae.timestamp) AS month,
    COUNT(*) AS total_events,
    SUM(ae.lines_changed) AS lines_changed,
    COUNT(DISTINCT ae.project_id) AS projects_active,
    COUNT(DISTINCT ae.session_id) AS sessions,
    SUM(CASE WHEN ae.event_type = 'commit' THEN 1 ELSE 0 END) AS commits,
    SUM(CASE WHEN ae.event_type = 'file_create' THEN 1 ELSE 0 END) AS files_created,
    SUM(CASE WHEN ae.event_type = 'file_modify' THEN 1 ELSE 0 END) AS files_modified,
    COUNT(DISTINCT ae.language) AS languages_used
FROM activity_event ae
GROUP BY strftime('%Y-%m', ae.timestamp)
ORDER BY month DESC;

-- ============================================================================
-- PROJECT COMPARISON — Cross-project quality comparison (US-007)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_project_comparison AS
SELECT
    p.id,
    p.name,
    p.primary_language,
    p.quality_score,
    p.health_score,
    p.total_lines,
    p.total_files,
    p.test_coverage_pct,
    p.git_total_commits,
    p.days_since_activity,
    RANK() OVER (ORDER BY p.quality_score DESC) AS quality_rank,
    RANK() OVER (ORDER BY p.health_score DESC) AS health_rank,
    RANK() OVER (ORDER BY p.total_lines DESC) AS size_rank,
    RANK() OVER (ORDER BY p.test_coverage_pct DESC) AS coverage_rank,
    NTILE(4) OVER (ORDER BY p.quality_score DESC) AS quality_quartile,
    ROUND(p.quality_score - (SELECT AVG(quality_score) FROM project WHERE quality_score IS NOT NULL), 1) AS quality_vs_avg,
    ROUND(p.health_score - (SELECT AVG(health_score) FROM project WHERE health_score IS NOT NULL), 1) AS health_vs_avg
FROM project p
WHERE p.quality_score IS NOT NULL AND p.health_score IS NOT NULL
ORDER BY p.quality_score DESC;

-- ============================================================================
-- DEPENDENCY DEBT — Aggregate space consumed by restorable deps
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dependency_debt AS
SELECT
    p.id AS project_id,
    p.name AS project_name,
    p.primary_language,
    p.dep_size_bytes,
    ROUND(CAST(p.dep_size_bytes AS REAL) / (1024 * 1024 * 1024), 2) AS dep_gb,
    p.code_size_bytes,
    ROUND(CAST(p.code_size_bytes AS REAL) / (1024 * 1024), 1) AS code_mb,
    CASE WHEN p.code_size_bytes > 0
        THEN ROUND(CAST(p.dep_size_bytes AS REAL) / p.code_size_bytes, 1)
        ELSE 0
    END AS dep_to_code_ratio,
    p.days_since_activity,
    (SELECT COUNT(*) FROM project_dependency pd WHERE pd.project_id = p.id) AS dep_count,
    (SELECT COUNT(*) FROM project_dependency pd WHERE pd.project_id = p.id AND pd.is_outdated = 1) AS outdated_deps,
    (SELECT COUNT(*) FROM project_dependency pd WHERE pd.project_id = p.id AND pd.has_vulnerability = 1) AS vuln_deps
FROM project p
WHERE p.dep_size_bytes > 0
ORDER BY p.dep_size_bytes DESC;

-- ============================================================================
-- CLEANUP CANDIDATES — Space items safe to clean
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_cleanup_candidates AS
SELECT
    si.id,
    si.path,
    si.item_type,
    si.size_bytes,
    ROUND(CAST(si.size_bytes AS REAL) / (1024 * 1024), 1) AS size_mb,
    si.file_count,
    si.is_restorable,
    si.restore_command,
    si.safety_level,
    si.safety_reason,
    si.age_days,
    si.last_accessed,
    p.name AS project_name,
    p.status AS project_status,
    p.days_since_activity AS project_days_idle,
    CASE
        WHEN si.safety_level = 'safe' AND si.age_days > 90 THEN 'strongly_recommended'
        WHEN si.safety_level = 'safe' AND si.age_days > 30 THEN 'recommended'
        WHEN si.safety_level = 'safe' THEN 'optional'
        WHEN si.safety_level = 'caution' THEN 'review_first'
        ELSE 'not_recommended'
    END AS cleanup_recommendation,
    CASE
        WHEN si.safety_level = 'safe' AND si.age_days > 90 THEN 5
        WHEN si.safety_level = 'safe' AND si.age_days > 30 THEN 4
        WHEN si.safety_level = 'safe' THEN 3
        WHEN si.safety_level = 'caution' THEN 2
        ELSE 1
    END AS cleanup_priority
FROM space_item si
LEFT JOIN project p ON si.project_id = p.id
WHERE si.is_cleaned = 0
ORDER BY cleanup_priority DESC, si.size_bytes DESC;

-- ============================================================================
-- SCAN SUMMARY — Latest scan results
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_scan_summary AS
SELECT
    sl.id,
    sl.scan_type,
    sl.status,
    sl.started_at,
    sl.completed_at,
    CASE
        WHEN sl.completed_at IS NOT NULL
        THEN ROUND((julianday(sl.completed_at) - julianday(sl.started_at)) * 86400.0, 1)
        ELSE NULL
    END AS duration_secs,
    sl.dirs_scanned,
    sl.files_scanned,
    sl.projects_found,
    sl.projects_new,
    sl.projects_updated,
    sl.errors_count,
    sl.peak_memory_kb,
    ROUND(CAST(sl.peak_memory_kb AS REAL) / 1024.0, 1) AS peak_memory_mb
FROM scan_log sl
ORDER BY sl.started_at DESC;

-- ============================================================================
-- TELEMETRY QUEUE — Unsent telemetry pings ready for dispatch
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_telemetry_queue AS
SELECT
    tp.id,
    tp.os_type,
    tp.arch,
    tp.axar_version,
    tp.feature_used,
    tp.screen_visited,
    tp.action_taken,
    tp.duration_ms,
    tp.terminal_type,
    tp.color_mode,
    tp.retry_count,
    tp.created_at,
    tp.send_error
FROM telemetry_ping tp
WHERE tp.is_sent = 0
    AND tp.retry_count < 3
ORDER BY tp.created_at ASC;

-- ============================================================================
-- CAREER OVERVIEW — Single-row aggregate developer stats
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_career_overview AS
SELECT
    (SELECT COUNT(*) FROM project) AS total_projects,
    (SELECT COUNT(*) FROM project WHERE status = 'active') AS active_projects,
    (SELECT COUNT(*) FROM project WHERE status = 'dormant') AS dormant_projects,
    (SELECT COUNT(*) FROM project WHERE status = 'abandoned') AS abandoned_projects,
    (SELECT SUM(total_lines) FROM project) AS total_lines,
    (SELECT SUM(size_bytes) FROM project) AS total_project_bytes,
    ROUND(CAST((SELECT SUM(size_bytes) FROM project) AS REAL) / (1024*1024*1024), 2) AS total_project_gb,
    (SELECT SUM(dep_size_bytes) FROM project) AS total_dep_bytes,
    ROUND(CAST((SELECT SUM(dep_size_bytes) FROM project) AS REAL) / (1024*1024*1024), 2) AS total_dep_gb,
    (SELECT COUNT(DISTINCT primary_language) FROM project WHERE primary_language IS NOT NULL) AS languages_used,
    (SELECT COUNT(DISTINCT framework) FROM project WHERE framework IS NOT NULL) AS frameworks_used,
    (SELECT COUNT(*) FROM runtime) AS runtimes_installed,
    (SELECT COUNT(*) FROM runtime WHERE is_outdated = 1) AS runtimes_outdated,
    (SELECT ROUND(AVG(quality_score), 1) FROM project WHERE quality_score IS NOT NULL) AS avg_quality,
    (SELECT ROUND(AVG(health_score), 1) FROM project WHERE health_score IS NOT NULL) AS avg_health,
    (SELECT MIN(created_at) FROM project) AS earliest_project,
    (SELECT MAX(last_modified) FROM project) AS latest_activity,
    (SELECT COUNT(*) FROM backup_session WHERE status = 'completed') AS total_backups,
    (SELECT SUM(size_bytes) FROM space_item WHERE is_restorable = 1 AND is_cleaned = 0) AS cleanable_bytes,
    ROUND(CAST((SELECT SUM(size_bytes) FROM space_item WHERE is_restorable = 1 AND is_cleaned = 0) AS REAL) / (1024*1024*1024), 2) AS cleanable_gb;

-- ============================================================================
-- FILE TYPE DISTRIBUTION — Files grouped by extension/language
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_file_type_distribution AS
SELECT
    pf.extension,
    pf.language,
    COUNT(*) AS file_count,
    SUM(pf.line_count) AS total_lines,
    SUM(pf.code_lines) AS total_code_lines,
    SUM(pf.byte_size) AS total_bytes,
    ROUND(AVG(pf.line_count), 0) AS avg_lines_per_file,
    MAX(pf.line_count) AS max_lines_in_file,
    ROUND(AVG(pf.complexity_avg), 2) AS avg_complexity,
    MAX(pf.complexity_max) AS max_complexity,
    SUM(pf.function_count) AS total_functions,
    SUM(pf.class_count) AS total_classes
FROM project_file pf
WHERE pf.extension IS NOT NULL
GROUP BY pf.extension, pf.language
ORDER BY total_lines DESC;

-- ============================================================================
-- ISSUE SUMMARY BY PROJECT — Aggregated issue counts per project
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_issue_summary AS
SELECT
    p.id AS project_id,
    p.name AS project_name,
    p.primary_language,
    COUNT(ci.id) AS total_issues,
    SUM(CASE WHEN ci.severity = 'critical' THEN 1 ELSE 0 END) AS critical_count,
    SUM(CASE WHEN ci.severity = 'error' THEN 1 ELSE 0 END) AS error_count,
    SUM(CASE WHEN ci.severity = 'warning' THEN 1 ELSE 0 END) AS warning_count,
    SUM(CASE WHEN ci.severity = 'info' THEN 1 ELSE 0 END) AS info_count,
    SUM(CASE WHEN ci.is_resolved = 1 THEN 1 ELSE 0 END) AS resolved_count,
    SUM(CASE WHEN ci.auto_fixable = 1 AND ci.is_resolved = 0 THEN 1 ELSE 0 END) AS auto_fixable_count,
    COUNT(DISTINCT ci.category) AS issue_categories,
    COUNT(DISTINCT ci.file_path) AS files_with_issues,
    ROUND(
        CAST(SUM(CASE WHEN ci.is_resolved = 1 THEN 1 ELSE 0 END) AS REAL) /
        NULLIF(COUNT(ci.id), 0) * 100, 1
    ) AS resolution_rate
FROM project p
LEFT JOIN code_issue ci ON ci.project_id = p.id
GROUP BY p.id, p.name, p.primary_language
HAVING COUNT(ci.id) > 0
ORDER BY critical_count DESC, error_count DESC;

-- ============================================================================
-- End of Views v2.0
-- ============================================================================
