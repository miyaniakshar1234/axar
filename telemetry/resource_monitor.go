// ============================================================================
// AXAR Go Resource Monitor — System resource tracking and alerting
// From PRD.md: "Real-time system resource monitoring and health tracking"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"encoding/json"
	"fmt"
	"math"
	"sort"
	"strings"
	"time"
)

// ============================================================================
// Resource Types
// ============================================================================

type ResourceKind string

const (
	ResourceCPU     ResourceKind = "cpu"
	ResourceMemory  ResourceKind = "memory"
	ResourceDisk    ResourceKind = "disk"
	ResourceNetwork ResourceKind = "network"
	ResourceGPU     ResourceKind = "gpu"
	ResourceIO      ResourceKind = "io"
	ResourceThread  ResourceKind = "thread"
	ResourceHandle  ResourceKind = "handle"
)

// ============================================================================
// Resource Sample
// ============================================================================

type ResourceSample struct {
	Kind       ResourceKind      `json:"kind"`
	Value      float64           `json:"value"`
	Capacity   float64           `json:"capacity"`
	Unit       string            `json:"unit"`
	Labels     map[string]string `json:"labels,omitempty"`
	SampledAt  time.Time         `json:"sampled_at"`
}

func (s *ResourceSample) UsagePct() float64 {
	if s.Capacity == 0 {
		return 0
	}
	return (s.Value / s.Capacity) * 100
}

func (s *ResourceSample) Available() float64 {
	return s.Capacity - s.Value
}

func (s *ResourceSample) Status() string {
	pct := s.UsagePct()
	if pct >= 90 {
		return "🔴 CRITICAL"
	} else if pct >= 75 {
		return "🟠 HIGH"
	} else if pct >= 50 {
		return "🟡 MODERATE"
	}
	return "🟢 NORMAL"
}

// ============================================================================
// Resource Timeline — Track a resource over time
// ============================================================================

type ResourceTimeline struct {
	Kind     ResourceKind     `json:"kind"`
	Name     string           `json:"name"`
	Unit     string           `json:"unit"`
	Samples  []ResourceSample `json:"samples"`
	MaxSamples int            `json:"-"`
}

func NewResourceTimeline(kind ResourceKind, name, unit string) *ResourceTimeline {
	return &ResourceTimeline{
		Kind:       kind,
		Name:       name,
		Unit:       unit,
		Samples:    make([]ResourceSample, 0, 100),
		MaxSamples: 5000,
	}
}

func (t *ResourceTimeline) Record(value, capacity float64, labels map[string]string) {
	if len(t.Samples) >= t.MaxSamples {
		t.Samples = t.Samples[1:]
	}
	t.Samples = append(t.Samples, ResourceSample{
		Kind:      t.Kind,
		Value:     value,
		Capacity:  capacity,
		Unit:      t.Unit,
		Labels:    labels,
		SampledAt: time.Now(),
	})
}

func (t *ResourceTimeline) Latest() *ResourceSample {
	if len(t.Samples) == 0 {
		return nil
	}
	return &t.Samples[len(t.Samples)-1]
}

func (t *ResourceTimeline) Count() int {
	return len(t.Samples)
}

func (t *ResourceTimeline) AvgUsage() float64 {
	if len(t.Samples) == 0 {
		return 0
	}
	sum := 0.0
	for _, s := range t.Samples {
		sum += s.UsagePct()
	}
	return sum / float64(len(t.Samples))
}

func (t *ResourceTimeline) PeakUsage() float64 {
	peak := 0.0
	for _, s := range t.Samples {
		pct := s.UsagePct()
		if pct > peak {
			peak = pct
		}
	}
	return peak
}

func (t *ResourceTimeline) MinUsage() float64 {
	if len(t.Samples) == 0 {
		return 0
	}
	min := t.Samples[0].UsagePct()
	for _, s := range t.Samples[1:] {
		pct := s.UsagePct()
		if pct < min {
			min = pct
		}
	}
	return min
}

func (t *ResourceTimeline) StdDev() float64 {
	if len(t.Samples) < 2 {
		return 0
	}
	avg := t.AvgUsage()
	variance := 0.0
	for _, s := range t.Samples {
		diff := s.UsagePct() - avg
		variance += diff * diff
	}
	return math.Sqrt(variance / float64(len(t.Samples)))
}

func (t *ResourceTimeline) Trend() string {
	if len(t.Samples) < 2 {
		return "→"
	}
	n := len(t.Samples)
	recent := t.Samples[n-1].UsagePct()
	older := t.Samples[0].UsagePct()
	diff := recent - older
	if diff > 5 {
		return "↑ Rising"
	} else if diff < -5 {
		return "↓ Falling"
	}
	return "→ Stable"
}

func (t *ResourceTimeline) Since(ts time.Time) []ResourceSample {
	result := make([]ResourceSample, 0)
	for _, s := range t.Samples {
		if s.SampledAt.After(ts) || s.SampledAt.Equal(ts) {
			result = append(result, s)
		}
	}
	return result
}

// ============================================================================
// Resource Budget — Track resource allocation
// ============================================================================

type ResourceBudget struct {
	Name      string       `json:"name"`
	Kind      ResourceKind `json:"kind"`
	Allocated float64      `json:"allocated"`
	Used      float64      `json:"used"`
	Unit      string       `json:"unit"`
	Soft      float64      `json:"soft_limit"`
	Hard      float64      `json:"hard_limit"`
}

func NewResourceBudget(name string, kind ResourceKind, allocated float64, unit string) *ResourceBudget {
	return &ResourceBudget{
		Name:      name,
		Kind:      kind,
		Allocated: allocated,
		Used:      0,
		Unit:      unit,
		Soft:      allocated * 0.8,
		Hard:      allocated * 0.95,
	}
}

func (b *ResourceBudget) Consume(amount float64) bool {
	if b.Used+amount > b.Allocated {
		return false
	}
	b.Used += amount
	return true
}

func (b *ResourceBudget) Release(amount float64) {
	b.Used -= amount
	if b.Used < 0 {
		b.Used = 0
	}
}

func (b *ResourceBudget) Remaining() float64 {
	return b.Allocated - b.Used
}

func (b *ResourceBudget) UsagePct() float64 {
	if b.Allocated == 0 {
		return 0
	}
	return (b.Used / b.Allocated) * 100
}

func (b *ResourceBudget) Status() string {
	if b.Used >= b.Hard {
		return "🔴 OVER HARD LIMIT"
	} else if b.Used >= b.Soft {
		return "🟡 OVER SOFT LIMIT"
	}
	return "🟢 WITHIN BUDGET"
}

// ============================================================================
// Resource Monitor — Central monitoring hub
// ============================================================================

type ResourceMonitor struct {
	timelines map[string]*ResourceTimeline
	budgets   map[string]*ResourceBudget
	alerts    []ResourceAlert
	maxAlerts int
}

type ResourceAlert struct {
	Resource  string       `json:"resource"`
	Kind      ResourceKind `json:"kind"`
	Level     string       `json:"level"`
	Message   string       `json:"message"`
	Value     float64      `json:"value"`
	Threshold float64      `json:"threshold"`
	FiredAt   time.Time    `json:"fired_at"`
}

func NewResourceMonitor() *ResourceMonitor {
	return &ResourceMonitor{
		timelines: make(map[string]*ResourceTimeline),
		budgets:   make(map[string]*ResourceBudget),
		alerts:    make([]ResourceAlert, 0),
		maxAlerts: 50,
	}
}

func (m *ResourceMonitor) RegisterTimeline(name string, kind ResourceKind, unit string) {
	if _, exists := m.timelines[name]; !exists {
		m.timelines[name] = NewResourceTimeline(kind, name, unit)
	}
}

func (m *ResourceMonitor) RegisterBudget(budget *ResourceBudget) {
	m.budgets[budget.Name] = budget
}

func (m *ResourceMonitor) Sample(name string, value, capacity float64) {
	t, ok := m.timelines[name]
	if !ok {
		return
	}
	t.Record(value, capacity, nil)

	// Check for breach
	pct := (value / capacity) * 100
	if pct >= 90 {
		m.addAlert(ResourceAlert{
			Resource:  name,
			Kind:      t.Kind,
			Level:     "critical",
			Message:   fmt.Sprintf("%s at %.1f%% capacity", name, pct),
			Value:     pct,
			Threshold: 90,
			FiredAt:   time.Now(),
		})
	}
}

func (m *ResourceMonitor) addAlert(alert ResourceAlert) {
	if len(m.alerts) >= m.maxAlerts {
		m.alerts = m.alerts[1:]
	}
	m.alerts = append(m.alerts, alert)
}

func (m *ResourceMonitor) GetTimeline(name string) *ResourceTimeline {
	return m.timelines[name]
}

func (m *ResourceMonitor) GetBudget(name string) *ResourceBudget {
	return m.budgets[name]
}

func (m *ResourceMonitor) AllTimelines() []*ResourceTimeline {
	result := make([]*ResourceTimeline, 0, len(m.timelines))
	for _, t := range m.timelines {
		result = append(result, t)
	}
	sort.Slice(result, func(i, j int) bool {
		return result[i].Name < result[j].Name
	})
	return result
}

func (m *ResourceMonitor) RecentAlerts(n int) []ResourceAlert {
	start := len(m.alerts) - n
	if start < 0 {
		start = 0
	}
	return m.alerts[start:]
}

func (m *ResourceMonitor) OverallHealth() string {
	critical := 0
	for _, t := range m.timelines {
		latest := t.Latest()
		if latest != nil && latest.UsagePct() >= 90 {
			critical++
		}
	}
	if critical > 2 {
		return "🔴 CRITICAL"
	} else if critical > 0 {
		return "🟡 DEGRADED"
	}
	return "🟢 HEALTHY"
}

// ============================================================================
// Report
// ============================================================================

func FormatResourceReport(m *ResourceMonitor) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("         AXAR RESOURCE MONITOR REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Overall:    %s\n", m.OverallHealth()))
	sb.WriteString(fmt.Sprintf("  Timelines:  %d\n", len(m.timelines)))
	sb.WriteString(fmt.Sprintf("  Budgets:    %d\n", len(m.budgets)))
	sb.WriteString(fmt.Sprintf("  Alerts:     %d\n\n", len(m.alerts)))

	timelines := m.AllTimelines()
	if len(timelines) > 0 {
		sb.WriteString("  ── Resources ────────────────────────────\n")
		for _, t := range timelines {
			latest := t.Latest()
			if latest != nil {
				bar_len := int(latest.UsagePct() / 5)
				if bar_len > 20 {
					bar_len = 20
				}
				bar := strings.Repeat("█", bar_len) + strings.Repeat("░", 20-bar_len)
				sb.WriteString(fmt.Sprintf("  %-12s %s %5.1f%% %s\n",
					t.Name, bar, latest.UsagePct(), latest.Status()))
			} else {
				sb.WriteString(fmt.Sprintf("  %-12s [no data]\n", t.Name))
			}
		}
		sb.WriteString("\n")
	}

	for _, b := range m.budgets {
		sb.WriteString(fmt.Sprintf("  Budget %-10s %.1f/%.1f %s (%s)\n",
			b.Name, b.Used, b.Allocated, b.Unit, b.Status()))
	}

	alerts := m.RecentAlerts(5)
	if len(alerts) > 0 {
		sb.WriteString("\n  ── Recent Alerts ────────────────────────\n")
		for _, a := range alerts {
			sb.WriteString(fmt.Sprintf("  [%s] %s\n", a.Level, a.Message))
		}
	}

	sb.WriteString("\n═══════════════════════════════════════════════\n")
	return sb.String()
}

func FormatResourceJSON(m *ResourceMonitor) (string, error) {
	data := struct {
		Health     string            `json:"health"`
		Timelines  int               `json:"timelines"`
		Alerts     []ResourceAlert   `json:"alerts"`
	}{
		Health:    m.OverallHealth(),
		Timelines: len(m.timelines),
		Alerts:   m.RecentAlerts(20),
	}
	out, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return "", err
	}
	return string(out), nil
}
