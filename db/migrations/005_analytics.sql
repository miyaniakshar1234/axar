-- ============================================================================
-- AXAR Analytics Queries — v2.0
-- Developer DNA calculations, productivity, trends, and comparative scoring
-- ============================================================================

-- ============================================================================
-- DEVELOPER DNA — Language distribution with trend (FR-014)
-- ============================================================================

-- Language usage weighted by recency (more recent = higher weight)
CREATE VIEW IF NOT EXISTS vw_developer_dna AS
WITH language_stats AS (
    SELECT
        pf.language,
        SUM(pf.line_count) AS total_lines,
        SUM(pf.code_lines) AS total_code_lines,
        COUNT(DISTINCT pf.project_id) AS project_count,
        COUNT(*) AS file_count,
        MAX(pf.last_modified) AS last_used,
        -- Recency weight: files modified in last 30 days get 3x, 90 days 2x, else 1x
        SUM(CASE
            WHEN julianday('now') - julianday(pf.last_modified) <= 30 THEN pf.line_count * 3.0
            WHEN julianday('now') - julianday(pf.last_modified) <= 90 THEN pf.line_count * 2.0
            ELSE pf.line_count * 1.0
        END) AS weighted_lines
    FROM project_file pf
    WHERE pf.language IS NOT NULL
    GROUP BY pf.language
),
total_weighted AS (
    SELECT SUM(weighted_lines) AS total FROM language_stats
)
SELECT
    ls.language,
    ls.total_lines,
    ls.total_code_lines,
    ls.project_count,
    ls.file_count,
    ls.last_used,
    ROUND(CAST(ls.total_lines AS REAL) / NULLIF((SELECT SUM(total_lines) FROM language_stats), 0) * 100, 2) AS raw_percentage,
    ROUND(CAST(ls.weighted_lines AS REAL) / NULLIF(tw.total, 0) * 100, 2) AS weighted_percentage,
    RANK() OVER (ORDER BY ls.weighted_lines DESC) AS rank_by_weight,
    RANK() OVER (ORDER BY ls.total_lines DESC) AS rank_by_volume,
    CASE
        WHEN RANK() OVER (ORDER BY ls.weighted_lines DESC) = 1 THEN 'primary'
        WHEN RANK() OVER (ORDER BY ls.weighted_lines DESC) <= 3 THEN 'strong'
        WHEN ls.weighted_lines > 0 THEN 'familiar'
        ELSE 'minimal'
    END AS proficiency_level
FROM language_stats ls
CROSS JOIN total_weighted tw
ORDER BY ls.weighted_lines DESC;

-- ============================================================================
-- LANGUAGE EVOLUTION — Monthly language trend for timeline (FR-015)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_language_evolution AS
WITH monthly_lang AS (
    SELECT
        strftime('%Y-%m', ae.timestamp) AS month,
        ae.language,
        SUM(ae.lines_changed) AS lines_changed,
        COUNT(*) AS events
    FROM activity_event ae
    WHERE ae.language IS NOT NULL
    GROUP BY strftime('%Y-%m', ae.timestamp), ae.language
),
monthly_total AS (
    SELECT month, SUM(lines_changed) AS total_lines FROM monthly_lang GROUP BY month
)
SELECT
    ml.month,
    ml.language,
    ml.lines_changed,
    ml.events,
    ROUND(CAST(ml.lines_changed AS REAL) / NULLIF(mt.total_lines, 0) * 100, 2) AS month_percentage,
    -- Running total percentage for stacked area chart
    SUM(ROUND(CAST(ml.lines_changed AS REAL) / NULLIF(mt.total_lines, 0) * 100, 2))
        OVER (PARTITION BY ml.month ORDER BY ml.lines_changed DESC) AS cumulative_pct
FROM monthly_lang ml
JOIN monthly_total mt ON ml.month = mt.month
ORDER BY ml.month DESC, ml.lines_changed DESC;

-- ============================================================================
-- BEHAVIORAL PATTERN DETECTION — Recurring patterns (FR-016)
-- ============================================================================

-- Project abandonment analysis
CREATE VIEW IF NOT EXISTS vw_abandonment_patterns AS
WITH project_lifecycle AS (
    SELECT
        p.id,
        p.name,
        p.primary_language,
        p.project_type,
        p.total_lines,
        p.git_total_commits,
        p.status,
        p.created_at,
        p.last_modified,
        p.days_since_activity,
        CASE
            WHEN p.total_lines < 100 THEN 'skeleton'
            WHEN p.total_lines < 500 THEN 'prototype'
            WHEN p.total_lines < 2000 THEN 'developing'
            WHEN p.total_lines < 10000 THEN 'substantial'
            ELSE 'mature'
        END AS project_stage,
        CASE
            WHEN p.has_readme = 0 AND p.has_tests = 0 THEN 'missing_both'
            WHEN p.has_readme = 0 THEN 'missing_readme'
            WHEN p.has_tests = 0 THEN 'missing_tests'
            ELSE 'complete'
        END AS completion_indicators,
        -- Calculate lifecycle in days
        CAST(julianday(COALESCE(p.last_modified, p.created_at)) - julianday(p.created_at) AS INTEGER) AS active_days
    FROM project p
)
SELECT
    project_stage,
    COUNT(*) AS project_count,
    SUM(CASE WHEN status = 'abandoned' THEN 1 ELSE 0 END) AS abandoned_count,
    ROUND(
        CAST(SUM(CASE WHEN status = 'abandoned' THEN 1 ELSE 0 END) AS REAL) /
        NULLIF(COUNT(*), 0) * 100, 1
    ) AS abandonment_rate,
    ROUND(AVG(active_days), 0) AS avg_active_days,
    ROUND(AVG(total_lines), 0) AS avg_lines_at_stop,
    GROUP_CONCAT(DISTINCT primary_language) AS languages_involved,
    GROUP_CONCAT(DISTINCT completion_indicators) AS common_missing
FROM project_lifecycle
GROUP BY project_stage
ORDER BY abandonment_rate DESC;

-- Technology repetition analysis
CREATE VIEW IF NOT EXISTS vw_technology_repetition AS
SELECT
    p.framework,
    p.primary_language,
    p.project_type,
    COUNT(*) AS repeat_count,
    ROUND(AVG(p.quality_score), 1) AS avg_quality,
    ROUND(AVG(p.total_lines), 0) AS avg_size,
    SUM(CASE WHEN p.status = 'active' THEN 1 ELSE 0 END) AS active_count,
    SUM(CASE WHEN p.status = 'abandoned' THEN 1 ELSE 0 END) AS abandoned_count,
    CASE
        WHEN COUNT(*) >= 5 THEN 'heavy_repetition'
        WHEN COUNT(*) >= 3 THEN 'moderate_repetition'
        WHEN COUNT(*) >= 2 THEN 'some_repetition'
        ELSE 'unique'
    END AS repetition_level
FROM project p
WHERE p.framework IS NOT NULL
GROUP BY p.framework, p.primary_language, p.project_type
HAVING COUNT(*) >= 2
ORDER BY repeat_count DESC;

-- ============================================================================
-- PRODUCTIVITY FINGERPRINT (FR-017)
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_productivity_fingerprint AS
WITH session_stats AS (
    SELECT
        ws.machine_id,
        COUNT(*) AS total_sessions,
        SUM(ws.duration_mins) AS total_minutes,
        ROUND(AVG(ws.duration_mins), 1) AS avg_session_mins,
        MAX(ws.duration_mins) AS longest_session_mins,
        SUM(ws.lines_changed) AS total_lines,
        SUM(ws.events_count) AS total_events,
        SUM(ws.projects_touched) AS total_project_touches
    FROM work_session ws
    GROUP BY ws.machine_id
),
peak_hour AS (
    SELECT machine_id, hour_of_day AS peak
    FROM (
        SELECT ae.machine_id, ae.hour_of_day, COUNT(*) AS cnt,
               ROW_NUMBER() OVER (PARTITION BY ae.machine_id ORDER BY COUNT(*) DESC) AS rn
        FROM activity_event ae
        GROUP BY ae.machine_id, ae.hour_of_day
    ) WHERE rn = 1
),
peak_day AS (
    SELECT machine_id, day_of_week AS peak
    FROM (
        SELECT ae.machine_id, ae.day_of_week, COUNT(*) AS cnt,
               ROW_NUMBER() OVER (PARTITION BY ae.machine_id ORDER BY COUNT(*) DESC) AS rn
        FROM activity_event ae
        GROUP BY ae.machine_id, ae.day_of_week
    ) WHERE rn = 1
)
SELECT
    ss.machine_id,
    ss.total_sessions,
    ROUND(ss.total_minutes / 60.0, 1) AS total_hours,
    ss.avg_session_mins,
    ss.longest_session_mins,
    ss.total_lines,
    ss.total_events,
    ph.peak AS peak_hour,
    CASE ph.peak
        WHEN 0 THEN '12am' WHEN 6 THEN '6am' WHEN 9 THEN '9am' WHEN 12 THEN '12pm'
        WHEN 15 THEN '3pm' WHEN 18 THEN '6pm' WHEN 21 THEN '9pm'
        ELSE ph.peak || ':00'
    END AS peak_hour_label,
    pd.peak AS peak_day_num,
    CASE pd.peak
        WHEN 0 THEN 'Sunday' WHEN 1 THEN 'Monday' WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday' WHEN 4 THEN 'Thursday' WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
    END AS peak_day_name,
    ROUND(CAST(ss.total_lines AS REAL) / NULLIF(ss.total_sessions, 0), 0) AS lines_per_session,
    ROUND(CAST(ss.total_lines AS REAL) / NULLIF(ss.total_minutes, 0) * 60, 0) AS lines_per_hour
FROM session_stats ss
LEFT JOIN peak_hour ph ON ss.machine_id = ph.machine_id
LEFT JOIN peak_day pd ON ss.machine_id = pd.machine_id;

-- ============================================================================
-- BLIND SPOT ANALYSIS (FR-018) — Compares dev portfolio vs taxonomy
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_blind_spots AS
WITH dev_languages AS (
    SELECT DISTINCT primary_language AS language FROM project WHERE primary_language IS NOT NULL
    UNION
    SELECT DISTINCT secondary_language FROM project WHERE secondary_language IS NOT NULL
    UNION
    SELECT DISTINCT language FROM project_file WHERE language IS NOT NULL
),
dev_patterns AS (
    SELECT DISTINCT architecture_pattern AS pattern FROM project WHERE architecture_pattern IS NOT NULL
)
SELECT
    lt.name AS technology,
    lt.category,
    lt.paradigm,
    lt.difficulty,
    lt.popularity_rank,
    CASE WHEN dl.language IS NOT NULL THEN 1 ELSE 0 END AS has_experience,
    CASE
        WHEN dl.language IS NOT NULL THEN 'experienced'
        WHEN lt.popularity_rank <= 10 THEN 'recommended'
        WHEN lt.difficulty = 'beginner' THEN 'easy_to_learn'
        ELSE 'optional'
    END AS learning_priority
FROM language_taxonomy lt
LEFT JOIN dev_languages dl ON lower(lt.name) = lower(dl.language)
ORDER BY has_experience ASC, lt.popularity_rank ASC;

-- Architecture pattern blind spots
CREATE VIEW IF NOT EXISTS vw_pattern_blind_spots AS
WITH dev_patterns AS (
    SELECT DISTINCT architecture_pattern AS pattern FROM project WHERE architecture_pattern IS NOT NULL
)
SELECT
    pt.name AS pattern,
    pt.category,
    pt.description,
    pt.complexity,
    CASE WHEN dp.pattern IS NOT NULL THEN 1 ELSE 0 END AS has_implemented,
    CASE
        WHEN dp.pattern IS NOT NULL THEN 'experienced'
        WHEN pt.complexity = 'simple' THEN 'easy_to_learn'
        WHEN pt.complexity = 'moderate' THEN 'recommended'
        ELSE 'advanced'
    END AS recommendation
FROM pattern_taxonomy pt
LEFT JOIN dev_patterns dp ON lower(pt.name) = lower(dp.pattern)
ORDER BY has_implemented ASC, pt.complexity ASC;

-- ============================================================================
-- STREAK CALCULATION — Consecutive days with code activity
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_current_streak AS
WITH daily_activity AS (
    SELECT DISTINCT date(ae.timestamp) AS activity_date
    FROM activity_event ae
    ORDER BY activity_date DESC
),
streak_calc AS (
    SELECT
        activity_date,
        julianday(activity_date) - ROW_NUMBER() OVER (ORDER BY activity_date DESC) AS streak_group
    FROM daily_activity
)
SELECT
    MIN(activity_date) AS streak_start,
    MAX(activity_date) AS streak_end,
    COUNT(*) AS streak_days,
    CASE
        WHEN MAX(activity_date) = date('now') THEN 'active'
        WHEN MAX(activity_date) = date('now', '-1 day') THEN 'at_risk'
        ELSE 'broken'
    END AS streak_status
FROM streak_calc
WHERE streak_group = (
    SELECT streak_group FROM streak_calc WHERE activity_date = (SELECT MAX(activity_date) FROM daily_activity) LIMIT 1
);

-- ============================================================================
-- BEST STREAK — Longest consecutive coding streak ever
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_best_streak AS
WITH daily_activity AS (
    SELECT DISTINCT date(ae.timestamp) AS activity_date
    FROM activity_event ae
),
streak_calc AS (
    SELECT
        activity_date,
        julianday(activity_date) - ROW_NUMBER() OVER (ORDER BY activity_date) AS streak_group
    FROM daily_activity
),
streaks AS (
    SELECT
        streak_group,
        MIN(activity_date) AS streak_start,
        MAX(activity_date) AS streak_end,
        COUNT(*) AS streak_days
    FROM streak_calc
    GROUP BY streak_group
)
SELECT
    streak_start,
    streak_end,
    streak_days,
    RANK() OVER (ORDER BY streak_days DESC) AS streak_rank
FROM streaks
ORDER BY streak_days DESC
LIMIT 10;

-- ============================================================================
-- QUALITY TREND — Quality score changes over time
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_quality_trend AS
WITH quality_timeline AS (
    SELECT
        al.record_id AS project_id,
        al.timestamp,
        json_extract(al.old_values, '$.quality_score') AS old_quality,
        json_extract(al.new_values, '$.quality_score') AS new_quality,
        json_extract(al.new_values, '$.health_score') AS new_health
    FROM audit_log al
    WHERE al.table_name = 'project'
        AND al.operation = 'UPDATE'
        AND json_extract(al.new_values, '$.quality_score') IS NOT NULL
)
SELECT
    qt.project_id,
    p.name AS project_name,
    qt.timestamp,
    CAST(qt.old_quality AS INTEGER) AS old_quality,
    CAST(qt.new_quality AS INTEGER) AS new_quality,
    CAST(qt.new_quality AS INTEGER) - CAST(qt.old_quality AS INTEGER) AS quality_delta,
    CAST(qt.new_health AS INTEGER) AS health_score
FROM quality_timeline qt
JOIN project p ON qt.project_id = p.id
ORDER BY qt.timestamp DESC;

-- ============================================================================
-- PROJECT SIMILARITY — Find similar projects based on stack
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_project_similarity AS
SELECT
    p1.id AS project_a_id,
    p1.name AS project_a_name,
    p2.id AS project_b_id,
    p2.name AS project_b_name,
    p1.primary_language AS shared_language,
    p1.framework AS shared_framework,
    -- Similarity score based on matching attributes
    (CASE WHEN p1.primary_language = p2.primary_language THEN 30 ELSE 0 END +
     CASE WHEN p1.framework = p2.framework THEN 25 ELSE 0 END +
     CASE WHEN p1.project_type = p2.project_type THEN 20 ELSE 0 END +
     CASE WHEN p1.architecture_pattern = p2.architecture_pattern THEN 15 ELSE 0 END +
     CASE WHEN ABS(p1.total_lines - p2.total_lines) < p1.total_lines * 0.3 THEN 10 ELSE 0 END
    ) AS similarity_score
FROM project p1
JOIN project p2 ON p1.id < p2.id
WHERE p1.primary_language = p2.primary_language
    AND (CASE WHEN p1.primary_language = p2.primary_language THEN 30 ELSE 0 END +
         CASE WHEN p1.framework = p2.framework THEN 25 ELSE 0 END +
         CASE WHEN p1.project_type = p2.project_type THEN 20 ELSE 0 END +
         CASE WHEN p1.architecture_pattern = p2.architecture_pattern THEN 15 ELSE 0 END) >= 50
ORDER BY similarity_score DESC;

-- ============================================================================
-- WEEKLY ACTIVITY REPORT
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_weekly_report AS
SELECT
    strftime('%Y-W%W', ae.timestamp) AS week,
    COUNT(*) AS total_events,
    SUM(ae.lines_changed) AS lines_changed,
    COUNT(DISTINCT ae.project_id) AS projects_touched,
    COUNT(DISTINCT ae.language) AS languages_used,
    SUM(CASE WHEN ae.event_type = 'commit' THEN 1 ELSE 0 END) AS commits,
    SUM(CASE WHEN ae.event_type = 'file_create' THEN 1 ELSE 0 END) AS new_files,
    COUNT(DISTINCT date(ae.timestamp)) AS active_days,
    ROUND(COUNT(*) * 1.0 / NULLIF(COUNT(DISTINCT date(ae.timestamp)), 0), 1) AS events_per_day
FROM activity_event ae
GROUP BY strftime('%Y-W%W', ae.timestamp)
ORDER BY week DESC;

-- ============================================================================
-- End of Analytics v2.0
-- ============================================================================
