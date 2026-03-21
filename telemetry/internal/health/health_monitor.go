// ============================================================================
// AXAR Go Health Monitor — System health monitoring and alerting
// From PRD.md: "Project health scoring, monitoring, trend analysis"
// the character of your code. the character of you.
// ============================================================================

package health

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
// Health Component Definitions
// ============================================================================

// HealthComponent identifies what's being measured
type HealthComponent string

const (
	ComponentCPU        HealthComponent = "cpu"
	ComponentMemory     HealthComponent = "memory"
	ComponentDisk       HealthComponent = "disk"
	ComponentNetwork    HealthComponent = "network"
	ComponentDatabase   HealthComponent = "database"
	ComponentBackup     HealthComponent = "backup"
	ComponentSecurity   HealthComponent = "security"
	ComponentCodeQuality HealthComponent = "code_quality"
	ComponentDependency HealthComponent = "dependency"
	ComponentActivity   HealthComponent = "activity"
)

// HealthStatus represents overall health classification
type HealthStatus string

const (
	StatusHealthy  HealthStatus = "healthy"
	StatusDegraded HealthStatus = "degraded"
	StatusWarning  HealthStatus = "warning"
	StatusCritical HealthStatus = "critical"
	StatusUnknown  HealthStatus = "unknown"
)

func StatusFromScore(score float64) HealthStatus {
	switch {
	case score >= 90:
		return StatusHealthy
	case score >= 70:
		return StatusDegraded
	case score >= 50:
		return StatusWarning
	case score > 0:
		return StatusCritical
	default:
		return StatusUnknown
	}
}

func (s HealthStatus) Emoji() string {
	switch s {
	case StatusHealthy:
		return "🟢"
	case StatusDegraded:
		return "🟡"
	case StatusWarning:
		return "🟠"
	case StatusCritical:
		return "🔴"
	default:
		return "⚪"
	}
}

// ============================================================================
// Health Check Result
// ============================================================================

// CheckResult is a single health measurement
type CheckResult struct {
	Component    HealthComponent `json:"component"`
	Score        float64         `json:"score"`        // 0-100
	Status       HealthStatus    `json:"status"`
	Message      string          `json:"message"`
	Details      map[string]any  `json:"details,omitempty"`
	Duration     time.Duration   `json:"duration_ns"`
	CheckedAt    time.Time       `json:"checked_at"`
	PerformedBy  string          `json:"performed_by,omitempty"`
}

func NewCheckResult(component HealthComponent, score float64, message string) CheckResult {
	return CheckResult{
		Component: component,
		Score:     math.Min(100, math.Max(0, score)),
		Status:    StatusFromScore(score),
		Message:   message,
		Details:   make(map[string]any),
		CheckedAt: time.Now(),
	}
}

func (cr *CheckResult) WithDetail(key string, value any) *CheckResult {
	cr.Details[key] = value
	return cr
}

// ============================================================================
// Health Report
// ============================================================================

// HealthReport is a comprehensive health snapshot
type HealthReport struct {
	ID           string         `json:"id"`
	OverallScore float64        `json:"overall_score"`
	Status       HealthStatus   `json:"status"`
	Components   []CheckResult  `json:"components"`
	Suggestions  []Suggestion   `json:"suggestions"`
	Trend        TrendDirection `json:"trend"`
	GeneratedAt  time.Time      `json:"generated_at"`
	DurationMs   int64          `json:"duration_ms"`
}

// TrendDirection indicates health direction
type TrendDirection string

const (
	TrendImproving TrendDirection = "improving"
	TrendStable    TrendDirection = "stable"
	TrendDeclining TrendDirection = "declining"
)

// Suggestion is an actionable health improvement
type Suggestion struct {
	Priority   int             `json:"priority"` // 1-5
	Component  HealthComponent `json:"component"`
	Message    string          `json:"message"`
	Impact     string          `json:"impact"`    // high, medium, low
	Category   string          `json:"category"`  // performance, security, reliability
}

// ============================================================================
// Weight Configuration
// ============================================================================

// ComponentWeight defines how much each component contributes to overall score
type ComponentWeight struct {
	Component HealthComponent
	Weight    float64
}

// DefaultWeights returns production health weights
func DefaultWeights() []ComponentWeight {
	return []ComponentWeight{
		{ComponentCodeQuality, 0.20},
		{ComponentSecurity, 0.15},
		{ComponentBackup, 0.15},
		{ComponentDependency, 0.10},
		{ComponentDatabase, 0.10},
		{ComponentDisk, 0.10},
		{ComponentActivity, 0.08},
		{ComponentCPU, 0.05},
		{ComponentMemory, 0.05},
		{ComponentNetwork, 0.02},
	}
}

// ============================================================================
// Health Checker Interface
// ============================================================================

// HealthChecker performs a specific health check
type HealthChecker interface {
	Component() HealthComponent
	Check() CheckResult
}

// ============================================================================
// Built-in Checkers
// ============================================================================

// CodeQualityChecker checks code quality metrics
type CodeQualityChecker struct {
	TotalFiles        int
	FilesWithIssues   int
	CriticalIssues    int
	AvgComplexity     float64
	TestCoverage      float64
	DocumentationPct  float64
}

func (c *CodeQualityChecker) Component() HealthComponent {
	return ComponentCodeQuality
}

func (c *CodeQualityChecker) Check() CheckResult {
	start := time.Now()
	score := 100.0

	// Issue ratio penalty
	if c.TotalFiles > 0 {
		issueRatio := float64(c.FilesWithIssues) / float64(c.TotalFiles)
		score -= issueRatio * 30
	}

	// Critical issues penalty
	score -= float64(c.CriticalIssues) * 5

	// Complexity penalty
	if c.AvgComplexity > 15 {
		score -= (c.AvgComplexity - 15) * 2
	}

	// Test coverage bonus
	score += c.TestCoverage * 0.2

	// Documentation bonus
	score += c.DocumentationPct * 0.1

	result := NewCheckResult(ComponentCodeQuality, score, "Code quality assessment")
	result.Duration = time.Since(start)
	result.WithDetail("total_files", c.TotalFiles)
	result.WithDetail("files_with_issues", c.FilesWithIssues)
	result.WithDetail("critical_issues", c.CriticalIssues)
	result.WithDetail("avg_complexity", c.AvgComplexity)
	result.WithDetail("test_coverage", c.TestCoverage)

	return result
}

// BackupChecker checks backup health
type BackupChecker struct {
	LastBackupAgo   time.Duration
	BackupCount     int
	SuccessRate     float64
	TotalSizeBytes  int64
}

func (c *BackupChecker) Component() HealthComponent {
	return ComponentBackup
}

func (c *BackupChecker) Check() CheckResult {
	start := time.Now()
	score := 100.0

	// Freshness penalty
	hours := c.LastBackupAgo.Hours()
	if hours > 168 { // 1 week
		score -= 40
	} else if hours > 72 {
		score -= 20
	} else if hours > 24 {
		score -= 10
	}

	// No backups at all
	if c.BackupCount == 0 {
		score -= 50
	}

	// Success rate
	score -= (100 - c.SuccessRate) * 0.3

	result := NewCheckResult(ComponentBackup, score, "Backup health assessment")
	result.Duration = time.Since(start)
	result.WithDetail("last_backup_hours_ago", int(hours))
	result.WithDetail("backup_count", c.BackupCount)
	result.WithDetail("success_rate", c.SuccessRate)

	return result
}

// DiskChecker checks disk usage health
type DiskChecker struct {
	UsedPercent     float64
	ReclaimableBytes int64
	LargestFile     int64
}

func (c *DiskChecker) Component() HealthComponent {
	return ComponentDisk
}

func (c *DiskChecker) Check() CheckResult {
	start := time.Now()
	score := 100.0

	if c.UsedPercent > 95 {
		score -= 50
	} else if c.UsedPercent > 90 {
		score -= 30
	} else if c.UsedPercent > 80 {
		score -= 15
	} else if c.UsedPercent > 70 {
		score -= 5
	}

	// Reclaimable space bonus
	if c.ReclaimableBytes > 1<<30 { // >1GB reclaimable
		score -= 10 // Should have cleaned up
	}

	result := NewCheckResult(ComponentDisk, score, "Disk usage assessment")
	result.Duration = time.Since(start)
	result.WithDetail("used_percent", c.UsedPercent)
	result.WithDetail("reclaimable_bytes", c.ReclaimableBytes)

	return result
}

// DependencyChecker checks dependency health
type DependencyChecker struct {
	TotalDeps       int
	OutdatedDeps    int
	VulnerableDeps  int
	DirectDeps      int
	TransitiveDeps  int
}

func (c *DependencyChecker) Component() HealthComponent {
	return ComponentDependency
}

func (c *DependencyChecker) Check() CheckResult {
	start := time.Now()
	score := 100.0

	// Vulnerable deps
	score -= float64(c.VulnerableDeps) * 15

	// Outdated deps ratio
	if c.TotalDeps > 0 {
		outdatedRatio := float64(c.OutdatedDeps) / float64(c.TotalDeps)
		score -= outdatedRatio * 20
	}

	// Dependency count penalty
	if c.TotalDeps > 100 {
		score -= 15
	} else if c.TotalDeps > 50 {
		score -= 5
	}

	result := NewCheckResult(ComponentDependency, score, "Dependency health assessment")
	result.Duration = time.Since(start)
	result.WithDetail("total_deps", c.TotalDeps)
	result.WithDetail("outdated_deps", c.OutdatedDeps)
	result.WithDetail("vulnerable_deps", c.VulnerableDeps)

	return result
}

// SecurityChecker checks security posture
type SecurityChecker struct {
	SecretsFound    int
	VulnCount       int
	LicenseIssues   int
	HasGitignore    bool
	HasSecurityPolicy bool
}

func (c *SecurityChecker) Component() HealthComponent {
	return ComponentSecurity
}

func (c *SecurityChecker) Check() CheckResult {
	start := time.Now()
	score := 100.0

	score -= float64(c.SecretsFound) * 20
	score -= float64(c.VulnCount) * 10
	score -= float64(c.LicenseIssues) * 5

	if !c.HasGitignore {
		score -= 10
	}
	if !c.HasSecurityPolicy {
		score -= 5
	}

	result := NewCheckResult(ComponentSecurity, score, "Security posture assessment")
	result.Duration = time.Since(start)
	result.WithDetail("secrets_found", c.SecretsFound)
	result.WithDetail("vulnerabilities", c.VulnCount)

	return result
}

// ============================================================================
// Health Monitor — Orchestrates checks
// ============================================================================

// Monitor coordinates health checks and generates reports
type Monitor struct {
	mu        sync.RWMutex
	checkers  []HealthChecker
	weights   map[HealthComponent]float64
	history   []HealthReport
	maxHistory int
	alertHandlers []AlertHandler
}

// AlertHandler processes health alerts
type AlertHandler func(component HealthComponent, status HealthStatus, message string)

// NewMonitor creates a health monitor
func NewMonitor() *Monitor {
	weights := make(map[HealthComponent]float64)
	for _, w := range DefaultWeights() {
		weights[w.Component] = w.Weight
	}

	return &Monitor{
		checkers:   make([]HealthChecker, 0),
		weights:    weights,
		history:    make([]HealthReport, 0),
		maxHistory: 100,
	}
}

// RegisterChecker adds a health checker
func (m *Monitor) RegisterChecker(checker HealthChecker) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.checkers = append(m.checkers, checker)
}

// OnAlert registers an alert handler
func (m *Monitor) OnAlert(handler AlertHandler) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.alertHandlers = append(m.alertHandlers, handler)
}

// RunChecks executes all health checks and generates a report
func (m *Monitor) RunChecks() HealthReport {
	start := time.Now()
	m.mu.RLock()
	checkers := make([]HealthChecker, len(m.checkers))
	copy(checkers, m.checkers)
	m.mu.RUnlock()

	// Run checks concurrently
	results := make([]CheckResult, len(checkers))
	var wg sync.WaitGroup
	for i, checker := range checkers {
		wg.Add(1)
		go func(idx int, c HealthChecker) {
			defer wg.Done()
			results[idx] = c.Check()
		}(i, checker)
	}
	wg.Wait()

	// Calculate weighted overall score
	totalWeight := 0.0
	weightedSum := 0.0
	for _, result := range results {
		weight, ok := m.weights[result.Component]
		if !ok {
			weight = 0.05 // default weight
		}
		weightedSum += result.Score * weight
		totalWeight += weight
	}

	overallScore := 0.0
	if totalWeight > 0 {
		overallScore = weightedSum / totalWeight
	}

	// Generate suggestions
	suggestions := m.generateSuggestions(results)

	// Determine trend
	trend := m.determineTrend(overallScore)

	report := HealthReport{
		ID:           fmt.Sprintf("health_%d", time.Now().UnixMilli()),
		OverallScore: math.Round(overallScore*10) / 10,
		Status:       StatusFromScore(overallScore),
		Components:   results,
		Suggestions:  suggestions,
		Trend:        trend,
		GeneratedAt:  time.Now(),
		DurationMs:   time.Since(start).Milliseconds(),
	}

	// Store in history
	m.mu.Lock()
	m.history = append(m.history, report)
	if len(m.history) > m.maxHistory {
		m.history = m.history[len(m.history)-m.maxHistory:]
	}
	m.mu.Unlock()

	// Fire alerts for critical components
	m.fireAlerts(results)

	return report
}

func (m *Monitor) generateSuggestions(results []CheckResult) []Suggestion {
	var suggestions []Suggestion

	for _, result := range results {
		if result.Score >= 90 {
			continue
		}

		switch result.Component {
		case ComponentBackup:
			if result.Score < 60 {
				suggestions = append(suggestions, Suggestion{
					Priority:  1,
					Component: ComponentBackup,
					Message:   "Critical: Backup health is poor. Run a backup immediately.",
					Impact:    "high",
					Category:  "reliability",
				})
			}
		case ComponentSecurity:
			secrets, _ := result.Details["secrets_found"].(int)
			if secrets > 0 {
				suggestions = append(suggestions, Suggestion{
					Priority:  1,
					Component: ComponentSecurity,
					Message:   fmt.Sprintf("Found %d exposed secrets. Rotate and remove immediately.", secrets),
					Impact:    "high",
					Category:  "security",
				})
			}
		case ComponentCodeQuality:
			if result.Score < 70 {
				suggestions = append(suggestions, Suggestion{
					Priority:  2,
					Component: ComponentCodeQuality,
					Message:   "Code quality needs improvement. Address critical issues first.",
					Impact:    "medium",
					Category:  "performance",
				})
			}
		case ComponentDisk:
			if result.Score < 50 {
				suggestions = append(suggestions, Suggestion{
					Priority:  2,
					Component: ComponentDisk,
					Message:   "Disk usage is high. Run space reclamation scan.",
					Impact:    "medium",
					Category:  "reliability",
				})
			}
		case ComponentDependency:
			vulns, _ := result.Details["vulnerable_deps"].(int)
			if vulns > 0 {
				suggestions = append(suggestions, Suggestion{
					Priority:  1,
					Component: ComponentDependency,
					Message:   fmt.Sprintf("Found %d vulnerable dependencies. Update immediately.", vulns),
					Impact:    "high",
					Category:  "security",
				})
			}
		}
	}

	sort.Slice(suggestions, func(i, j int) bool {
		return suggestions[i].Priority < suggestions[j].Priority
	})

	return suggestions
}

func (m *Monitor) determineTrend(currentScore float64) TrendDirection {
	m.mu.RLock()
	defer m.mu.RUnlock()

	if len(m.history) < 3 {
		return TrendStable
	}

	recent := m.history[len(m.history)-3:]
	avgRecent := 0.0
	for _, r := range recent {
		avgRecent += r.OverallScore
	}
	avgRecent /= 3

	delta := currentScore - avgRecent
	if delta > 2 {
		return TrendImproving
	} else if delta < -2 {
		return TrendDeclining
	}
	return TrendStable
}

func (m *Monitor) fireAlerts(results []CheckResult) {
	m.mu.RLock()
	handlers := make([]AlertHandler, len(m.alertHandlers))
	copy(handlers, m.alertHandlers)
	m.mu.RUnlock()

	for _, result := range results {
		if result.Status == StatusCritical || result.Status == StatusWarning {
			for _, handler := range handlers {
				handler(result.Component, result.Status, result.Message)
			}
		}
	}
}

// History returns health check history
func (m *Monitor) History(limit int) []HealthReport {
	m.mu.RLock()
	defer m.mu.RUnlock()
	if limit > len(m.history) {
		limit = len(m.history)
	}
	return append([]HealthReport{}, m.history[len(m.history)-limit:]...)
}

// ============================================================================
// Report Formatting
// ============================================================================

// FormatReport generates a human-readable health report
func FormatReport(report HealthReport) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("          AXAR HEALTH REPORT\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Overall: %s %.1f/100 (%s)\n",
		report.Status.Emoji(), report.OverallScore, report.Status))
	sb.WriteString(fmt.Sprintf("  Trend:   %s\n", report.Trend))
	sb.WriteString(fmt.Sprintf("  Time:    %dms\n\n", report.DurationMs))

	sb.WriteString("  ── Components ────────────────────────\n")
	for _, comp := range report.Components {
		bar := strings.Repeat("█", int(comp.Score/5))
		pad := strings.Repeat("░", 20-int(comp.Score/5))
		sb.WriteString(fmt.Sprintf("  %-14s %s%s %5.1f %s\n",
			comp.Component, bar, pad, comp.Score, comp.Status.Emoji()))
	}

	if len(report.Suggestions) > 0 {
		sb.WriteString("\n  ── Suggestions ───────────────────────\n")
		for _, s := range report.Suggestions {
			icon := "💡"
			if s.Impact == "high" {
				icon = "⚠️"
			}
			sb.WriteString(fmt.Sprintf("  %s [P%d] %s\n", icon, s.Priority, s.Message))
		}
	}

	sb.WriteString("\n═══════════════════════════════════════════\n")
	return sb.String()
}

// ToJSON serializes a health report
func ToJSON(report HealthReport) string {
	data, _ := json.MarshalIndent(report, "", "  ")
	return string(data)
}
