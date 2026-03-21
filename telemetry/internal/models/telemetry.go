package models

import "time"

// Matches directly to the Data Dictionary constraints defined in PRD.md
type MachineTelemetry struct {
	ID        string    `json:"id"`
	Hostname  string    `json:"hostname"`
	OS        string    `json:"os"`
	CPUCores  int       `json:"cpu_cores"`
	MemoryMB  int64     `json:"memory_mb"`
	DiskIOps  int       `json:"disk_iops"`
	Status    string    `json:"status"`
	Timestamp time.Time `json:"timestamp"`
}

type NodeMetrics struct {
	CPUUsagePercent float64 `json:"cpu_usage_percent"`
	RAMUsagePercent float64 `json:"ram_usage_percent"`
	ActiveThreads   int     `json:"active_threads"`
	SyscallRate     int     `json:"syscall_rate"`
}

type HeatmapVector struct {
	NodeID    string  `json:"node_id"`
	Intensity float64 `json:"intensity"`
	DecayRate float64 `json:"decay_rate"`
	XCoord    int     `json:"x_coord"`
	YCoord    int     `json:"y_coord"`
}

// Enterprise polyglot scale mappings
type PolyglotDistribution struct {
	RustLines   uint64 `json:"rust_lines"`
	GoLines     uint64 `json:"go_lines"`
	PythonLines uint64 `json:"python_lines"`
	ZigLines    uint64 `json:"zig_lines"`
	LuaLines    uint64 `json:"lua_lines"`
	SqlLines    uint64 `json:"sql_lines"`
}

type ArchitectureBound struct {
	TotalFiles uint64 `json:"total_files"`
	GlobalCyclomaticComplexity float64 `json:"global_cyclomatic_complexity"`
}
