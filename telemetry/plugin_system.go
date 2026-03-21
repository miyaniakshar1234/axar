// ============================================================================
// AXAR Go Plugin System — Dynamic plugin lifecycle management
// From PRD.md: "Extensible plugin architecture for custom scanners"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Plugin Types
// ============================================================================

// PluginType categorizes plugin functionality
type PluginType string

const (
	PluginScanner   PluginType = "scanner"
	PluginAnalyzer  PluginType = "analyzer"
	PluginReporter  PluginType = "reporter"
	PluginHook      PluginType = "hook"
	PluginTransform PluginType = "transform"
	PluginIntegrate PluginType = "integration"
)

// PluginState tracks plugin lifecycle
type PluginState string

const (
	PluginStateRegistered PluginState = "registered"
	PluginStateLoading    PluginState = "loading"
	PluginStateActive     PluginState = "active"
	PluginStatePaused     PluginState = "paused"
	PluginStateError      PluginState = "error"
	PluginStateDisabled   PluginState = "disabled"
	PluginStateUnloaded   PluginState = "unloaded"
)

// ============================================================================
// Plugin Manifest
// ============================================================================

// PluginManifest describes a plugin's metadata
type PluginManifest struct {
	Name         string            `json:"name"`
	Version      string            `json:"version"`
	Description  string            `json:"description"`
	Author       string            `json:"author"`
	License      string            `json:"license"`
	Homepage     string            `json:"homepage"`
	Type         PluginType        `json:"type"`
	Entry        string            `json:"entry"` // Main file path
	MinVersion   string            `json:"min_version"`
	Dependencies []string          `json:"dependencies"`
	Permissions  []string          `json:"permissions"`
	Config       map[string]string `json:"config"`
	Tags         []string          `json:"tags"`
	Priority     int               `json:"priority"` // Higher = runs first
}

// Validate checks manifest completeness
func (m *PluginManifest) Validate() error {
	if m.Name == "" {
		return fmt.Errorf("plugin name is required")
	}
	if m.Version == "" {
		return fmt.Errorf("plugin version is required")
	}
	if m.Type == "" {
		return fmt.Errorf("plugin type is required")
	}
	if m.Entry == "" {
		return fmt.Errorf("plugin entry point is required")
	}
	return nil
}

// ID generates a unique identifier
func (m *PluginManifest) ID() string {
	h := sha256.Sum256([]byte(m.Name + "@" + m.Version))
	return hex.EncodeToString(h[:8])
}

// ============================================================================
// Plugin Interface
// ============================================================================

// Plugin defines the interface all plugins must implement
type Plugin interface {
	Init(config map[string]string) error
	Execute(ctx *PluginContext) (*PluginResult, error)
	Cleanup() error
	Health() PluginHealth
}

// PluginContext provides execution context to plugins
type PluginContext struct {
	ProjectPath string
	Config      map[string]string
	Data        map[string]interface{}
	Logger      PluginLogger
	Events      *EventBus
	Cancel      chan struct{}
}

// PluginResult contains execution output
type PluginResult struct {
	Success   bool                   `json:"success"`
	Message   string                 `json:"message"`
	Data      map[string]interface{} `json:"data"`
	Metrics   map[string]float64     `json:"metrics"`
	Artifacts []string               `json:"artifacts"`
	Duration  time.Duration          `json:"-"`
}

// PluginHealth reports plugin health status
type PluginHealth struct {
	Status  string  `json:"status"` // healthy, degraded, unhealthy
	Score   float64 `json:"score"`  // 0-100
	Message string  `json:"message"`
}

// PluginLogger provides structured logging
type PluginLogger struct {
	prefix string
	logs   *[]PluginLog
	mu     *sync.Mutex
}

type PluginLog struct {
	Level     string    `json:"level"`
	Message   string    `json:"message"`
	Plugin    string    `json:"plugin"`
	Timestamp time.Time `json:"timestamp"`
}

func (l *PluginLogger) Info(msg string) {
	l.log("info", msg)
}

func (l *PluginLogger) Warn(msg string) {
	l.log("warn", msg)
}

func (l *PluginLogger) Error(msg string) {
	l.log("error", msg)
}

func (l *PluginLogger) Debug(msg string) {
	l.log("debug", msg)
}

func (l *PluginLogger) log(level, msg string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	*l.logs = append(*l.logs, PluginLog{
		Level:     level,
		Message:   msg,
		Plugin:    l.prefix,
		Timestamp: time.Now(),
	})
}

// ============================================================================
// Event Bus — Inter-plugin communication
// ============================================================================

type EventBus struct {
	mu       sync.RWMutex
	handlers map[string][]EventHandler
	history  []BusEvent
}

type EventHandler func(event BusEvent)

type BusEvent struct {
	Name      string                 `json:"name"`
	Source    string                  `json:"source"`
	Data      map[string]interface{} `json:"data"`
	Timestamp time.Time              `json:"timestamp"`
}

func NewEventBus() *EventBus {
	return &EventBus{
		handlers: make(map[string][]EventHandler),
		history:  make([]BusEvent, 0),
	}
}

func (eb *EventBus) On(event string, handler EventHandler) {
	eb.mu.Lock()
	defer eb.mu.Unlock()
	eb.handlers[event] = append(eb.handlers[event], handler)
}

func (eb *EventBus) Emit(event BusEvent) {
	eb.mu.RLock()
	handlers := eb.handlers[event.Name]
	// Also call wildcard handlers
	wildcards := eb.handlers["*"]
	eb.mu.RUnlock()

	// Record history
	eb.mu.Lock()
	eb.history = append(eb.history, event)
	if len(eb.history) > 100 {
		eb.history = eb.history[len(eb.history)-100:]
	}
	eb.mu.Unlock()

	for _, h := range handlers {
		h(event)
	}
	for _, h := range wildcards {
		h(event)
	}
}

func (eb *EventBus) History() []BusEvent {
	eb.mu.RLock()
	defer eb.mu.RUnlock()
	result := make([]BusEvent, len(eb.history))
	copy(result, eb.history)
	return result
}

// ============================================================================
// Plugin Registry — Manages plugin lifecycle
// ============================================================================

// PluginEntry wraps a plugin with metadata
type PluginEntry struct {
	Manifest  PluginManifest `json:"manifest"`
	State     PluginState    `json:"state"`
	Plugin    Plugin         `json:"-"`
	LoadedAt  time.Time      `json:"loaded_at"`
	LastRun   time.Time      `json:"last_run"`
	RunCount  int            `json:"run_count"`
	Errors    int            `json:"errors"`
	TotalMs   int64          `json:"total_ms"`
	LastError string         `json:"last_error"`
}

type PluginRegistry struct {
	mu       sync.RWMutex
	plugins  map[string]*PluginEntry
	order    []string // Execution order
	eventBus *EventBus
	logs     []PluginLog
	logMu    sync.Mutex
	hooks    RegistryHooks
}

type RegistryHooks struct {
	OnLoad    func(name string)
	OnUnload  func(name string)
	OnExecute func(name string, duration time.Duration)
	OnError   func(name string, err error)
}

// NewPluginRegistry creates a new registry
func NewPluginRegistry() *PluginRegistry {
	return &PluginRegistry{
		plugins:  make(map[string]*PluginEntry),
		order:    make([]string, 0),
		eventBus: NewEventBus(),
		logs:     make([]PluginLog, 0),
	}
}

// Register adds a plugin to the registry
func (r *PluginRegistry) Register(manifest PluginManifest, plugin Plugin) error {
	if err := manifest.Validate(); err != nil {
		return fmt.Errorf("invalid manifest: %w", err)
	}

	r.mu.Lock()
	defer r.mu.Unlock()

	if _, exists := r.plugins[manifest.Name]; exists {
		return fmt.Errorf("plugin '%s' already registered", manifest.Name)
	}

	entry := &PluginEntry{
		Manifest: manifest,
		State:    PluginStateRegistered,
		Plugin:   plugin,
	}

	r.plugins[manifest.Name] = entry
	r.order = append(r.order, manifest.Name)
	r.sortByPriority()

	r.eventBus.Emit(BusEvent{
		Name:      "plugin.registered",
		Source:    manifest.Name,
		Timestamp: time.Now(),
	})

	return nil
}

// Load initializes a plugin
func (r *PluginRegistry) Load(name string) error {
	r.mu.Lock()
	entry, ok := r.plugins[name]
	if !ok {
		r.mu.Unlock()
		return fmt.Errorf("plugin '%s' not found", name)
	}
	entry.State = PluginStateLoading
	r.mu.Unlock()

	// Check dependencies
	for _, dep := range entry.Manifest.Dependencies {
		r.mu.RLock()
		depEntry, depOk := r.plugins[dep]
		r.mu.RUnlock()
		if !depOk {
			r.setError(name, fmt.Errorf("missing dependency: %s", dep))
			return fmt.Errorf("missing dependency: %s", dep)
		}
		if depEntry.State != PluginStateActive {
			r.setError(name, fmt.Errorf("dependency '%s' not active", dep))
			return fmt.Errorf("dependency '%s' not active", dep)
		}
	}

	err := entry.Plugin.Init(entry.Manifest.Config)
	if err != nil {
		r.setError(name, err)
		return fmt.Errorf("plugin init failed: %w", err)
	}

	r.mu.Lock()
	entry.State = PluginStateActive
	entry.LoadedAt = time.Now()
	r.mu.Unlock()

	if r.hooks.OnLoad != nil {
		r.hooks.OnLoad(name)
	}

	r.eventBus.Emit(BusEvent{
		Name:      "plugin.loaded",
		Source:    name,
		Timestamp: time.Now(),
	})

	return nil
}

// Unload stops a plugin
func (r *PluginRegistry) Unload(name string) error {
	r.mu.Lock()
	entry, ok := r.plugins[name]
	if !ok {
		r.mu.Unlock()
		return fmt.Errorf("plugin '%s' not found", name)
	}
	r.mu.Unlock()

	if err := entry.Plugin.Cleanup(); err != nil {
		r.setError(name, err)
	}

	r.mu.Lock()
	entry.State = PluginStateUnloaded
	r.mu.Unlock()

	if r.hooks.OnUnload != nil {
		r.hooks.OnUnload(name)
	}

	return nil
}

// Execute runs a specific plugin
func (r *PluginRegistry) Execute(name string, projectPath string) (*PluginResult, error) {
	r.mu.RLock()
	entry, ok := r.plugins[name]
	if !ok {
		r.mu.RUnlock()
		return nil, fmt.Errorf("plugin '%s' not found", name)
	}
	if entry.State != PluginStateActive {
		r.mu.RUnlock()
		return nil, fmt.Errorf("plugin '%s' is not active (state: %s)", name, entry.State)
	}
	r.mu.RUnlock()

	ctx := &PluginContext{
		ProjectPath: projectPath,
		Config:      entry.Manifest.Config,
		Data:        make(map[string]interface{}),
		Logger: PluginLogger{
			prefix: name,
			logs:   &r.logs,
			mu:     &r.logMu,
		},
		Events: r.eventBus,
		Cancel: make(chan struct{}),
	}

	start := time.Now()
	result, err := entry.Plugin.Execute(ctx)
	duration := time.Since(start)

	r.mu.Lock()
	entry.LastRun = time.Now()
	entry.RunCount++
	entry.TotalMs += duration.Milliseconds()
	if err != nil {
		entry.Errors++
		entry.LastError = err.Error()
	}
	r.mu.Unlock()

	if result != nil {
		result.Duration = duration
	}

	if r.hooks.OnExecute != nil {
		r.hooks.OnExecute(name, duration)
	}
	if err != nil && r.hooks.OnError != nil {
		r.hooks.OnError(name, err)
	}

	return result, err
}

// ExecuteAll runs all active plugins in priority order
func (r *PluginRegistry) ExecuteAll(projectPath string) map[string]*PluginResult {
	results := make(map[string]*PluginResult)
	r.mu.RLock()
	order := make([]string, len(r.order))
	copy(order, r.order)
	r.mu.RUnlock()

	for _, name := range order {
		r.mu.RLock()
		entry := r.plugins[name]
		r.mu.RUnlock()
		if entry != nil && entry.State == PluginStateActive {
			result, err := r.Execute(name, projectPath)
			if err != nil {
				results[name] = &PluginResult{
					Success: false,
					Message: err.Error(),
				}
			} else {
				results[name] = result
			}
		}
	}

	return results
}

// Pause pauses a plugin
func (r *PluginRegistry) Pause(name string) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	entry, ok := r.plugins[name]
	if !ok {
		return fmt.Errorf("plugin '%s' not found", name)
	}
	entry.State = PluginStatePaused
	return nil
}

// Resume resumes a paused plugin
func (r *PluginRegistry) Resume(name string) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	entry, ok := r.plugins[name]
	if !ok {
		return fmt.Errorf("plugin '%s' not found", name)
	}
	if entry.State != PluginStatePaused {
		return fmt.Errorf("plugin '%s' is not paused", name)
	}
	entry.State = PluginStateActive
	return nil
}

// Get returns a plugin entry
func (r *PluginRegistry) Get(name string) *PluginEntry {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.plugins[name]
}

// List returns all registered plugins
func (r *PluginRegistry) List() []*PluginEntry {
	r.mu.RLock()
	defer r.mu.RUnlock()
	result := make([]*PluginEntry, 0, len(r.plugins))
	for _, name := range r.order {
		if entry, ok := r.plugins[name]; ok {
			result = append(result, entry)
		}
	}
	return result
}

// ListByType returns plugins of a specific type
func (r *PluginRegistry) ListByType(pt PluginType) []*PluginEntry {
	r.mu.RLock()
	defer r.mu.RUnlock()
	result := make([]*PluginEntry, 0)
	for _, name := range r.order {
		if entry, ok := r.plugins[name]; ok && entry.Manifest.Type == pt {
			result = append(result, entry)
		}
	}
	return result
}

// ActiveCount returns number of active plugins
func (r *PluginRegistry) ActiveCount() int {
	r.mu.RLock()
	defer r.mu.RUnlock()
	count := 0
	for _, entry := range r.plugins {
		if entry.State == PluginStateActive {
			count++
		}
	}
	return count
}

// HealthCheck runs health checks on all active plugins
func (r *PluginRegistry) HealthCheck() map[string]PluginHealth {
	r.mu.RLock()
	defer r.mu.RUnlock()
	results := make(map[string]PluginHealth)
	for name, entry := range r.plugins {
		if entry.State == PluginStateActive {
			results[name] = entry.Plugin.Health()
		}
	}
	return results
}

// Internal helpers
func (r *PluginRegistry) setError(name string, err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if entry, ok := r.plugins[name]; ok {
		entry.State = PluginStateError
		entry.LastError = err.Error()
		entry.Errors++
	}
}

func (r *PluginRegistry) sortByPriority() {
	sort.SliceStable(r.order, func(i, j int) bool {
		pi := r.plugins[r.order[i]].Manifest.Priority
		pj := r.plugins[r.order[j]].Manifest.Priority
		return pi > pj
	})
}

// ============================================================================
// Report Formatting
// ============================================================================

// FormatPluginReport generates a text report
func FormatPluginReport(registry *PluginRegistry) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("         AXAR PLUGIN REGISTRY REPORT\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")

	plugins := registry.List()
	sb.WriteString(fmt.Sprintf("  Total Plugins: %d\n", len(plugins)))
	sb.WriteString(fmt.Sprintf("  Active:        %d\n\n", registry.ActiveCount()))

	stateEmoji := map[PluginState]string{
		PluginStateActive:     "🟢",
		PluginStatePaused:     "🟡",
		PluginStateError:      "🔴",
		PluginStateDisabled:   "⚫",
		PluginStateRegistered: "⚪",
		PluginStateLoading:    "🔵",
		PluginStateUnloaded:   "⚫",
	}

	for _, entry := range plugins {
		emoji := stateEmoji[entry.State]
		if emoji == "" {
			emoji = "⚪"
		}
		sb.WriteString(fmt.Sprintf("  %s %-20s v%-8s [%s]\n",
			emoji, entry.Manifest.Name, entry.Manifest.Version, entry.State))
		if entry.RunCount > 0 {
			avgMs := float64(entry.TotalMs) / float64(entry.RunCount)
			sb.WriteString(fmt.Sprintf("     Runs: %d | Errors: %d | Avg: %.1fms\n",
				entry.RunCount, entry.Errors, avgMs))
		}
		if entry.LastError != "" {
			sb.WriteString(fmt.Sprintf("     Last Error: %s\n", entry.LastError))
		}
	}

	sb.WriteString("\n═══════════════════════════════════════════\n")
	return sb.String()
}

// FormatPluginJSON returns registry data as JSON
func FormatPluginJSON(registry *PluginRegistry) (string, error) {
	plugins := registry.List()
	type PluginInfo struct {
		Name     string      `json:"name"`
		Version  string      `json:"version"`
		Type     PluginType  `json:"type"`
		State    PluginState `json:"state"`
		RunCount int         `json:"run_count"`
		Errors   int         `json:"errors"`
		AvgMs    float64     `json:"avg_ms"`
	}

	infos := make([]PluginInfo, len(plugins))
	for i, entry := range plugins {
		avgMs := float64(0)
		if entry.RunCount > 0 {
			avgMs = float64(entry.TotalMs) / float64(entry.RunCount)
		}
		infos[i] = PluginInfo{
			Name:     entry.Manifest.Name,
			Version:  entry.Manifest.Version,
			Type:     entry.Manifest.Type,
			State:    entry.State,
			RunCount: entry.RunCount,
			Errors:   entry.Errors,
			AvgMs:    avgMs,
		}
	}

	data, err := json.MarshalIndent(infos, "", "  ")
	if err != nil {
		return "", err
	}
	return string(data), nil
}

// ============================================================================
// Path helper
// ============================================================================

func pluginDir(base, name string) string {
	return filepath.Join(base, "plugins", name)
}
