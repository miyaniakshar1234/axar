-- ============================================================================
-- AXAR FTS5 Full-Text Search — v2.0
-- Project search, file content indexing, and fuzzy matching (FR-006)
-- ============================================================================

-- ============================================================================
-- PROJECT SEARCH INDEX — Fuzzy search across all projects
-- ============================================================================

CREATE VIRTUAL TABLE IF NOT EXISTS fts_projects USING fts5(
    name,
    description,
    summary,
    primary_language,
    framework,
    project_type,
    path,
    content='project',
    content_rowid='rowid',
    tokenize='porter unicode61 remove_diacritics 2'
);

-- Triggers to keep FTS in sync with project table
CREATE TRIGGER IF NOT EXISTS trg_fts_project_insert
AFTER INSERT ON project
BEGIN
    INSERT INTO fts_projects (rowid, name, description, summary, primary_language, framework, project_type, path)
    VALUES (NEW.rowid, NEW.name, NEW.description, NEW.summary, NEW.primary_language, NEW.framework, NEW.project_type, NEW.path);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_project_update
AFTER UPDATE ON project
BEGIN
    INSERT INTO fts_projects (fts_projects, rowid, name, description, summary, primary_language, framework, project_type, path)
    VALUES ('delete', OLD.rowid, OLD.name, OLD.description, OLD.summary, OLD.primary_language, OLD.framework, OLD.project_type, OLD.path);
    INSERT INTO fts_projects (rowid, name, description, summary, primary_language, framework, project_type, path)
    VALUES (NEW.rowid, NEW.name, NEW.description, NEW.summary, NEW.primary_language, NEW.framework, NEW.project_type, NEW.path);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_project_delete
AFTER DELETE ON project
BEGIN
    INSERT INTO fts_projects (fts_projects, rowid, name, description, summary, primary_language, framework, project_type, path)
    VALUES ('delete', OLD.rowid, OLD.name, OLD.description, OLD.summary, OLD.primary_language, OLD.framework, OLD.project_type, OLD.path);
END;

-- ============================================================================
-- FILE SEARCH INDEX — Search across all source file metadata
-- ============================================================================

CREATE VIRTUAL TABLE IF NOT EXISTS fts_files USING fts5(
    filename,
    relative_path,
    language,
    category,
    content='project_file',
    content_rowid='rowid',
    tokenize='porter unicode61'
);

CREATE TRIGGER IF NOT EXISTS trg_fts_file_insert
AFTER INSERT ON project_file
BEGIN
    INSERT INTO fts_files (rowid, filename, relative_path, language, category)
    VALUES (NEW.rowid, NEW.filename, NEW.relative_path, NEW.language, NEW.category);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_file_update
AFTER UPDATE ON project_file
BEGIN
    INSERT INTO fts_files (fts_files, rowid, filename, relative_path, language, category)
    VALUES ('delete', OLD.rowid, OLD.filename, OLD.relative_path, OLD.language, OLD.category);
    INSERT INTO fts_files (rowid, filename, relative_path, language, category)
    VALUES (NEW.rowid, NEW.filename, NEW.relative_path, NEW.language, NEW.category);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_file_delete
AFTER DELETE ON project_file
BEGIN
    INSERT INTO fts_files (fts_files, rowid, filename, relative_path, language, category)
    VALUES ('delete', OLD.rowid, OLD.filename, OLD.relative_path, OLD.language, OLD.category);
END;

-- ============================================================================
-- CODE ISSUE SEARCH INDEX
-- ============================================================================

CREATE VIRTUAL TABLE IF NOT EXISTS fts_issues USING fts5(
    title,
    description,
    suggestion,
    category,
    rule_id,
    content='code_issue',
    content_rowid='rowid',
    tokenize='porter unicode61'
);

CREATE TRIGGER IF NOT EXISTS trg_fts_issue_insert
AFTER INSERT ON code_issue
BEGIN
    INSERT INTO fts_issues (rowid, title, description, suggestion, category, rule_id)
    VALUES (NEW.rowid, NEW.title, NEW.description, NEW.suggestion, NEW.category, NEW.rule_id);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_issue_update
AFTER UPDATE ON code_issue
BEGIN
    INSERT INTO fts_issues (fts_issues, rowid, title, description, suggestion, category, rule_id)
    VALUES ('delete', OLD.rowid, OLD.title, OLD.description, OLD.suggestion, OLD.category, OLD.rule_id);
    INSERT INTO fts_issues (rowid, title, description, suggestion, category, rule_id)
    VALUES (NEW.rowid, NEW.title, NEW.description, NEW.suggestion, NEW.category, NEW.rule_id);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_issue_delete
AFTER DELETE ON code_issue
BEGIN
    INSERT INTO fts_issues (fts_issues, rowid, title, description, suggestion, category, rule_id)
    VALUES ('delete', OLD.rowid, OLD.title, OLD.description, OLD.suggestion, OLD.category, OLD.rule_id);
END;

-- ============================================================================
-- NEXT STEP SEARCH INDEX
-- ============================================================================

CREATE VIRTUAL TABLE IF NOT EXISTS fts_next_steps USING fts5(
    title,
    description,
    reasoning,
    category,
    content='next_step',
    content_rowid='rowid',
    tokenize='porter unicode61'
);

CREATE TRIGGER IF NOT EXISTS trg_fts_ns_insert
AFTER INSERT ON next_step
BEGIN
    INSERT INTO fts_next_steps (rowid, title, description, reasoning, category)
    VALUES (NEW.rowid, NEW.title, NEW.description, NEW.reasoning, NEW.category);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_ns_update
AFTER UPDATE ON next_step
BEGIN
    INSERT INTO fts_next_steps (fts_next_steps, rowid, title, description, reasoning, category)
    VALUES ('delete', OLD.rowid, OLD.title, OLD.description, OLD.reasoning, OLD.category);
    INSERT INTO fts_next_steps (rowid, title, description, reasoning, category)
    VALUES (NEW.rowid, NEW.title, NEW.description, NEW.reasoning, NEW.category);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_ns_delete
AFTER DELETE ON next_step
BEGIN
    INSERT INTO fts_next_steps (fts_next_steps, rowid, title, description, reasoning, category)
    VALUES ('delete', OLD.rowid, OLD.title, OLD.description, OLD.reasoning, OLD.category);
END;

-- ============================================================================
-- RUNTIME SEARCH INDEX
-- ============================================================================

CREATE VIRTUAL TABLE IF NOT EXISTS fts_runtimes USING fts5(
    name,
    display_name,
    category,
    install_method,
    content='runtime',
    content_rowid='rowid',
    tokenize='unicode61'
);

CREATE TRIGGER IF NOT EXISTS trg_fts_runtime_insert
AFTER INSERT ON runtime
BEGIN
    INSERT INTO fts_runtimes (rowid, name, display_name, category, install_method)
    VALUES (NEW.rowid, NEW.name, NEW.display_name, NEW.category, NEW.install_method);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_runtime_update
AFTER UPDATE ON runtime
BEGIN
    INSERT INTO fts_runtimes (fts_runtimes, rowid, name, display_name, category, install_method)
    VALUES ('delete', OLD.rowid, OLD.name, OLD.display_name, OLD.category, OLD.install_method);
    INSERT INTO fts_runtimes (rowid, name, display_name, category, install_method)
    VALUES (NEW.rowid, NEW.name, NEW.display_name, NEW.category, NEW.install_method);
END;

CREATE TRIGGER IF NOT EXISTS trg_fts_runtime_delete
AFTER DELETE ON runtime
BEGIN
    INSERT INTO fts_runtimes (fts_runtimes, rowid, name, display_name, category, install_method)
    VALUES ('delete', OLD.rowid, OLD.name, OLD.display_name, OLD.category, OLD.install_method);
END;

-- ============================================================================
-- SEARCH HELPER VIEWS — Unified search results
-- ============================================================================

-- Unified project search with ranking
CREATE VIEW IF NOT EXISTS vw_search_projects AS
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
    p.last_modified,
    fp.rank AS search_rank
FROM fts_projects fp
JOIN project p ON fp.rowid = p.rowid
ORDER BY fp.rank;

-- Search across audit log for specific changes
CREATE VIEW IF NOT EXISTS vw_search_audit AS
SELECT
    al.id,
    al.table_name,
    al.record_id,
    al.operation,
    al.changed_fields,
    al.timestamp,
    al.changed_by,
    CASE al.table_name
        WHEN 'project' THEN (SELECT name FROM project WHERE id = al.record_id)
        WHEN 'runtime' THEN (SELECT display_name FROM runtime WHERE id = al.record_id)
        WHEN 'backup_session' THEN (SELECT destination FROM backup_session WHERE id = al.record_id)
        ELSE al.record_id
    END AS record_label
FROM audit_log al
ORDER BY al.timestamp DESC;

-- ============================================================================
-- SEED LANGUAGE TAXONOMY — Reference data for blind spot analysis
-- ============================================================================

INSERT OR IGNORE INTO language_taxonomy (name, category, paradigm, difficulty, popularity_rank, color_hex, icon_char) VALUES
    ('JavaScript', 'web_frontend', 'multi-paradigm', 'beginner', 1, '#F7DF1E', ''),
    ('Python', 'web_backend', 'multi-paradigm', 'beginner', 2, '#4B8BBE', ''),
    ('TypeScript', 'web_frontend', 'multi-paradigm', 'intermediate', 3, '#3178C6', ''),
    ('Java', 'web_backend', 'object-oriented', 'intermediate', 4, '#E76F00', ''),
    ('C#', 'web_backend', 'object-oriented', 'intermediate', 5, '#68217A', ''),
    ('C++', 'systems', 'multi-paradigm', 'advanced', 6, '#659AD2', ''),
    ('PHP', 'web_backend', 'multi-paradigm', 'beginner', 7, '#8892BF', ''),
    ('Go', 'web_backend', 'concurrent', 'intermediate', 8, '#00ADD8', ''),
    ('Rust', 'systems', 'multi-paradigm', 'expert', 9, '#CE422B', ''),
    ('Swift', 'mobile', 'multi-paradigm', 'intermediate', 10, '#FA7343', ''),
    ('Kotlin', 'mobile', 'multi-paradigm', 'intermediate', 11, '#7F52FF', ''),
    ('Ruby', 'web_backend', 'object-oriented', 'beginner', 12, '#CC342D', ''),
    ('Dart', 'mobile', 'object-oriented', 'intermediate', 13, '#54C5F8', ''),
    ('Scala', 'web_backend', 'functional', 'advanced', 14, '#DC322F', ''),
    ('R', 'data_science', 'functional', 'intermediate', 15, '#276DC3', ''),
    ('Lua', 'scripting', 'multi-paradigm', 'beginner', 16, '#000080', ''),
    ('Julia', 'data_science', 'multi-paradigm', 'intermediate', 17, '#9558B2', ''),
    ('Zig', 'systems', 'imperative', 'advanced', 18, '#F7A41D', ''),
    ('Haskell', 'functional', 'functional', 'expert', 19, '#5D4F85', ''),
    ('Elixir', 'web_backend', 'functional', 'advanced', 20, '#6E4A7E', ''),
    ('C', 'systems', 'procedural', 'advanced', 21, '#A8B9CC', ''),
    ('Shell', 'scripting', 'procedural', 'beginner', 22, '#4EAA25', ''),
    ('SQL', 'database', 'declarative', 'intermediate', 23, '#E38C00', ''),
    ('HTML', 'markup', 'declarative', 'beginner', 24, '#E34F26', ''),
    ('CSS', 'markup', 'declarative', 'beginner', 25, '#1572B6', ''),
    ('Nim', 'systems', 'multi-paradigm', 'intermediate', 26, '#FFE953', ''),
    ('Crystal', 'web_backend', 'object-oriented', 'intermediate', 27, '#000100', ''),
    ('V', 'systems', 'imperative', 'intermediate', 28, '#4F87C4', ''),
    ('OCaml', 'functional', 'functional', 'advanced', 29, '#EC6813', ''),
    ('Erlang', 'web_backend', 'functional', 'advanced', 30, '#A90533', ''),
    ('Clojure', 'web_backend', 'functional', 'advanced', 31, '#5881D8', ''),
    ('F#', 'functional', 'functional', 'advanced', 32, '#B845FC', ''),
    ('Terraform', 'devops', 'declarative', 'intermediate', 33, '#7B42BC', ''),
    ('Docker', 'devops', 'declarative', 'beginner', 34, '#2496ED', ''),
    ('Perl', 'scripting', 'multi-paradigm', 'intermediate', 35, '#39457E', '');

-- ============================================================================
-- SEED PATTERN TAXONOMY
-- ============================================================================

INSERT OR IGNORE INTO pattern_taxonomy (name, category, description, complexity) VALUES
    ('mvc', 'architecture', 'Model-View-Controller separation of concerns', 'simple'),
    ('mvvm', 'architecture', 'Model-View-ViewModel with data binding', 'moderate'),
    ('clean_arch', 'architecture', 'Clean Architecture with dependency inversion', 'complex'),
    ('hexagonal', 'architecture', 'Ports and adapters pattern', 'complex'),
    ('microservice', 'architecture', 'Distributed service architecture', 'complex'),
    ('monolith', 'architecture', 'Single deployment unit', 'simple'),
    ('event_driven', 'architecture', 'Asynchronous event-based communication', 'complex'),
    ('rest_api', 'architecture', 'RESTful API design', 'moderate'),
    ('graphql', 'architecture', 'Graph query language API', 'moderate'),
    ('serverless', 'architecture', 'Function-as-a-Service deployment', 'moderate'),
    ('layered', 'architecture', 'N-tier layered architecture', 'simple'),
    ('cqrs', 'architecture', 'Command Query Responsibility Segregation', 'complex'),
    ('saga', 'architecture', 'Distributed transaction saga pattern', 'expert'),
    ('pipeline', 'architecture', 'Data processing pipeline', 'moderate'),
    ('plugin_based', 'architecture', 'Extensible plugin architecture', 'complex'),
    ('repository_pattern', 'data_access', 'Abstract data access layer', 'simple'),
    ('unit_of_work', 'data_access', 'Transactional work grouping', 'moderate'),
    ('observer', 'behavioral', 'Event subscription pattern', 'simple'),
    ('strategy', 'behavioral', 'Interchangeable algorithm pattern', 'simple'),
    ('factory', 'creational', 'Object creation abstraction', 'simple'),
    ('builder', 'creational', 'Step-by-step object construction', 'moderate'),
    ('singleton', 'creational', 'Single instance guarantee', 'simple'),
    ('decorator', 'structural', 'Dynamic behavior extension', 'moderate'),
    ('adapter', 'structural', 'Interface translation', 'simple'),
    ('facade', 'structural', 'Simplified interface to complex system', 'simple'),
    ('proxy', 'structural', 'Controlled access intermediary', 'moderate'),
    ('actor_model', 'concurrency', 'Message-passing concurrency', 'complex'),
    ('csp', 'concurrency', 'Communicating Sequential Processes', 'complex'),
    ('circuit_breaker', 'integration', 'Fault tolerance pattern', 'moderate'),
    ('retry', 'integration', 'Automatic retry with backoff', 'simple');

-- ============================================================================
-- End of Search & Taxonomy v2.0
-- ============================================================================
