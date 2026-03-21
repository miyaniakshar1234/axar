// ============================================================================
// AXAR Go Log Aggregator — Structured log collection and analysis
// From PRD.md: "Centralized log management with pattern analysis"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Log Levels
// ============================================================================

type LogLevel int

const (
	LevelTrace LogLevel = iota
	LevelDebug
	LevelInfo
	LevelWarn
	LevelError
	LevelFatal
)

func (l LogLevel) String() string {
	names := [...]string{"TRACE", "DEBUG", "INFO", "WARN", "ERROR", "FATAL"}
	if int(l) < len(names) {
		return names[l]
	}
	return "UNKNOWN"
}

func (l LogLevel) Emoji() string {
	emojis := [...]string{"🔍", "🐛", "ℹ️", "⚠️", "❌", "💀"}
	if int(l) < len(emojis) {
		return emojis[l]
	}
	return "❓"
}

func ParseLogLevel(s string) LogLevel {
	switch strings.ToUpper(s) {
	case "TRACE":
		return LevelTrace
	case "DEBUG":
		return LevelDebug
	case "INFO":
		return LevelInfo
	case "WARN", "WARNING":
		return LevelWarn
	case "ERROR", "ERR":
		return LevelError
	case "FATAL", "CRITICAL":
		return LevelFatal
	default:
		return LevelInfo
	}
}

// ============================================================================
// Log Entry
// ============================================================================

type LogEntry struct {
	Timestamp time.Time         `json:"timestamp"`
	Level     LogLevel          `json:"level"`
	LevelStr  string            `json:"level_str"`
	Message   string            `json:"message"`
	Source    string            `json:"source"`
	Component string            `json:"component"`
	TraceID   string            `json:"trace_id,omitempty"`
	SpanID    string            `json:"span_id,omitempty"`
	Fields    map[string]string `json:"fields,omitempty"`
	Tags      []string          `json:"tags,omitempty"`
	Duration  time.Duration     `json:"duration,omitempty"`
}

func NewLogEntry(level LogLevel, message string) *LogEntry {
	return &LogEntry{
		Timestamp: time.Now(),
		Level:     level,
		LevelStr:  level.String(),
		Message:   message,
		Fields:    make(map[string]string),
		Tags:      make([]string, 0),
	}
}

func (e *LogEntry) WithSource(source string) *LogEntry {
	e.Source = source
	return e
}

func (e *LogEntry) WithComponent(comp string) *LogEntry {
	e.Component = comp
	return e
}

func (e *LogEntry) WithTraceID(tid string) *LogEntry {
	e.TraceID = tid
	return e
}

func (e *LogEntry) WithField(key, value string) *LogEntry {
	e.Fields[key] = value
	return e
}

func (e *LogEntry) WithTag(tag string) *LogEntry {
	e.Tags = append(e.Tags, tag)
	return e
}

func (e *LogEntry) WithDuration(d time.Duration) *LogEntry {
	e.Duration = d
	return e
}

func (e *LogEntry) Format() string {
	ts := e.Timestamp.Format("2006-01-02 15:04:05.000")
	src := ""
	if e.Source != "" {
		src = fmt.Sprintf(" [%s]", e.Source)
	}
	return fmt.Sprintf("%s %s%s %s", ts, e.Level.Emoji(), src, e.Message)
}

func (e *LogEntry) JSON() (string, error) {
	data, err := json.Marshal(e)
	if err != nil {
		return "", err
	}
	return string(data), nil
}

// ============================================================================
// Log Pattern
// ============================================================================

type LogPattern struct {
	Name       string         `json:"name"`
	Pattern    *regexp.Regexp `json:"-"`
	PatternStr string         `json:"pattern"`
	Level      LogLevel       `json:"level"`
	Count      int            `json:"count"`
	LastSeen   time.Time      `json:"last_seen"`
	Category   string         `json:"category"`
}

func NewLogPattern(name, pattern string, level LogLevel, cat string) (*LogPattern, error) {
	re, err := regexp.Compile(pattern)
	if err != nil {
		return nil, err
	}
	return &LogPattern{
		Name: name, Pattern: re, PatternStr: pattern,
		Level: level, Category: cat,
	}, nil
}

func (p *LogPattern) Matches(entry *LogEntry) bool {
	if p.Pattern.MatchString(entry.Message) {
		p.Count++
		p.LastSeen = entry.Timestamp
		return true
	}
	return false
}

// ============================================================================
// Log Store — Thread-safe storage with querying
// ============================================================================

type LogStore struct {
	mu       sync.RWMutex
	entries  []*LogEntry
	maxSize  int
	patterns []*LogPattern
	stats    LogStats
}

type LogStats struct {
	TotalEntries int            `json:"total_entries"`
	ByLevel      map[string]int `json:"by_level"`
	BySource     map[string]int `json:"by_source"`
	ByComponent  map[string]int `json:"by_component"`
	FirstEntry   time.Time      `json:"first_entry"`
	LastEntry    time.Time      `json:"last_entry"`
	ErrorRate    float64        `json:"error_rate"`
}

func NewLogStore(maxSize int) *LogStore {
	if maxSize <= 0 {
		maxSize = 10000
	}
	return &LogStore{
		entries: make([]*LogEntry, 0),
		maxSize: maxSize,
		stats: LogStats{
			ByLevel:     make(map[string]int),
			BySource:    make(map[string]int),
			ByComponent: make(map[string]int),
		},
	}
}

func (s *LogStore) Add(entry *LogEntry) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.entries) >= s.maxSize {
		s.entries = s.entries[1:]
	}
	s.entries = append(s.entries, entry)
	s.stats.TotalEntries++
	s.stats.ByLevel[entry.Level.String()]++
	if entry.Source != "" {
		s.stats.BySource[entry.Source]++
	}
	if entry.Component != "" {
		s.stats.ByComponent[entry.Component]++
	}
	if s.stats.FirstEntry.IsZero() {
		s.stats.FirstEntry = entry.Timestamp
	}
	s.stats.LastEntry = entry.Timestamp
	errors := s.stats.ByLevel["ERROR"] + s.stats.ByLevel["FATAL"]
	if s.stats.TotalEntries > 0 {
		s.stats.ErrorRate = float64(errors) / float64(s.stats.TotalEntries) * 100
	}
	for _, p := range s.patterns {
		p.Matches(entry)
	}
}

func (s *LogStore) AddPattern(name, pattern string, level LogLevel, cat string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, err := NewLogPattern(name, pattern, level, cat)
	if err != nil {
		return err
	}
	s.patterns = append(s.patterns, p)
	return nil
}

type LogQuery struct {
	MinLevel  LogLevel
	Source    string
	Component string
	Contains  string
	Tags      []string
	Since     time.Time
	Until     time.Time
	TraceID   string
	Limit     int
	SortDesc  bool
}

func (s *LogStore) Query(opts LogQuery) []*LogEntry {
	s.mu.RLock()
	defer s.mu.RUnlock()
	var results []*LogEntry
	for _, entry := range s.entries {
		if entry.Level < opts.MinLevel {
			continue
		}
		if opts.Source != "" && entry.Source != opts.Source {
			continue
		}
		if opts.Component != "" && entry.Component != opts.Component {
			continue
		}
		if opts.Contains != "" && !strings.Contains(strings.ToLower(entry.Message), strings.ToLower(opts.Contains)) {
			continue
		}
		if opts.TraceID != "" && entry.TraceID != opts.TraceID {
			continue
		}
		if !opts.Since.IsZero() && entry.Timestamp.Before(opts.Since) {
			continue
		}
		if !opts.Until.IsZero() && entry.Timestamp.After(opts.Until) {
			continue
		}
		results = append(results, entry)
	}
	if opts.SortDesc {
		sort.Slice(results, func(i, j int) bool {
			return results[i].Timestamp.After(results[j].Timestamp)
		})
	}
	if opts.Limit > 0 && len(results) > opts.Limit {
		results = results[:opts.Limit]
	}
	return results
}

func (s *LogStore) Recent(n int) []*LogEntry {
	s.mu.RLock()
	defer s.mu.RUnlock()
	start := len(s.entries) - n
	if start < 0 {
		start = 0
	}
	result := make([]*LogEntry, len(s.entries)-start)
	copy(result, s.entries[start:])
	return result
}

func (s *LogStore) Errors() []*LogEntry {
	return s.Query(LogQuery{MinLevel: LevelError})
}

func (s *LogStore) GetStats() LogStats {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.stats
}

func (s *LogStore) Count() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.entries)
}

func (s *LogStore) Clear() {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.entries = s.entries[:0]
	s.stats = LogStats{
		ByLevel:     make(map[string]int),
		BySource:    make(map[string]int),
		ByComponent: make(map[string]int),
	}
}

// ============================================================================
// Log Aggregator — Multi-source collection
// ============================================================================

type LogHandler func(entry *LogEntry)

type AlertRule struct {
	Name     string        `json:"name"`
	Level    LogLevel      `json:"level"`
	Pattern  string        `json:"pattern"`
	Cooldown time.Duration
	LastFired time.Time
	Callback func(entry *LogEntry)
}

type LogAggregator struct {
	stores   map[string]*LogStore
	global   *LogStore
	mu       sync.RWMutex
	handlers []LogHandler
	rules    []AlertRule
}

func NewLogAggregator() *LogAggregator {
	return &LogAggregator{
		stores:   make(map[string]*LogStore),
		global:   NewLogStore(50000),
		handlers: make([]LogHandler, 0),
		rules:    make([]AlertRule, 0),
	}
}

func (a *LogAggregator) RegisterSource(name string, maxSize int) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.stores[name] = NewLogStore(maxSize)
}

func (a *LogAggregator) Ingest(entry *LogEntry) {
	a.mu.RLock()
	defer a.mu.RUnlock()
	if entry.Source != "" {
		if store, ok := a.stores[entry.Source]; ok {
			store.Add(entry)
		}
	}
	a.global.Add(entry)
	for _, handler := range a.handlers {
		handler(entry)
	}
	for i := range a.rules {
		rule := &a.rules[i]
		if entry.Level >= rule.Level {
			if rule.Pattern == "" || strings.Contains(entry.Message, rule.Pattern) {
				if time.Since(rule.LastFired) > rule.Cooldown {
					rule.LastFired = time.Now()
					if rule.Callback != nil {
						rule.Callback(entry)
					}
				}
			}
		}
	}
}

func (a *LogAggregator) AddHandler(handler LogHandler) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.handlers = append(a.handlers, handler)
}

func (a *LogAggregator) AddAlertRule(rule AlertRule) {
	a.mu.Lock()
	defer a.mu.Unlock()
	a.rules = append(a.rules, rule)
}

func (a *LogAggregator) GetSource(name string) *LogStore {
	a.mu.RLock()
	defer a.mu.RUnlock()
	return a.stores[name]
}

func (a *LogAggregator) Global() *LogStore {
	return a.global
}

func (a *LogAggregator) Sources() []string {
	a.mu.RLock()
	defer a.mu.RUnlock()
	names := make([]string, 0, len(a.stores))
	for name := range a.stores {
		names = append(names, name)
	}
	sort.Strings(names)
	return names
}

func (a *LogAggregator) TotalEntries() int {
	return a.global.Count()
}

// ============================================================================
// Report Formatting
// ============================================================================

func FormatLogReport(agg *LogAggregator) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("           AXAR LOG AGGREGATOR REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")
	stats := agg.global.GetStats()
	sb.WriteString(fmt.Sprintf("  Total Entries: %d\n", stats.TotalEntries))
	sb.WriteString(fmt.Sprintf("  Error Rate:    %.1f%%\n", stats.ErrorRate))
	sb.WriteString(fmt.Sprintf("  Sources:       %d\n\n", len(agg.Sources())))
	sb.WriteString("  ── By Level ──────────────────────────────\n")
	levels := []LogLevel{LevelTrace, LevelDebug, LevelInfo, LevelWarn, LevelError, LevelFatal}
	for _, level := range levels {
		count := stats.ByLevel[level.String()]
		if count > 0 {
			pct := float64(count) / float64(stats.TotalEntries) * 100
			bar := strings.Repeat("█", int(pct/3))
			sb.WriteString(fmt.Sprintf("  %s %-6s %4d (%4.1f%%) %s\n",
				level.Emoji(), level.String(), count, pct, bar))
		}
	}
	sb.WriteString("\n═══════════════════════════════════════════════\n")
	return sb.String()
}

func FormatLogJSON(agg *LogAggregator) (string, error) {
	data := map[string]interface{}{
		"stats":   agg.global.GetStats(),
		"sources": agg.Sources(),
		"total":   agg.TotalEntries(),
	}
	result, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return "", err
	}
	return string(result), nil
}
