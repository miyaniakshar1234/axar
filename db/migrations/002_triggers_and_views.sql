-- ==============================================================================
-- AXAR DATABASE MIGRATIONS - 002_triggers_and_views.sql
-- ==============================================================================
-- Advanced triggers mapping the BrainstormingIdea.md limits and PRD.md safety constraints

-- 1. Prevent Overriding System Default Configurations
CREATE TRIGGER IF NOT EXISTS prevent_sys_config_delete 
BEFORE DELETE ON system_config
FOR EACH ROW
BEGIN
    SELECT CASE 
        WHEN OLD.key LIKE 'sys_core_%' THEN
            RAISE(ABORT, 'Cannot delete critical system core configuration bounds')
    END;
END;

-- 2. Audit Trail for Developer Identity Scaling
CREATE TABLE IF NOT EXISTS developer_score_audit (
    audit_id INTEGER PRIMARY KEY AUTOINCREMENT,
    dev_id INTEGER NOT NULL,
    old_score REAL,
    new_score REAL,
    reason TEXT,
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY(dev_id) REFERENCES developer_identities(dev_id) ON DELETE CASCADE
);

CREATE TRIGGER IF NOT EXISTS log_elite_score_changes
AFTER UPDATE OF elite_score ON developer_identities
FOR EACH ROW
WHEN OLD.elite_score <> NEW.elite_score
BEGIN
    INSERT INTO developer_score_audit(dev_id, old_score, new_score, reason)
    VALUES (NEW.dev_id, OLD.elite_score, NEW.elite_score, 'Automated score recalculation epoch');
END;

-- 3. Complex Graph Traversal View (ProjectUniverse.md)
-- Allows Rust to instantly query deep coupling metrics without manual recursive JOIN loops inside code.
CREATE VIEW IF NOT EXISTS v_ast_dependency_chain AS
SELECT 
    source.module_name AS dependent_module,
    source.node_type AS dependent_type,
    target.module_name AS provider_module,
    target.node_type AS provider_type,
    edges.coupling_strength,
    edges.edge_type
FROM ast_edges edges
JOIN ast_nodes source ON edges.source_node_id = source.node_id
JOIN ast_nodes target ON edges.target_node_id = target.node_id
WHERE edges.coupling_strength > 0.7;

-- 4. Active DAG Execution State View (Parallelengine.md)
CREATE VIEW IF NOT EXISTS v_dag_active_tasks AS
SELECT 
    task_id, 
    task_name, 
    execution_epoch, 
    status, 
    executed_at 
FROM dag_execution_logs
WHERE status IN ('PENDING', 'RUNNING')
ORDER BY execution_epoch ASC;

-- 5. Auto-Cleanup Stale DAG Logs safely keeping latest 10,000 runs
CREATE TRIGGER IF NOT EXISTS truncate_dag_logs
AFTER INSERT ON dag_execution_logs
BEGIN
    DELETE FROM dag_execution_logs
    WHERE task_id NOT IN (
        SELECT task_id FROM dag_execution_logs 
        ORDER BY executed_at DESC 
        LIMIT 10000
    );
END;
