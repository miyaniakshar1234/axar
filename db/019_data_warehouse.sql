-- ============================================================================
-- AXAR SQL — Data Warehouse & Dimensional Analytics
-- From PRD.md: "Data warehousing for long-term analytics and reporting"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Fact Tables — Core measurement tables
-- ============================================================================

-- Scan fact table (each scan event is a fact)
CREATE TABLE IF NOT EXISTS fact_scans (
    scan_id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    scan_date_key INTEGER NOT NULL,
    scan_time_key INTEGER NOT NULL,
    scanner_type TEXT NOT NULL DEFAULT 'full',
    files_scanned INTEGER DEFAULT 0,
    directories_scanned INTEGER DEFAULT 0,
    total_lines INTEGER DEFAULT 0,
    total_size_bytes INTEGER DEFAULT 0,
    issues_found INTEGER DEFAULT 0,
    warnings_found INTEGER DEFAULT 0,
    errors_found INTEGER DEFAULT 0,
    duration_ms INTEGER DEFAULT 0,
    throughput_files_per_sec REAL DEFAULT 0.0,
    throughput_mb_per_sec REAL DEFAULT 0.0,
    languages_detected INTEGER DEFAULT 0,
    test_files_found INTEGER DEFAULT 0,
    config_files_found INTEGER DEFAULT 0,
    health_score REAL DEFAULT 0.0,
    is_incremental INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id),
    FOREIGN KEY (scan_date_key) REFERENCES dim_date(date_key),
    FOREIGN KEY (scan_time_key) REFERENCES dim_time(time_key)
);

-- Build fact table
CREATE TABLE IF NOT EXISTS fact_builds (
    build_id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    build_date_key INTEGER NOT NULL,
    build_type TEXT NOT NULL CHECK (build_type IN ('debug', 'release', 'test', 'lint', 'bench')),
    status TEXT NOT NULL CHECK (status IN ('success', 'failure', 'cancelled', 'timeout')),
    duration_ms INTEGER DEFAULT 0,
    compile_time_ms INTEGER DEFAULT 0,
    link_time_ms INTEGER DEFAULT 0,
    warnings INTEGER DEFAULT 0,
    errors INTEGER DEFAULT 0,
    artifact_size_bytes INTEGER DEFAULT 0,
    cache_hits INTEGER DEFAULT 0,
    cache_misses INTEGER DEFAULT 0,
    memory_peak_mb REAL DEFAULT 0.0,
    cpu_peak_pct REAL DEFAULT 0.0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

-- Dependency fact table
CREATE TABLE IF NOT EXISTS fact_dependencies (
    dep_id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    snapshot_date_key INTEGER NOT NULL,
    dep_name TEXT NOT NULL,
    dep_version TEXT NOT NULL,
    dep_type TEXT DEFAULT 'runtime' CHECK (dep_type IN ('runtime', 'dev', 'build', 'optional', 'peer')),
    is_outdated INTEGER DEFAULT 0,
    is_vulnerable INTEGER DEFAULT 0,
    vulnerability_count INTEGER DEFAULT 0,
    vulnerability_severity TEXT DEFAULT 'none' CHECK (vulnerability_severity IN ('none', 'low', 'medium', 'high', 'critical')),
    license TEXT DEFAULT 'unknown',
    license_risk TEXT DEFAULT 'unknown' CHECK (license_risk IN ('none', 'low', 'medium', 'high', 'unknown')),
    size_bytes INTEGER DEFAULT 0,
    transitive_deps INTEGER DEFAULT 0,
    last_publish_date TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

-- Code quality fact table
CREATE TABLE IF NOT EXISTS fact_code_quality (
    quality_id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL,
    analysis_date_key INTEGER NOT NULL,
    language TEXT NOT NULL,
    file_path TEXT NOT NULL,
    lines_of_code INTEGER DEFAULT 0,
    cyclomatic_complexity REAL DEFAULT 0.0,
    cognitive_complexity REAL DEFAULT 0.0,
    maintainability_index REAL DEFAULT 0.0,
    duplicated_lines INTEGER DEFAULT 0,
    code_smells INTEGER DEFAULT 0,
    technical_debt_minutes INTEGER DEFAULT 0,
    test_coverage_pct REAL DEFAULT 0.0,
    comment_ratio REAL DEFAULT 0.0,
    grade TEXT DEFAULT 'C' CHECK (grade IN ('A', 'B', 'C', 'D', 'F')),
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

-- ============================================================================
-- 2. Dimension Tables
-- ============================================================================

-- Date dimension for time-based analytics
CREATE TABLE IF NOT EXISTS dim_date (
    date_key INTEGER PRIMARY KEY,
    full_date TEXT NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    month INTEGER NOT NULL,
    month_name TEXT NOT NULL,
    week INTEGER NOT NULL,
    day_of_month INTEGER NOT NULL,
    day_of_week INTEGER NOT NULL,
    day_name TEXT NOT NULL,
    is_weekend INTEGER NOT NULL DEFAULT 0,
    is_holiday INTEGER NOT NULL DEFAULT 0,
    fiscal_year INTEGER NOT NULL,
    fiscal_quarter INTEGER NOT NULL
);

-- Time dimension for intra-day analysis
CREATE TABLE IF NOT EXISTS dim_time (
    time_key INTEGER PRIMARY KEY,
    hour INTEGER NOT NULL,
    minute INTEGER NOT NULL,
    period TEXT NOT NULL CHECK (period IN ('AM', 'PM')),
    hour_12 INTEGER NOT NULL,
    time_bucket TEXT NOT NULL CHECK (time_bucket IN (
        'early_morning', 'morning', 'late_morning',
        'afternoon', 'late_afternoon', 'evening', 'night'
    )),
    is_business_hours INTEGER NOT NULL DEFAULT 0
);

-- ============================================================================
-- 3. Populate Date Dimension (2024-2026)
-- ============================================================================

INSERT OR IGNORE INTO dim_date
WITH RECURSIVE dates(n) AS (
    SELECT 0
    UNION ALL
    SELECT n + 1 FROM dates WHERE n < 1095
)
SELECT
    CAST(STRFTIME('%Y%m%d', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS date_key,
    DATE('2024-01-01', '+' || n || ' days') AS full_date,
    CAST(STRFTIME('%Y', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS year,
    (CAST(STRFTIME('%m', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) - 1) / 3 + 1 AS quarter,
    CAST(STRFTIME('%m', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS month,
    CASE CAST(STRFTIME('%m', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER)
        WHEN 1 THEN 'January' WHEN 2 THEN 'February' WHEN 3 THEN 'March'
        WHEN 4 THEN 'April' WHEN 5 THEN 'May' WHEN 6 THEN 'June'
        WHEN 7 THEN 'July' WHEN 8 THEN 'August' WHEN 9 THEN 'September'
        WHEN 10 THEN 'October' WHEN 11 THEN 'November' WHEN 12 THEN 'December'
    END AS month_name,
    CAST(STRFTIME('%W', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS week,
    CAST(STRFTIME('%d', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS day_of_month,
    CAST(STRFTIME('%w', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS day_of_week,
    CASE CAST(STRFTIME('%w', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER)
        WHEN 0 THEN 'Sunday' WHEN 1 THEN 'Monday' WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday' WHEN 4 THEN 'Thursday' WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
    END AS day_name,
    CASE WHEN CAST(STRFTIME('%w', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) IN (0, 6) THEN 1 ELSE 0 END AS is_weekend,
    0 AS is_holiday,
    CAST(STRFTIME('%Y', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) AS fiscal_year,
    (CAST(STRFTIME('%m', DATE('2024-01-01', '+' || n || ' days')) AS INTEGER) - 1) / 3 + 1 AS fiscal_quarter
FROM dates;

-- ============================================================================
-- 4. Populate Time Dimension
-- ============================================================================

INSERT OR IGNORE INTO dim_time
WITH RECURSIVE times(n) AS (
    SELECT 0
    UNION ALL
    SELECT n + 1 FROM times WHERE n < 1439
)
SELECT
    n AS time_key,
    n / 60 AS hour,
    n % 60 AS minute,
    CASE WHEN n / 60 < 12 THEN 'AM' ELSE 'PM' END AS period,
    CASE WHEN n / 60 = 0 THEN 12 WHEN n / 60 > 12 THEN n / 60 - 12 ELSE n / 60 END AS hour_12,
    CASE
        WHEN n / 60 < 6 THEN 'night'
        WHEN n / 60 < 9 THEN 'early_morning'
        WHEN n / 60 < 12 THEN 'morning'
        WHEN n / 60 < 13 THEN 'late_morning'
        WHEN n / 60 < 15 THEN 'afternoon'
        WHEN n / 60 < 18 THEN 'late_afternoon'
        WHEN n / 60 < 21 THEN 'evening'
        ELSE 'night'
    END AS time_bucket,
    CASE WHEN n / 60 >= 9 AND n / 60 < 17 THEN 1 ELSE 0 END AS is_business_hours
FROM times;

-- ============================================================================
-- 5. Monthly Aggregation Views
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_monthly_scan_summary AS
SELECT
    d.year,
    d.month,
    d.month_name,
    COUNT(f.scan_id) AS total_scans,
    SUM(f.files_scanned) AS total_files,
    SUM(f.total_lines) AS total_lines,
    SUM(f.total_size_bytes) AS total_bytes,
    AVG(f.duration_ms) AS avg_duration_ms,
    AVG(f.health_score) AS avg_health,
    SUM(f.issues_found) AS total_issues,
    SUM(f.errors_found) AS total_errors,
    MAX(f.files_scanned) AS peak_files,
    SUM(CASE WHEN f.health_score >= 80 THEN 1 ELSE 0 END) AS healthy_scans,
    SUM(CASE WHEN f.health_score < 50 THEN 1 ELSE 0 END) AS unhealthy_scans
FROM fact_scans f
JOIN dim_date d ON f.scan_date_key = d.date_key
GROUP BY d.year, d.month, d.month_name
ORDER BY d.year, d.month;

-- ============================================================================
-- 6. Build Performance Analytics
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_build_performance AS
WITH build_stats AS (
    SELECT
        project_id,
        build_type,
        status,
        duration_ms,
        warnings,
        errors,
        cache_hits,
        cache_misses,
        CASE
            WHEN cache_hits + cache_misses > 0
            THEN CAST(cache_hits AS REAL) / (cache_hits + cache_misses) * 100
            ELSE 0
        END AS cache_hit_rate,
        CASE
            WHEN status = 'success' THEN 1
            ELSE 0
        END AS is_success
    FROM fact_builds
)
SELECT
    project_id,
    build_type,
    COUNT(*) AS total_builds,
    SUM(is_success) AS successful,
    COUNT(*) - SUM(is_success) AS failed,
    ROUND(CAST(SUM(is_success) AS REAL) / COUNT(*) * 100, 1) AS success_rate,
    ROUND(AVG(duration_ms), 0) AS avg_duration_ms,
    MIN(duration_ms) AS min_duration_ms,
    MAX(duration_ms) AS max_duration_ms,
    ROUND(AVG(cache_hit_rate), 1) AS avg_cache_rate,
    SUM(warnings) AS total_warnings,
    SUM(errors) AS total_errors,
    CASE
        WHEN CAST(SUM(is_success) AS REAL) / COUNT(*) >= 0.95 THEN '🟢 EXCELLENT'
        WHEN CAST(SUM(is_success) AS REAL) / COUNT(*) >= 0.80 THEN '🟡 GOOD'
        WHEN CAST(SUM(is_success) AS REAL) / COUNT(*) >= 0.60 THEN '🟠 FAIR'
        ELSE '🔴 POOR'
    END AS reliability_tier
FROM build_stats
GROUP BY project_id, build_type
ORDER BY success_rate DESC;

-- ============================================================================
-- 7. Dependency Risk Matrix
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dependency_risk_matrix AS
SELECT
    project_id,
    dep_name,
    dep_version,
    dep_type,
    license,
    is_outdated,
    is_vulnerable,
    vulnerability_count,
    vulnerability_severity,
    license_risk,
    -- Risk score calculation
    (CASE WHEN is_outdated THEN 20 ELSE 0 END +
     CASE WHEN is_vulnerable THEN 30 ELSE 0 END +
     CASE vulnerability_severity
        WHEN 'critical' THEN 50
        WHEN 'high' THEN 35
        WHEN 'medium' THEN 20
        WHEN 'low' THEN 10
        ELSE 0
     END +
     CASE license_risk
        WHEN 'high' THEN 25
        WHEN 'medium' THEN 15
        WHEN 'low' THEN 5
        ELSE 0
     END) AS risk_score,
    CASE
        WHEN (CASE WHEN is_outdated THEN 20 ELSE 0 END +
              CASE WHEN is_vulnerable THEN 30 ELSE 0 END +
              CASE vulnerability_severity WHEN 'critical' THEN 50 WHEN 'high' THEN 35 ELSE 0 END) > 60
        THEN '🔴 CRITICAL'
        WHEN (CASE WHEN is_outdated THEN 20 ELSE 0 END +
              CASE WHEN is_vulnerable THEN 30 ELSE 0 END) > 30
        THEN '🟡 WARNING'
        ELSE '🟢 OK'
    END AS risk_tier,
    CASE
        WHEN is_vulnerable AND vulnerability_severity IN ('critical', 'high')
        THEN 'IMMEDIATE: Update to non-vulnerable version'
        WHEN is_outdated AND is_vulnerable
        THEN 'URGENT: Update both version and security patches'
        WHEN is_outdated
        THEN 'MODERATE: Plan version update'
        WHEN license_risk = 'high'
        THEN 'REVIEW: Check license compliance'
        ELSE 'OK: No action needed'
    END AS recommendation
FROM fact_dependencies
ORDER BY risk_score DESC;

-- ============================================================================
-- 8. Code Quality Trends
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_code_quality_trends AS
WITH quality_by_month AS (
    SELECT
        d.year,
        d.month,
        d.month_name,
        f.language,
        COUNT(*) AS files_analyzed,
        SUM(f.lines_of_code) AS total_loc,
        AVG(f.cyclomatic_complexity) AS avg_complexity,
        AVG(f.maintainability_index) AS avg_maintainability,
        SUM(f.duplicated_lines) AS total_duplication,
        SUM(f.code_smells) AS total_smells,
        SUM(f.technical_debt_minutes) AS total_debt_min,
        AVG(f.test_coverage_pct) AS avg_coverage,
        SUM(CASE WHEN f.grade = 'A' THEN 1 ELSE 0 END) AS grade_a,
        SUM(CASE WHEN f.grade IN ('D', 'F') THEN 1 ELSE 0 END) AS grade_poor
    FROM fact_code_quality f
    JOIN dim_date d ON f.analysis_date_key = d.date_key
    GROUP BY d.year, d.month, d.month_name, f.language
)
SELECT
    year,
    month,
    month_name,
    language,
    files_analyzed,
    total_loc,
    ROUND(avg_complexity, 1) AS avg_complexity,
    ROUND(avg_maintainability, 1) AS avg_maintainability,
    total_duplication,
    total_smells,
    ROUND(total_debt_min / 60.0, 1) AS tech_debt_hours,
    ROUND(avg_coverage, 1) AS avg_test_coverage,
    grade_a,
    grade_poor,
    CASE
        WHEN avg_maintainability >= 80 AND avg_complexity < 10 THEN '🟢 EXCELLENT'
        WHEN avg_maintainability >= 60 AND avg_complexity < 20 THEN '🟡 GOOD'
        WHEN avg_maintainability >= 40 THEN '🟠 FAIR'
        ELSE '🔴 POOR'
    END AS quality_tier
FROM quality_by_month
ORDER BY year, month, language;

-- ============================================================================
-- 9. Executive Data Warehouse Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_warehouse_dashboard AS
SELECT
    -- Scan metrics
    (SELECT COUNT(*) FROM fact_scans) AS total_scans,
    (SELECT SUM(files_scanned) FROM fact_scans) AS total_files_scanned,
    (SELECT SUM(total_lines) FROM fact_scans) AS total_lines_scanned,
    (SELECT ROUND(AVG(health_score), 1) FROM fact_scans) AS avg_health_score,
    (SELECT ROUND(AVG(duration_ms), 0) FROM fact_scans) AS avg_scan_duration_ms,

    -- Build metrics
    (SELECT COUNT(*) FROM fact_builds) AS total_builds,
    (SELECT ROUND(SUM(CASE WHEN status = 'success' THEN 1.0 ELSE 0 END) / MAX(COUNT(*), 1) * 100, 1) FROM fact_builds) AS build_success_rate,
    (SELECT ROUND(AVG(duration_ms), 0) FROM fact_builds) AS avg_build_duration_ms,

    -- Dependency metrics
    (SELECT COUNT(DISTINCT dep_name) FROM fact_dependencies) AS unique_deps,
    (SELECT COUNT(*) FROM fact_dependencies WHERE is_vulnerable = 1) AS vulnerable_deps,
    (SELECT COUNT(*) FROM fact_dependencies WHERE is_outdated = 1) AS outdated_deps,

    -- Code quality metrics
    (SELECT COUNT(DISTINCT file_path) FROM fact_code_quality) AS analyzed_files,
    (SELECT ROUND(AVG(maintainability_index), 1) FROM fact_code_quality) AS avg_maintainability,
    (SELECT SUM(technical_debt_minutes) FROM fact_code_quality) AS total_debt_minutes,
    (SELECT ROUND(AVG(test_coverage_pct), 1) FROM fact_code_quality) AS avg_test_coverage,

    -- Date range
    (SELECT MIN(full_date) FROM dim_date) AS date_range_start,
    (SELECT MAX(full_date) FROM dim_date) AS date_range_end,

    -- Time dimension
    (SELECT COUNT(*) FROM dim_time WHERE is_business_hours = 1) AS business_minutes_per_day;

-- ============================================================================
-- 10. Automated Triggers
-- ============================================================================

-- Auto populate date key on scan insert
CREATE TRIGGER IF NOT EXISTS trg_scan_date_key
AFTER INSERT ON fact_scans
WHEN NEW.scan_date_key = 0
BEGIN
    UPDATE fact_scans SET
        scan_date_key = CAST(STRFTIME('%Y%m%d', NEW.created_at) AS INTEGER),
        scan_time_key = CAST(STRFTIME('%H', NEW.created_at) AS INTEGER) * 60 +
                        CAST(STRFTIME('%M', NEW.created_at) AS INTEGER)
    WHERE scan_id = NEW.scan_id;
END;

-- Auto calculate build cache hit rate
CREATE TRIGGER IF NOT EXISTS trg_build_cache_calc
AFTER INSERT ON fact_builds
WHEN NEW.cache_hits + NEW.cache_misses > 0
BEGIN
    UPDATE fact_builds SET
        build_date_key = CAST(STRFTIME('%Y%m%d', NEW.created_at) AS INTEGER)
    WHERE build_id = NEW.build_id AND build_date_key = 0;
END;

-- Alert trigger for critical vulnerabilities
CREATE TRIGGER IF NOT EXISTS trg_critical_vuln_alert
AFTER INSERT ON fact_dependencies
WHEN NEW.vulnerability_severity = 'critical'
BEGIN
    INSERT INTO activity_timeline (project_id, event_type, title, description, impact_score, tags)
    VALUES (
        NEW.project_id,
        'incident',
        'Critical Vulnerability: ' || NEW.dep_name,
        'Version ' || NEW.dep_version || ' has ' || NEW.vulnerability_count ||
        ' critical vulnerabilities. Immediate action required.',
        1.0,
        '["security", "vulnerability", "critical"]'
    );
END;
