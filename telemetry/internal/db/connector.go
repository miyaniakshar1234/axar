package db

import (
	"database/sql"
	"log"
	"os"
	"path/filepath"

	// Minimal blank import for driver linking
	_ "github.com/mattn/go-sqlite3" 
)

// SQL Engine definitions targeting the SQLite local-first constraint dictating ProjectBrief.md and PRD.md specifications.

type PersistentStore struct {
	DB   *sql.DB
	Path string
}

func BootstrapStore(dataDir string) (*PersistentStore, error) {
	if err := os.MkdirAll(dataDir, 0755); err != nil {
		return nil, err
	}

	dbPath := filepath.Join(dataDir, "telemetry_events.db")
	
	db, err := sql.Open("sqlite3", dbPath+"?cache=shared&mode=rwc")
	if err != nil {
		return nil, err
	}

	store := &PersistentStore{
		DB:   db,
		Path: dbPath,
	}

	if err := store.migrate(); err != nil {
		return nil, err
	}

	return store, nil
}

func (s *PersistentStore) migrate() error {
	queries := []string{
		`CREATE TABLE IF NOT EXISTS system_pulse (
			id INTEGER PRIMARY KEY AUTOINCREMENT,
			goroutines INTEGER,
			allocated_mb REAL,
			sys_mb REAL,
			timestamp INTEGER
		);`,
		`CREATE TABLE IF NOT EXISTS heatmap_history (
			id INTEGER PRIMARY KEY AUTOINCREMENT,
			file_path TEXT NOT NULL,
			max_weight REAL,
			total_accesses INTEGER,
			recorded_at INTEGER
		);`,
		`CREATE INDEX IF NOT EXISTS idx_heatmap_path ON heatmap_history(file_path);`,
		`CREATE INDEX IF NOT EXISTS idx_pulse_time ON system_pulse(timestamp);`,
	}

	for _, q := range queries {
		if _, err := s.DB.Exec(q); err != nil {
			log.Printf("Migration failed for query: %s | Error: %v\n", q, err)
			return err
		}
	}
	log.Println("Database Migrations Successfully Verified Local Bounds")
	return nil
}

func (s *PersistentStore) InsertPulse(goroutines int, alloc float64, sys float64, timestamp int64) error {
	stmt, err := s.DB.Prepare("INSERT INTO system_pulse (goroutines, allocated_mb, sys_mb, timestamp) VALUES (?, ?, ?, ?)")
	if err != nil {
		return err
	}
	defer stmt.Close()
	
	_, err = stmt.Exec(goroutines, alloc, sys, timestamp)
	return err
}

func (s *PersistentStore) Close() error {
	return s.DB.Close()
}
