-- ============================================================================
-- AXAR SQL — Graph Analytics & Relationship Intelligence
-- From PRD.md: "Relationship analysis with graph-based queries"
-- the character of your code. the character of you.
-- ============================================================================

-- ============================================================================
-- 1. Graph Node Registry
-- ============================================================================

CREATE TABLE IF NOT EXISTS graph_nodes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    node_type TEXT NOT NULL CHECK (node_type IN (
        'file', 'module', 'function', 'class', 'package',
        'service', 'database', 'api', 'user', 'event'
    )),
    name TEXT NOT NULL,
    namespace TEXT DEFAULT '',
    language TEXT DEFAULT '',
    metadata TEXT DEFAULT '{}',
    weight REAL DEFAULT 1.0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    updated_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    UNIQUE(node_type, name, namespace)
);

CREATE INDEX IF NOT EXISTS idx_graph_nodes_type ON graph_nodes(node_type);
CREATE INDEX IF NOT EXISTS idx_graph_nodes_name ON graph_nodes(name);
CREATE INDEX IF NOT EXISTS idx_graph_nodes_lang ON graph_nodes(language);

-- ============================================================================
-- 2. Graph Edge Registry
-- ============================================================================

CREATE TABLE IF NOT EXISTS graph_edges (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    source_id INTEGER NOT NULL,
    target_id INTEGER NOT NULL,
    edge_type TEXT NOT NULL CHECK (edge_type IN (
        'imports', 'calls', 'extends', 'implements', 'depends_on',
        'contains', 'references', 'triggers', 'produces', 'consumes',
        'tests', 'documents', 'deploys_to'
    )),
    weight REAL DEFAULT 1.0,
    metadata TEXT DEFAULT '{}',
    bidirectional INTEGER DEFAULT 0,
    created_at TEXT NOT NULL DEFAULT (DATETIME('now')),
    FOREIGN KEY (source_id) REFERENCES graph_nodes(id),
    FOREIGN KEY (target_id) REFERENCES graph_nodes(id),
    UNIQUE(source_id, target_id, edge_type)
);

CREATE INDEX IF NOT EXISTS idx_graph_edges_source ON graph_edges(source_id);
CREATE INDEX IF NOT EXISTS idx_graph_edges_target ON graph_edges(target_id);
CREATE INDEX IF NOT EXISTS idx_graph_edges_type ON graph_edges(edge_type);

-- ============================================================================
-- 3. Node Centrality View — Identify most connected nodes
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_node_centrality AS
WITH out_degree AS (
    SELECT source_id AS node_id, COUNT(*) AS out_count, SUM(weight) AS out_weight
    FROM graph_edges GROUP BY source_id
),
in_degree AS (
    SELECT target_id AS node_id, COUNT(*) AS in_count, SUM(weight) AS in_weight
    FROM graph_edges GROUP BY target_id
)
SELECT
    n.id,
    n.name,
    n.node_type,
    n.language,
    COALESCE(od.out_count, 0) AS out_degree,
    COALESCE(id.in_count, 0) AS in_degree,
    COALESCE(od.out_count, 0) + COALESCE(id.in_count, 0) AS total_degree,
    ROUND(COALESCE(od.out_weight, 0) + COALESCE(id.in_weight, 0), 2) AS weighted_degree,
    CASE
        WHEN COALESCE(od.out_count, 0) + COALESCE(id.in_count, 0) > 20 THEN '🔴 Hub Node'
        WHEN COALESCE(od.out_count, 0) + COALESCE(id.in_count, 0) > 10 THEN '🟡 Connected'
        WHEN COALESCE(od.out_count, 0) + COALESCE(id.in_count, 0) > 3 THEN '🟢 Normal'
        ELSE '⚪ Leaf'
    END AS centrality_class,
    ROUND(
        CAST(COALESCE(id.in_count, 0) AS REAL) /
        NULLIF(COALESCE(od.out_count, 0), 0),
        2
    ) AS fan_in_ratio
FROM graph_nodes n
LEFT JOIN out_degree od ON od.node_id = n.id
LEFT JOIN in_degree id ON id.node_id = n.id
ORDER BY total_degree DESC;

-- ============================================================================
-- 4. Edge Distribution View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_edge_distribution AS
SELECT
    edge_type,
    COUNT(*) AS edge_count,
    ROUND(AVG(weight), 2) AS avg_weight,
    COUNT(CASE WHEN bidirectional = 1 THEN 1 END) AS bidirectional_count,
    ROUND(CAST(COUNT(*) AS REAL) / (SELECT COUNT(*) FROM graph_edges) * 100, 1) AS pct_of_total,
    CASE
        WHEN COUNT(*) > 50 THEN '████████'
        WHEN COUNT(*) > 20 THEN '██████'
        WHEN COUNT(*) > 10 THEN '████'
        WHEN COUNT(*) > 5 THEN '██'
        ELSE '█'
    END AS bar
FROM graph_edges
GROUP BY edge_type
ORDER BY edge_count DESC;

-- ============================================================================
-- 5. Language Coupling View — Cross-language dependencies
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_language_coupling AS
SELECT
    src.language AS source_lang,
    tgt.language AS target_lang,
    COUNT(*) AS connections,
    GROUP_CONCAT(DISTINCT e.edge_type) AS edge_types,
    ROUND(AVG(e.weight), 2) AS avg_weight,
    CASE
        WHEN src.language = tgt.language THEN '🔵 Internal'
        ELSE '🔗 Cross-Language'
    END AS coupling_type,
    CASE
        WHEN COUNT(*) > 20 THEN '🔴 Tight Coupling'
        WHEN COUNT(*) > 10 THEN '🟡 Moderate'
        WHEN COUNT(*) > 3 THEN '🟢 Loose'
        ELSE '⚪ Minimal'
    END AS coupling_level
FROM graph_edges e
JOIN graph_nodes src ON e.source_id = src.id
JOIN graph_nodes tgt ON e.target_id = tgt.id
WHERE src.language != '' AND tgt.language != ''
GROUP BY src.language, tgt.language
ORDER BY connections DESC;

-- ============================================================================
-- 6. Dependency Chain View — Multi-hop relationships
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_dependency_chains AS
WITH RECURSIVE dep_chain AS (
    SELECT
        e.source_id AS root_id,
        e.target_id AS current_id,
        1 AS depth,
        src.name || ' -> ' || tgt.name AS chain,
        e.edge_type AS via
    FROM graph_edges e
    JOIN graph_nodes src ON e.source_id = src.id
    JOIN graph_nodes tgt ON e.target_id = tgt.id
    WHERE e.edge_type IN ('depends_on', 'imports', 'calls')

    UNION ALL

    SELECT
        dc.root_id,
        e.target_id,
        dc.depth + 1,
        dc.chain || ' -> ' || tgt.name,
        e.edge_type
    FROM dep_chain dc
    JOIN graph_edges e ON dc.current_id = e.source_id
    JOIN graph_nodes tgt ON e.target_id = tgt.id
    WHERE dc.depth < 6
    AND e.edge_type IN ('depends_on', 'imports', 'calls')
)
SELECT
    root_node.name AS root,
    chain,
    depth,
    via,
    CASE
        WHEN depth >= 5 THEN '🔴 Deep Chain'
        WHEN depth >= 3 THEN '🟡 Moderate'
        ELSE '🟢 Shallow'
    END AS depth_indicator
FROM dep_chain
JOIN graph_nodes root_node ON dep_chain.root_id = root_node.id
ORDER BY depth DESC;

-- ============================================================================
-- 7. Orphan Detection View
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_orphan_nodes AS
SELECT
    n.id,
    n.name,
    n.node_type,
    n.language,
    n.created_at,
    '⚠️ No connections' AS status
FROM graph_nodes n
LEFT JOIN graph_edges e_out ON n.id = e_out.source_id
LEFT JOIN graph_edges e_in ON n.id = e_in.target_id
WHERE e_out.id IS NULL AND e_in.id IS NULL
ORDER BY n.created_at;

-- ============================================================================
-- 8. Impact Analysis View — What breaks if you change X
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_impact_analysis AS
WITH RECURSIVE impact AS (
    SELECT
        source_id AS changed_id,
        target_id AS affected_id,
        1 AS impact_depth,
        edge_type AS via
    FROM graph_edges
    WHERE edge_type IN ('depends_on', 'imports', 'extends', 'implements')

    UNION ALL

    SELECT
        i.changed_id,
        e.target_id,
        i.impact_depth + 1,
        e.edge_type
    FROM impact i
    JOIN graph_edges e ON i.affected_id = e.source_id
    WHERE i.impact_depth < 4
    AND e.edge_type IN ('depends_on', 'imports', 'extends', 'implements')
)
SELECT
    changed.name AS changed_node,
    changed.node_type AS changed_type,
    COUNT(DISTINCT i.affected_id) AS affected_count,
    MIN(i.impact_depth) AS min_depth,
    MAX(i.impact_depth) AS max_depth,
    GROUP_CONCAT(DISTINCT affected.name) AS affected_nodes,
    CASE
        WHEN COUNT(DISTINCT i.affected_id) > 10 THEN '🔴 HIGH IMPACT'
        WHEN COUNT(DISTINCT i.affected_id) > 5 THEN '🟡 MODERATE'
        WHEN COUNT(DISTINCT i.affected_id) > 1 THEN '🟢 LOW'
        ELSE '⚪ ISOLATED'
    END AS impact_level
FROM impact i
JOIN graph_nodes changed ON i.changed_id = changed.id
JOIN graph_nodes affected ON i.affected_id = affected.id
GROUP BY i.changed_id
ORDER BY affected_count DESC;

-- ============================================================================
-- 9. Automated Edge Counting Trigger
-- ============================================================================

CREATE TRIGGER IF NOT EXISTS trg_graph_node_updated
AFTER INSERT ON graph_edges
BEGIN
    UPDATE graph_nodes SET updated_at = DATETIME('now')
    WHERE id = NEW.source_id OR id = NEW.target_id;
END;

-- ============================================================================
-- 10. Graph Summary Dashboard
-- ============================================================================

CREATE VIEW IF NOT EXISTS vw_graph_dashboard AS
SELECT
    (SELECT COUNT(*) FROM graph_nodes) AS total_nodes,
    (SELECT COUNT(*) FROM graph_edges) AS total_edges,
    (SELECT COUNT(DISTINCT node_type) FROM graph_nodes) AS node_types,
    (SELECT COUNT(DISTINCT edge_type) FROM graph_edges) AS edge_types,
    (SELECT COUNT(DISTINCT language) FROM graph_nodes WHERE language != '') AS languages,

    -- Density
    CASE
        WHEN (SELECT COUNT(*) FROM graph_nodes) > 1
        THEN ROUND(
            CAST((SELECT COUNT(*) FROM graph_edges) AS REAL) /
            ((SELECT COUNT(*) FROM graph_nodes) * ((SELECT COUNT(*) FROM graph_nodes) - 1)),
            4
        )
        ELSE 0
    END AS density,

    -- Orphans
    (SELECT COUNT(*) FROM vw_orphan_nodes) AS orphan_count,

    -- Health score
    CASE
        WHEN (SELECT COUNT(*) FROM vw_orphan_nodes) = 0
             AND (SELECT COUNT(*) FROM graph_edges) > (SELECT COUNT(*) FROM graph_nodes)
        THEN 'A — Well Connected'
        WHEN (SELECT COUNT(*) FROM vw_orphan_nodes) < 5
        THEN 'B — Good'
        WHEN (SELECT COUNT(*) FROM vw_orphan_nodes) < 10
        THEN 'C — Needs Work'
        ELSE 'D — Fragmented'
    END AS graph_health;

-- ============================================================================
-- 11. Seed — Register AXAR core modules
-- ============================================================================

INSERT OR IGNORE INTO graph_nodes (node_type, name, namespace, language) VALUES
    ('module', 'axar-core', 'src', 'Rust'),
    ('module', 'scanner', 'src/scanner', 'Rust'),
    ('module', 'config', 'src/config', 'Rust'),
    ('module', 'template', 'src/template', 'Rust'),
    ('module', 'cli', 'src/cli', 'Rust'),
    ('module', 'ipc', 'src/ipc', 'Rust'),
    ('module', 'health', 'src/health', 'Rust'),
    ('module', 'tui', 'src/tui', 'Rust'),
    ('module', 'telemetry-server', 'telemetry', 'Go'),
    ('module', 'health-monitor', 'telemetry', 'Go'),
    ('module', 'metrics-collector', 'telemetry', 'Go'),
    ('module', 'task-scheduler', 'telemetry', 'Go'),
    ('module', 'log-aggregator', 'telemetry', 'Go'),
    ('module', 'dep-graph', 'telemetry', 'Go'),
    ('module', 'json-parser', 'zig', 'Zig'),
    ('module', 'btree', 'zig', 'Zig'),
    ('module', 'event-loop', 'zig', 'Zig'),
    ('module', 'thread-pool', 'zig', 'Zig'),
    ('module', 'serializer', 'zig', 'Zig'),
    ('module', 'compression', 'zig', 'Zig'),
    ('module', 'analytics', 'python', 'Python'),
    ('module', 'type-checker', 'python', 'Python'),
    ('module', 'ast-visitor', 'python', 'Python'),
    ('module', 'cache-manager', 'python', 'Python'),
    ('module', 'dsl-engine', 'plugins', 'Lua'),
    ('module', 'profiler', 'plugins', 'Lua'),
    ('module', 'serializer-lua', 'plugins', 'Lua'),
    ('module', 'event-bus', 'plugins', 'Lua'),
    ('service', 'sqlite-db', 'db', 'SQL'),
    ('service', 'compliance', 'db', 'SQL'),
    ('service', 'optimizer', 'db', 'SQL');

-- Seed edges
INSERT OR IGNORE INTO graph_edges (source_id, target_id, edge_type, weight) VALUES
    (1, 2, 'contains', 1.0), (1, 3, 'contains', 1.0), (1, 4, 'contains', 1.0),
    (1, 5, 'contains', 1.0), (1, 6, 'contains', 1.0), (1, 7, 'contains', 1.0),
    (1, 8, 'contains', 1.0),
    (2, 3, 'depends_on', 0.8), (5, 3, 'depends_on', 0.9),
    (6, 9, 'calls', 1.0), (6, 15, 'calls', 1.0),
    (8, 7, 'depends_on', 0.7), (8, 2, 'depends_on', 0.6),
    (9, 10, 'contains', 1.0), (9, 11, 'contains', 1.0),
    (9, 12, 'contains', 1.0), (9, 13, 'contains', 1.0),
    (9, 14, 'contains', 1.0),
    (21, 22, 'depends_on', 0.9), (21, 23, 'depends_on', 0.8),
    (25, 26, 'depends_on', 0.7), (25, 27, 'depends_on', 0.8),
    (25, 28, 'depends_on', 0.6),
    (29, 30, 'contains', 1.0), (29, 31, 'contains', 1.0),
    (1, 9, 'calls', 1.0), (1, 15, 'calls', 0.9),
    (1, 21, 'calls', 0.8), (1, 25, 'calls', 0.7),
    (1, 29, 'depends_on', 1.0);
