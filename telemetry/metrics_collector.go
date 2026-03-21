// ============================================================================
// AXAR Go Metrics Collector — Real-time system and application metrics
// From PRD.md: "Telemetry collection, aggregation, and reporting"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"encoding/json"
	"fmt"
	"math"
	"sort"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Metric Types
// ============================================================================

// MetricKind classifies metrics
type MetricKind string

const (
	MetricCounter   MetricKind = "counter"
	MetricGauge     MetricKind = "gauge"
	MetricHistogram MetricKind = "histogram"
	MetricTimer     MetricKind = "timer"
	MetricRate      MetricKind = "rate"
)

// MetricUnit provides display units
type MetricUnit string

const (
	UnitCount       MetricUnit = "count"
	UnitBytes       MetricUnit = "bytes"
	UnitMillis      MetricUnit = "ms"
	UnitSeconds     MetricUnit = "seconds"
	UnitPercent     MetricUnit = "percent"
	UnitPerSecond   MetricUnit = "per_second"
	UnitMegabytes   MetricUnit = "MB"
	UnitNone        MetricUnit = ""
)

// ============================================================================
// Metric Value
// ============================================================================

// MetricValue represents a single measurement
type MetricValue struct {
	Value     float64    `json:"value"`
	Timestamp time.Time  `json:"timestamp"`
	Labels    map[string]string `json:"labels,omitempty"`
}

// ============================================================================
// Counter — Monotonically increasing metric
// ============================================================================

type Counter struct {
	mu     sync.Mutex
	name   string
	value  float64
	unit   MetricUnit
	labels map[string]string
	reset  time.Time
}

func NewCounter(name string) *Counter {
	return &Counter{
		name:   name,
		value:  0,
		unit:   UnitCount,
		labels: make(map[string]string),
		reset:  time.Now(),
	}
}

func (c *Counter) Inc() {
	c.mu.Lock()
	c.value++
	c.mu.Unlock()
}

func (c *Counter) Add(v float64) {
	c.mu.Lock()
	c.value += v
	c.mu.Unlock()
}

func (c *Counter) Value() float64 {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.value
}

func (c *Counter) Reset() {
	c.mu.Lock()
	c.value = 0
	c.reset = time.Now()
	c.mu.Unlock()
}

func (c *Counter) Rate() float64 {
	c.mu.Lock()
	defer c.mu.Unlock()
	elapsed := time.Since(c.reset).Seconds()
	if elapsed == 0 {
		return 0
	}
	return c.value / elapsed
}

// ============================================================================
// Gauge — Point-in-time value
// ============================================================================

type Gauge struct {
	mu     sync.Mutex
	name   string
	value  float64
	min    float64
	max    float64
	unit   MetricUnit
	labels map[string]string
	set    bool
}

func NewGauge(name string) *Gauge {
	return &Gauge{
		name:   name,
		unit:   UnitCount,
		labels: make(map[string]string),
	}
}

func (g *Gauge) Set(v float64) {
	g.mu.Lock()
	g.value = v
	if !g.set || v < g.min {
		g.min = v
	}
	if !g.set || v > g.max {
		g.max = v
	}
	g.set = true
	g.mu.Unlock()
}

func (g *Gauge) Inc() {
	g.mu.Lock()
	g.value++
	if g.value > g.max {
		g.max = g.value
	}
	g.mu.Unlock()
}

func (g *Gauge) Dec() {
	g.mu.Lock()
	g.value--
	if g.value < g.min {
		g.min = g.value
	}
	g.mu.Unlock()
}

func (g *Gauge) Value() float64 {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.value
}

func (g *Gauge) Min() float64 {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.min
}

func (g *Gauge) Max() float64 {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.max
}

// ============================================================================
// Histogram — Distribution of values
// ============================================================================

type Histogram struct {
	mu       sync.Mutex
	name     string
	values   []float64
	unit     MetricUnit
	labels   map[string]string
	maxSize  int
	count    int64
	sum      float64
}

func NewHistogram(name string) *Histogram {
	return &Histogram{
		name:    name,
		values:  make([]float64, 0, 1000),
		unit:    UnitMillis,
		labels:  make(map[string]string),
		maxSize: 10000,
	}
}

func (h *Histogram) Observe(v float64) {
	h.mu.Lock()
	h.count++
	h.sum += v
	if len(h.values) < h.maxSize {
		h.values = append(h.values, v)
	}
	h.mu.Unlock()
}

func (h *Histogram) Count() int64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.count
}

func (h *Histogram) Sum() float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.sum
}

func (h *Histogram) Mean() float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.count == 0 {
		return 0
	}
	return h.sum / float64(h.count)
}

func (h *Histogram) Percentile(p float64) float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.values) == 0 {
		return 0
	}
	sorted := make([]float64, len(h.values))
	copy(sorted, h.values)
	sort.Float64s(sorted)

	idx := int(p / 100.0 * float64(len(sorted)-1))
	if idx >= len(sorted) {
		idx = len(sorted) - 1
	}
	return sorted[idx]
}

func (h *Histogram) P50() float64 { return h.Percentile(50) }
func (h *Histogram) P90() float64 { return h.Percentile(90) }
func (h *Histogram) P95() float64 { return h.Percentile(95) }
func (h *Histogram) P99() float64 { return h.Percentile(99) }

func (h *Histogram) StdDev() float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.values) < 2 {
		return 0
	}
	mean := h.sum / float64(h.count)
	var sumSqDiff float64
	for _, v := range h.values {
		diff := v - mean
		sumSqDiff += diff * diff
	}
	return math.Sqrt(sumSqDiff / float64(len(h.values)-1))
}

func (h *Histogram) Min() float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.values) == 0 {
		return 0
	}
	min := h.values[0]
	for _, v := range h.values[1:] {
		if v < min {
			min = v
		}
	}
	return min
}

func (h *Histogram) Max() float64 {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.values) == 0 {
		return 0
	}
	max := h.values[0]
	for _, v := range h.values[1:] {
		if v > max {
			max = v
		}
	}
	return max
}

func (h *Histogram) Reset() {
	h.mu.Lock()
	h.values = h.values[:0]
	h.count = 0
	h.sum = 0
	h.mu.Unlock()
}

// ============================================================================
// Timer — Measure duration of operations
// ============================================================================

type Timer struct {
	histogram *Histogram
	start     time.Time
}

func NewTimer(name string) *Timer {
	return &Timer{
		histogram: NewHistogram(name),
	}
}

func (t *Timer) Start() *TimerContext {
	return &TimerContext{
		timer: t,
		start: time.Now(),
	}
}

func (t *Timer) Record(d time.Duration) {
	t.histogram.Observe(float64(d.Milliseconds()))
}

func (t *Timer) Stats() *Histogram {
	return t.histogram
}

type TimerContext struct {
	timer *Timer
	start time.Time
}

func (tc *TimerContext) Stop() time.Duration {
	d := time.Since(tc.start)
	tc.timer.Record(d)
	return d
}

// ============================================================================
// Rate Meter — Track rates over time windows
// ============================================================================

type RateMeter struct {
	mu      sync.Mutex
	name    string
	unit    MetricUnit
	windows []RateWindow
}

type RateWindow struct {
	Duration time.Duration
	Count    int64
	LastReset time.Time
}

func NewRateMeter(name string) *RateMeter {
	now := time.Now()
	return &RateMeter{
		name: name,
		unit: UnitPerSecond,
		windows: []RateWindow{
			{Duration: 1 * time.Minute, LastReset: now},
			{Duration: 5 * time.Minute, LastReset: now},
			{Duration: 15 * time.Minute, LastReset: now},
			{Duration: 1 * time.Hour, LastReset: now},
		},
	}
}

func (r *RateMeter) Mark() {
	r.mu.Lock()
	defer r.mu.Unlock()
	now := time.Now()
	for i := range r.windows {
		if now.Sub(r.windows[i].LastReset) > r.windows[i].Duration {
			r.windows[i].Count = 0
			r.windows[i].LastReset = now
		}
		r.windows[i].Count++
	}
}

func (r *RateMeter) Rate1m() float64 { return r.rateFor(0) }
func (r *RateMeter) Rate5m() float64 { return r.rateFor(1) }
func (r *RateMeter) Rate15m() float64 { return r.rateFor(2) }
func (r *RateMeter) Rate1h() float64 { return r.rateFor(3) }

func (r *RateMeter) rateFor(idx int) float64 {
	r.mu.Lock()
	defer r.mu.Unlock()
	if idx >= len(r.windows) {
		return 0
	}
	w := r.windows[idx]
	elapsed := time.Since(w.LastReset).Seconds()
	if elapsed == 0 {
		return float64(w.Count)
	}
	return float64(w.Count) / elapsed
}

// ============================================================================
// Metrics Registry — Central collection point
// ============================================================================

type MetricsRegistry struct {
	mu         sync.RWMutex
	counters   map[string]*Counter
	gauges     map[string]*Gauge
	histograms map[string]*Histogram
	timers     map[string]*Timer
	rates      map[string]*RateMeter
	labels     map[string]string
	created    time.Time
}

func NewMetricsRegistry() *MetricsRegistry {
	return &MetricsRegistry{
		counters:   make(map[string]*Counter),
		gauges:     make(map[string]*Gauge),
		histograms: make(map[string]*Histogram),
		timers:     make(map[string]*Timer),
		rates:      make(map[string]*RateMeter),
		labels:     make(map[string]string),
		created:    time.Now(),
	}
}

func (r *MetricsRegistry) Counter(name string) *Counter {
	r.mu.Lock()
	defer r.mu.Unlock()
	if c, ok := r.counters[name]; ok {
		return c
	}
	c := NewCounter(name)
	r.counters[name] = c
	return c
}

func (r *MetricsRegistry) Gauge(name string) *Gauge {
	r.mu.Lock()
	defer r.mu.Unlock()
	if g, ok := r.gauges[name]; ok {
		return g
	}
	g := NewGauge(name)
	r.gauges[name] = g
	return g
}

func (r *MetricsRegistry) Histogram(name string) *Histogram {
	r.mu.Lock()
	defer r.mu.Unlock()
	if h, ok := r.histograms[name]; ok {
		return h
	}
	h := NewHistogram(name)
	r.histograms[name] = h
	return h
}

func (r *MetricsRegistry) Timer(name string) *Timer {
	r.mu.Lock()
	defer r.mu.Unlock()
	if t, ok := r.timers[name]; ok {
		return t
	}
	t := NewTimer(name)
	r.timers[name] = t
	return t
}

func (r *MetricsRegistry) Rate(name string) *RateMeter {
	r.mu.Lock()
	defer r.mu.Unlock()
	if rm, ok := r.rates[name]; ok {
		return rm
	}
	rm := NewRateMeter(name)
	r.rates[name] = rm
	return rm
}

// Snapshot returns all metrics as a map
func (r *MetricsRegistry) Snapshot() map[string]interface{} {
	r.mu.RLock()
	defer r.mu.RUnlock()

	snap := make(map[string]interface{})
	snap["uptime_seconds"] = time.Since(r.created).Seconds()

	counters := make(map[string]float64)
	for name, c := range r.counters {
		counters[name] = c.Value()
	}
	snap["counters"] = counters

	gauges := make(map[string]float64)
	for name, g := range r.gauges {
		gauges[name] = g.Value()
	}
	snap["gauges"] = gauges

	histograms := make(map[string]map[string]float64)
	for name, h := range r.histograms {
		histograms[name] = map[string]float64{
			"count":  float64(h.Count()),
			"mean":   h.Mean(),
			"p50":    h.P50(),
			"p90":    h.P90(),
			"p95":    h.P95(),
			"p99":    h.P99(),
			"min":    h.Min(),
			"max":    h.Max(),
			"stddev": h.StdDev(),
		}
	}
	snap["histograms"] = histograms

	rates := make(map[string]map[string]float64)
	for name, rm := range r.rates {
		rates[name] = map[string]float64{
			"1m":  rm.Rate1m(),
			"5m":  rm.Rate5m(),
			"15m": rm.Rate15m(),
			"1h":  rm.Rate1h(),
		}
	}
	snap["rates"] = rates

	return snap
}

// Total returns total number of registered metrics
func (r *MetricsRegistry) Total() int {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return len(r.counters) + len(r.gauges) + len(r.histograms) + len(r.timers) + len(r.rates)
}

// ============================================================================
// Report Formatting
// ============================================================================

func FormatMetricsReport(reg *MetricsRegistry) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("          AXAR METRICS REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Uptime: %.0fs\n", time.Since(reg.created).Seconds()))
	sb.WriteString(fmt.Sprintf("  Total Metrics: %d\n\n", reg.Total()))

	reg.mu.RLock()
	defer reg.mu.RUnlock()

	if len(reg.counters) > 0 {
		sb.WriteString("  ── Counters ─────────────────────────────\n")
		for name, c := range reg.counters {
			sb.WriteString(fmt.Sprintf("  %-30s %12.0f (%.1f/s)\n", name, c.Value(), c.Rate()))
		}
		sb.WriteString("\n")
	}

	if len(reg.gauges) > 0 {
		sb.WriteString("  ── Gauges ───────────────────────────────\n")
		for name, g := range reg.gauges {
			sb.WriteString(fmt.Sprintf("  %-30s %12.1f [min:%.1f max:%.1f]\n",
				name, g.Value(), g.Min(), g.Max()))
		}
		sb.WriteString("\n")
	}

	if len(reg.histograms) > 0 {
		sb.WriteString("  ── Histograms ───────────────────────────\n")
		for name, h := range reg.histograms {
			sb.WriteString(fmt.Sprintf("  %s:\n", name))
			sb.WriteString(fmt.Sprintf("    count=%d mean=%.1f p50=%.1f p95=%.1f p99=%.1f\n",
				h.Count(), h.Mean(), h.P50(), h.P95(), h.P99()))
		}
		sb.WriteString("\n")
	}

	if len(reg.rates) > 0 {
		sb.WriteString("  ── Rates ────────────────────────────────\n")
		for name, rm := range reg.rates {
			sb.WriteString(fmt.Sprintf("  %-20s 1m:%.1f  5m:%.1f  15m:%.1f  1h:%.1f\n",
				name, rm.Rate1m(), rm.Rate5m(), rm.Rate15m(), rm.Rate1h()))
		}
		sb.WriteString("\n")
	}

	sb.WriteString("═══════════════════════════════════════════════\n")
	return sb.String()
}

// FormatMetricsJSON returns metrics as JSON
func FormatMetricsJSON(reg *MetricsRegistry) (string, error) {
	snap := reg.Snapshot()
	data, err := json.MarshalIndent(snap, "", "  ")
	if err != nil {
		return "", err
	}
	return string(data), nil
}
