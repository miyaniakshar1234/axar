use rusqlite::{params, Connection, Result};
use std::path::Path;
use uuid::Uuid;

pub struct Database {
    conn: Connection,
}

impl Database {
    pub fn new<P: AsRef<Path>>(path: P) -> Result<Self> {
        let conn = Connection::open(path)?;
        
        // Strictly optimized PRAGMA rules for Titan Epoch
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA synchronous = NORMAL;
             PRAGMA mmap_size = 30000000000;
             PRAGMA temp_store = MEMORY;
             PRAGMA busy_timeout = 5000;"
        )?;

        // Schema 5.1 Entities
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS projects (
                id VARCHAR PRIMARY KEY,
                path TEXT UNIQUE NOT NULL,
                name TEXT NOT NULL,
                primary_language VARCHAR,
                total_files INTEGER DEFAULT 0,
                total_size_bytes INTEGER DEFAULT 0,
                last_scanned_at INTEGER,
                health_score INTEGER DEFAULT 100
            );

            CREATE TABLE IF NOT EXISTS files (
                id VARCHAR PRIMARY KEY,
                project_id VARCHAR NOT NULL,
                relative_path TEXT NOT NULL,
                extension VARCHAR,
                size_bytes INTEGER,
                modified_at INTEGER,
                FOREIGN KEY(project_id) REFERENCES projects(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS embeddings (
                entity_id VARCHAR NOT NULL,
                entity_type VARCHAR NOT NULL,
                vector BLOB NOT NULL
            );

            CREATE TABLE IF NOT EXISTS timeline_events (
                id VARCHAR PRIMARY KEY,
                timestamp INTEGER NOT NULL,
                event_type VARCHAR NOT NULL,
                payload JSON
            );"
        )?;
        
        unsafe {
            conn.load_extension_enable()?;
            // Ignoring errors if extension not found locally - degrades gracefully
            if let Err(e) = conn.load_extension("sqlite_vec", None) {
                println!("[DB] Note: sqlite_vec embedding accelerator not loaded: {}", e);
            }
            conn.load_extension_disable()?;
        }
        
        Ok(Self { conn })
    }

    pub fn get_project_by_uuid(&self, id: &str) -> Result<(String, String)> {
        let mut stmt = self.conn.prepare("SELECT name, path FROM projects WHERE id = ?1")?;
        let mut rows = stmt.query(params![id])?;
        if let Some(row) = rows.next()? {
            Ok((row.get(0)?, row.get(1)?))
        } else {
            Err(rusqlite::Error::QueryReturnedNoRows)
        }
    }

    pub fn insert_project(&self, path: &str, name: &str, lang: &str) -> Result<String> {
        let uuid = Uuid::new_v4().to_string();
        let timestamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs() as i64;
            
        self.conn.execute(
            "INSERT INTO projects (id, path, name, primary_language, last_scanned_at) 
             VALUES (?1, ?2, ?3, ?4, ?5)
             ON CONFLICT(path) DO UPDATE SET 
                last_scanned_at=excluded.last_scanned_at,
                primary_language=excluded.primary_language",
            params![uuid, path, name, lang, timestamp],
        )?;
        Ok(uuid)
    }

    pub fn insert_file_batch(&mut self, project_id: &str, files: Vec<(&str, &str, i64, i64)>) -> Result<()> {
        let tx = self.conn.transaction()?;
        {
            let mut stmt = tx.prepare(
                "INSERT INTO files (id, project_id, relative_path, extension, size_bytes, modified_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)"
            )?;
            for (rel_path, ext, size, mtime) in files {
                let file_uuid = Uuid::new_v4().to_string();
                stmt.execute(params![file_uuid, project_id, rel_path, ext, size, mtime])?;
            }
        }
        tx.commit()?;
        Ok(())
    }
}
