-- ==============================================================================
-- AXAR DATABASE MIGRATIONS - 001_initial_schema.sql
-- ==============================================================================
-- Fulfilling PRD.md and Project_Idea_Conversation.md specifications requiring
-- native SQLite storage layers for persistent graph topologies and telemetry boundaries.

PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;          -- Essential for high concurrent Python/Go/Rust reads
PRAGMA synchronous = NORMAL;        -- Tradeoff safely between performance and integrity
PRAGMA cache_size = -64000;         -- 64MB Cache size for graph caching

-- 1. Project Global Ecosystem Config Table (CommandDesign.md)
CREATE TABLE IF NOT EXISTS system_config (
    config_id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT UNIQUE NOT NULL,
    value JSON NOT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    modified_by TEXT NOT NULL -- Track if Rust, Python, Go, or Lua modified this config
);

-- 2. Developer Identity Profiles (Developercard_&_Visualdesign.md)
CREATE TABLE IF NOT EXISTS developer_identities (
    dev_id INTEGER PRIMARY KEY AUTOINCREMENT,
    email TEXT UNIQUE NOT NULL,
    github_handle TEXT,
    elite_score REAL DEFAULT 0.0,
    technical_debt_created INTEGER DEFAULT 0,
    lines_contributed_rust INTEGER DEFAULT 0,
    lines_contributed_python INTEGER DEFAULT 0,
    lines_contributed_go INTEGER DEFAULT 0,
    lines_contributed_zig INTEGER DEFAULT 0,
    lines_contributed_lua INTEGER DEFAULT 0,
    last_active TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- 3. AST Structural Nodes Mapping `ProjectUniverse.md`
CREATE TABLE IF NOT EXISTS ast_nodes (
    node_id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_path TEXT NOT NULL,
    module_name TEXT NOT NULL,
    node_type VARCHAR(50) NOT NULL, -- Class, Function, Interface
    cyclomatic_complexity INTEGER,
    lines_of_code INTEGER,
    raw_signature TEXT,
    embedded_vector BLOB,           -- sqlite_vec embedded structure for AI RAG boundaries
    last_scraped TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    UNIQUE(project_path, module_name)
);

-- 4. AST Connectivity Edges Mapping `ProjectUniverse.md`
CREATE TABLE IF NOT EXISTS ast_edges (
    edge_id INTEGER PRIMARY KEY AUTOINCREMENT,
    source_node_id INTEGER NOT NULL,
    target_node_id INTEGER NOT NULL,
    coupling_strength REAL DEFAULT 1.0, -- Represents tightness of dependency (1.0 = direct import, 0.5 = implicit usage)
    edge_type VARCHAR(50) NOT NULL,     -- CALLS, INHERITS, IMPLEMENTS
    FOREIGN KEY(source_node_id) REFERENCES ast_nodes(node_id) ON DELETE CASCADE,
    FOREIGN KEY(target_node_id) REFERENCES ast_nodes(node_id) ON DELETE CASCADE,
    UNIQUE(source_node_id, target_node_id, edge_type)
);

-- 5. DAG Execution Task Logs `Parallelengine.md`
CREATE TABLE IF NOT EXISTS dag_execution_logs (
    task_id INTEGER PRIMARY KEY AUTOINCREMENT,
    task_name VARCHAR(255) NOT NULL,
    execution_epoch INTEGER NOT NULL, -- Sequential identifier mapping topological layers
    runtime_ms INTEGER,
    status VARCHAR(20) NOT NULL,      -- SUCCESS, FAILED, PENDING
    stdout_dump TEXT,
    executed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Indices for massive scaling limits
CREATE INDEX IF NOT EXISTS idx_ast_nodes_type ON ast_nodes(node_type);
CREATE INDEX IF NOT EXISTS idx_ast_edges_source ON ast_edges(source_node_id);
CREATE INDEX IF NOT EXISTS idx_ast_edges_target ON ast_edges(target_node_id);
CREATE INDEX IF NOT EXISTS idx_dag_epoch ON dag_execution_logs(execution_epoch);
