// ============================================================================
// AXAR Go Config Watcher — File-based configuration with hot reload
// From PRD.md: "Dynamic configuration management with change detection"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"fmt"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Config Value Types
// ============================================================================

type CfgValueType int

const (
	CfgString  CfgValueType = iota
	CfgInt
	CfgFloat
	CfgBool
	CfgList
	CfgMap
)

func (t CfgValueType) String() string {
	names := [...]string{"string", "int", "float", "bool", "list", "map"}
	if int(t) < len(names) { return names[t] }
	return "unknown"
}

// ============================================================================
// Config Entry
// ============================================================================

type CfgEntry struct {
	Key       string
	Value     interface{}
	VType     CfgValueType
	Source    string
	Secret    bool
	Default   interface{}
	Required  bool
	Desc      string
	UpdatedAt time.Time
	Version   int
}

func NewCfgEntry(key string, value interface{}, vtype CfgValueType) *CfgEntry {
	return &CfgEntry{
		Key:       key,
		Value:     value,
		VType:     vtype,
		Source:    "default",
		UpdatedAt: time.Now(),
		Version:   1,
	}
}

func (e *CfgEntry) DisplayValue() string {
	if e.Secret { return "***REDACTED***" }
	return fmt.Sprintf("%v", e.Value)
}

func (e *CfgEntry) StringVal() string {
	if s, ok := e.Value.(string); ok { return s }
	return fmt.Sprintf("%v", e.Value)
}

func (e *CfgEntry) IntVal() int {
	if i, ok := e.Value.(int); ok { return i }
	return 0
}

func (e *CfgEntry) FloatVal() float64 {
	if f, ok := e.Value.(float64); ok { return f }
	return 0
}

func (e *CfgEntry) BoolVal() bool {
	if b, ok := e.Value.(bool); ok { return b }
	return false
}

// ============================================================================
// Config Namespace
// ============================================================================

type CfgNamespace struct {
	Name     string
	Entries  map[string]*CfgEntry
	Priority int
	Source   string
	mu       sync.RWMutex
}

func NewCfgNamespace(name, source string, priority int) *CfgNamespace {
	return &CfgNamespace{
		Name:     name,
		Entries:  make(map[string]*CfgEntry),
		Priority: priority,
		Source:   source,
	}
}

func (ns *CfgNamespace) Set(key string, value interface{}, vtype CfgValueType) {
	ns.mu.Lock()
	defer ns.mu.Unlock()
	if existing, ok := ns.Entries[key]; ok {
		existing.Value = value
		existing.Version++
		existing.UpdatedAt = time.Now()
	} else {
		ns.Entries[key] = NewCfgEntry(key, value, vtype)
		ns.Entries[key].Source = ns.Source
	}
}

func (ns *CfgNamespace) Get(key string) *CfgEntry {
	ns.mu.RLock()
	defer ns.mu.RUnlock()
	return ns.Entries[key]
}

func (ns *CfgNamespace) Keys() []string {
	ns.mu.RLock()
	defer ns.mu.RUnlock()
	keys := make([]string, 0, len(ns.Entries))
	for k := range ns.Entries { keys = append(keys, k) }
	return keys
}

func (ns *CfgNamespace) Count() int {
	ns.mu.RLock()
	defer ns.mu.RUnlock()
	return len(ns.Entries)
}

// ============================================================================
// Change Event
// ============================================================================

type CfgChangeEvent struct {
	Key       string
	OldValue  interface{}
	NewValue  interface{}
	Source    string
	Timestamp time.Time
}

type CfgChangeHandler func(CfgChangeEvent)

// ============================================================================
// Config Watcher
// ============================================================================

type ConfigWatcher struct {
	mu         sync.RWMutex
	namespaces []*CfgNamespace
	watchers   map[string][]CfgChangeHandler
	globalWatch []CfgChangeHandler
	changes    []CfgChangeEvent
	totalGets  int64
	totalSets  int64
	created    time.Time
}

func NewConfigWatcher() *ConfigWatcher {
	cw := &ConfigWatcher{
		namespaces:  make([]*CfgNamespace, 0),
		watchers:    make(map[string][]CfgChangeHandler),
		globalWatch: make([]CfgChangeHandler, 0),
		changes:     make([]CfgChangeEvent, 0),
		created:     time.Now(),
	}
	// Add default namespace
	cw.AddNamespace("defaults", "default", 0)
	return cw
}

func (cw *ConfigWatcher) AddNamespace(name, source string, priority int) *CfgNamespace {
	cw.mu.Lock()
	defer cw.mu.Unlock()
	ns := NewCfgNamespace(name, source, priority)
	cw.namespaces = append(cw.namespaces, ns)
	// Sort by priority descending
	for i := len(cw.namespaces) - 1; i > 0; i-- {
		if cw.namespaces[i].Priority > cw.namespaces[i-1].Priority {
			cw.namespaces[i], cw.namespaces[i-1] = cw.namespaces[i-1], cw.namespaces[i]
		}
	}
	return ns
}

func (cw *ConfigWatcher) Set(key string, value interface{}, vtype CfgValueType) {
	cw.mu.Lock()
	cw.totalSets++
	cw.mu.Unlock()

	// Set in first (default) namespace
	if len(cw.namespaces) > 0 {
		ns := cw.namespaces[len(cw.namespaces)-1]
		old := ns.Get(key)
		var oldVal interface{}
		if old != nil { oldVal = old.Value }
		ns.Set(key, value, vtype)

		event := CfgChangeEvent{
			Key:       key,
			OldValue:  oldVal,
			NewValue:  value,
			Source:    ns.Source,
			Timestamp: time.Now(),
		}
		cw.mu.Lock()
		cw.changes = append(cw.changes, event)
		cw.mu.Unlock()
		cw.notifyWatchers(event)
	}
}

func (cw *ConfigWatcher) Get(key string) interface{} {
	cw.mu.RLock()
	cw.mu.RUnlock()
	cw.mu.Lock()
	cw.totalGets++
	cw.mu.Unlock()

	cw.mu.RLock()
	defer cw.mu.RUnlock()
	for _, ns := range cw.namespaces {
		if entry := ns.Get(key); entry != nil {
			return entry.Value
		}
	}
	return nil
}

func (cw *ConfigWatcher) GetString(key, defaultVal string) string {
	val := cw.Get(key)
	if s, ok := val.(string); ok { return s }
	return defaultVal
}

func (cw *ConfigWatcher) GetInt(key string, defaultVal int) int {
	val := cw.Get(key)
	if i, ok := val.(int); ok { return i }
	return defaultVal
}

func (cw *ConfigWatcher) GetBool(key string, defaultVal bool) bool {
	val := cw.Get(key)
	if b, ok := val.(bool); ok { return b }
	return defaultVal
}

func (cw *ConfigWatcher) GetFloat(key string, defaultVal float64) float64 {
	val := cw.Get(key)
	if f, ok := val.(float64); ok { return f }
	return defaultVal
}

func (cw *ConfigWatcher) Has(key string) bool {
	return cw.Get(key) != nil
}

func (cw *ConfigWatcher) Watch(key string, handler CfgChangeHandler) {
	cw.mu.Lock()
	defer cw.mu.Unlock()
	cw.watchers[key] = append(cw.watchers[key], handler)
}

func (cw *ConfigWatcher) WatchAll(handler CfgChangeHandler) {
	cw.mu.Lock()
	defer cw.mu.Unlock()
	cw.globalWatch = append(cw.globalWatch, handler)
}

func (cw *ConfigWatcher) notifyWatchers(event CfgChangeEvent) {
	cw.mu.RLock()
	handlers := cw.watchers[event.Key]
	global := cw.globalWatch
	cw.mu.RUnlock()

	for _, h := range handlers { h(event) }
	for _, h := range global { h(event) }
}

func (cw *ConfigWatcher) AllKeys() []string {
	cw.mu.RLock()
	defer cw.mu.RUnlock()
	seen := make(map[string]bool)
	for _, ns := range cw.namespaces {
		for _, k := range ns.Keys() { seen[k] = true }
	}
	keys := make([]string, 0, len(seen))
	for k := range seen { keys = append(keys, k) }
	return keys
}

func (cw *ConfigWatcher) LoadMap(data map[string]interface{}, nsName string, priority int) {
	ns := cw.AddNamespace(nsName, "map", priority)
	for k, v := range data {
		ns.Set(k, v, CfgString)
	}
}

func (cw *ConfigWatcher) ChangeHistory() []CfgChangeEvent {
	cw.mu.RLock()
	defer cw.mu.RUnlock()
	return cw.changes
}

type CfgWatcherStats struct {
	Namespaces  int
	TotalKeys   int
	TotalGets   int64
	TotalSets   int64
	Changes     int
	Watchers    int
	Uptime      time.Duration
}

func (cw *ConfigWatcher) Stats() CfgWatcherStats {
	cw.mu.RLock()
	defer cw.mu.RUnlock()
	watchCount := len(cw.globalWatch)
	for _, handlers := range cw.watchers {
		watchCount += len(handlers)
	}
	return CfgWatcherStats{
		Namespaces: len(cw.namespaces),
		TotalKeys:  len(cw.AllKeys()),
		TotalGets:  cw.totalGets,
		TotalSets:  cw.totalSets,
		Changes:    len(cw.changes),
		Watchers:   watchCount,
		Uptime:     time.Since(cw.created),
	}
}

func FormatConfigWatcherReport(cw *ConfigWatcher) string {
	st := cw.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR CONFIG WATCHER REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Namespaces: %d\n", st.Namespaces))
	sb.WriteString(fmt.Sprintf("  Keys:       %d\n", st.TotalKeys))
	sb.WriteString(fmt.Sprintf("  Gets:       %d\n", st.TotalGets))
	sb.WriteString(fmt.Sprintf("  Sets:       %d\n", st.TotalSets))
	sb.WriteString(fmt.Sprintf("  Changes:    %d\n", st.Changes))
	sb.WriteString(fmt.Sprintf("  Watchers:   %d\n\n", st.Watchers))

	cw.mu.RLock()
	for _, ns := range cw.namespaces {
		sb.WriteString(fmt.Sprintf("  📦 %-15s [prio=%d] %d keys\n",
			ns.Name, ns.Priority, ns.Count()))
	}
	cw.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
