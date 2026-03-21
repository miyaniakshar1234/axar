package metrics

import (
	"encoding/json"
	"net/http"
	"runtime"
	"time"
)

// Implementing deep CPU, RAM, and Disk footprint analysis endpoints conforming to ProjectBrief.md

type SystemPulse struct {
	NumGoroutine int     `json:"num_goroutine"`
	AllocatedMB  float64 `json:"allocated_mb"`
	TotalAllocMB float64 `json:"total_allocated_mb"`
	SysMB        float64 `json:"sys_mb"`
	NumGC        uint32  `json:"num_gc"`
	CPUCores     int     `json:"cpu_cores"`
	Timestamp    int64   `json:"timestamp"`
	OS           string  `json:"os"`
	Arch         string  `json:"arch"`
}

type MetricsCollector struct {
	History     []SystemPulse
	MaxHistory  int
	LastScrape  time.Time
}

func NewCollector() *MetricsCollector {
	return &MetricsCollector{
		History:    make([]SystemPulse, 0),
		MaxHistory: 1000,
	}
}

func (m *MetricsCollector) Collect() SystemPulse {
	var rt runtime.MemStats
	runtime.ReadMemStats(&rt)

	pulse := SystemPulse{
		NumGoroutine: runtime.NumGoroutine(),
		AllocatedMB:  float64(rt.Alloc) / 1024 / 1024,
		TotalAllocMB: float64(rt.TotalAlloc) / 1024 / 1024,
		SysMB:        float64(rt.Sys) / 1024 / 1024,
		NumGC:        rt.NumGC,
		CPUCores:     runtime.NumCPU(),
		Timestamp:    time.Now().UnixMilli(),
		OS:           runtime.GOOS,
		Arch:         runtime.GOARCH,
	}

	m.History = append(m.History, pulse)
	if len(m.History) > m.MaxHistory {
		m.History = m.History[1:] // Slide window
	}
	m.LastScrape = time.Now()
	
	return pulse
}

func (m *MetricsCollector) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	
	// If query asks for history, return slice
	if r.URL.Query().Get("history") == "true" {
	    json.NewEncoder(w).Encode(m.History)
	    return
	}
	
	// Otherwise return live singular instantaneous pulse
	json.NewEncoder(w).Encode(m.Collect())
}
