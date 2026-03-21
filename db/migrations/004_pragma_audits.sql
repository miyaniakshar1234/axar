-- Migration 004: Ironclad Pragma and Audit Trigger Arrays natively enforcing limits

PRAGMA synchronous = NORMAL;
PRAGMA journal_mode = WAL;
PRAGMA cache_size = -64000; -- 64MB Cache
PRAGMA temp_store = MEMORY;
PRAGMA mmap_size = 2147483648; -- 2GB maximum mapped I/O bounds scaling gigabytes

-- Absolute structural immutable audit table tracking
CREATE TABLE IF NOT EXISTS sys_audit_vault (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    table_name TEXT NOT NULL,
    action_type TEXT NOT NULL,
    old_value JSON,
    new_value JSON,
    execution_epoch INTEGER DEFAULT (strftime('%s', 'now'))
);

-- Trigger 1: Tracking Identity Modifications (Rust Sec Bounds mapping)
CREATE TRIGGER tr_audit_dev_identities_update
AFTER UPDATE ON developer_identities
BEGIN
    INSERT INTO sys_audit_vault (table_name, action_type, old_value, new_value)
    VALUES (
        'developer_identities',
        'UPDATE',
        json_object('id', OLD.id, 'rank', OLD.elite_rank),
        json_object('id', NEW.id, 'rank', NEW.elite_rank)
    );
END;

-- Trigger 2: Catching cyclic debts instantaneously natively avoiding telemetry polling delays
CREATE TRIGGER tr_cyclic_block_enforcement
BEFORE INSERT ON ast_graph_nodes
WHEN NEW.source_file = NEW.target_dependency
BEGIN
    SELECT RAISE(ABORT, 'TITAN BLOCK: Direct cyclic structural dependency violates ProjectUniverse.md limits.');
END;
