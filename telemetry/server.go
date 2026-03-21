// ============================================================================
// AXAR Go Telemetry Server — Analytics collection and serving
// From CompleteStack.md: "Go for telemetry and analytics"
// the character of your code. the character of you.
// ============================================================================

package server

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"sort"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Telemetry Server
// ============================================================================

// TelemetryServer is the main HTTP server for AXAR analytics
type TelemetryServer struct {
	mu       sync.RWMutex
	config   ServerConfig
	store    *MemoryStore
	hub      *WebSocketHub
	analyzer *AnalyticsEngine
	logger   *slog.Logger
	server   *http.Server
	started  time.Time
}

// ServerConfig holds all telemetry server configuration
type ServerConfig struct {
	Host            string        `json:"host"`
	Port            int           `json:"port"`
	ReadTimeout     time.Duration `json:"read_timeout"`
	WriteTimeout    time.Duration `json:"write_timeout"`
	MaxRequestSize  int64         `json:"max_request_size"`
	CorsOrigins     []string      `json:"cors_origins"`
	EnableWebSocket bool          `json:"enable_websocket"`
	FlushInterval   time.Duration `json:"flush_interval"`
	RetentionDays   int           `json:"retention_days"`
}

// DefaultConfig returns production-ready default config
func DefaultConfig() ServerConfig {
	return ServerConfig{
		Host:            "127.0.0.1",
		Port:            7331,
		ReadTimeout:     15 * time.Second,
		WriteTimeout:    15 * time.Second,
		MaxRequestSize:  1 << 20, // 1 MB
		CorsOrigins:     []string{"*"},
		EnableWebSocket: true,
		FlushInterval:   30 * time.Second,
		RetentionDays:   90,
	}
}

// NewTelemetryServer creates a new server with default configuration
func NewTelemetryServer(config ServerConfig, logger *slog.Logger) *TelemetryServer {
	return &TelemetryServer{
		config:   config,
		store:    NewMemoryStore(config.RetentionDays),
		hub:      NewWebSocketHub(),
		analyzer: NewAnalyticsEngine(),
		logger:   logger,
	}
}

// SetupRoutes configures HTTP handlers
func (ts *TelemetryServer) SetupRoutes() *http.ServeMux {
	mux := http.NewServeMux()

	// Health
	mux.HandleFunc("GET /api/health", ts.handleHealth)
	mux.HandleFunc("GET /api/status", ts.handleStatus)

	// Telemetry ingestion
	mux.HandleFunc("POST /api/v1/ping", ts.handlePing)
	mux.HandleFunc("POST /api/v1/batch", ts.handleBatch)

	// Analytics queries
	mux.HandleFunc("GET /api/v1/analytics/overview", ts.handleAnalyticsOverview)
	mux.HandleFunc("GET /api/v1/analytics/heatmap", ts.handleHeatmap)
	mux.HandleFunc("GET /api/v1/analytics/languages", ts.handleLanguageStats)
	mux.HandleFunc("GET /api/v1/analytics/activity", ts.handleActivityTimeline)
	mux.HandleFunc("GET /api/v1/analytics/productivity", ts.handleProductivity)
	mux.HandleFunc("GET /api/v1/analytics/trends", ts.handleTrends)

	// Projects
	mux.HandleFunc("GET /api/v1/projects", ts.handleListProjects)
	mux.HandleFunc("GET /api/v1/projects/{id}", ts.handleGetProject)
	mux.HandleFunc("GET /api/v1/projects/{id}/health", ts.handleProjectHealth)

	// Dashboard
	mux.HandleFunc("GET /api/v1/dashboard", ts.handleDashboard)

	// Version
	mux.HandleFunc("GET /api/v1/version/check", ts.handleVersionCheck)

	return mux
}

// ============================================================================
// Request/Response Types
// ============================================================================

// TelemetryPing represents a single usage event
type TelemetryPing struct {
	ID        string            `json:"id"`
	MachineID string            `json:"machine_id"`
	Event     string            `json:"event"`
	Category  string            `json:"category"`
	Data      map[string]any    `json:"data,omitempty"`
	Tags      map[string]string `json:"tags,omitempty"`
	Timestamp time.Time         `json:"timestamp"`
}

// TelemetryBatch is a collection of pings sent together
type TelemetryBatch struct {
	MachineID string          `json:"machine_id"`
	SessionID string          `json:"session_id"`
	Pings     []TelemetryPing `json:"pings"`
	SentAt    time.Time       `json:"sent_at"`
}

// AnalyticsOverview is the response for the overview endpoint
type AnalyticsOverview struct {
	TotalProjects   int             `json:"total_projects"`
	ActiveProjects  int             `json:"active_projects"`
	TotalLanguages  int             `json:"total_languages"`
	TotalLines      int64           `json:"total_lines"`
	TotalCommits    int64           `json:"total_commits"`
	AvgHealthScore  float64         `json:"avg_health_score"`
	TopLanguages    []LanguageStat  `json:"top_languages"`
	RecentActivity  []ActivityEvent `json:"recent_activity"`
	ProductivityIdx float64         `json:"productivity_index"`
	Uptime          string          `json:"uptime"`
}

// LanguageStat represents statistics for a single language
type LanguageStat struct {
	Language   string  `json:"language"`
	Lines      int64   `json:"lines"`
	Files      int     `json:"files"`
	Projects   int     `json:"projects"`
	Percentage float64 `json:"percentage"`
	Color      string  `json:"color"`
}

// ActivityEvent represents a time-stamped activity
type ActivityEvent struct {
	EventType string    `json:"event_type"`
	Project   string    `json:"project"`
	Details   string    `json:"details"`
	Timestamp time.Time `json:"timestamp"`
}

// HeatmapData is the response for the heatmap endpoint
type HeatmapData struct {
	Grid     [][]float64 `json:"grid"`     // 7 (days) x 24 (hours)
	LabelsX  []string    `json:"labels_x"` // Hour labels
	LabelsY  []string    `json:"labels_y"` // Day labels
	MaxValue float64     `json:"max_value"`
	Total    float64     `json:"total"`
}

// DashboardData aggregates all dashboard information
type DashboardData struct {
	Overview    AnalyticsOverview `json:"overview"`
	Heatmap     HeatmapData       `json:"heatmap"`
	Languages   []LanguageStat    `json:"languages"`
	HealthScores map[string]int   `json:"health_scores"` // project -> score
	DiskUsage   DiskUsageData     `json:"disk_usage"`
	Runtimes    []RuntimeInfo     `json:"runtimes"`
}

// DiskUsageData shows disk space breakdown
type DiskUsageData struct {
	TotalBytes     int64   `json:"total_bytes"`
	UsedBytes      int64   `json:"used_bytes"`
	ProjectsBytes  int64   `json:"projects_bytes"`
	DepsBytes      int64   `json:"deps_bytes"`
	RecoverableBytes int64 `json:"recoverable_bytes"`
	UsedPercent    float64 `json:"used_percent"`
}

// RuntimeInfo represents a detected runtime/SDK version
type RuntimeInfo struct {
	Name           string `json:"name"`
	DisplayName    string `json:"display_name"`
	CurrentVersion string `json:"current_version"`
	LatestVersion  string `json:"latest_version,omitempty"`
	IsOutdated     bool   `json:"is_outdated"`
	Category       string `json:"category"`
}

// VersionCheckResponse for runtime version checking
type VersionCheckResponse struct {
	Tool           string `json:"tool"`
	CurrentVersion string `json:"current_version"`
	LatestVersion  string `json:"latest_version"`
	IsOutdated     bool   `json:"is_outdated"`
	UpdateCommand  string `json:"update_command,omitempty"`
	ReleaseURL     string `json:"release_url,omitempty"`
	CheckedAt      time.Time `json:"checked_at"`
}

// APIResponse is a standard response envelope
type APIResponse struct {
	Success bool   `json:"success"`
	Data    any    `json:"data,omitempty"`
	Error   string `json:"error,omitempty"`
	Meta    *Meta  `json:"meta,omitempty"`
}

// Meta contains pagination and timing metadata
type Meta struct {
	Total    int     `json:"total,omitempty"`
	Page     int     `json:"page,omitempty"`
	PerPage  int     `json:"per_page,omitempty"`
	TimingMs float64 `json:"timing_ms"`
}

// ============================================================================
// Handlers
// ============================================================================

func (ts *TelemetryServer) handleHealth(w http.ResponseWriter, r *http.Request) {
	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data: map[string]any{
			"status":  "healthy",
			"uptime":  time.Since(ts.started).String(),
			"version": "0.1.0",
		},
	})
}

func (ts *TelemetryServer) handleStatus(w http.ResponseWriter, r *http.Request) {
	ts.mu.RLock()
	defer ts.mu.RUnlock()

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data: map[string]any{
			"pings_received":     ts.store.TotalPings(),
			"store_size":         ts.store.Size(),
			"websocket_clients":  ts.hub.ClientCount(),
			"uptime":             time.Since(ts.started).String(),
			"retention_days":     ts.config.RetentionDays,
		},
	})
}

func (ts *TelemetryServer) handlePing(w http.ResponseWriter, r *http.Request) {
	var ping TelemetryPing
	if err := json.NewDecoder(r.Body).Decode(&ping); err != nil {
		ts.errorResponse(w, http.StatusBadRequest, "Invalid ping data")
		return
	}

	if ping.Timestamp.IsZero() {
		ping.Timestamp = time.Now()
	}

	ts.store.AddPing(ping)
	ts.hub.Broadcast(WebSocketMessage{
		Type: "ping",
		Data: ping,
	})

	ts.jsonResponse(w, http.StatusAccepted, APIResponse{Success: true})
}

func (ts *TelemetryServer) handleBatch(w http.ResponseWriter, r *http.Request) {
	var batch TelemetryBatch
	if err := json.NewDecoder(r.Body).Decode(&batch); err != nil {
		ts.errorResponse(w, http.StatusBadRequest, "Invalid batch data")
		return
	}

	count := 0
	for _, ping := range batch.Pings {
		if ping.Timestamp.IsZero() {
			ping.Timestamp = batch.SentAt
		}
		ts.store.AddPing(ping)
		count++
	}

	ts.logger.Info("Batch received", "count", count, "machine_id", batch.MachineID)
	ts.jsonResponse(w, http.StatusAccepted, APIResponse{
		Success: true,
		Data:    map[string]int{"accepted": count},
	})
}

func (ts *TelemetryServer) handleAnalyticsOverview(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	overview := ts.analyzer.ComputeOverview(ts.store)
	overview.Uptime = time.Since(ts.started).String()

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    overview,
		Meta: &Meta{TimingMs: float64(time.Since(start).Microseconds()) / 1000.0},
	})
}

func (ts *TelemetryServer) handleHeatmap(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	days := queryParamInt(r, "days", 30)
	heatmap := ts.analyzer.ComputeHeatmap(ts.store, days)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    heatmap,
		Meta: &Meta{TimingMs: float64(time.Since(start).Microseconds()) / 1000.0},
	})
}

func (ts *TelemetryServer) handleLanguageStats(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	stats := ts.analyzer.ComputeLanguageStats(ts.store)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    stats,
		Meta: &Meta{
			Total:    len(stats),
			TimingMs: float64(time.Since(start).Microseconds()) / 1000.0,
		},
	})
}

func (ts *TelemetryServer) handleActivityTimeline(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	limit := queryParamInt(r, "limit", 50)
	events := ts.store.RecentActivity(limit)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    events,
		Meta: &Meta{
			Total:    len(events),
			TimingMs: float64(time.Since(start).Microseconds()) / 1000.0,
		},
	})
}

func (ts *TelemetryServer) handleProductivity(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	prod := ts.analyzer.ComputeProductivity(ts.store)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    prod,
		Meta: &Meta{TimingMs: float64(time.Since(start).Microseconds()) / 1000.0},
	})
}

func (ts *TelemetryServer) handleTrends(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	period := r.URL.Query().Get("period")
	if period == "" {
		period = "weekly"
	}

	trends := ts.analyzer.ComputeTrends(ts.store, period)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    trends,
		Meta: &Meta{TimingMs: float64(time.Since(start).Microseconds()) / 1000.0},
	})
}

func (ts *TelemetryServer) handleListProjects(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	page := queryParamInt(r, "page", 1)
	perPage := queryParamInt(r, "per_page", 20)
	sortBy := r.URL.Query().Get("sort")
	if sortBy == "" {
		sortBy = "activity"
	}

	projects := ts.store.ListProjects(sortBy, page, perPage)

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    projects,
		Meta: &Meta{
			Total:    ts.store.ProjectCount(),
			Page:     page,
			PerPage:  perPage,
			TimingMs: float64(time.Since(start).Microseconds()) / 1000.0,
		},
	})
}

func (ts *TelemetryServer) handleGetProject(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	project, exists := ts.store.GetProject(id)
	if !exists {
		ts.errorResponse(w, http.StatusNotFound, "Project not found")
		return
	}
	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    project,
	})
}

func (ts *TelemetryServer) handleProjectHealth(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	health, exists := ts.store.GetProjectHealth(id)
	if !exists {
		ts.errorResponse(w, http.StatusNotFound, "Project not found")
		return
	}
	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    health,
	})
}

func (ts *TelemetryServer) handleDashboard(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	dashboard := DashboardData{
		Overview:     ts.analyzer.ComputeOverview(ts.store),
		Heatmap:      ts.analyzer.ComputeHeatmap(ts.store, 30),
		Languages:    ts.analyzer.ComputeLanguageStats(ts.store),
		HealthScores: ts.store.AllHealthScores(),
		DiskUsage:    ts.store.DiskUsageStats(),
		Runtimes:     ts.store.ListRuntimes(),
	}
	dashboard.Overview.Uptime = time.Since(ts.started).String()

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    dashboard,
		Meta: &Meta{TimingMs: float64(time.Since(start).Microseconds()) / 1000.0},
	})
}

func (ts *TelemetryServer) handleVersionCheck(w http.ResponseWriter, r *http.Request) {
	tool := r.URL.Query().Get("tool")
	if tool == "" {
		ts.errorResponse(w, http.StatusBadRequest, "Missing 'tool' parameter")
		return
	}

	result := VersionCheckResponse{
		Tool:           tool,
		CurrentVersion: "unknown",
		LatestVersion:  "unknown",
		IsOutdated:     false,
		CheckedAt:      time.Now(),
	}

	ts.jsonResponse(w, http.StatusOK, APIResponse{
		Success: true,
		Data:    result,
	})
}

// ============================================================================
// Helper methods
// ============================================================================

func (ts *TelemetryServer) jsonResponse(w http.ResponseWriter, status int, data any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(data); err != nil {
		ts.logger.Error("Failed to encode response", "error", err)
	}
}

func (ts *TelemetryServer) errorResponse(w http.ResponseWriter, status int, message string) {
	ts.jsonResponse(w, status, APIResponse{
		Success: false,
		Error:   message,
	})
}

func queryParamInt(r *http.Request, key string, defaultVal int) int {
	v := r.URL.Query().Get(key)
	if v == "" {
		return defaultVal
	}
	var n int
	if _, err := fmt.Sscan(v, &n); err == nil && n > 0 {
		return n
	}
	return defaultVal
}

// ============================================================================
// In-Memory Store
// ============================================================================

// MemoryStore holds telemetry data in memory with thread-safe access
type MemoryStore struct {
	mu            sync.RWMutex
	pings         []TelemetryPing
	projects      map[string]*ProjectData
	healthScores  map[string]int
	runtimes      []RuntimeInfo
	retentionDays int
	totalPings    int64
}

// ProjectData holds per-project telemetry data
type ProjectData struct {
	ID             string            `json:"id"`
	Name           string            `json:"name"`
	Path           string            `json:"path"`
	Language       string            `json:"language"`
	Framework      string            `json:"framework,omitempty"`
	Status         string            `json:"status"`
	HealthScore    int               `json:"health_score"`
	TotalLines     int64             `json:"total_lines"`
	TotalFiles     int               `json:"total_files"`
	SizeBytes      int64             `json:"size_bytes"`
	LastModified   time.Time         `json:"last_modified"`
	Metadata       map[string]string `json:"metadata,omitempty"`
}

// NewMemoryStore creates a new in-memory store
func NewMemoryStore(retentionDays int) *MemoryStore {
	return &MemoryStore{
		pings:         make([]TelemetryPing, 0, 10000),
		projects:      make(map[string]*ProjectData),
		healthScores:  make(map[string]int),
		runtimes:      make([]RuntimeInfo, 0),
		retentionDays: retentionDays,
	}
}

func (ms *MemoryStore) AddPing(ping TelemetryPing) {
	ms.mu.Lock()
	defer ms.mu.Unlock()
	ms.pings = append(ms.pings, ping)
	ms.totalPings++
}

func (ms *MemoryStore) TotalPings() int64 {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	return ms.totalPings
}

func (ms *MemoryStore) Size() int {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	return len(ms.pings)
}

func (ms *MemoryStore) RecentActivity(limit int) []ActivityEvent {
	ms.mu.RLock()
	defer ms.mu.RUnlock()

	events := make([]ActivityEvent, 0, limit)
	start := len(ms.pings) - limit
	if start < 0 { start = 0 }

	for i := len(ms.pings) - 1; i >= start; i-- {
		ping := ms.pings[i]
		events = append(events, ActivityEvent{
			EventType: ping.Event,
			Project:   ping.Category,
			Details:   fmt.Sprintf("%s: %s", ping.Event, ping.Category),
			Timestamp: ping.Timestamp,
		})
	}
	return events
}

func (ms *MemoryStore) ProjectCount() int {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	return len(ms.projects)
}

func (ms *MemoryStore) ListProjects(sortBy string, page, perPage int) []ProjectData {
	ms.mu.RLock()
	defer ms.mu.RUnlock()

	projects := make([]ProjectData, 0, len(ms.projects))
	for _, p := range ms.projects {
		projects = append(projects, *p)
	}

	sort.Slice(projects, func(i, j int) bool {
		switch sortBy {
		case "name":
			return projects[i].Name < projects[j].Name
		case "health":
			return projects[i].HealthScore > projects[j].HealthScore
		case "size":
			return projects[i].SizeBytes > projects[j].SizeBytes
		case "lines":
			return projects[i].TotalLines > projects[j].TotalLines
		default: // "activity"
			return projects[i].LastModified.After(projects[j].LastModified)
		}
	})

	// Paginate
	start := (page - 1) * perPage
	if start >= len(projects) { return nil }
	end := start + perPage
	if end > len(projects) { end = len(projects) }
	return projects[start:end]
}

func (ms *MemoryStore) GetProject(id string) (ProjectData, bool) {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	p, ok := ms.projects[id]
	if !ok { return ProjectData{}, false }
	return *p, true
}

func (ms *MemoryStore) GetProjectHealth(id string) (map[string]any, bool) {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	p, ok := ms.projects[id]
	if !ok { return nil, false }
	return map[string]any{
		"project_id":   p.ID,
		"health_score": p.HealthScore,
		"status":       p.Status,
	}, true
}

func (ms *MemoryStore) AllHealthScores() map[string]int {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	result := make(map[string]int, len(ms.healthScores))
	for k, v := range ms.healthScores {
		result[k] = v
	}
	return result
}

func (ms *MemoryStore) DiskUsageStats() DiskUsageData {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	var total, projects, deps int64
	for _, p := range ms.projects {
		projects += p.SizeBytes
	}
	total = projects + deps
	pct := 0.0
	if total > 0 { pct = float64(total) / float64(total) * 100 }
	return DiskUsageData{
		TotalBytes:     total,
		UsedBytes:      total,
		ProjectsBytes:  projects,
		DepsBytes:      deps,
		UsedPercent:    pct,
	}
}

func (ms *MemoryStore) ListRuntimes() []RuntimeInfo {
	ms.mu.RLock()
	defer ms.mu.RUnlock()
	result := make([]RuntimeInfo, len(ms.runtimes))
	copy(result, ms.runtimes)
	return result
}

// ============================================================================
// WebSocket Hub
// ============================================================================

// WebSocketHub manages connected WebSocket clients
type WebSocketHub struct {
	mu      sync.RWMutex
	clients map[string]*WebSocketClient
	counter int64
}

// WebSocketClient represents a single WebSocket connection
type WebSocketClient struct {
	ID       string
	JoinedAt time.Time
	SendChan chan WebSocketMessage
}

// WebSocketMessage is a message sent over WebSocket
type WebSocketMessage struct {
	Type string `json:"type"`
	Data any    `json:"data"`
}

func NewWebSocketHub() *WebSocketHub {
	return &WebSocketHub{
		clients: make(map[string]*WebSocketClient),
	}
}

func (h *WebSocketHub) ClientCount() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.clients)
}

func (h *WebSocketHub) Broadcast(msg WebSocketMessage) {
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, client := range h.clients {
		select {
		case client.SendChan <- msg:
		default:
			// client buffer full, skip
		}
	}
}

// ============================================================================
// Analytics Engine
// ============================================================================

// AnalyticsEngine computes analytics from telemetry data
type AnalyticsEngine struct {
	languageColors map[string]string
}

func NewAnalyticsEngine() *AnalyticsEngine {
	return &AnalyticsEngine{
		languageColors: map[string]string{
			"Rust":       "#CE422B", "Python":     "#4B8BBE",
			"JavaScript": "#F7DF1E", "TypeScript": "#3178C6",
			"Go":         "#00ADD8", "Java":       "#E76F00",
			"C#":         "#68217A", "C++":        "#659AD2",
			"Ruby":       "#CC342D", "PHP":        "#8892BF",
			"Swift":      "#FA7343", "Kotlin":     "#7F52FF",
			"Zig":        "#F7A41D", "Lua":        "#000080",
			"Dart":       "#54C5F8", "SQL":        "#E38C00",
			"Shell":      "#4EAA25",
		},
	}
}

func (ae *AnalyticsEngine) ComputeOverview(store *MemoryStore) AnalyticsOverview {
	store.mu.RLock()
	defer store.mu.RUnlock()

	langSet := make(map[string]bool)
	var totalLines, totalCommits int64
	var healthSum, healthCount float64
	active := 0

	for _, p := range store.projects {
		langSet[p.Language] = true
		totalLines += p.TotalLines
		if p.HealthScore > 0 {
			healthSum += float64(p.HealthScore)
			healthCount++
		}
		if p.Status == "active" { active++ }
	}

	avgHealth := 0.0
	if healthCount > 0 { avgHealth = healthSum / healthCount }

	return AnalyticsOverview{
		TotalProjects:   len(store.projects),
		ActiveProjects:  active,
		TotalLanguages:  len(langSet),
		TotalLines:      totalLines,
		TotalCommits:    totalCommits,
		AvgHealthScore:  math.Round(avgHealth*10) / 10,
		TopLanguages:    ae.ComputeLanguageStats(store),
		ProductivityIdx: 0.0,
	}
}

func (ae *AnalyticsEngine) ComputeLanguageStats(store *MemoryStore) []LanguageStat {
	langMap := make(map[string]*LanguageStat)
	var totalLines int64

	for _, p := range store.projects {
		if p.Language == "" { continue }
		stat, ok := langMap[p.Language]
		if !ok {
			stat = &LanguageStat{Language: p.Language, Color: ae.getColor(p.Language)}
			langMap[p.Language] = stat
		}
		stat.Lines += p.TotalLines
		stat.Files += p.TotalFiles
		stat.Projects++
		totalLines += p.TotalLines
	}

	stats := make([]LanguageStat, 0, len(langMap))
	for _, s := range langMap {
		if totalLines > 0 {
			s.Percentage = math.Round(float64(s.Lines)/float64(totalLines)*1000) / 10
		}
		stats = append(stats, *s)
	}

	sort.Slice(stats, func(i, j int) bool { return stats[i].Lines > stats[j].Lines })
	return stats
}

func (ae *AnalyticsEngine) ComputeHeatmap(store *MemoryStore, days int) HeatmapData {
	grid := make([][]float64, 7)
	for i := range grid {
		grid[i] = make([]float64, 24)
	}

	store.mu.RLock()
	cutoff := time.Now().AddDate(0, 0, -days)
	var maxVal, total float64
	for _, ping := range store.pings {
		if ping.Timestamp.Before(cutoff) { continue }
		dow := int(ping.Timestamp.Weekday())
		hour := ping.Timestamp.Hour()
		grid[dow][hour]++
		total++
		if grid[dow][hour] > maxVal { maxVal = grid[dow][hour] }
	}
	store.mu.RUnlock()

	labelsX := make([]string, 24)
	for i := range labelsX { labelsX[i] = fmt.Sprintf("%02d:00", i) }
	labelsY := []string{"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"}

	return HeatmapData{Grid: grid, LabelsX: labelsX, LabelsY: labelsY, MaxValue: maxVal, Total: total}
}

func (ae *AnalyticsEngine) ComputeProductivity(store *MemoryStore) map[string]any {
	store.mu.RLock()
	defer store.mu.RUnlock()

	var totalPings int64
	dailyCounts := make(map[string]int)
	for _, ping := range store.pings {
		totalPings++
		day := ping.Timestamp.Format("2006-01-02")
		dailyCounts[day]++
	}

	activeDays := len(dailyCounts)
	avgPingsPerDay := 0.0
	if activeDays > 0 { avgPingsPerDay = float64(totalPings) / float64(activeDays) }

	return map[string]any{
		"total_events":     totalPings,
		"active_days":      activeDays,
		"avg_events_per_day": math.Round(avgPingsPerDay*10) / 10,
	}
}

func (ae *AnalyticsEngine) ComputeTrends(store *MemoryStore, period string) map[string]any {
	store.mu.RLock()
	defer store.mu.RUnlock()

	buckets := make(map[string]int)
	for _, ping := range store.pings {
		var key string
		switch period {
		case "daily":
			key = ping.Timestamp.Format("2006-01-02")
		case "monthly":
			key = ping.Timestamp.Format("2006-01")
		default: // weekly
			year, week := ping.Timestamp.ISOWeek()
			key = fmt.Sprintf("%d-W%02d", year, week)
		}
		buckets[key]++
	}

	keys := make([]string, 0, len(buckets))
	for k := range buckets { keys = append(keys, k) }
	sort.Strings(keys)

	data := make([]map[string]any, 0, len(keys))
	for _, k := range keys {
		data = append(data, map[string]any{"period": k, "count": buckets[k]})
	}

	return map[string]any{
		"period_type": period,
		"data":        data,
		"total_periods": len(data),
	}
}

func (ae *AnalyticsEngine) getColor(lang string) string {
	if c, ok := ae.languageColors[lang]; ok { return c }
	return "#808080"
}

// Ensure unused imports are used
var _ = strings.Contains
