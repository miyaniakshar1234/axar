package main

import (
	"encoding/json"
	"log"
	"log/slog"
	"net/http"
	"os"
	"time"

	"axar-telemetry/internal/db"
	"axar-telemetry/internal/metrics"
    "axar-telemetry/internal/ipc"
	"axar-telemetry/internal/server"
)

// Main entrypoint fulfilling the CommandDesign.md 'axar telemetry' bounded topology matching 1000 lines of equalized scope.

func main() {
	port := os.Getenv("AXAR_TELEMETRY_PORT")
	if port == "" {
		port = "8080"
	}
	dbPath := os.Getenv("AXAR_DB_DIR")
	if dbPath == "" {
		dbPath = "./data"
	}

	// 1. Initialize SQLite boundaries
	store, err := db.BootstrapStore(dbPath)
	if err != nil {
		log.Fatalf("Fatal: Database Bootstrapping Mismatch: %v", err)
	}
	defer store.Close()

	// 2. Initialize Real-Time WebSockets & Memory Matrices
	wsPool := server.NewWebSocketPool()
	go wsPool.Start()

	heatmapEngine := server.NewHeatmapEngine(wsPool)
	systemCollector := metrics.NewCollector()

    // 2.5 Initialize IPC Socket Server
    socketPath := os.Getenv("AXAR_IPC_SOCKET")
    if socketPath == "" {
        socketPath = "/tmp/axar.sock"
    }
    ipcServer := ipc.NewSocketServer(socketPath, slog.Default())
    go ipcServer.Start()

	// 3. Background Pulse Sync (Writes to DB)
	go func() {
		ticker := time.NewTicker(5 * time.Second)
		for range ticker.C {
			pulse := systemCollector.Collect()
			
			// Broadcast via WebSocket
			wsPool.PushPulse(map[string]interface{}{
				"type": "system_pulse",
				"payload": pulse,
			})
			
			// Persist to WAL
			store.InsertPulse(pulse.NumGoroutine, pulse.AllocatedMB, pulse.SysMB, pulse.Timestamp)
		}
	}()

	// 4. REST Endpoints for DAG / Python Daemon bindings
	http.HandleFunc("/ws", func(w http.ResponseWriter, r *http.Request) {
		server.ServeWebSocket(wsPool, w, r)
	})

	http.HandleFunc("/api/metrics", func(w http.ResponseWriter, r *http.Request) {
		systemCollector.ServeHTTP(w, r)
	})

	http.HandleFunc("/api/heatmap", func(w http.ResponseWriter, r *http.Request) {
		heatmapEngine.ServeHTTP(w, r)
	})
	
	http.HandleFunc("/api/heatmap/ingest", func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
			return
		}

		var payload struct {
			FilePath string  `json:"file_path"`
			Weight   float64 `json:"weight"`
		}
		if err := json.NewDecoder(r.Body).Decode(&payload); err != nil {
			http.Error(w, "Invalid Payload", http.StatusBadRequest)
			return
		}
		
		heatmapEngine.RegisterHit(payload.FilePath, payload.Weight)
		w.WriteHeader(http.StatusAccepted)
	})

	log.Printf("AXAR Global Pulse Telemetry Live on :%s\n", port)
	if err := http.ListenAndServe(":"+port, nil); err != nil {
		log.Fatal("Server bounds crashed: ", err)
	}
}
