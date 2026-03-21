// ============================================================================
// AXAR Go Configuration Server — Central config management with hot reload
// From CompleteStack.md: "Layered configuration with environment overrides"
// the character of your code. the character of you.
// ============================================================================

package config

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ============================================================================
// Configuration Source Types
// ============================================================================

// SourceType identifies where a config value came from
type SourceType int

const (
	SourceDefault SourceType = iota
	SourceFile
	SourceEnvironment
	SourceCLI
	SourceRuntime
)

func (s SourceType) String() string {
	names := []string{"default", "file", "environment", "cli", "runtime"}
	if int(s) < len(names) {
		return names[s]
	}
	return "unknown"
}

// Priority returns the source priority (higher = wins)
func (s SourceType) Priority() int {
	return int(s) // CLI > Environment > File > Default
}

// ============================================================================
// Configuration Value
// ============================================================================

// ConfigValue holds a typed configuration value with metadata
type ConfigValue struct {
	Key       string     `json:"key"`
	Value     any        `json:"value"`
	Type      string     `json:"type"` // string, int, float, bool, duration, list
	Source    SourceType  `json:"source"`
	SetAt     time.Time  `json:"set_at"`
	IsSecret  bool       `json:"is_secret,omitempty"`
	Validated bool       `json:"validated"`
}

// String returns the value as a string
func (cv ConfigValue) String() string {
	if cv.IsSecret {
		return "***"
	}
	return fmt.Sprintf("%v", cv.Value)
}

// AsString returns the value as string
func (cv ConfigValue) AsString() string {
	if s, ok := cv.Value.(string); ok {
		return s
	}
	return fmt.Sprintf("%v", cv.Value)
}

// AsInt returns the value as int
func (cv ConfigValue) AsInt() int {
	switch v := cv.Value.(type) {
	case int:
		return v
	case int64:
		return int(v)
	case float64:
		return int(v)
	case string:
		i, _ := strconv.Atoi(v)
		return i
	default:
		return 0
	}
}

// AsFloat returns the value as float64
func (cv ConfigValue) AsFloat() float64 {
	switch v := cv.Value.(type) {
	case float64:
		return v
	case int:
		return float64(v)
	case string:
		f, _ := strconv.ParseFloat(v, 64)
		return f
	default:
		return 0
	}
}

// AsBool returns the value as bool
func (cv ConfigValue) AsBool() bool {
	switch v := cv.Value.(type) {
	case bool:
		return v
	case string:
		return v == "true" || v == "1" || v == "yes"
	case int:
		return v != 0
	default:
		return false
	}
}

// AsDuration returns the value as time.Duration
func (cv ConfigValue) AsDuration() time.Duration {
	switch v := cv.Value.(type) {
	case time.Duration:
		return v
	case string:
		d, _ := time.ParseDuration(v)
		return d
	case int:
		return time.Duration(v) * time.Millisecond
	default:
		return 0
	}
}

// ============================================================================
// Schema Definition — Describes expected config shape
// ============================================================================

// SchemaEntry defines a single config key's expected shape
type SchemaEntry struct {
	Key          string `json:"key"`
	Type         string `json:"type"` // string, int, float, bool, duration, list
	Required     bool   `json:"required"`
	Default      any    `json:"default,omitempty"`
	Description  string `json:"description"`
	Secret       bool   `json:"secret,omitempty"`
	MinValue     any    `json:"min,omitempty"`
	MaxValue     any    `json:"max,omitempty"`
	AllowedValues []any `json:"allowed_values,omitempty"`
	EnvVar       string `json:"env_var,omitempty"` // Override with this env var
}

// Schema is the complete config schema
type Schema struct {
	entries map[string]SchemaEntry
}

// NewSchema creates a new schema
func NewSchema() *Schema {
	return &Schema{entries: make(map[string]SchemaEntry)}
}

// Add registers a schema entry
func (s *Schema) Add(entry SchemaEntry) *Schema {
	s.entries[entry.Key] = entry
	return s
}

// Validate checks a config store against the schema
func (s *Schema) Validate(store *Store) []ValidationError {
	var errors []ValidationError

	for key, entry := range s.entries {
		val, ok := store.Get(key)
		if !ok {
			if entry.Required {
				errors = append(errors, ValidationError{
					Key:     key,
					Message: "required key is missing",
				})
			}
			continue
		}

		// Type check
		if !isValidType(val.Value, entry.Type) {
			errors = append(errors, ValidationError{
				Key:     key,
				Message: fmt.Sprintf("expected type %s, got %T", entry.Type, val.Value),
			})
			continue
		}

		// Range check for numbers
		if entry.MinValue != nil {
			if toFloat(val.Value) < toFloat(entry.MinValue) {
				errors = append(errors, ValidationError{
					Key:     key,
					Message: fmt.Sprintf("value %v is below minimum %v", val.Value, entry.MinValue),
				})
			}
		}
		if entry.MaxValue != nil {
			if toFloat(val.Value) > toFloat(entry.MaxValue) {
				errors = append(errors, ValidationError{
					Key:     key,
					Message: fmt.Sprintf("value %v is above maximum %v", val.Value, entry.MaxValue),
				})
			}
		}

		// Allowed values check
		if len(entry.AllowedValues) > 0 {
			found := false
			for _, allowed := range entry.AllowedValues {
				if fmt.Sprintf("%v", val.Value) == fmt.Sprintf("%v", allowed) {
					found = true
					break
				}
			}
			if !found {
				errors = append(errors, ValidationError{
					Key:     key,
					Message: fmt.Sprintf("value %v not in allowed values", val.Value),
				})
			}
		}
	}

	return errors
}

// ValidationError represents a config validation failure
type ValidationError struct {
	Key     string `json:"key"`
	Message string `json:"message"`
}

func (ve ValidationError) Error() string {
	return fmt.Sprintf("%s: %s", ve.Key, ve.Message)
}

func isValidType(value any, expectedType string) bool {
	switch expectedType {
	case "string":
		_, ok := value.(string)
		return ok
	case "int":
		switch value.(type) {
		case int, int64, float64:
			return true
		}
		return false
	case "float":
		switch value.(type) {
		case float64, int:
			return true
		}
		return false
	case "bool":
		_, ok := value.(bool)
		return ok
	case "duration":
		switch value.(type) {
		case time.Duration, string:
			return true
		}
		return false
	default:
		return true
	}
}

func toFloat(v any) float64 {
	switch x := v.(type) {
	case int:
		return float64(x)
	case int64:
		return float64(x)
	case float64:
		return x
	default:
		return 0
	}
}

// ============================================================================
// Configuration Store — Thread-safe layered config
// ============================================================================

// Store is a thread-safe configuration store
type Store struct {
	mu        sync.RWMutex
	values    map[string]ConfigValue
	schema    *Schema
	watchers  map[string][]ChangeHandler
	history   []ChangeEvent
	maxHist   int
	version   atomic.Int64
}

// ChangeHandler is called when a config value changes
type ChangeHandler func(key string, oldValue, newValue ConfigValue)

// ChangeEvent records a config change
type ChangeEvent struct {
	Key       string     `json:"key"`
	OldValue  any        `json:"old_value,omitempty"`
	NewValue  any        `json:"new_value"`
	Source    SourceType  `json:"source"`
	ChangedAt time.Time  `json:"changed_at"`
}

// NewStore creates a new config store
func NewStore(schema *Schema) *Store {
	s := &Store{
		values:   make(map[string]ConfigValue),
		schema:   schema,
		watchers: make(map[string][]ChangeHandler),
		history:  make([]ChangeEvent, 0),
		maxHist:  1000,
	}

	// Load schema defaults
	if schema != nil {
		for key, entry := range schema.entries {
			if entry.Default != nil {
				s.values[key] = ConfigValue{
					Key:       key,
					Value:     entry.Default,
					Type:      entry.Type,
					Source:    SourceDefault,
					SetAt:     time.Now(),
					IsSecret:  entry.Secret,
					Validated: true,
				}
			}
		}
	}

	return s
}

// Set stores a config value
func (s *Store) Set(key string, value any, source SourceType) {
	s.mu.Lock()
	defer s.mu.Unlock()

	old, exists := s.values[key]

	// Check priority — higher source wins
	if exists && source.Priority() < old.Source.Priority() {
		return // Lower priority source cannot override
	}

	valType := "string"
	switch value.(type) {
	case int, int64:
		valType = "int"
	case float64:
		valType = "float"
	case bool:
		valType = "bool"
	case time.Duration:
		valType = "duration"
	}

	isSecret := false
	if s.schema != nil {
		if entry, ok := s.schema.entries[key]; ok {
			isSecret = entry.Secret
			valType = entry.Type
		}
	}

	newVal := ConfigValue{
		Key:       key,
		Value:     value,
		Type:      valType,
		Source:    source,
		SetAt:     time.Now(),
		IsSecret:  isSecret,
		Validated: true,
	}

	s.values[key] = newVal
	s.version.Add(1)

	// Record change
	event := ChangeEvent{
		Key:       key,
		NewValue:  value,
		Source:    source,
		ChangedAt: time.Now(),
	}
	if exists {
		event.OldValue = old.Value
	}
	s.history = append(s.history, event)
	if len(s.history) > s.maxHist {
		s.history = s.history[len(s.history)-s.maxHist:]
	}

	// Notify watchers
	if handlers, ok := s.watchers[key]; ok {
		for _, handler := range handlers {
			go handler(key, old, newVal)
		}
	}
	// Wildcard watchers
	if handlers, ok := s.watchers["*"]; ok {
		for _, handler := range handlers {
			go handler(key, old, newVal)
		}
	}
}

// Get retrieves a config value
func (s *Store) Get(key string) (ConfigValue, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	v, ok := s.values[key]
	return v, ok
}

// GetString retrieves a string value with default
func (s *Store) GetString(key, defaultVal string) string {
	if v, ok := s.Get(key); ok {
		return v.AsString()
	}
	return defaultVal
}

// GetInt retrieves an int value with default
func (s *Store) GetInt(key string, defaultVal int) int {
	if v, ok := s.Get(key); ok {
		return v.AsInt()
	}
	return defaultVal
}

// GetFloat retrieves a float value with default
func (s *Store) GetFloat(key string, defaultVal float64) float64 {
	if v, ok := s.Get(key); ok {
		return v.AsFloat()
	}
	return defaultVal
}

// GetBool retrieves a bool value with default
func (s *Store) GetBool(key string, defaultVal bool) bool {
	if v, ok := s.Get(key); ok {
		return v.AsBool()
	}
	return defaultVal
}

// GetDuration retrieves a duration value with default
func (s *Store) GetDuration(key string, defaultVal time.Duration) time.Duration {
	if v, ok := s.Get(key); ok {
		return v.AsDuration()
	}
	return defaultVal
}

// Keys returns all config keys
func (s *Store) Keys() []string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	keys := make([]string, 0, len(s.values))
	for k := range s.values {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return keys
}

// Watch registers a handler for config changes
func (s *Store) Watch(key string, handler ChangeHandler) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.watchers[key] = append(s.watchers[key], handler)
}

// History returns recent config changes
func (s *Store) History(limit int) []ChangeEvent {
	s.mu.RLock()
	defer s.mu.RUnlock()
	if limit > len(s.history) {
		limit = len(s.history)
	}
	return append([]ChangeEvent{}, s.history[len(s.history)-limit:]...)
}

// Version returns the current config version
func (s *Store) Version() int64 {
	return s.version.Load()
}

// Size returns the number of config entries
func (s *Store) Size() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.values)
}

// ============================================================================
// Environment Loader
// ============================================================================

// LoadFromEnv loads config values from environment variables
func LoadFromEnv(store *Store, schema *Schema, prefix string) int {
	loaded := 0
	for key, entry := range schema.entries {
		envVar := entry.EnvVar
		if envVar == "" {
			// Generate env var from key: "scan.max_depth" -> "AXAR_SCAN_MAX_DEPTH"
			envVar = prefix + strings.ToUpper(strings.ReplaceAll(key, ".", "_"))
		}

		val, ok := os.LookupEnv(envVar)
		if !ok {
			continue
		}

		var parsed any
		switch entry.Type {
		case "int":
			parsed, _ = strconv.Atoi(val)
		case "float":
			parsed, _ = strconv.ParseFloat(val, 64)
		case "bool":
			parsed = val == "true" || val == "1" || val == "yes"
		case "duration":
			parsed, _ = time.ParseDuration(val)
		default:
			parsed = val
		}

		store.Set(key, parsed, SourceEnvironment)
		loaded++
	}
	return loaded
}

// ============================================================================
// JSON Loader
// ============================================================================

// LoadFromJSON loads config from a JSON file
func LoadFromJSON(store *Store, path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}

	var raw map[string]any
	if err := json.Unmarshal(data, &raw); err != nil {
		return err
	}

	flattenJSON(store, "", raw)
	return nil
}

func flattenJSON(store *Store, prefix string, data map[string]any) {
	for key, value := range data {
		fullKey := key
		if prefix != "" {
			fullKey = prefix + "." + key
		}

		switch v := value.(type) {
		case map[string]any:
			flattenJSON(store, fullKey, v)
		default:
			store.Set(fullKey, value, SourceFile)
		}
	}
}

// SaveToJSON saves current config to a JSON file
func SaveToJSON(store *Store, path string) error {
	data := make(map[string]any)
	for _, key := range store.Keys() {
		if val, ok := store.Get(key); ok && !val.IsSecret {
			data[key] = val.Value
		}
	}

	bytes, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return err
	}

	return os.WriteFile(path, bytes, 0644)
}

// ============================================================================
// AXAR Default Schema
// ============================================================================

// AxarSchema returns production AXAR config schema
func AxarSchema() *Schema {
	schema := NewSchema()

	schema.Add(SchemaEntry{Key: "app.name", Type: "string", Default: "AXAR", Description: "Application name"})
	schema.Add(SchemaEntry{Key: "app.version", Type: "string", Default: "1.0.0", Description: "App version"})
	schema.Add(SchemaEntry{Key: "app.debug", Type: "bool", Default: false, Description: "Debug mode", EnvVar: "AXAR_DEBUG"})
	schema.Add(SchemaEntry{Key: "app.log_level", Type: "string", Default: "info", AllowedValues: []any{"debug", "info", "warn", "error"}})

	schema.Add(SchemaEntry{Key: "scan.max_depth", Type: "int", Default: 5, MinValue: 1, MaxValue: 20})
	schema.Add(SchemaEntry{Key: "scan.workers", Type: "int", Default: 4, MinValue: 1, MaxValue: 32})
	schema.Add(SchemaEntry{Key: "scan.interval", Type: "duration", Default: "30m"})
	schema.Add(SchemaEntry{Key: "scan.include_hidden", Type: "bool", Default: false})

	schema.Add(SchemaEntry{Key: "backup.enabled", Type: "bool", Default: true})
	schema.Add(SchemaEntry{Key: "backup.destination", Type: "string", Required: true})
	schema.Add(SchemaEntry{Key: "backup.max_size_mb", Type: "int", Default: 100, MinValue: 1})
	schema.Add(SchemaEntry{Key: "backup.retain_count", Type: "int", Default: 5, MinValue: 1})
	schema.Add(SchemaEntry{Key: "backup.incremental", Type: "bool", Default: true})

	schema.Add(SchemaEntry{Key: "telemetry.enabled", Type: "bool", Default: true})
	schema.Add(SchemaEntry{Key: "telemetry.port", Type: "int", Default: 9090, MinValue: 1024, MaxValue: 65535, EnvVar: "AXAR_TELEMETRY_PORT"})
	schema.Add(SchemaEntry{Key: "telemetry.interval", Type: "duration", Default: "5s"})

	schema.Add(SchemaEntry{Key: "db.path", Type: "string", Default: "axar.db"})
	schema.Add(SchemaEntry{Key: "db.wal_mode", Type: "bool", Default: true})
	schema.Add(SchemaEntry{Key: "db.busy_timeout_ms", Type: "int", Default: 5000, MinValue: 100})

	schema.Add(SchemaEntry{Key: "ml.enabled", Type: "bool", Default: false})
	schema.Add(SchemaEntry{Key: "ml.model", Type: "string", Default: "default", EnvVar: "AXAR_ML_MODEL"})

	schema.Add(SchemaEntry{Key: "ui.theme", Type: "string", Default: "dark", AllowedValues: []any{"dark", "light", "auto"}})
	schema.Add(SchemaEntry{Key: "ui.animations", Type: "bool", Default: true})
	schema.Add(SchemaEntry{Key: "ui.refresh_rate_ms", Type: "int", Default: 100, MinValue: 16, MaxValue: 1000})

	schema.Add(SchemaEntry{Key: "ipc.mode", Type: "string", Default: "msgpack", AllowedValues: []any{"msgpack", "json", "protobuf"}, EnvVar: "AXAR_IPC_MODE"})
	schema.Add(SchemaEntry{Key: "ipc.buffer_size", Type: "int", Default: 65536, MinValue: 1024})

	return schema
}

// ============================================================================
// Config Report
// ============================================================================

// FormatReport generates a human-readable config report
func FormatReport(store *Store) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("         AXAR Configuration Report\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")

	keys := store.Keys()
	currentSection := ""

	for _, key := range keys {
		section := strings.Split(key, ".")[0]
		if section != currentSection {
			if currentSection != "" {
				sb.WriteString("\n")
			}
			sb.WriteString(fmt.Sprintf("  [%s]\n", strings.ToUpper(section)))
			currentSection = section
		}

		val, _ := store.Get(key)
		displayVal := val.String()
		source := val.Source.String()
		sb.WriteString(fmt.Sprintf("    %-28s = %-20s (%s)\n", key, displayVal, source))
	}

	sb.WriteString(fmt.Sprintf("\nTotal: %d keys, Version: %d\n", store.Size(), store.Version()))
	sb.WriteString("═══════════════════════════════════════════\n")
	return sb.String()
}

// DiffStores compares two config stores
func DiffStores(a, b *Store) []ConfigDiff {
	var diffs []ConfigDiff

	aKeys := make(map[string]bool)
	for _, k := range a.Keys() {
		aKeys[k] = true
		va, _ := a.Get(k)
		vb, ok := b.Get(k)
		if !ok {
			diffs = append(diffs, ConfigDiff{Key: k, Type: "removed", OldValue: va.Value})
		} else if fmt.Sprintf("%v", va.Value) != fmt.Sprintf("%v", vb.Value) {
			diffs = append(diffs, ConfigDiff{Key: k, Type: "changed", OldValue: va.Value, NewValue: vb.Value})
		}
	}

	for _, k := range b.Keys() {
		if !aKeys[k] {
			vb, _ := b.Get(k)
			diffs = append(diffs, ConfigDiff{Key: k, Type: "added", NewValue: vb.Value})
		}
	}

	return diffs
}

// ConfigDiff represents a difference between two configs
type ConfigDiff struct {
	Key      string `json:"key"`
	Type     string `json:"type"` // added, removed, changed
	OldValue any    `json:"old_value,omitempty"`
	NewValue any    `json:"new_value,omitempty"`
}

// ============================================================================
// File Watcher (stub for hot reload)
// ============================================================================

// FileWatcher watches config files for changes
type FileWatcher struct {
	path     string
	store    *Store
	interval time.Duration
	stopCh   chan struct{}
	lastMod  time.Time
}

// NewFileWatcher creates a new file watcher
func NewFileWatcher(path string, store *Store, interval time.Duration) *FileWatcher {
	return &FileWatcher{
		path:     path,
		store:    store,
		interval: interval,
		stopCh:   make(chan struct{}),
	}
}

// Start begins watching for changes
func (fw *FileWatcher) Start() {
	go func() {
		ticker := time.NewTicker(fw.interval)
		defer ticker.Stop()

		for {
			select {
			case <-fw.stopCh:
				return
			case <-ticker.C:
				info, err := os.Stat(fw.path)
				if err != nil {
					continue
				}
				if info.ModTime().After(fw.lastMod) {
					fw.lastMod = info.ModTime()
					_ = LoadFromJSON(fw.store, fw.path)
				}
			}
		}
	}()
}

// Stop stops the file watcher
func (fw *FileWatcher) Stop() {
	close(fw.stopCh)
}

// Ensure math import is used
var _ = math.Max
var _ = filepath.Join
