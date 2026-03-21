-- ============================================================================
-- AXAR Cache & Version Check Tables — v2.0
-- TTL-based caching for version checking, API responses, and computed values
-- ============================================================================

-- ============================================================================
-- VERSION_CACHE — 24h TTL for runtime version lookups (FR-032)
-- ============================================================================

CREATE TABLE IF NOT EXISTS version_cache (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    runtime_name    TEXT NOT NULL,
    latest_version  TEXT NOT NULL,
    release_date    TEXT,
    release_notes   TEXT,
    download_url    TEXT,
    api_source      TEXT NOT NULL,        -- e.g. 'nodejs.org', 'pypi.org', 'crates.io'
    response_hash   TEXT,
    http_status     INTEGER,
    fetched_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    expires_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now', '+24 hours')),
    is_expired      INTEGER GENERATED ALWAYS AS (
        CASE WHEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') > expires_at THEN 1 ELSE 0 END
    ) STORED,
    hit_count       INTEGER NOT NULL DEFAULT 0,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(runtime_name, api_source)
);

CREATE INDEX IF NOT EXISTS idx_vc_runtime ON version_cache(runtime_name);
CREATE INDEX IF NOT EXISTS idx_vc_expired ON version_cache(is_expired);
CREATE INDEX IF NOT EXISTS idx_vc_fetched ON version_cache(fetched_at DESC);

-- ============================================================================
-- COMPUTED_CACHE — Memoized expensive computations
-- ============================================================================

CREATE TABLE IF NOT EXISTS computed_cache (
    cache_key       TEXT PRIMARY KEY,
    cache_type      TEXT NOT NULL CHECK (
        cache_type IN ('quality_score', 'health_score', 'language_dist', 'space_audit',
                       'developer_dna', 'blind_spots', 'productivity', 'similarity',
                       'streak', 'timeline', 'heatmap', 'dependency_tree')
    ),
    entity_id       TEXT,                  -- project_id, machine_id, etc.
    value_json      TEXT NOT NULL,          -- Cached computation result as JSON
    input_hash      TEXT,                   -- Hash of inputs; if inputs change, cache is stale
    computed_at     TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    ttl_seconds     INTEGER NOT NULL DEFAULT 3600,   -- 1 hour default TTL
    expires_at      TEXT GENERATED ALWAYS AS (
        strftime('%Y-%m-%dT%H:%M:%fZ', computed_at, '+' || ttl_seconds || ' seconds')
    ) STORED,
    hit_count       INTEGER NOT NULL DEFAULT 0,
    last_hit        TEXT,
    byte_size       INTEGER GENERATED ALWAYS AS (length(value_json)) STORED,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_cc_type ON computed_cache(cache_type);
CREATE INDEX IF NOT EXISTS idx_cc_entity ON computed_cache(entity_id);
CREATE INDEX IF NOT EXISTS idx_cc_expires ON computed_cache(expires_at);
CREATE INDEX IF NOT EXISTS idx_cc_computed ON computed_cache(computed_at DESC);

-- ============================================================================
-- API_RESPONSE_CACHE — Cache external API responses
-- ============================================================================

CREATE TABLE IF NOT EXISTS api_response_cache (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    url             TEXT NOT NULL,
    method          TEXT NOT NULL DEFAULT 'GET',
    request_hash    TEXT NOT NULL UNIQUE,  -- Hash of URL + method + body
    response_status INTEGER NOT NULL,
    response_body   TEXT NOT NULL,
    response_headers TEXT,                 -- JSON
    content_type    TEXT,
    byte_size       INTEGER GENERATED ALWAYS AS (length(response_body)) STORED,
    fetched_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    ttl_seconds     INTEGER NOT NULL DEFAULT 86400,  -- 24h default
    expires_at      TEXT GENERATED ALWAYS AS (
        strftime('%Y-%m-%dT%H:%M:%fZ', fetched_at, '+' || ttl_seconds || ' seconds')
    ) STORED,
    hit_count       INTEGER NOT NULL DEFAULT 0,
    last_hit        TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_arc_hash ON api_response_cache(request_hash);
CREATE INDEX IF NOT EXISTS idx_arc_url ON api_response_cache(url);
CREATE INDEX IF NOT EXISTS idx_arc_expires ON api_response_cache(expires_at);

-- ============================================================================
-- SCAN_CACHE — Cache filesystem scan results for daemon updates
-- ============================================================================

CREATE TABLE IF NOT EXISTS scan_cache (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    path            TEXT NOT NULL UNIQUE,
    path_type       TEXT NOT NULL CHECK (path_type IN ('directory', 'file')),
    last_scanned    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    file_hash       TEXT,
    file_size       INTEGER DEFAULT 0,
    file_mtime      TEXT,
    is_changed      INTEGER NOT NULL DEFAULT 0 CHECK (is_changed IN (0, 1)),
    change_type     TEXT CHECK (change_type IS NULL OR change_type IN ('created', 'modified', 'deleted')),
    project_id      TEXT REFERENCES project(id) ON DELETE SET NULL,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_sc_path ON scan_cache(path);
CREATE INDEX IF NOT EXISTS idx_sc_changed ON scan_cache(is_changed);
CREATE INDEX IF NOT EXISTS idx_sc_project ON scan_cache(project_id);
CREATE INDEX IF NOT EXISTS idx_sc_scanned ON scan_cache(last_scanned DESC);

-- ============================================================================
-- CACHE MANAGEMENT TRIGGERS
-- ============================================================================

-- Increment hit counter on version cache access
CREATE TRIGGER IF NOT EXISTS trg_vc_hit_counter
AFTER UPDATE OF hit_count ON version_cache
FOR EACH ROW
BEGIN
    UPDATE version_cache SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = NEW.id;
END;

-- Auto-purge expired cache entries when cache grows too large
CREATE TRIGGER IF NOT EXISTS trg_computed_cache_purge
AFTER INSERT ON computed_cache
WHEN (SELECT COUNT(*) FROM computed_cache) > 5000
BEGIN
    DELETE FROM computed_cache
    WHERE cache_key IN (
        SELECT cache_key FROM computed_cache
        WHERE strftime('%Y-%m-%dT%H:%M:%fZ', 'now') > expires_at
        ORDER BY hit_count ASC
        LIMIT 500
    );
END;

-- Auto-purge expired API response cache
CREATE TRIGGER IF NOT EXISTS trg_api_cache_purge
AFTER INSERT ON api_response_cache
WHEN (SELECT COUNT(*) FROM api_response_cache) > 1000
BEGIN
    DELETE FROM api_response_cache
    WHERE id IN (
        SELECT id FROM api_response_cache
        WHERE strftime('%Y-%m-%dT%H:%M:%fZ', 'now') > expires_at
        ORDER BY hit_count ASC
        LIMIT 200
    );
END;

-- ============================================================================
-- CACHE ANALYTICS VIEWS
-- ============================================================================

-- Overall cache health
CREATE VIEW IF NOT EXISTS vw_cache_health AS
SELECT 'version_cache' AS cache_type,
    COUNT(*) AS total_entries,
    SUM(CASE WHEN is_expired = 0 THEN 1 ELSE 0 END) AS valid_entries,
    SUM(CASE WHEN is_expired = 1 THEN 1 ELSE 0 END) AS expired_entries,
    SUM(hit_count) AS total_hits,
    ROUND(AVG(hit_count), 1) AS avg_hits
FROM version_cache
UNION ALL
SELECT 'computed_cache',
    COUNT(*),
    SUM(CASE WHEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') <= expires_at THEN 1 ELSE 0 END),
    SUM(CASE WHEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') > expires_at THEN 1 ELSE 0 END),
    SUM(hit_count),
    ROUND(AVG(hit_count), 1)
FROM computed_cache
UNION ALL
SELECT 'api_response_cache',
    COUNT(*),
    SUM(CASE WHEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') <= expires_at THEN 1 ELSE 0 END),
    SUM(CASE WHEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') > expires_at THEN 1 ELSE 0 END),
    SUM(hit_count),
    ROUND(AVG(hit_count), 1)
FROM api_response_cache;

-- Cache memory footprint
CREATE VIEW IF NOT EXISTS vw_cache_memory AS
SELECT
    'version_cache' AS cache,
    SUM(length(latest_version) + COALESCE(length(release_notes), 0)) AS bytes_used
FROM version_cache
UNION ALL
SELECT 'computed_cache', SUM(byte_size) FROM computed_cache
UNION ALL
SELECT 'api_response_cache', SUM(byte_size) FROM api_response_cache;

-- ============================================================================
-- End of Cache Tables v2.0
-- ============================================================================
