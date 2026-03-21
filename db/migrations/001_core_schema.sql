-- ============================================================================
-- AXAR Core Database Schema — v2.0
-- the character of your code. the character of you.
-- Created by: Aksharbhai Miyani
-- ============================================================================
-- This schema implements all entities from PRD Section 7 with production-grade
-- constraints, indexes, triggers, and computed columns for the AXAR developer
-- intelligence system.
-- ============================================================================

PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA foreign_keys = ON;
PRAGMA cache_size = -8000;        -- 8MB cache
PRAGMA mmap_size = 268435456;     -- 256MB mmap
PRAGMA temp_store = MEMORY;
PRAGMA busy_timeout = 5000;
PRAGMA wal_autocheckpoint = 1000;
PRAGMA page_size = 4096;

-- ============================================================================
-- SCHEMA VERSION TRACKING
-- ============================================================================

CREATE TABLE IF NOT EXISTS schema_version (
    version         INTEGER PRIMARY KEY,
    description     TEXT NOT NULL,
    applied_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    checksum        TEXT,
    rollback_sql    TEXT
);

INSERT OR IGNORE INTO schema_version (version, description) 
VALUES (1, 'Initial core schema — PRD v1.0 entities');

-- ============================================================================
-- MACHINE — FR-001: Host machine identity
-- ============================================================================

CREATE TABLE IF NOT EXISTS machine (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    hostname        TEXT NOT NULL,
    os_type         TEXT NOT NULL CHECK (os_type IN ('windows', 'macos', 'linux', 'freebsd', 'unknown')),
    os_version      TEXT NOT NULL DEFAULT '',
    os_pretty_name  TEXT NOT NULL DEFAULT '',
    arch            TEXT NOT NULL CHECK (arch IN ('x86_64', 'aarch64', 'arm', 'riscv64', 'unknown')),
    kernel_version  TEXT NOT NULL DEFAULT '',
    cpu_model       TEXT NOT NULL DEFAULT '',
    cpu_cores       INTEGER NOT NULL DEFAULT 0 CHECK (cpu_cores >= 0),
    cpu_threads     INTEGER NOT NULL DEFAULT 0 CHECK (cpu_threads >= 0),
    ram_bytes       INTEGER NOT NULL DEFAULT 0 CHECK (ram_bytes >= 0),
    total_disk_bytes INTEGER NOT NULL DEFAULT 0 CHECK (total_disk_bytes >= 0),
    free_disk_bytes INTEGER NOT NULL DEFAULT 0 CHECK (free_disk_bytes >= 0),
    gpu_model       TEXT,
    shell_default   TEXT,
    terminal_name   TEXT,
    terminal_colors INTEGER NOT NULL DEFAULT 256 CHECK (terminal_colors IN (16, 256, 16777216)),
    sixel_support   INTEGER NOT NULL DEFAULT 0 CHECK (sixel_support IN (0, 1)),
    kitty_support   INTEGER NOT NULL DEFAULT 0 CHECK (kitty_support IN (0, 1)),
    braille_support INTEGER NOT NULL DEFAULT 1 CHECK (braille_support IN (0, 1)),
    first_seen      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    last_scanned    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    scan_count      INTEGER NOT NULL DEFAULT 0 CHECK (scan_count >= 0),
    axar_version    TEXT NOT NULL DEFAULT '0.0.0',
    config_path     TEXT,
    data_dir        TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_machine_hostname ON machine(hostname);
CREATE INDEX IF NOT EXISTS idx_machine_os ON machine(os_type, arch);
CREATE INDEX IF NOT EXISTS idx_machine_last_scanned ON machine(last_scanned);

-- ============================================================================
-- DRIVE — T02: Mounted drive inventory
-- ============================================================================

CREATE TABLE IF NOT EXISTS drive (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    mount_point     TEXT NOT NULL,
    device_path     TEXT NOT NULL DEFAULT '',
    fs_type         TEXT NOT NULL DEFAULT 'unknown',
    drive_type      TEXT NOT NULL DEFAULT 'unknown' CHECK (drive_type IN ('nvme', 'ssd', 'hdd', 'usb', 'network', 'optical', 'ramdisk', 'unknown')),
    total_bytes     INTEGER NOT NULL DEFAULT 0 CHECK (total_bytes >= 0),
    free_bytes      INTEGER NOT NULL DEFAULT 0 CHECK (free_bytes >= 0),
    used_bytes      INTEGER GENERATED ALWAYS AS (total_bytes - free_bytes) STORED,
    usage_pct       REAL GENERATED ALWAYS AS (
        CASE WHEN total_bytes > 0 THEN ROUND((CAST(total_bytes - free_bytes AS REAL) / total_bytes) * 100, 2) ELSE 0.0 END
    ) STORED,
    read_speed_mbps REAL NOT NULL DEFAULT 0.0,
    write_speed_mbps REAL NOT NULL DEFAULT 0.0,
    is_removable    INTEGER NOT NULL DEFAULT 0 CHECK (is_removable IN (0, 1)),
    is_readonly     INTEGER NOT NULL DEFAULT 0 CHECK (is_readonly IN (0, 1)),
    label           TEXT,
    serial          TEXT,
    first_seen      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    last_seen       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id, mount_point)
);

CREATE INDEX IF NOT EXISTS idx_drive_machine ON drive(machine_id);
CREATE INDEX IF NOT EXISTS idx_drive_type ON drive(drive_type);
CREATE INDEX IF NOT EXISTS idx_drive_usage ON drive(usage_pct DESC);

-- ============================================================================
-- PROJECT — FR-001..FR-006: Core project entity
-- ============================================================================

CREATE TABLE IF NOT EXISTS project (
    id                  TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id          TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    drive_id            TEXT REFERENCES drive(id) ON DELETE SET NULL,
    path                TEXT NOT NULL,
    name                TEXT NOT NULL,
    description         TEXT,
    summary             TEXT,
    primary_language    TEXT,
    secondary_language  TEXT,
    framework           TEXT,
    framework_version   TEXT,
    project_type        TEXT NOT NULL DEFAULT 'unknown' CHECK (
        project_type IN ('web_app', 'cli_tool', 'library', 'api', 'mobile', 'desktop',
                         'script', 'research', 'game', 'embedded', 'data_science',
                         'microservice', 'monorepo', 'documentation', 'config', 'unknown')
    ),
    architecture_pattern TEXT CHECK (
        architecture_pattern IS NULL OR architecture_pattern IN (
            'mvc', 'mvvm', 'clean_arch', 'hexagonal', 'microservice', 'monolith',
            'event_driven', 'rest_api', 'graphql', 'serverless', 'layered',
            'repository_pattern', 'cqrs', 'saga', 'pipeline', 'plugin_based',
            'modular_monolith', 'spa', 'ssr', 'static_site', 'unknown'
        )
    ),
    status              TEXT NOT NULL DEFAULT 'active' CHECK (
        status IN ('active', 'dormant', 'abandoned', 'archived', 'template')
    ),
    health_score        INTEGER DEFAULT NULL CHECK (health_score IS NULL OR (health_score >= 0 AND health_score <= 100)),
    quality_score       INTEGER DEFAULT NULL CHECK (quality_score IS NULL OR (quality_score >= 0 AND quality_score <= 100)),
    security_score      INTEGER DEFAULT NULL CHECK (security_score IS NULL OR (security_score >= 0 AND security_score <= 100)),
    completeness_score  INTEGER DEFAULT NULL CHECK (completeness_score IS NULL OR (completeness_score >= 0 AND completeness_score <= 100)),
    test_coverage_pct   REAL DEFAULT NULL CHECK (test_coverage_pct IS NULL OR (test_coverage_pct >= 0.0 AND test_coverage_pct <= 100.0)),
    size_bytes          INTEGER NOT NULL DEFAULT 0 CHECK (size_bytes >= 0),
    code_size_bytes     INTEGER NOT NULL DEFAULT 0 CHECK (code_size_bytes >= 0),
    dep_size_bytes      INTEGER NOT NULL DEFAULT 0 CHECK (dep_size_bytes >= 0),
    total_files         INTEGER NOT NULL DEFAULT 0 CHECK (total_files >= 0),
    total_lines         INTEGER NOT NULL DEFAULT 0 CHECK (total_lines >= 0),
    total_functions     INTEGER NOT NULL DEFAULT 0 CHECK (total_functions >= 0),
    total_classes       INTEGER NOT NULL DEFAULT 0 CHECK (total_classes >= 0),
    total_modules       INTEGER NOT NULL DEFAULT 0 CHECK (total_modules >= 0),
    git_initialized     INTEGER NOT NULL DEFAULT 0 CHECK (git_initialized IN (0, 1)),
    git_remote_url      TEXT,
    git_branch          TEXT,
    git_total_commits   INTEGER DEFAULT 0 CHECK (git_total_commits >= 0),
    git_first_commit    TEXT,
    git_last_commit     TEXT,
    git_contributors    INTEGER DEFAULT 0,
    has_readme          INTEGER NOT NULL DEFAULT 0 CHECK (has_readme IN (0, 1)),
    has_license         INTEGER NOT NULL DEFAULT 0 CHECK (has_license IN (0, 1)),
    has_ci              INTEGER NOT NULL DEFAULT 0 CHECK (has_ci IN (0, 1)),
    has_tests           INTEGER NOT NULL DEFAULT 0 CHECK (has_tests IN (0, 1)),
    has_docker          INTEGER NOT NULL DEFAULT 0 CHECK (has_docker IN (0, 1)),
    has_env_file        INTEGER NOT NULL DEFAULT 0 CHECK (has_env_file IN (0, 1)),
    has_lockfile        INTEGER NOT NULL DEFAULT 0 CHECK (has_lockfile IN (0, 1)),
    run_command         TEXT,
    build_command       TEXT,
    test_command        TEXT,
    install_command     TEXT,
    marker_file         TEXT,
    last_opened         TEXT,
    last_modified       TEXT,
    last_analyzed       TEXT,
    days_since_activity INTEGER GENERATED ALWAYS AS (
        CASE WHEN last_modified IS NOT NULL
        THEN CAST(julianday('now') - julianday(last_modified) AS INTEGER)
        ELSE NULL END
    ) STORED,
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id, path)
);

CREATE INDEX IF NOT EXISTS idx_project_machine ON project(machine_id);
CREATE INDEX IF NOT EXISTS idx_project_language ON project(primary_language);
CREATE INDEX IF NOT EXISTS idx_project_framework ON project(framework);
CREATE INDEX IF NOT EXISTS idx_project_type ON project(project_type);
CREATE INDEX IF NOT EXISTS idx_project_status ON project(status);
CREATE INDEX IF NOT EXISTS idx_project_health ON project(health_score DESC);
CREATE INDEX IF NOT EXISTS idx_project_quality ON project(quality_score DESC);
CREATE INDEX IF NOT EXISTS idx_project_size ON project(size_bytes DESC);
CREATE INDEX IF NOT EXISTS idx_project_activity ON project(last_modified DESC);
CREATE INDEX IF NOT EXISTS idx_project_name ON project(name COLLATE NOCASE);
CREATE INDEX IF NOT EXISTS idx_project_days_since ON project(days_since_activity);

-- ============================================================================
-- PROJECT_FILE — Individual source files within projects
-- ============================================================================

CREATE TABLE IF NOT EXISTS project_file (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    relative_path   TEXT NOT NULL,
    filename        TEXT NOT NULL,
    extension       TEXT,
    language        TEXT,
    category        TEXT NOT NULL DEFAULT 'source' CHECK (
        category IN ('source', 'test', 'config', 'documentation', 'asset',
                     'build', 'ci', 'dependency', 'generated', 'data', 'unknown')
    ),
    line_count      INTEGER NOT NULL DEFAULT 0 CHECK (line_count >= 0),
    byte_size       INTEGER NOT NULL DEFAULT 0 CHECK (byte_size >= 0),
    blank_lines     INTEGER NOT NULL DEFAULT 0 CHECK (blank_lines >= 0),
    comment_lines   INTEGER NOT NULL DEFAULT 0 CHECK (comment_lines >= 0),
    code_lines      INTEGER GENERATED ALWAYS AS (line_count - blank_lines - comment_lines) STORED,
    function_count  INTEGER NOT NULL DEFAULT 0 CHECK (function_count >= 0),
    class_count     INTEGER NOT NULL DEFAULT 0 CHECK (class_count >= 0),
    import_count    INTEGER NOT NULL DEFAULT 0 CHECK (import_count >= 0),
    complexity_avg  REAL DEFAULT NULL,
    complexity_max  INTEGER DEFAULT NULL,
    has_errors      INTEGER NOT NULL DEFAULT 0 CHECK (has_errors IN (0, 1)),
    hash_sha256     TEXT,
    last_modified   TEXT NOT NULL,
    last_analyzed   TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(project_id, relative_path)
);

CREATE INDEX IF NOT EXISTS idx_pf_project ON project_file(project_id);
CREATE INDEX IF NOT EXISTS idx_pf_language ON project_file(language);
CREATE INDEX IF NOT EXISTS idx_pf_category ON project_file(category);
CREATE INDEX IF NOT EXISTS idx_pf_size ON project_file(byte_size DESC);
CREATE INDEX IF NOT EXISTS idx_pf_lines ON project_file(line_count DESC);
CREATE INDEX IF NOT EXISTS idx_pf_extension ON project_file(extension);
CREATE INDEX IF NOT EXISTS idx_pf_modified ON project_file(last_modified DESC);

-- ============================================================================
-- CODE_ISSUE — FR-011: Specific code quality issues
-- ============================================================================

CREATE TABLE IF NOT EXISTS code_issue (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    file_id         TEXT REFERENCES project_file(id) ON DELETE CASCADE,
    file_path       TEXT NOT NULL,
    line_number     INTEGER CHECK (line_number IS NULL OR line_number > 0),
    column_number   INTEGER CHECK (column_number IS NULL OR column_number > 0),
    end_line        INTEGER CHECK (end_line IS NULL OR end_line >= line_number),
    severity        TEXT NOT NULL CHECK (severity IN ('info', 'warning', 'error', 'critical')),
    category        TEXT NOT NULL CHECK (
        category IN ('naming', 'duplication', 'complexity', 'security', 'performance',
                     'error_handling', 'testing', 'documentation', 'style', 'architecture',
                     'dependency', 'accessibility', 'compatibility', 'memory', 'concurrency')
    ),
    rule_id         TEXT NOT NULL,
    title           TEXT NOT NULL,
    description     TEXT NOT NULL,
    suggestion      TEXT,
    code_snippet    TEXT,
    auto_fixable    INTEGER NOT NULL DEFAULT 0 CHECK (auto_fixable IN (0, 1)),
    fix_diff        TEXT,
    confidence      REAL NOT NULL DEFAULT 1.0 CHECK (confidence >= 0.0 AND confidence <= 1.0),
    is_resolved     INTEGER NOT NULL DEFAULT 0 CHECK (is_resolved IN (0, 1)),
    resolved_at     TEXT,
    false_positive  INTEGER NOT NULL DEFAULT 0 CHECK (false_positive IN (0, 1)),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_issue_project ON code_issue(project_id);
CREATE INDEX IF NOT EXISTS idx_issue_file ON code_issue(file_id);
CREATE INDEX IF NOT EXISTS idx_issue_severity ON code_issue(severity);
CREATE INDEX IF NOT EXISTS idx_issue_category ON code_issue(category);
CREATE INDEX IF NOT EXISTS idx_issue_rule ON code_issue(rule_id);
CREATE INDEX IF NOT EXISTS idx_issue_resolved ON code_issue(is_resolved);
CREATE INDEX IF NOT EXISTS idx_issue_created ON code_issue(created_at DESC);

-- ============================================================================
-- RUNTIME — FR-031..FR-034: Installed runtimes and version managers
-- ============================================================================

CREATE TABLE IF NOT EXISTS runtime (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    name            TEXT NOT NULL,
    display_name    TEXT NOT NULL,
    category        TEXT NOT NULL DEFAULT 'language' CHECK (
        category IN ('language', 'package_manager', 'build_tool', 'container',
                     'version_manager', 'editor', 'shell', 'utility', 'database', 'cloud')
    ),
    current_version TEXT NOT NULL,
    latest_version  TEXT,
    latest_checked  TEXT,
    is_outdated     INTEGER GENERATED ALWAYS AS (
        CASE WHEN latest_version IS NOT NULL AND current_version != latest_version THEN 1 ELSE 0 END
    ) STORED,
    install_path    TEXT NOT NULL,
    install_method  TEXT CHECK (
        install_method IS NULL OR install_method IN (
            'system', 'homebrew', 'apt', 'dnf', 'pacman', 'winget', 'scoop', 'choco',
            'cargo', 'npm', 'pip', 'go', 'manual', 'version_manager', 'snap', 'flatpak', 'unknown'
        )
    ),
    version_manager TEXT,
    managed_versions TEXT,    -- JSON array of installed versions
    last_used       TEXT,
    usage_frequency TEXT DEFAULT 'unknown' CHECK (
        usage_frequency IN ('daily', 'weekly', 'monthly', 'rarely', 'never', 'unknown')
    ),
    projects_using  INTEGER NOT NULL DEFAULT 0 CHECK (projects_using >= 0),
    update_command  TEXT,
    check_command   TEXT,
    homepage_url    TEXT,
    release_notes_url TEXT,
    first_detected  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id, name, install_path)
);

CREATE INDEX IF NOT EXISTS idx_runtime_machine ON runtime(machine_id);
CREATE INDEX IF NOT EXISTS idx_runtime_name ON runtime(name);
CREATE INDEX IF NOT EXISTS idx_runtime_category ON runtime(category);
CREATE INDEX IF NOT EXISTS idx_runtime_outdated ON runtime(is_outdated);
CREATE INDEX IF NOT EXISTS idx_runtime_last_used ON runtime(last_used DESC);

-- ============================================================================
-- PROJECT_RUNTIME — Many-to-many: which projects use which runtimes
-- ============================================================================

CREATE TABLE IF NOT EXISTS project_runtime (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    runtime_id      TEXT NOT NULL REFERENCES runtime(id) ON DELETE CASCADE,
    required_version TEXT,
    version_constraint TEXT,     -- e.g. ">=18.0.0", "^3.9"
    is_compatible   INTEGER DEFAULT NULL CHECK (is_compatible IS NULL OR is_compatible IN (0, 1)),
    detected_from   TEXT,        -- e.g. "package.json engines", ".python-version"
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(project_id, runtime_id)
);

CREATE INDEX IF NOT EXISTS idx_pr_project ON project_runtime(project_id);
CREATE INDEX IF NOT EXISTS idx_pr_runtime ON project_runtime(runtime_id);
CREATE INDEX IF NOT EXISTS idx_pr_compat ON project_runtime(is_compatible);

-- ============================================================================
-- SPACE_ITEM — FR-020..FR-023: Space audit items
-- ============================================================================

CREATE TABLE IF NOT EXISTS space_item (
    id                  TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id          TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    project_id          TEXT REFERENCES project(id) ON DELETE SET NULL,
    path                TEXT NOT NULL,
    item_type           TEXT NOT NULL CHECK (
        item_type IN ('node_modules', 'venv', 'target', 'pycache', 'gradle',
                      'build', 'dist', 'next', 'nuxt', 'vendor', 'pods',
                      'cache', 'logs', 'temp', 'artifact', 'media', 'database',
                      'docker_layer', 'git_objects', 'other')
    ),
    size_bytes          INTEGER NOT NULL DEFAULT 0 CHECK (size_bytes >= 0),
    file_count          INTEGER NOT NULL DEFAULT 0 CHECK (file_count >= 0),
    is_restorable       INTEGER NOT NULL DEFAULT 0 CHECK (is_restorable IN (0, 1)),
    restore_command     TEXT,
    safety_level        TEXT NOT NULL DEFAULT 'safe' CHECK (
        safety_level IN ('safe', 'caution', 'dangerous', 'unknown')
    ),
    safety_reason       TEXT,
    last_accessed       TEXT,
    age_days            INTEGER GENERATED ALWAYS AS (
        CASE WHEN last_accessed IS NOT NULL
        THEN CAST(julianday('now') - julianday(last_accessed) AS INTEGER)
        ELSE NULL END
    ) STORED,
    is_cleaned          INTEGER NOT NULL DEFAULT 0 CHECK (is_cleaned IN (0, 1)),
    cleaned_at          TEXT,
    cleaned_size_bytes  INTEGER DEFAULT 0,
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id, path)
);

CREATE INDEX IF NOT EXISTS idx_space_machine ON space_item(machine_id);
CREATE INDEX IF NOT EXISTS idx_space_project ON space_item(project_id);
CREATE INDEX IF NOT EXISTS idx_space_type ON space_item(item_type);
CREATE INDEX IF NOT EXISTS idx_space_size ON space_item(size_bytes DESC);
CREATE INDEX IF NOT EXISTS idx_space_restorable ON space_item(is_restorable);
CREATE INDEX IF NOT EXISTS idx_space_safety ON space_item(safety_level);
CREATE INDEX IF NOT EXISTS idx_space_age ON space_item(age_days DESC);

-- ============================================================================
-- BACKUP_SESSION — FR-024..FR-029: Backup operations
-- ============================================================================

CREATE TABLE IF NOT EXISTS backup_session (
    id                  TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id          TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    session_type        TEXT NOT NULL DEFAULT 'full' CHECK (session_type IN ('full', 'incremental', 'selective')),
    destination         TEXT NOT NULL,
    dest_drive_type     TEXT,
    status              TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'scanning', 'copying', 'verifying', 'completed', 'failed', 'cancelled', 'paused')
    ),
    started_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    completed_at        TEXT,
    duration_secs       REAL GENERATED ALWAYS AS (
        CASE WHEN completed_at IS NOT NULL
        THEN (julianday(completed_at) - julianday(started_at)) * 86400.0
        ELSE NULL END
    ) STORED,
    projects_total      INTEGER NOT NULL DEFAULT 0 CHECK (projects_total >= 0),
    projects_backed_up  INTEGER NOT NULL DEFAULT 0 CHECK (projects_backed_up >= 0),
    projects_skipped    INTEGER NOT NULL DEFAULT 0 CHECK (projects_skipped >= 0),
    projects_failed     INTEGER NOT NULL DEFAULT 0 CHECK (projects_failed >= 0),
    total_size_bytes    INTEGER NOT NULL DEFAULT 0 CHECK (total_size_bytes >= 0),
    copied_size_bytes   INTEGER NOT NULL DEFAULT 0 CHECK (copied_size_bytes >= 0),
    excluded_size_bytes INTEGER NOT NULL DEFAULT 0 CHECK (excluded_size_bytes >= 0),
    saved_pct           REAL GENERATED ALWAYS AS (
        CASE WHEN total_size_bytes > 0
        THEN ROUND((CAST(excluded_size_bytes AS REAL) / total_size_bytes) * 100, 1)
        ELSE 0.0 END
    ) STORED,
    files_copied        INTEGER NOT NULL DEFAULT 0 CHECK (files_copied >= 0),
    files_failed        INTEGER NOT NULL DEFAULT 0 CHECK (files_failed >= 0),
    speed_bytes_per_sec REAL DEFAULT 0.0,
    manifest_path       TEXT,
    previous_session_id TEXT REFERENCES backup_session(id),
    error_message       TEXT,
    worker_count        INTEGER NOT NULL DEFAULT 4 CHECK (worker_count > 0),
    checksum_verified   INTEGER NOT NULL DEFAULT 0 CHECK (checksum_verified IN (0, 1)),
    encryption_enabled  INTEGER NOT NULL DEFAULT 0 CHECK (encryption_enabled IN (0, 1)),
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_backup_machine ON backup_session(machine_id);
CREATE INDEX IF NOT EXISTS idx_backup_status ON backup_session(status);
CREATE INDEX IF NOT EXISTS idx_backup_started ON backup_session(started_at DESC);
CREATE INDEX IF NOT EXISTS idx_backup_dest ON backup_session(destination);
CREATE INDEX IF NOT EXISTS idx_backup_type ON backup_session(session_type);

-- ============================================================================
-- BACKUP_ENTRY — Individual project backup records
-- ============================================================================

CREATE TABLE IF NOT EXISTS backup_entry (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    session_id      TEXT NOT NULL REFERENCES backup_session(id) ON DELETE CASCADE,
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    source_path     TEXT NOT NULL,
    dest_path       TEXT NOT NULL,
    project_type    TEXT,
    restore_command TEXT,
    status          TEXT NOT NULL DEFAULT 'pending' CHECK (
        status IN ('pending', 'copying', 'verifying', 'completed', 'failed', 'skipped')
    ),
    total_files     INTEGER NOT NULL DEFAULT 0 CHECK (total_files >= 0),
    copied_files    INTEGER NOT NULL DEFAULT 0 CHECK (copied_files >= 0),
    source_bytes    INTEGER NOT NULL DEFAULT 0 CHECK (source_bytes >= 0),
    copied_bytes    INTEGER NOT NULL DEFAULT 0 CHECK (copied_bytes >= 0),
    excluded_bytes  INTEGER NOT NULL DEFAULT 0 CHECK (excluded_bytes >= 0),
    excluded_dirs   TEXT,         -- JSON array of excluded directory names
    checksum_match  INTEGER DEFAULT NULL CHECK (checksum_match IS NULL OR checksum_match IN (0, 1)),
    error_message   TEXT,
    started_at      TEXT,
    completed_at    TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_be_session ON backup_entry(session_id);
CREATE INDEX IF NOT EXISTS idx_be_project ON backup_entry(project_id);
CREATE INDEX IF NOT EXISTS idx_be_status ON backup_entry(status);

-- ============================================================================
-- DEVELOPER_STAT — FR-014..FR-019: Aggregated developer analytics
-- ============================================================================

CREATE TABLE IF NOT EXISTS developer_stat (
    id                  TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id          TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    period_type         TEXT NOT NULL CHECK (period_type IN ('day', 'week', 'month', 'quarter', 'year', 'all_time')),
    period_start        TEXT NOT NULL,
    period_end          TEXT NOT NULL,
    language            TEXT,            -- NULL = aggregate across all languages
    lines_written       INTEGER NOT NULL DEFAULT 0,
    lines_deleted       INTEGER NOT NULL DEFAULT 0,
    net_lines           INTEGER GENERATED ALWAYS AS (lines_written - lines_deleted) STORED,
    files_created       INTEGER NOT NULL DEFAULT 0,
    files_modified      INTEGER NOT NULL DEFAULT 0,
    files_deleted       INTEGER NOT NULL DEFAULT 0,
    commits_made        INTEGER NOT NULL DEFAULT 0,
    projects_touched    INTEGER NOT NULL DEFAULT 0,
    projects_created    INTEGER NOT NULL DEFAULT 0,
    peak_hour           INTEGER CHECK (peak_hour IS NULL OR (peak_hour >= 0 AND peak_hour <= 23)),
    peak_day            TEXT CHECK (peak_day IS NULL OR peak_day IN ('Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun')),
    session_count       INTEGER NOT NULL DEFAULT 0,
    total_session_mins  REAL NOT NULL DEFAULT 0.0,
    avg_session_mins    REAL GENERATED ALWAYS AS (
        CASE WHEN session_count > 0 THEN ROUND(total_session_mins / session_count, 1) ELSE 0.0 END
    ) STORED,
    longest_session_mins REAL NOT NULL DEFAULT 0.0,
    streak_days         INTEGER NOT NULL DEFAULT 0,
    max_streak_days     INTEGER NOT NULL DEFAULT 0,
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id, period_type, period_start, language)
);

CREATE INDEX IF NOT EXISTS idx_ds_machine ON developer_stat(machine_id);
CREATE INDEX IF NOT EXISTS idx_ds_period ON developer_stat(period_type, period_start);
CREATE INDEX IF NOT EXISTS idx_ds_language ON developer_stat(language);
CREATE INDEX IF NOT EXISTS idx_ds_streak ON developer_stat(streak_days DESC);

-- ============================================================================
-- DEVELOPER_PROFILE — The computed developer identity
-- ============================================================================

CREATE TABLE IF NOT EXISTS developer_profile (
    id                  TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id          TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    display_name        TEXT,
    archetype           TEXT,            -- e.g. "full-stack product engineer"
    primary_language    TEXT,
    secondary_language  TEXT,
    career_start_date   TEXT,
    career_months       INTEGER DEFAULT 0,
    total_projects      INTEGER NOT NULL DEFAULT 0,
    active_projects     INTEGER NOT NULL DEFAULT 0,
    total_lines_written INTEGER NOT NULL DEFAULT 0,
    total_career_hours  REAL NOT NULL DEFAULT 0.0,
    languages_fluent    INTEGER NOT NULL DEFAULT 0,
    avg_quality_score   REAL DEFAULT NULL,
    dependency_debt_gb  REAL NOT NULL DEFAULT 0.0,
    current_streak      INTEGER NOT NULL DEFAULT 0,
    best_streak         INTEGER NOT NULL DEFAULT 0,
    peak_hour           INTEGER DEFAULT NULL,
    best_day            TEXT DEFAULT NULL,
    language_distribution TEXT,    -- JSON object {lang: percentage}
    skill_strengths     TEXT,     -- JSON array of top skills
    technical_gaps      TEXT,     -- JSON array of identified gaps
    behavioral_patterns TEXT,    -- JSON array of detected patterns
    growth_trajectory   TEXT,    -- "improving", "stable", "declining"
    last_computed       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    created_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(machine_id)
);

-- ============================================================================
-- TELEMETRY_PING — FR-043..FR-045: Anonymous telemetry
-- ============================================================================

CREATE TABLE IF NOT EXISTS telemetry_ping (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_hash    TEXT NOT NULL,       -- SHA-256 of machine_id, not machine_id itself
    os_type         TEXT NOT NULL,
    arch            TEXT NOT NULL,
    axar_version    TEXT NOT NULL,
    feature_used    TEXT NOT NULL,
    screen_visited  TEXT,
    action_taken    TEXT,
    duration_ms     INTEGER CHECK (duration_ms IS NULL OR duration_ms >= 0),
    terminal_type   TEXT,
    color_mode      TEXT,
    is_sent         INTEGER NOT NULL DEFAULT 0 CHECK (is_sent IN (0, 1)),
    sent_at         TEXT,
    send_error      TEXT,
    retry_count     INTEGER NOT NULL DEFAULT 0,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_tp_sent ON telemetry_ping(is_sent);
CREATE INDEX IF NOT EXISTS idx_tp_feature ON telemetry_ping(feature_used);
CREATE INDEX IF NOT EXISTS idx_tp_created ON telemetry_ping(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_tp_version ON telemetry_ping(axar_version);

-- ============================================================================
-- LANGUAGE_TAXONOMY — Developer blind spots reference data
-- ============================================================================

CREATE TABLE IF NOT EXISTS language_taxonomy (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    name            TEXT NOT NULL UNIQUE,
    category        TEXT NOT NULL CHECK (
        category IN ('systems', 'web_frontend', 'web_backend', 'mobile', 'data_science',
                     'devops', 'scripting', 'functional', 'embedded', 'database', 'markup')
    ),
    paradigm        TEXT,
    difficulty      TEXT CHECK (difficulty IS NULL OR difficulty IN ('beginner', 'intermediate', 'advanced', 'expert')),
    popularity_rank INTEGER,
    color_hex       TEXT,
    icon_char       TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ============================================================================
-- PATTERN_TAXONOMY — Architecture and design patterns reference
-- ============================================================================

CREATE TABLE IF NOT EXISTS pattern_taxonomy (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    name            TEXT NOT NULL UNIQUE,
    category        TEXT NOT NULL CHECK (
        category IN ('architecture', 'design', 'behavioral', 'structural', 'creational',
                     'concurrency', 'data_access', 'integration', 'testing', 'deployment')
    ),
    description     TEXT,
    complexity      TEXT CHECK (complexity IN ('simple', 'moderate', 'complex', 'expert')),
    languages       TEXT,        -- JSON array of common implementation languages
    prerequisites   TEXT,        -- JSON array of prerequisite patterns
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ============================================================================
-- SCAN_LOG — Daemon scan tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS scan_log (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    scan_type       TEXT NOT NULL CHECK (scan_type IN ('full', 'incremental', 'targeted', 'daemon')),
    status          TEXT NOT NULL DEFAULT 'running' CHECK (
        status IN ('running', 'completed', 'failed', 'cancelled')
    ),
    started_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    completed_at    TEXT,
    dirs_scanned    INTEGER NOT NULL DEFAULT 0,
    files_scanned   INTEGER NOT NULL DEFAULT 0,
    projects_found  INTEGER NOT NULL DEFAULT 0,
    projects_new    INTEGER NOT NULL DEFAULT 0,
    projects_updated INTEGER NOT NULL DEFAULT 0,
    errors_count    INTEGER NOT NULL DEFAULT 0,
    error_details   TEXT,          -- JSON array
    peak_memory_kb  INTEGER DEFAULT 0,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_scan_machine ON scan_log(machine_id);
CREATE INDEX IF NOT EXISTS idx_scan_type ON scan_log(scan_type);
CREATE INDEX IF NOT EXISTS idx_scan_started ON scan_log(started_at DESC);

-- ============================================================================
-- CONFIG_STORE — Key-value configuration persistence
-- ============================================================================

CREATE TABLE IF NOT EXISTS config_store (
    key             TEXT PRIMARY KEY,
    value           TEXT NOT NULL,
    value_type      TEXT NOT NULL DEFAULT 'string' CHECK (
        value_type IN ('string', 'integer', 'float', 'boolean', 'json')
    ),
    category        TEXT NOT NULL DEFAULT 'general',
    description     TEXT,
    is_sensitive    INTEGER NOT NULL DEFAULT 0 CHECK (is_sensitive IN (0, 1)),
    default_value   TEXT,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_config_category ON config_store(category);

-- ============================================================================
-- EXCLUSION_PATTERN — Backup/cleanup exclusion rules
-- ============================================================================

CREATE TABLE IF NOT EXISTS exclusion_pattern (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    pattern         TEXT NOT NULL UNIQUE,
    pattern_type    TEXT NOT NULL CHECK (pattern_type IN ('directory', 'file', 'glob', 'regex')),
    category        TEXT NOT NULL DEFAULT 'dependency' CHECK (
        category IN ('dependency', 'build', 'cache', 'ide', 'os', 'custom')
    ),
    is_restorable   INTEGER NOT NULL DEFAULT 1 CHECK (is_restorable IN (0, 1)),
    restore_hint    TEXT,
    description     TEXT,
    is_enabled      INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

-- ============================================================================
-- SEED EXCLUSION PATTERNS — From BackupEngine.md and PRD FR-021
-- ============================================================================

INSERT OR IGNORE INTO exclusion_pattern (pattern, pattern_type, category, is_restorable, restore_hint, description) VALUES
    ('node_modules',     'directory', 'dependency', 1, 'npm install',       'Node.js dependencies'),
    ('.venv',            'directory', 'dependency', 1, 'python -m venv .venv && pip install -r requirements.txt', 'Python virtual environment'),
    ('venv',             'directory', 'dependency', 1, 'python -m venv venv', 'Python virtual environment (alt)'),
    ('target',           'directory', 'build',      1, 'cargo build',       'Rust build artifacts'),
    ('__pycache__',      'directory', 'cache',      1, NULL,                'Python bytecode cache'),
    ('.gradle',          'directory', 'build',      1, 'gradle build',      'Gradle build cache'),
    ('build',            'directory', 'build',      1, NULL,                'Generic build output'),
    ('dist',             'directory', 'build',      1, NULL,                'Distribution output'),
    ('.next',            'directory', 'build',      1, 'npm run build',     'Next.js build output'),
    ('out',              'directory', 'build',      1, NULL,                'Generic output directory'),
    ('.nuxt',            'directory', 'build',      1, 'npm run build',     'Nuxt.js build output'),
    ('vendor',           'directory', 'dependency', 1, 'composer install',  'PHP/Go vendor dependencies'),
    ('.tox',             'directory', 'build',      1, 'tox',               'Python tox environments'),
    ('.pytest_cache',    'directory', 'cache',      1, NULL,                'Pytest cache'),
    ('.mypy_cache',      'directory', 'cache',      1, NULL,                'MyPy type check cache'),
    ('.ruff_cache',      'directory', 'cache',      1, NULL,                'Ruff linter cache'),
    ('Pods',             'directory', 'dependency', 1, 'pod install',       'iOS CocoaPods'),
    ('.dart_tool',       'directory', 'build',      1, 'flutter pub get',   'Dart tooling cache'),
    ('.pub-cache',       'directory', 'cache',      1, NULL,                'Dart pub cache'),
    ('zig-cache',        'directory', 'build',      1, 'zig build',         'Zig build cache'),
    ('zig-out',          'directory', 'build',      1, 'zig build',         'Zig output directory'),
    ('.DS_Store',        'file',      'os',         0, NULL,                'macOS metadata'),
    ('Thumbs.db',        'file',      'os',         0, NULL,                'Windows thumbnail cache'),
    ('.env',             'file',      'custom',     0, NULL,                'Environment variables (SECURITY)'),
    ('.env.local',       'file',      'custom',     0, NULL,                'Local env overrides (SECURITY)');

-- ============================================================================
-- PROJECT_DEPENDENCY — Explicit dependency tracking
-- ============================================================================

CREATE TABLE IF NOT EXISTS project_dependency (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    name            TEXT NOT NULL,
    version         TEXT,
    version_constraint TEXT,
    dep_type        TEXT NOT NULL DEFAULT 'production' CHECK (
        dep_type IN ('production', 'development', 'peer', 'optional', 'build')
    ),
    registry        TEXT,
    is_direct       INTEGER NOT NULL DEFAULT 1 CHECK (is_direct IN (0, 1)),
    has_vulnerability INTEGER NOT NULL DEFAULT 0 CHECK (has_vulnerability IN (0, 1)),
    vulnerability_severity TEXT CHECK (vulnerability_severity IS NULL OR vulnerability_severity IN ('low', 'medium', 'high', 'critical')),
    latest_version  TEXT,
    is_outdated     INTEGER GENERATED ALWAYS AS (
        CASE WHEN latest_version IS NOT NULL AND version IS NOT NULL AND version != latest_version 
        THEN 1 ELSE 0 END
    ) STORED,
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    UNIQUE(project_id, name, dep_type)
);

CREATE INDEX IF NOT EXISTS idx_dep_project ON project_dependency(project_id);
CREATE INDEX IF NOT EXISTS idx_dep_name ON project_dependency(name);
CREATE INDEX IF NOT EXISTS idx_dep_vuln ON project_dependency(has_vulnerability);
CREATE INDEX IF NOT EXISTS idx_dep_outdated ON project_dependency(is_outdated);

-- ============================================================================
-- ACTIVITY_EVENT — Fine-grained file system activity for productivity analysis
-- ============================================================================

CREATE TABLE IF NOT EXISTS activity_event (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    project_id      TEXT REFERENCES project(id) ON DELETE SET NULL,
    event_type      TEXT NOT NULL CHECK (event_type IN ('file_create', 'file_modify', 'file_delete', 'commit', 'build', 'run', 'test')),
    file_path       TEXT,
    language        TEXT,
    lines_changed   INTEGER DEFAULT 0,
    timestamp       TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    hour_of_day     INTEGER GENERATED ALWAYS AS (CAST(strftime('%H', timestamp) AS INTEGER)) STORED,
    day_of_week     INTEGER GENERATED ALWAYS AS (CAST(strftime('%w', timestamp) AS INTEGER)) STORED,
    week_of_year    INTEGER GENERATED ALWAYS AS (CAST(strftime('%W', timestamp) AS INTEGER)) STORED,
    session_id      TEXT
);

CREATE INDEX IF NOT EXISTS idx_ae_machine ON activity_event(machine_id);
CREATE INDEX IF NOT EXISTS idx_ae_project ON activity_event(project_id);
CREATE INDEX IF NOT EXISTS idx_ae_timestamp ON activity_event(timestamp DESC);
CREATE INDEX IF NOT EXISTS idx_ae_hour ON activity_event(hour_of_day);
CREATE INDEX IF NOT EXISTS idx_ae_day ON activity_event(day_of_week);
CREATE INDEX IF NOT EXISTS idx_ae_type ON activity_event(event_type);
CREATE INDEX IF NOT EXISTS idx_ae_session ON activity_event(session_id);
CREATE INDEX IF NOT EXISTS idx_ae_language ON activity_event(language);

-- ============================================================================
-- WORK_SESSION — Detected continuous work periods
-- ============================================================================

CREATE TABLE IF NOT EXISTS work_session (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    machine_id      TEXT NOT NULL REFERENCES machine(id) ON DELETE CASCADE,
    started_at      TEXT NOT NULL,
    ended_at        TEXT NOT NULL,
    duration_mins   REAL GENERATED ALWAYS AS (
        ROUND((julianday(ended_at) - julianday(started_at)) * 1440.0, 1)
    ) STORED,
    events_count    INTEGER NOT NULL DEFAULT 0,
    projects_touched INTEGER NOT NULL DEFAULT 0,
    languages_used  TEXT,           -- JSON array
    lines_changed   INTEGER NOT NULL DEFAULT 0,
    primary_project TEXT REFERENCES project(id),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ws_machine ON work_session(machine_id);
CREATE INDEX IF NOT EXISTS idx_ws_started ON work_session(started_at DESC);
CREATE INDEX IF NOT EXISTS idx_ws_duration ON work_session(duration_mins DESC);
CREATE INDEX IF NOT EXISTS idx_ws_primary ON work_session(primary_project);

-- ============================================================================
-- NEXT_STEP — FR-012: What to build next suggestions
-- ============================================================================

CREATE TABLE IF NOT EXISTS next_step (
    id              TEXT PRIMARY KEY DEFAULT (lower(hex(randomblob(16)))),
    project_id      TEXT NOT NULL REFERENCES project(id) ON DELETE CASCADE,
    priority        INTEGER NOT NULL DEFAULT 3 CHECK (priority >= 1 AND priority <= 5),
    category        TEXT NOT NULL CHECK (
        category IN ('missing_feature', 'incomplete_impl', 'security_fix', 'performance',
                     'testing', 'documentation', 'refactor', 'dependency_update', 'architecture')
    ),
    title           TEXT NOT NULL,
    description     TEXT NOT NULL,
    reasoning       TEXT,
    estimated_effort TEXT CHECK (estimated_effort IS NULL OR estimated_effort IN ('trivial', 'small', 'medium', 'large', 'epic')),
    file_path       TEXT,
    line_number     INTEGER,
    is_completed    INTEGER NOT NULL DEFAULT 0 CHECK (is_completed IN (0, 1)),
    completed_at    TEXT,
    is_dismissed    INTEGER NOT NULL DEFAULT 0 CHECK (is_dismissed IN (0, 1)),
    created_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at      TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ns_project ON next_step(project_id);
CREATE INDEX IF NOT EXISTS idx_ns_priority ON next_step(priority DESC);
CREATE INDEX IF NOT EXISTS idx_ns_category ON next_step(category);
CREATE INDEX IF NOT EXISTS idx_ns_completed ON next_step(is_completed);

-- ============================================================================
-- End of Core Schema v2.0
-- ============================================================================
