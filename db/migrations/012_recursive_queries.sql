-- ============================================================================
-- AXAR Recursive Queries — v2.0
-- Complex CTEs for dependency trees, hierarchies, and timeline reconstruction
-- ============================================================================

-- ============================================================================
-- DEPENDENCY TREE — Recursive project dependency chain
-- ============================================================================

-- Given a project, walk the dependency tree to find transitive dependencies
-- This simulates npm/cargo-style dependency resolution via stored dep data
CREATE VIEW IF NOT EXISTS vw_dependency_tree AS
WITH RECURSIVE dep_tree AS (
    -- Base: direct dependencies
    SELECT
        pd.project_id AS root_project_id,
        pd.name AS dep_name,
        pd.version AS dep_version,
        pd.dep_type,
        pd.has_vulnerability,
        pd.vulnerability_severity,
        1 AS depth,
        pd.name AS dep_path
    FROM project_dependency pd
    WHERE pd.is_direct = 1

    UNION ALL

    -- Recursive: if a dependency is itself a project, get its dependencies
    SELECT
        dt.root_project_id,
        pd2.name AS dep_name,
        pd2.version AS dep_version,
        pd2.dep_type,
        pd2.has_vulnerability,
        pd2.vulnerability_severity,
        dt.depth + 1 AS depth,
        dt.dep_path || ' → ' || pd2.name AS dep_path
    FROM dep_tree dt
    JOIN project p ON lower(p.name) = lower(dt.dep_name)
    JOIN project_dependency pd2 ON pd2.project_id = p.id AND pd2.is_direct = 1
    WHERE dt.depth < 10  -- Prevent infinite recursion
)
SELECT
    dp.root_project_id,
    p.name AS project_name,
    dp.dep_name,
    dp.dep_version,
    dp.dep_type,
    dp.has_vulnerability,
    dp.vulnerability_severity,
    dp.depth,
    dp.dep_path
FROM dep_tree dp
JOIN project p ON dp.root_project_id = p.id
ORDER BY dp.root_project_id, dp.depth, dp.dep_name;

-- ============================================================================
-- FILE SYSTEM TREE — Recursive directory structure of a project
-- ============================================================================

-- Build a tree view of project files grouped by directory
CREATE VIEW IF NOT EXISTS vw_file_tree AS
WITH RECURSIVE path_parts AS (
    -- Base: extract first directory component
    SELECT
        pf.id AS file_id,
        pf.project_id,
        pf.relative_path,
        pf.filename,
        pf.language,
        pf.line_count,
        pf.byte_size,
        CASE
            WHEN instr(pf.relative_path, '/') > 0
            THEN substr(pf.relative_path, 1, instr(pf.relative_path, '/') - 1)
            ELSE pf.filename
        END AS component,
        CASE
            WHEN instr(pf.relative_path, '/') > 0
            THEN substr(pf.relative_path, instr(pf.relative_path, '/') + 1)
            ELSE NULL
        END AS remaining_path,
        1 AS depth

    UNION ALL

    -- Recursive: split remaining path into components
    SELECT
        pp.file_id,
        pp.project_id,
        pp.relative_path,
        pp.filename,
        pp.language,
        pp.line_count,
        pp.byte_size,
        CASE
            WHEN pp.remaining_path IS NOT NULL AND instr(pp.remaining_path, '/') > 0
            THEN substr(pp.remaining_path, 1, instr(pp.remaining_path, '/') - 1)
            ELSE pp.remaining_path
        END AS component,
        CASE
            WHEN pp.remaining_path IS NOT NULL AND instr(pp.remaining_path, '/') > 0
            THEN substr(pp.remaining_path, instr(pp.remaining_path, '/') + 1)
            ELSE NULL
        END AS remaining_path,
        pp.depth + 1
    FROM path_parts pp
    WHERE pp.remaining_path IS NOT NULL AND pp.depth < 15
)
SELECT
    project_id,
    component AS dir_or_file,
    depth,
    COUNT(DISTINCT file_id) AS file_count,
    SUM(line_count) AS total_lines,
    SUM(byte_size) AS total_bytes,
    GROUP_CONCAT(DISTINCT language) AS languages
FROM path_parts
GROUP BY project_id, component, depth
ORDER BY project_id, depth, component;

-- ============================================================================
-- DEVELOPER TIMELINE RECONSTRUCTION (FR-015)
-- ============================================================================

-- Reconstruct career timeline from various date sources
CREATE VIEW IF NOT EXISTS vw_developer_timeline AS
WITH date_events AS (
    -- Project creation dates
    SELECT
        date(p.created_at) AS event_date,
        'project_created' AS event_type,
        p.name AS event_label,
        p.primary_language AS context,
        1 AS significance
    FROM project p
    WHERE p.created_at IS NOT NULL

    UNION ALL

    -- First git commits
    SELECT
        date(p.git_first_commit) AS event_date,
        'first_commit' AS event_type,
        p.name AS event_label,
        p.primary_language AS context,
        2 AS significance
    FROM project p
    WHERE p.git_first_commit IS NOT NULL

    UNION ALL

    -- Runtime installations (from first_detected)
    SELECT
        date(r.first_detected) AS event_date,
        'runtime_installed' AS event_type,
        r.display_name || ' ' || r.current_version AS event_label,
        r.category AS context,
        1 AS significance
    FROM runtime r
    WHERE r.first_detected IS NOT NULL

    UNION ALL

    -- Backup milestones
    SELECT
        date(bs.started_at) AS event_date,
        'backup' AS event_type,
        bs.projects_backed_up || ' projects backed up' AS event_label,
        bs.destination AS context,
        1 AS significance
    FROM backup_session bs
    WHERE bs.status = 'completed'
),
ordered_events AS (
    SELECT
        event_date,
        event_type,
        event_label,
        context,
        significance,
        ROW_NUMBER() OVER (ORDER BY event_date ASC) AS event_order,
        LAG(event_date) OVER (ORDER BY event_date ASC) AS prev_date,
        LEAD(event_date) OVER (ORDER BY event_date ASC) AS next_date
    FROM date_events
    WHERE event_date IS NOT NULL
    ORDER BY event_date ASC
)
SELECT
    oe.event_date,
    oe.event_type,
    oe.event_label,
    oe.context,
    oe.significance,
    oe.event_order,
    CASE
        WHEN oe.prev_date IS NOT NULL
        THEN CAST(julianday(oe.event_date) - julianday(oe.prev_date) AS INTEGER)
        ELSE NULL
    END AS days_since_prev,
    CASE
        WHEN oe.prev_date IS NOT NULL AND CAST(julianday(oe.event_date) - julianday(oe.prev_date) AS INTEGER) > 90
        THEN 'gap'
        ELSE 'continuous'
    END AS activity_continuity
FROM ordered_events oe;

-- ============================================================================
-- CAREER PERIOD CLUSTERING — Group timeline into meaningful phases
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_career_phases AS
WITH monthly_activity AS (
    SELECT
        strftime('%Y-%m', ae.timestamp) AS month,
        COUNT(*) AS events,
        COUNT(DISTINCT ae.project_id) AS projects,
        COUNT(DISTINCT ae.language) AS languages,
        SUM(ae.lines_changed) AS lines
    FROM activity_event ae
    GROUP BY strftime('%Y-%m', ae.timestamp)
),
phase_detection AS (
    SELECT
        month,
        events,
        projects,
        languages,
        lines,
        -- Detect phase changes: significant shift in activity level
        CASE
            WHEN events > LAG(events, 1, 0) OVER (ORDER BY month) * 2 THEN 'ramp_up'
            WHEN events < LAG(events, 1, events) OVER (ORDER BY month) * 0.5 THEN 'wind_down'
            WHEN projects > LAG(projects, 1, 0) OVER (ORDER BY month) THEN 'expanding'
            WHEN languages > LAG(languages, 1, 0) OVER (ORDER BY month) THEN 'diversifying'
            ELSE 'stable'
        END AS phase_type,
        SUM(events) OVER (ORDER BY month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rolling_3m_events
    FROM monthly_activity
)
SELECT
    month,
    events,
    projects,
    languages,
    lines,
    phase_type,
    rolling_3m_events,
    CASE
        WHEN rolling_3m_events > (SELECT AVG(events) * 3 FROM monthly_activity) * 1.5 THEN 'peak'
        WHEN rolling_3m_events < (SELECT AVG(events) * 3 FROM monthly_activity) * 0.5 THEN 'valley'
        ELSE 'normal'
    END AS intensity_level
FROM phase_detection
ORDER BY month;

-- ============================================================================
-- PROJECT COUPLING — Find tightly coupled projects (worked on together)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_project_coupling AS
WITH session_projects AS (
    SELECT
        ae.session_id,
        ae.project_id,
        date(ae.timestamp) AS work_date
    FROM activity_event ae
    WHERE ae.project_id IS NOT NULL AND ae.session_id IS NOT NULL
    GROUP BY ae.session_id, ae.project_id
),
co_occurrence AS (
    SELECT
        sp1.project_id AS project_a,
        sp2.project_id AS project_b,
        COUNT(DISTINCT sp1.session_id) AS shared_sessions,
        MIN(sp1.work_date) AS first_co_work,
        MAX(sp1.work_date) AS last_co_work
    FROM session_projects sp1
    JOIN session_projects sp2 ON sp1.session_id = sp2.session_id AND sp1.project_id < sp2.project_id
    GROUP BY sp1.project_id, sp2.project_id
    HAVING COUNT(DISTINCT sp1.session_id) >= 3
)
SELECT
    pa.name AS project_a_name,
    pb.name AS project_b_name,
    co.shared_sessions,
    co.first_co_work,
    co.last_co_work,
    pa.primary_language AS lang_a,
    pb.primary_language AS lang_b,
    CASE
        WHEN co.shared_sessions >= 20 THEN 'tightly_coupled'
        WHEN co.shared_sessions >= 10 THEN 'moderately_coupled'
        ELSE 'loosely_coupled'
    END AS coupling_level
FROM co_occurrence co
JOIN project pa ON co.project_a = pa.id
JOIN project pb ON co.project_b = pb.id
ORDER BY co.shared_sessions DESC;

-- ============================================================================
-- CUMULATIVE GROWTH — Running totals for career timeline chart
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_cumulative_growth AS
WITH monthly_counts AS (
    SELECT
        strftime('%Y-%m', p.created_at) AS month,
        COUNT(*) AS new_projects,
        SUM(p.total_lines) AS new_lines
    FROM project p
    WHERE p.created_at IS NOT NULL
    GROUP BY strftime('%Y-%m', p.created_at)
)
SELECT
    mc.month,
    mc.new_projects,
    mc.new_lines,
    SUM(mc.new_projects) OVER (ORDER BY mc.month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_projects,
    SUM(mc.new_lines) OVER (ORDER BY mc.month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_lines,
    -- Year-over-year comparison
    mc.new_projects - COALESCE(
        LAG(mc.new_projects, 12) OVER (ORDER BY mc.month), 0
    ) AS yoy_project_delta
FROM monthly_counts mc
ORDER BY mc.month;

-- ============================================================================
-- ISSUE RESOLUTION TREND — Track issue resolution over time
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_issue_resolution_trend AS
WITH monthly_issues AS (
    SELECT
        strftime('%Y-%m', ci.created_at) AS month,
        COUNT(*) AS issues_created,
        SUM(CASE WHEN ci.severity = 'critical' THEN 1 ELSE 0 END) AS critical_created,
        SUM(CASE WHEN ci.severity = 'error' THEN 1 ELSE 0 END) AS error_created
    FROM code_issue ci
    GROUP BY strftime('%Y-%m', ci.created_at)
),
monthly_resolved AS (
    SELECT
        strftime('%Y-%m', ci.resolved_at) AS month,
        COUNT(*) AS issues_resolved,
        ROUND(AVG(julianday(ci.resolved_at) - julianday(ci.created_at)), 1) AS avg_resolution_days
    FROM code_issue ci
    WHERE ci.resolved_at IS NOT NULL
    GROUP BY strftime('%Y-%m', ci.resolved_at)
)
SELECT
    COALESCE(mi.month, mr.month) AS month,
    COALESCE(mi.issues_created, 0) AS created,
    COALESCE(mr.issues_resolved, 0) AS resolved,
    COALESCE(mi.issues_created, 0) - COALESCE(mr.issues_resolved, 0) AS net_change,
    mr.avg_resolution_days,
    SUM(COALESCE(mi.issues_created, 0) - COALESCE(mr.issues_resolved, 0))
        OVER (ORDER BY COALESCE(mi.month, mr.month)) AS cumulative_open
FROM monthly_issues mi
FULL OUTER JOIN monthly_resolved mr ON mi.month = mr.month
ORDER BY month;

-- ============================================================================
-- BACKUP EFFICIENCY TREND — How backup performance changes over time
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_backup_efficiency AS
WITH backup_metrics AS (
    SELECT
        bs.id,
        date(bs.started_at) AS backup_date,
        bs.session_type,
        bs.duration_secs,
        bs.total_size_bytes,
        bs.copied_size_bytes,
        bs.excluded_size_bytes,
        bs.saved_pct,
        bs.speed_bytes_per_sec,
        bs.projects_backed_up,
        bs.files_copied,
        ROW_NUMBER() OVER (ORDER BY bs.started_at) AS backup_number,
        LAG(bs.duration_secs) OVER (ORDER BY bs.started_at) AS prev_duration,
        LAG(bs.total_size_bytes) OVER (ORDER BY bs.started_at) AS prev_total_size
    FROM backup_session bs
    WHERE bs.status = 'completed'
)
SELECT
    backup_date,
    session_type,
    ROUND(duration_secs, 1) AS duration_secs,
    ROUND(CAST(total_size_bytes AS REAL) / (1024*1024*1024), 2) AS total_gb,
    ROUND(CAST(copied_size_bytes AS REAL) / (1024*1024*1024), 2) AS copied_gb,
    ROUND(CAST(excluded_size_bytes AS REAL) / (1024*1024*1024), 2) AS saved_gb,
    saved_pct,
    ROUND(speed_bytes_per_sec / (1024*1024), 1) AS speed_mbps,
    projects_backed_up,
    files_copied,
    backup_number,
    CASE
        WHEN prev_duration IS NOT NULL AND prev_duration > 0
        THEN ROUND((duration_secs - prev_duration) / prev_duration * 100, 1)
        ELSE NULL
    END AS duration_change_pct,
    CASE
        WHEN prev_total_size IS NOT NULL AND prev_total_size > 0
        THEN ROUND((CAST(total_size_bytes AS REAL) - prev_total_size) / prev_total_size * 100, 1)
        ELSE NULL
    END AS size_change_pct
FROM backup_metrics
ORDER BY backup_date;

-- ============================================================================
-- End of Recursive Queries v2.0
-- ============================================================================
