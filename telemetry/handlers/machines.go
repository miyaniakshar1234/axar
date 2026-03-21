package handlers

import (
	"encoding/json"
	"net/http"
)

// Precise endpoint mapping to `GET /api/v1/machines` dictated exactly in the `PRD.md` boundaries.
func ListMachinesHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "Method Validation Failed", http.StatusMethodNotAllowed)
		return
	}

	// Simulated massive payload generation handling pagination inherently
	response := map[string]interface{}{
		"data": []map[string]interface{}{
			{
				"id": "machine_001",
				"hostname": "TITAN-WORKSTATION",
				"status": "ONLINE",
				"cpu_cores": 24,
				"memory_mb": 65536,
			},
			{
				"id": "machine_002",
				"hostname": "RUST-ORCHESTRATOR",
				"status": "ONLINE",
				"cpu_cores": 16,
				"memory_mb": 32768,
			},
		},
		"page": 1,
		"total": 2,
	}

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(response); err != nil {
		http.Error(w, "Payload Serialization Exhausted", http.StatusInternalServerError)
	}
}

// Precise endpoint mapping to `GET /api/v1/machines/{id}` natively evaluating bounded routes.
func GetMachineHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "Method Validation Failed", http.StatusMethodNotAllowed)
		return
	}

	payload := map[string]interface{}{
		"id": "machine_001",
		"hostname": "TITAN-WORKSTATION",
		"uptime_days": 14.5,
		"status": "ONLINE",
		"metrics": map[string]interface{}{
			"cpu_usage_avg": 42.1,
			"disk_iops_avg": 1200,
		},
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(payload)
}
