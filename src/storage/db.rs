use rusqlite::{params, Connection, Result};
use std::path::Path;
use uuid::Uuid;

/// AXAR IPC Channel 1: SQLite Persistence Layer
/// Optimized for high-throughput bulk metadata storage (WAL mode).
pub struct Database {
    conn: Connection,
}

impl Database {
    pub fn open(path: &Path) -> Result<Self> {
        let conn = Connection::open(path)?;
        
        // AXAR Performance Tuning (Parallelengine.md)
        conn.pragma_update(None, "journal_mode", "WAL")?;
        conn.pragma_update(None, "synchronous", "NORMAL")?;
        conn.pragma_update(None, "temp_store", "MEMORY")?;
        conn.pragma_update(None, "cache_size", "-20000")?; // ~20MB cache
        
        let db = Self { conn };
        db.init_schema()?;
        Ok(db)
    }

    fn init_schema(&self) -> Result<()> {
        self.conn.execute_batch(
            "BEGIN;
             CREATE TABLE IF NOT EXISTS projects (
                 id TEXT PRIMARY KEY,
                 name TEXT NOT NULL,
                 path TEXT NOT NULL UNIQUE,
                 language TEXT,
                 framework TEXT,
                 quality_score INTEGER DEFAULT 0,
                 last_opened DATETIME,
                 discovered_at DATETIME DEFAULT CURRENT_TIMESTAMP
             );
             CREATE INDEX IF NOT EXISTS idx_projects_path ON projects(path);
             CREATE TABLE IF NOT EXISTS file_index (
                 path TEXT PRIMARY KEY,
                 size INTEGER,
                 modified_at INTEGER,
                 is_dir BOOLEAN
             );
             COMMIT;"
        )?;
        Ok(())
    }

    pub fn insert_project(&self, name: &str, path: &str, lang: &str) -> Result<()> {
        let id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT OR IGNORE INTO projects (id, name, path, language) VALUES (?1, ?2, ?3, ?4)",
            params![id, name, path, lang],
        )?;
        Ok(())
    }

    pub fn get_active_projects(&self) -> Result<Vec<(String, String)>> {
        let mut stmt = self.conn.prepare("SELECT name, language FROM projects ORDER BY discovered_at DESC LIMIT 10")?;
        let rows = stmt.query_map([], |row| {
            Ok((row.get(0)?, row.get(1)?))
        })?;
        
        let mut results = Vec::new();
        for row in rows {
            results.push(row?);
        }
        Ok(results)
    }
}
