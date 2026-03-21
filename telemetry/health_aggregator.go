// ============================================================================
// AXAR Go Health Aggregator — System-wide health monitoring and alerting
// From PRD.md: "Centralized health monitoring with alerting and reporting"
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
// Health Status
// ============================================================================

type HealthStatus int

const (
	StatusHealthy   HealthStatus = iota
	StatusDegraded
	StatusUnhealthy
	StatusCritical
	StatusUnknown
)

func (s HealthStatus) String() string {
	names := [...]string{"healthy", "degraded", "unhealthy", "critical", "unknown"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s HealthStatus) Emoji() string {
	emojis := [...]string{"🟢", "🟡", "🟠", "🔴", "⚪"}
	if int(s) < len(emojis) { return emojis[s] }
	return "⚪"
}

// ============================================================================
// Health Check
// ============================================================================

type HealthCheck struct {
	Name          string
	Component     string
	Status        HealthStatus
	Message       string
	LastChecked   time.Time
	Duration      time.Duration
	Consecutive   int
	CheckFn       func() (HealthStatus, string)
	Interval      time.Duration
	Timeout       time.Duration
	FailThreshold int
	RecoverThreshold int
	Tags          []string
}

func NewHealthCheck(name, component string, fn func() (HealthStatus, string)) *HealthCheck {
	return &HealthCheck{
		Name:             name,
		Component:        component,
		Status:           StatusUnknown,
		CheckFn:          fn,
		Interval:         30 * time.Second,
		Timeout:          5 * time.Second,
		FailThreshold:    3,
		RecoverThreshold: 2,
		Tags:             make([]string, 0),
	}
}

func (hc *HealthCheck) Run() {
	hc.LastChecked = time.Now()
	start := time.Now()
	status, msg := hc.CheckFn()
	hc.Duration = time.Since(start)
	hc.Message = msg

	if status == hc.Status {
		hc.Consecutive++
	} else {
		// Only change status after threshold
		if status > hc.Status {
			hc.Consecutive++
			if hc.Consecutive >= hc.FailThreshold {
				hc.Status = status
				hc.Consecutive = 0
			}
		} else {
			hc.Consecutive++
			if hc.Consecutive >= hc.RecoverThreshold {
				hc.Status = status
				hc.Consecutive = 0
			}
		}
	}
}

func (hc *HealthCheck) IsHealthy() bool { return hc.Status == StatusHealthy }

// ============================================================================
// Alert
// ============================================================================

type AlertSeverity int

const (
	AlertInfo    AlertSeverity = iota
	AlertWarning
	AlertError
	AlertCritical
)

func (s AlertSeverity) String() string {
	names := [...]string{"info", "warning", "error", "critical"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s AlertSeverity) Emoji() string {
	emojis := [...]string{"ℹ️", "⚠️", "❌", "🚨"}
	if int(s) < len(emojis) { return emojis[s] }
	return "❓"
}

type Alert struct {
	ID        string
	Severity  AlertSeverity
	Source    string
	Message   string
	Timestamp time.Time
	Acknowledged bool
	AckedBy   string
	Resolved  bool
	Metadata  map[string]string
}

func NewAlert(severity AlertSeverity, source, message string) *Alert {
	return &Alert{
		ID:        fmt.Sprintf("alert-%d", time.Now().UnixNano()),
		Severity:  severity,
		Source:    source,
		Message:   message,
		Timestamp: time.Now(),
		Metadata:  make(map[string]string),
	}
}

func (a *Alert) Acknowledge(by string) { a.Acknowledged = true; a.AckedBy = by }
func (a *Alert) Resolve() { a.Resolved = true }
func (a *Alert) Age() time.Duration { return time.Since(a.Timestamp) }

// ============================================================================
// Health Aggregator
// ============================================================================

type HealthAggregator struct {
	mu       sync.RWMutex
	checks   map[string]*HealthCheck
	alerts   []*Alert
	handlers []func(*Alert)
	created  time.Time

	TotalChecks    int64
	TotalAlerts    int64
	AcknowledgedAlerts int64
}

func NewHealthAggregator() *HealthAggregator {
	return &HealthAggregator{
		checks:   make(map[string]*HealthCheck),
		alerts:   make([]*Alert, 0),
		handlers: make([]func(*Alert), 0),
		created:  time.Now(),
	}
}

func (ha *HealthAggregator) Register(check *HealthCheck) {
	ha.mu.Lock()
	defer ha.mu.Unlock()
	ha.checks[check.Name] = check
}

func (ha *HealthAggregator) RunAll() {
	ha.mu.Lock()
	defer ha.mu.Unlock()
	for _, check := range ha.checks {
		prevStatus := check.Status
		check.Run()
		ha.TotalChecks++

		// Generate alert on status change
		if check.Status != prevStatus && check.Status > StatusHealthy {
			severity := AlertInfo
			if check.Status == StatusDegraded { severity = AlertWarning }
			if check.Status == StatusUnhealthy { severity = AlertError }
			if check.Status == StatusCritical { severity = AlertCritical }

			alert := NewAlert(severity, check.Name, check.Message)
			ha.alerts = append(ha.alerts, alert)
			ha.TotalAlerts++

			for _, handler := range ha.handlers {
				handler(alert)
			}
		}
	}
}

func (ha *HealthAggregator) OnAlert(handler func(*Alert)) {
	ha.mu.Lock()
	defer ha.mu.Unlock()
	ha.handlers = append(ha.handlers, handler)
}

func (ha *HealthAggregator) OverallStatus() HealthStatus {
	ha.mu.RLock()
	defer ha.mu.RUnlock()

	worst := StatusHealthy
	for _, check := range ha.checks {
		if check.Status > worst {
			worst = check.Status
		}
	}
	return worst
}

func (ha *HealthAggregator) GetCheck(name string) *HealthCheck {
	ha.mu.RLock()
	defer ha.mu.RUnlock()
	return ha.checks[name]
}

func (ha *HealthAggregator) ActiveAlerts() []*Alert {
	ha.mu.RLock()
	defer ha.mu.RUnlock()
	active := make([]*Alert, 0)
	for _, a := range ha.alerts {
		if !a.Resolved {
			active = append(active, a)
		}
	}
	return active
}

func (ha *HealthAggregator) AcknowledgeAlert(id, by string) bool {
	ha.mu.Lock()
	defer ha.mu.Unlock()
	for _, a := range ha.alerts {
		if a.ID == id {
			a.Acknowledge(by)
			ha.AcknowledgedAlerts++
			return true
		}
	}
	return false
}

type AggregatorStats struct {
	Checks          int
	Healthy         int
	Degraded        int
	Unhealthy       int
	Critical        int
	ActiveAlerts    int
	TotalAlerts     int64
	AckedAlerts     int64
	Uptime          time.Duration
}

func (ha *HealthAggregator) Stats() AggregatorStats {
	ha.mu.RLock()
	defer ha.mu.RUnlock()

	stats := AggregatorStats{
		Checks:      len(ha.checks),
		TotalAlerts: ha.TotalAlerts,
		AckedAlerts: ha.AcknowledgedAlerts,
		Uptime:      time.Since(ha.created),
	}

	for _, c := range ha.checks {
		switch c.Status {
		case StatusHealthy:  stats.Healthy++
		case StatusDegraded: stats.Degraded++
		case StatusUnhealthy: stats.Unhealthy++
		case StatusCritical: stats.Critical++
		}
	}

	for _, a := range ha.alerts {
		if !a.Resolved { stats.ActiveAlerts++ }
	}
	return stats
}

func FormatHealthReport(ha *HealthAggregator) string {
	stats := ha.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR HEALTH AGGREGATOR REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	overall := ha.OverallStatus()
	sb.WriteString(fmt.Sprintf("  Overall: %s %s\n\n", overall.Emoji(), overall.String()))
	sb.WriteString(fmt.Sprintf("  Checks:    %d\n", stats.Checks))
	sb.WriteString(fmt.Sprintf("  🟢 Healthy:    %d\n", stats.Healthy))
	sb.WriteString(fmt.Sprintf("  🟡 Degraded:   %d\n", stats.Degraded))
	sb.WriteString(fmt.Sprintf("  🟠 Unhealthy:  %d\n", stats.Unhealthy))
	sb.WriteString(fmt.Sprintf("  🔴 Critical:   %d\n\n", stats.Critical))

	sb.WriteString(fmt.Sprintf("  Active Alerts: %d\n", stats.ActiveAlerts))
	sb.WriteString(fmt.Sprintf("  Total Alerts:  %d\n", stats.TotalAlerts))
	sb.WriteString(fmt.Sprintf("  Acknowledged:  %d\n", stats.AckedAlerts))
	sb.WriteString(fmt.Sprintf("  Uptime:        %s\n\n", stats.Uptime.Round(time.Second)))

	ha.mu.RLock()
	for name, check := range ha.checks {
		sb.WriteString(fmt.Sprintf("  %s %-20s %s  (%s)\n",
			check.Status.Emoji(), name, check.Message, check.Duration.Round(time.Millisecond)))
	}
	ha.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
