-- ============================================================================
-- AXAR SQL — Query Optimizer & Index Advisory Framework
-- From PRD.md: "Performance optimization with smart query analysis"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Query Log — Track all executed queries
-- ============================================================================

CREATE TABLE IF NOT EXISTS query_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    query_hash TEXT NOT NULL,
    query_text TEXT NOT NULL,
    query_type TEXT NOT NULL CHECK (query_type IN (
        'SELECT', 'INSERT', 'UPDATE', 'DELETE',
        'CREATE', 'ALTER', 'DROP', 'PRAGMA'
    )),
    tables_accessed TEXT DEFAULT '[]',
    execution_time_ms REAL NOT NULL DEFAULT 0,
    rows_examined INTEGER DEFAULT 0,
    rows_returned INTEGER DEFAULT 0,
    used_index TEXT DEFAULT '',
    full_scan INTEGER DEFAULT 0,
    temp_tables INTEGER DEFAULT 0,
    sort_operations INTEGER DEFAULT 0,
    project_id INTEGER DEFAULT NULL,
    executed_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (project_id) REFERENCES projects(id)
);

CREATE INDEX IF NOT EXISTS idx_query_log_hash ON query_log(query_hash);
CREATE INDEX IF NOT EXISTS idx_query_log_time ON query_log(executed_at);
CREATE INDEX IF NOT EXISTS idx_query_log_exec ON query_log(execution_time_ms);

-- ============================================================================
-- 2. Index Advisory — Recommended indexes
-- ============================================================================

CREATE TABLE IF NOT EXISTS index_advisory (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    table_name TEXT NOT NULL,
    column_names TEXT NOT NULL,
    index_type TEXT NOT NULL DEFAULT 'btree' CHECK (index_type IN (
        'btree', 'hash', 'covering', 'partial', 'composite'
    )),
    reason TEXT NOT NULL,
    estimated_improvement REAL DEFAULT 0,
    query_count INTEGER DEFAULT 1,
    status TEXT DEFAULT 'suggested' CHECK (status IN (
        'suggested', 'approved', 'applied', 'rejected', 'reverted'
    )),
    create_sql TEXT DEFAULT '',
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    applied_at TEXT DEFAULT NULL,
    UNIQUE(table_name, column_names)
);

-- ============================================================================
-- 3. Table Statistics — Size and usage tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS table_statistics (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    table_name TEXT NOT NULL,
    row_count INTEGER DEFAULT 0,
    avg_row_size_bytes INTEGER DEFAULT 0,
    total_size_bytes INTEGER DEFAULT 0,
    index_count INTEGER DEFAULT 0,
    index_size_bytes INTEGER DEFAULT 0,
    last_analyze TEXT DEFAULT NULL,
    read_count INTEGER DEFAULT 0,
    write_count INTEGER DEFAULT 0,
    fragmentation_pct REAL DEFAULT 0,
    collected_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(table_name)
);

-- ============================================================================
-- 4. Slow Query View — Identify performance bottlenecks
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_slow_queries AS
SELECT
    query_hash,
    query_type,
    SUBSTR(query_text, 1, 120) AS query_preview,
    COUNT(*) AS execution_count,
    ROUND(AVG(execution_time_ms), 2) AS avg_time_ms,
    ROUND(MAX(execution_time_ms), 2) AS max_time_ms,
    ROUND(MIN(execution_time_ms), 2) AS min_time_ms,
    ROUND(SUM(execution_time_ms), 2) AS total_time_ms,
    SUM(rows_examined) AS total_rows_examined,
    SUM(full_scan) AS full_scan_count,
    SUM(sort_operations) AS total_sorts,
    MAX(executed_at) AS last_executed,
    CASE
        WHEN AVG(execution_time_ms) > 1000 THEN '🔴 CRITICAL'
        WHEN AVG(execution_time_ms) > 500 THEN '🟠 SLOW'
        WHEN AVG(execution_time_ms) > 100 THEN '🟡 MODERATE'
        ELSE '🟢 FAST'
    END AS performance_tier,
    CASE
        WHEN SUM(full_scan) > 0 AND AVG(execution_time_ms) > 100
        THEN 'Consider adding index on accessed columns'
        WHEN AVG(rows_examined) > 1000 AND AVG(rows_returned) < 10
        THEN 'High examination-to-return ratio — needs optimization'
        WHEN SUM(sort_operations) > execution_count
        THEN 'Frequent sorting — consider indexed ORDER BY'
        ELSE 'No immediate optimization needed'
    END AS recommendation
FROM query_log
GROUP BY query_hash
HAVING COUNT(*) > 1
ORDER BY total_time_ms DESC;

-- ============================================================================
-- 5. Index Effectiveness View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_index_effectiveness AS
SELECT
    ts.table_name,
    ts.row_count,
    ts.index_count,
    ts.read_count,
    ts.write_count,
    CASE
        WHEN ts.read_count + ts.write_count > 0
        THEN ROUND(CAST(ts.read_count AS REAL) / (ts.read_count + ts.write_count) * 100, 1)
        ELSE 0
    END AS read_pct,
    ROUND(ts.total_size_bytes / 1024.0 / 1024.0, 2) AS table_size_mb,
    ROUND(ts.index_size_bytes / 1024.0 / 1024.0, 2) AS index_size_mb,
    CASE
        WHEN ts.total_size_bytes > 0
        THEN ROUND(CAST(ts.index_size_bytes AS REAL) / ts.total_size_bytes * 100, 1)
        ELSE 0
    END AS index_overhead_pct,
    ts.fragmentation_pct,
    CASE
        WHEN ts.fragmentation_pct > 30 THEN '🔴 HIGH'
        WHEN ts.fragmentation_pct > 15 THEN '🟡 MODERATE'
        ELSE '🟢 LOW'
    END AS frag_status,
    CASE
        WHEN ts.index_count = 0 AND ts.row_count > 1000 THEN '⚠️ No indexes on large table'
        WHEN ts.index_count > 10 THEN '⚠️ Too many indexes (write overhead)'
        WHEN ts.read_count > ts.write_count * 10 AND ts.index_count < 2 THEN '💡 Read-heavy — add indexes'
        WHEN ts.write_count > ts.read_count * 10 AND ts.index_count > 5 THEN '💡 Write-heavy — reduce indexes'
        ELSE '✅ Balanced'
    END AS index_advice
FROM table_statistics ts
ORDER BY ts.total_size_bytes DESC;

-- ============================================================================
-- 6. Query Pattern Analysis View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_query_patterns AS
WITH pattern_stats AS (
    SELECT
        query_type,
        JSON_EXTRACT(tables_accessed, '$[0]') AS primary_table,
        COUNT(*) AS frequency,
        ROUND(AVG(execution_time_ms), 2) AS avg_ms,
        ROUND(SUM(execution_time_ms), 2) AS total_ms,
        SUM(full_scan) AS scans,
        SUM(rows_examined) AS rows_exam
    FROM query_log
    WHERE executed_at > DATETIME('now', '-7 days')
    GROUP BY query_type, primary_table
)
SELECT
    query_type,
    COALESCE(primary_table, 'unknown') AS table_name,
    frequency,
    avg_ms,
    total_ms,
    scans,
    rows_exam,
    CASE
        WHEN frequency > 1000 THEN '🔥 HOT PATH'
        WHEN frequency > 100 THEN '🌡️ WARM'
        WHEN frequency > 10 THEN '❄️ COOL'
        ELSE '🧊 COLD'
    END AS access_temp,
    ROUND(CAST(frequency AS REAL) / 7, 1) AS queries_per_day
FROM pattern_stats
ORDER BY total_ms DESC;

-- ============================================================================
-- 7. Automated Index Suggestion Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_suggest_index
AFTER INSERT ON query_log
WHEN NEW.full_scan = 1 AND NEW.execution_time_ms > 50
BEGIN
    INSERT OR REPLACE INTO index_advisory (table_name, column_names, reason, estimated_improvement, query_count, create_sql)
    VALUES (
        COALESCE(JSON_EXTRACT(NEW.tables_accessed, '$[0]'), 'unknown'),
        'auto_detected',
        'Full table scan detected with execution time > 50ms (query: ' || SUBSTR(NEW.query_text, 1, 80) || ')',
        CASE
            WHEN NEW.execution_time_ms > 500 THEN 80.0
            WHEN NEW.execution_time_ms > 100 THEN 50.0
            ELSE 20.0
        END,
        COALESCE(
            (SELECT query_count + 1 FROM index_advisory
             WHERE table_name = COALESCE(JSON_EXTRACT(NEW.tables_accessed, '$[0]'), 'unknown')
             AND column_names = 'auto_detected'),
            1
        ),
        'CREATE INDEX IF NOT EXISTS idx_auto_' ||
        REPLACE(COALESCE(JSON_EXTRACT(NEW.tables_accessed, '$[0]'), 'tbl'), ' ', '_') ||
        ' ON ' || COALESCE(JSON_EXTRACT(NEW.tables_accessed, '$[0]'), 'unknown') || '(...)'
    );
END;

-- ============================================================================
-- 8. Query Performance Summary Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_query_perf_alert
AFTER INSERT ON query_log
WHEN NEW.execution_time_ms > 1000
BEGIN
    INSERT INTO activity_timeline (project_id, event_type, title, description, impact_score, tags)
    VALUES (
        COALESCE(NEW.project_id, 1),
        'performance',
        'Slow Query Alert: ' || NEW.query_type || ' (' || CAST(ROUND(NEW.execution_time_ms) AS INTEGER) || 'ms)',
        'Query on ' || COALESCE(JSON_EXTRACT(NEW.tables_accessed, '$[0]'), 'unknown') ||
        ' took ' || CAST(ROUND(NEW.execution_time_ms) AS INTEGER) || 'ms. ' ||
        CASE WHEN NEW.full_scan = 1 THEN 'FULL SCAN detected. ' ELSE '' END ||
        'Rows examined: ' || CAST(NEW.rows_examined AS TEXT),
        CASE
            WHEN NEW.execution_time_ms > 5000 THEN 1.0
            WHEN NEW.execution_time_ms > 2000 THEN 0.8
            ELSE 0.6
        END,
        '["performance", "slow-query", "optimization"]'
    );
END;

-- ============================================================================
-- 9. Optimizer Dashboard View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_optimizer_dashboard AS
SELECT
    -- Query stats
    (SELECT COUNT(*) FROM query_log) AS total_queries,
    (SELECT COUNT(DISTINCT query_hash) FROM query_log) AS unique_queries,
    (SELECT ROUND(AVG(execution_time_ms), 2) FROM query_log) AS avg_query_ms,
    (SELECT COUNT(*) FROM query_log WHERE execution_time_ms > 1000) AS slow_queries,
    (SELECT COUNT(*) FROM query_log WHERE full_scan = 1) AS full_scans,

    -- Index advisory
    (SELECT COUNT(*) FROM index_advisory WHERE status = 'suggested') AS pending_suggestions,
    (SELECT COUNT(*) FROM index_advisory WHERE status = 'applied') AS applied_indexes,
    (SELECT ROUND(AVG(estimated_improvement), 1) FROM index_advisory WHERE status = 'suggested') AS avg_estimated_improvement,

    -- Table stats
    (SELECT COUNT(*) FROM table_statistics) AS tracked_tables,
    (SELECT SUM(row_count) FROM table_statistics) AS total_rows,
    (SELECT ROUND(SUM(total_size_bytes) / 1024.0 / 1024.0, 2) FROM table_statistics) AS total_db_size_mb,
    (SELECT ROUND(AVG(fragmentation_pct), 1) FROM table_statistics) AS avg_fragmentation,

    -- Health grade
    CASE
        WHEN (SELECT COUNT(*) FROM query_log WHERE full_scan = 1) = 0
             AND (SELECT AVG(execution_time_ms) FROM query_log) < 50
        THEN 'A — Excellent'
        WHEN (SELECT AVG(execution_time_ms) FROM query_log) < 200
        THEN 'B — Good'
        WHEN (SELECT AVG(execution_time_ms) FROM query_log) < 500
        THEN 'C — Fair'
        ELSE 'D — Needs Work'
    END AS performance_grade;
