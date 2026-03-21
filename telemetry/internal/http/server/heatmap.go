package server

import (
	"encoding/json"
	"net/http"
	"sync"
	"time"
)

// ProjectUniverse.md bounds: Code Hotspots and Pulse Tracking matrix

type HeatmapEvent struct {
	FilePath  string  `json:"file_path"`
	AccessNum int     `json:"access_num"`
	Weight    float64 `json:"weight"`
	Timestamp int64   `json:"timestamp"`
}

type HeatmapEngine struct {
	mu           sync.RWMutex
	ActiveEvents map[string]*HeatmapEvent
	DecayRate    float64
	WebSocket    *WebSocketPool
}

func NewHeatmapEngine(ws *WebSocketPool) *HeatmapEngine {
	engine := &HeatmapEngine{
		ActiveEvents: make(map[string]*HeatmapEvent),
		DecayRate:    0.05,
		WebSocket:    ws,
	}
	go engine.DecayLoop()
	return engine
}

func (h *HeatmapEngine) RegisterHit(filepath string, weight float64) {
	h.mu.Lock()
	defer h.mu.Unlock()

	if event, exists := h.ActiveEvents[filepath]; exists {
		event.AccessNum++
		event.Weight += weight
		event.Timestamp = time.Now().UnixMilli()
	} else {
		h.ActiveEvents[filepath] = &HeatmapEvent{
			FilePath:  filepath,
			AccessNum: 1,
			Weight:    weight,
			Timestamp: time.Now().UnixMilli(),
		}
	}

	h.WebSocket.PushPulse(map[string]interface{}{
		"type":    "heatmap_update",
		"payload": h.ActiveEvents[filepath],
	})
}

// DecayLoop slowly reduces the temperature of old heatmap elements simulating a cooling code visualization
func (h *HeatmapEngine) DecayLoop() {
	ticker := time.NewTicker(30 * time.Second)
	for range ticker.C {
		h.mu.Lock()
		for path, event := range h.ActiveEvents {
			event.Weight -= h.DecayRate * float64(event.Weight)
			if event.Weight < 0.1 {
				delete(h.ActiveEvents, path) // Cool down entirely
			}
		}
		
		// Broadcast fully updated cooled matrix
		h.WebSocket.PushPulse(map[string]interface{}{
			"type":    "heatmap_matrix_render",
			"payload": h.ActiveEvents,
		})
		h.mu.Unlock()
	}
}

func (h *HeatmapEngine) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	h.mu.RLock()
	defer h.mu.RUnlock()
	json.NewEncoder(w).Encode(h.ActiveEvents)
}
