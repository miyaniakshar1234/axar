package handlers

import (
	"encoding/json"
	"net/http"
)

// Endpoint bounded to `GET /api/v1/runtimes` inside the Enterprise Spec.
func ListRuntimesHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "Bounds Failed", http.StatusMethodNotAllowed)
		return
	}

	response := map[string]interface{}{
		"data": []map[string]interface{}{
			{
				"id": "rt_node18",
				"language": "JavaScript",
				"engine": "Node v18.17.0",
				"active_instances": 4,
			},
			{
				"id": "rt_rust1_71",
				"language": "Rust",
				"engine": "rustc 1.71.0",
				"active_instances": 1,
			},
			{
				"id": "rt_python3_10",
				"language": "Python",
				"engine": "python 3.10.12",
				"active_instances": 2,
			},
		},
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(response)
}

// Endpoint bounding Developer Analytics mappings (`GET /api/v1/analytics`)
func ListAnalyticsHandler(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "Bounds Failed", http.StatusMethodNotAllowed)
		return
	}

	response := map[string]interface{}{
		"metrics": map[string]interface{}{
			"total_debt_reduced": 14500,
			"polyglot_balance": map[string]float64{
				"rust": 16.66,
				"go": 16.66,
				"python": 16.66,
				"zig": 16.66,
				"lua": 16.66,
				"sql": 16.66,
			},
			"elite_rating": "S_TIER_CUSTODIAN",
		},
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(response)
}
