// ============================================================================
// AXAR Go Analytics Engine — Developer metrics and intelligence
// From PRD.md: "Developer DNA profiling and analytics"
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
// Developer Profile
// ============================================================================

// LanguageProfile tracks a developer's usage of a language
type LanguageProfile struct {
	Name         string   `json:"name"`
	Files        int      `json:"files"`
	Lines        int64    `json:"lines"`
	Percentage   float64  `json:"percentage"`
	Proficiency  string   `json:"proficiency"`
	Frameworks   []string `json:"frameworks,omitempty"`
	ColorHex     string   `json:"color_hex"`
	FirstUsed    string   `json:"first_used,omitempty"`
	LastUsed     string   `json:"last_used,omitempty"`
}

// DeveloperProfile holds a complete developer profile
type DeveloperProfile struct {
	Name            string            `json:"name"`
	Title           string            `json:"title"`
	TotalProjects   int               `json:"total_projects"`
	TotalLines      int64             `json:"total_lines"`
	TotalFiles      int               `json:"total_files"`
	TotalCommits    int               `json:"total_commits"`
	ActiveStreak    int               `json:"active_streak_days"`
	LongestStreak   int               `json:"longest_streak_days"`
	Languages       []LanguageProfile `json:"languages"`
	Specializations []string          `json:"specializations"`
	Frameworks      []string          `json:"frameworks"`
	OverallScore    float64           `json:"overall_score"`
	DiversityScore  float64           `json:"diversity_score"`
	ConsistencyScore float64          `json:"consistency_score"`
	QualityScore    float64           `json:"quality_score"`
	Fingerprint     string            `json:"fingerprint"`
	GeneratedAt     string            `json:"generated_at"`
}

// ============================================================================
// Language Color Map
// ============================================================================

var languageColors = map[string]string{
	"Rust": "#CE422B", "Python": "#4B8BBE", "JavaScript": "#F7DF1E",
	"TypeScript": "#3178C6", "Go": "#00ADD8", "Java": "#E76F00",
	"Ruby": "#CC342D", "PHP": "#8892BF", "Swift": "#FA7343",
	"Kotlin": "#7F52FF", "Zig": "#F7A41D", "Lua": "#000080",
	"C": "#555555", "C++": "#00599C", "C#": "#68217A",
	"Dart": "#54C5F8", "SQL": "#E38C00", "Shell": "#4EAA25",
	"Elixir": "#6E4A7E", "Haskell": "#5D4F85", "Scala": "#DC322F",
	"R": "#276DC3", "Julia": "#9558B2", "OCaml": "#EC6813",
}

// ============================================================================
// Proficiency Calculator
// ============================================================================

// CalculateProficiency determines a developer's proficiency level
func CalculateProficiency(lines int64, files int, monthsExperience int) string {
	score := 0.0

	// Lines contribution (40%)
	switch {
	case lines >= 100000:
		score += 0.40
	case lines >= 50000:
		score += 0.32
	case lines >= 10000:
		score += 0.24
	case lines >= 1000:
		score += 0.16
	default:
		score += 0.08
	}

	// Files contribution (30%)
	fileScore := math.Min(float64(files)/100.0, 1.0)
	score += 0.30 * fileScore

	// Experience contribution (30%)
	expScore := math.Min(float64(monthsExperience)/24.0, 1.0)
	score += 0.30 * expScore

	switch {
	case score >= 0.8:
		return "expert"
	case score >= 0.6:
		return "advanced"
	case score >= 0.3:
		return "intermediate"
	default:
		return "beginner"
	}
}

// ============================================================================
// Profile Builder
// ============================================================================

// ProjectData holds project data for profile building
type ProjectData struct {
	Name       string            `json:"name"`
	Language   string            `json:"language"`
	Framework  string            `json:"framework,omitempty"`
	TotalFiles int               `json:"total_files"`
	TotalLines int64             `json:"total_lines"`
	HasGit     bool              `json:"has_git"`
	HasReadme  bool              `json:"has_readme"`
	HasTests   bool              `json:"has_tests"`
	HasCI      bool              `json:"has_ci"`
	HasLicense bool              `json:"has_license"`
	Languages  map[string]int64  `json:"languages,omitempty"`
}

// ActivityData holds daily activity data
type ActivityData struct {
	Date       string `json:"date"`
	LinesAdded int64  `json:"lines_added"`
	Commits    int    `json:"commits"`
}

// BuildProfile creates a complete developer profile
func BuildProfile(name string, projects []ProjectData, activity []ActivityData) DeveloperProfile {
	profile := DeveloperProfile{
		Name:        name,
		GeneratedAt: time.Now().Format("2006-01-02 15:04"),
	}

	// Aggregate language stats
	langData := make(map[string]struct {
		files      int
		lines      int64
		frameworks map[string]bool
	})

	for _, proj := range projects {
		profile.TotalProjects++
		profile.TotalFiles += proj.TotalFiles
		profile.TotalLines += proj.TotalLines

		ld, ok := langData[proj.Language]
		if !ok {
			ld.frameworks = make(map[string]bool)
		}
		ld.files += proj.TotalFiles
		ld.lines += proj.TotalLines
		if proj.Framework != "" {
			ld.frameworks[proj.Framework] = true
		}
		langData[proj.Language] = ld
	}

	// Build language profiles
	totalLines := int64(0)
	for _, ld := range langData {
		totalLines += ld.lines
	}
	if totalLines == 0 {
		totalLines = 1
	}

	for lang, ld := range langData {
		fws := make([]string, 0)
		for fw := range ld.frameworks {
			fws = append(fws, fw)
		}
		sort.Strings(fws)

		color := languageColors[lang]
		if color == "" {
			color = "#808080"
		}

		lp := LanguageProfile{
			Name:        lang,
			Files:       ld.files,
			Lines:       ld.lines,
			Percentage:  math.Round(float64(ld.lines)/float64(totalLines)*1000) / 10,
			Proficiency: CalculateProficiency(ld.lines, ld.files, 12),
			Frameworks:  fws,
			ColorHex:    color,
		}
		profile.Languages = append(profile.Languages, lp)
	}

	// Sort languages by lines descending
	sort.Slice(profile.Languages, func(i, j int) bool {
		return profile.Languages[i].Lines > profile.Languages[j].Lines
	})

	// Compute scores
	profile.DiversityScore = computeDiversity(profile.Languages)
	profile.ConsistencyScore = computeConsistency(activity)
	profile.QualityScore = computeQuality(projects)
	profile.OverallScore = math.Round(
		(profile.DiversityScore*0.25 +
			profile.ConsistencyScore*0.35 +
			profile.QualityScore*0.40) * 10) / 10

	// Determine specializations
	for i, lang := range profile.Languages {
		if i >= 3 {
			break
		}
		if lang.Proficiency == "advanced" || lang.Proficiency == "expert" {
			profile.Specializations = append(profile.Specializations, lang.Name+" Developer")
		}
	}
	if len(profile.Specializations) == 0 && len(profile.Languages) > 0 {
		profile.Specializations = append(profile.Specializations, profile.Languages[0].Name+" Developer")
	}

	// Generate title
	profile.Title = generateTitle(profile.OverallScore)

	// Collect frameworks
	allFw := make(map[string]bool)
	for _, lang := range profile.Languages {
		for _, fw := range lang.Frameworks {
			allFw[fw] = true
		}
	}
	for fw := range allFw {
		profile.Frameworks = append(profile.Frameworks, fw)
	}
	sort.Strings(profile.Frameworks)

	// Compute streak
	profile.ActiveStreak, profile.LongestStreak = computeStreaks(activity)

	return profile
}

func computeDiversity(languages []LanguageProfile) float64 {
	if len(languages) <= 1 {
		return 10.0
	}
	totalLines := int64(0)
	for _, l := range languages {
		totalLines += l.Lines
	}
	if totalLines == 0 {
		return 10.0
	}

	entropy := 0.0
	for _, l := range languages {
		p := float64(l.Lines) / float64(totalLines)
		if p > 0 {
			entropy -= p * math.Log2(p)
		}
	}
	maxEntropy := math.Log2(float64(len(languages)))
	if maxEntropy == 0 {
		return 10.0
	}
	return math.Round(math.Min(entropy/maxEntropy*100, 100)*10) / 10
}

func computeConsistency(activity []ActivityData) float64 {
	if len(activity) == 0 {
		return 50.0
	}
	uniqueDays := make(map[string]bool)
	for _, a := range activity {
		uniqueDays[a.Date] = true
	}
	return math.Round(math.Min(float64(len(uniqueDays))/30.0*100, 100)*10) / 10
}

func computeQuality(projects []ProjectData) float64 {
	if len(projects) == 0 {
		return 0.0
	}
	total := 0.0
	for _, p := range projects {
		score := 50.0
		if p.HasGit { score += 15 }
		if p.HasReadme { score += 10 }
		if p.HasTests { score += 10 }
		if p.HasCI { score += 10 }
		if p.HasLicense { score += 5 }
		total += math.Min(score, 100)
	}
	return math.Round(total/float64(len(projects))*10) / 10
}

func computeStreaks(activity []ActivityData) (current int, longest int) {
	if len(activity) == 0 {
		return 0, 0
	}

	dates := make([]string, 0, len(activity))
	seen := make(map[string]bool)
	for _, a := range activity {
		if !seen[a.Date] {
			dates = append(dates, a.Date)
			seen[a.Date] = true
		}
	}
	sort.Strings(dates)

	streak := 1
	maxStreak := 1
	for i := 1; i < len(dates); i++ {
		t1, _ := time.Parse("2006-01-02", dates[i-1])
		t2, _ := time.Parse("2006-01-02", dates[i])
		if t2.Sub(t1).Hours() <= 24 {
			streak++
			if streak > maxStreak {
				maxStreak = streak
			}
		} else {
			streak = 1
		}
	}

	// Check if current streak is still active
	if len(dates) > 0 {
		lastDate, _ := time.Parse("2006-01-02", dates[len(dates)-1])
		if time.Since(lastDate).Hours() <= 48 {
			current = streak
		}
	}

	return current, maxStreak
}

func generateTitle(score float64) string {
	switch {
	case score >= 90:
		return "Principal Software Architect"
	case score >= 75:
		return "Senior Software Engineer"
	case score >= 50:
		return "Software Engineer"
	case score >= 25:
		return "Junior Developer"
	default:
		return "Aspiring Developer"
	}
}

// ============================================================================
// Trend Analyzer
// ============================================================================

// TrendAnalyzer provides time-series analysis over developer metrics
type TrendAnalyzer struct {
	mu     sync.RWMutex
	series map[string][]DataPoint
}

// DataPoint is a timestamped metric value
type DataPoint struct {
	Timestamp time.Time `json:"timestamp"`
	Value     float64   `json:"value"`
	Label     string    `json:"label,omitempty"`
}

// TrendResult holds the result of a trend analysis
type TrendResult struct {
	MetricName    string  `json:"metric_name"`
	Count         int     `json:"count"`
	Mean          float64 `json:"mean"`
	StdDev        float64 `json:"std_dev"`
	Min           float64 `json:"min"`
	Max           float64 `json:"max"`
	Trend         string  `json:"trend"` // "increasing", "decreasing", "stable"
	Slope         float64 `json:"slope"`
	Percentiles   map[string]float64 `json:"percentiles"`
	MovingAvg     []float64 `json:"moving_avg,omitempty"`
}

// NewTrendAnalyzer creates a new trend analyzer
func NewTrendAnalyzer() *TrendAnalyzer {
	return &TrendAnalyzer{
		series: make(map[string][]DataPoint),
	}
}

// AddPoint adds a data point to a metric series
func (ta *TrendAnalyzer) AddPoint(metric string, value float64) {
	ta.mu.Lock()
	defer ta.mu.Unlock()
	ta.series[metric] = append(ta.series[metric], DataPoint{
		Timestamp: time.Now(),
		Value:     value,
	})
}

// AddPointWithLabel adds a labeled data point
func (ta *TrendAnalyzer) AddPointWithLabel(metric string, value float64, label string) {
	ta.mu.Lock()
	defer ta.mu.Unlock()
	ta.series[metric] = append(ta.series[metric], DataPoint{
		Timestamp: time.Now(),
		Value:     value,
		Label:     label,
	})
}

// Analyze performs statistical analysis on a metric series
func (ta *TrendAnalyzer) Analyze(metric string) (TrendResult, error) {
	ta.mu.RLock()
	points, ok := ta.series[metric]
	ta.mu.RUnlock()

	if !ok || len(points) == 0 {
		return TrendResult{}, fmt.Errorf("metric %s not found", metric)
	}

	values := make([]float64, len(points))
	for i, p := range points {
		values[i] = p.Value
	}

	result := TrendResult{
		MetricName: metric,
		Count:      len(values),
	}

	// Basic statistics
	result.Mean = mean(values)
	result.StdDev = stddev(values, result.Mean)
	result.Min = min64(values)
	result.Max = max64(values)

	// Linear regression for trend
	result.Slope = linearSlope(values)
	if math.Abs(result.Slope) < result.StdDev*0.1 {
		result.Trend = "stable"
	} else if result.Slope > 0 {
		result.Trend = "increasing"
	} else {
		result.Trend = "decreasing"
	}

	// Percentiles
	result.Percentiles = map[string]float64{
		"p25": percentile(values, 25),
		"p50": percentile(values, 50),
		"p75": percentile(values, 75),
		"p90": percentile(values, 90),
		"p99": percentile(values, 99),
	}

	// Moving average (window=5)
	result.MovingAvg = movingAverage(values, 5)

	return result, nil
}

// MetricNames returns all tracked metric names
func (ta *TrendAnalyzer) MetricNames() []string {
	ta.mu.RLock()
	defer ta.mu.RUnlock()
	names := make([]string, 0, len(ta.series))
	for name := range ta.series {
		names = append(names, name)
	}
	sort.Strings(names)
	return names
}

// SeriesLength returns the number of points in a series
func (ta *TrendAnalyzer) SeriesLength(metric string) int {
	ta.mu.RLock()
	defer ta.mu.RUnlock()
	return len(ta.series[metric])
}

// ============================================================================
// Statistical Functions
// ============================================================================

func mean(values []float64) float64 {
	if len(values) == 0 { return 0 }
	sum := 0.0
	for _, v := range values { sum += v }
	return sum / float64(len(values))
}

func stddev(values []float64, avg float64) float64 {
	if len(values) < 2 { return 0 }
	sumSq := 0.0
	for _, v := range values {
		d := v - avg
		sumSq += d * d
	}
	return math.Sqrt(sumSq / float64(len(values)))
}

func min64(values []float64) float64 {
	if len(values) == 0 { return 0 }
	m := values[0]
	for _, v := range values[1:] {
		if v < m { m = v }
	}
	return m
}

func max64(values []float64) float64 {
	if len(values) == 0 { return 0 }
	m := values[0]
	for _, v := range values[1:] {
		if v > m { m = v }
	}
	return m
}

func linearSlope(values []float64) float64 {
	n := float64(len(values))
	if n < 2 { return 0 }
	sumX, sumY, sumXY, sumX2 := 0.0, 0.0, 0.0, 0.0
	for i, y := range values {
		x := float64(i)
		sumX += x
		sumY += y
		sumXY += x * y
		sumX2 += x * x
	}
	denom := n*sumX2 - sumX*sumX
	if denom == 0 { return 0 }
	return (n*sumXY - sumX*sumY) / denom
}

func percentile(values []float64, pct float64) float64 {
	sorted := make([]float64, len(values))
	copy(sorted, values)
	sort.Float64s(sorted)

	idx := pct / 100.0 * float64(len(sorted)-1)
	lower := int(math.Floor(idx))
	upper := int(math.Ceil(idx))
	if lower == upper || upper >= len(sorted) {
		return sorted[lower]
	}
	w := idx - float64(lower)
	return sorted[lower]*(1-w) + sorted[upper]*w
}

func movingAverage(values []float64, window int) []float64 {
	if len(values) < window { return values }
	result := make([]float64, len(values)-window+1)
	sum := 0.0
	for i := 0; i < window; i++ { sum += values[i] }
	result[0] = sum / float64(window)
	for i := window; i < len(values); i++ {
		sum += values[i] - values[i-window]
		result[i-window+1] = sum / float64(window)
	}
	return result
}

// ============================================================================
// Report Generation
// ============================================================================

// FormatProfileReport generates a human-readable profile report
func FormatProfileReport(profile DeveloperProfile) string {
	var sb strings.Builder

	sb.WriteString("╭────────────────────────────────────────╮\n")
	sb.WriteString(fmt.Sprintf("│  %-36s  │\n", profile.Name))
	sb.WriteString(fmt.Sprintf("│  %-36s  │\n", profile.Title))
	sb.WriteString("├────────────────────────────────────────┤\n")

	stats := fmt.Sprintf("  %d projects · %s lines",
		profile.TotalProjects, formatNumber(profile.TotalLines))
	sb.WriteString(fmt.Sprintf("│%-40s│\n", stats))
	sb.WriteString("├────────────────────────────────────────┤\n")

	for _, lang := range profile.Languages {
		pct := lang.Percentage
		barWidth := int(math.Round(pct / 5))
		bar := strings.Repeat("█", barWidth) + strings.Repeat("░", 20-barWidth)
		line := fmt.Sprintf("  %-10s %s %5.1f%%", lang.Name, bar, pct)
		sb.WriteString(fmt.Sprintf("│%-40s│\n", line))
	}

	sb.WriteString("├────────────────────────────────────────┤\n")
	scoreLine := fmt.Sprintf("  Overall Score: %.0f/100", profile.OverallScore)
	sb.WriteString(fmt.Sprintf("│%-40s│\n", scoreLine))
	sb.WriteString("╰────────────────────────────────────────╯\n")

	return sb.String()
}

// ToJSON serializes a profile to JSON
func ToJSON(profile DeveloperProfile) ([]byte, error) {
	return json.MarshalIndent(profile, "", "  ")
}

func formatNumber(n int64) string {
	if n < 1000 { return fmt.Sprintf("%d", n) }
	if n < 1000000 { return fmt.Sprintf("%.1fK", float64(n)/1000) }
	return fmt.Sprintf("%.1fM", float64(n)/1000000)
}

// ============================================================================
// Similarity Engine
// ============================================================================

// SimilarityEngine compares developer profiles
type SimilarityEngine struct {}

// CosineSimilarity computes cosine similarity between two feature vectors
func (se SimilarityEngine) CosineSimilarity(a, b []float64) float64 {
	if len(a) != len(b) || len(a) == 0 { return 0 }
	dotProduct := 0.0
	normA := 0.0
	normB := 0.0
	for i := range a {
		dotProduct += a[i] * b[i]
		normA += a[i] * a[i]
		normB += b[i] * b[i]
	}
	denom := math.Sqrt(normA) * math.Sqrt(normB)
	if denom == 0 { return 0 }
	return dotProduct / denom
}

// JaccardSimilarity computes Jaccard index between two sets
func (se SimilarityEngine) JaccardSimilarity(setA, setB map[string]bool) float64 {
	intersection := 0
	for k := range setA {
		if setB[k] { intersection++ }
	}
	union := len(setA) + len(setB) - intersection
	if union == 0 { return 0 }
	return float64(intersection) / float64(union)
}

// ProfileToVector converts a profile to a feature vector for comparison
func (se SimilarityEngine) ProfileToVector(profile DeveloperProfile) []float64 {
	return []float64{
		float64(profile.TotalProjects),
		float64(profile.TotalLines) / 1000,
		float64(len(profile.Languages)),
		profile.OverallScore,
		profile.DiversityScore,
		profile.ConsistencyScore,
		profile.QualityScore,
	}
}

// CompareProfiles returns a similarity score between two profiles (0-100)
func (se SimilarityEngine) CompareProfiles(a, b DeveloperProfile) float64 {
	vecA := se.ProfileToVector(a)
	vecB := se.ProfileToVector(b)
	cosine := se.CosineSimilarity(vecA, vecB)

	// Language overlap
	setA := make(map[string]bool)
	setB := make(map[string]bool)
	for _, l := range a.Languages { setA[l.Name] = true }
	for _, l := range b.Languages { setB[l.Name] = true }
	jaccard := se.JaccardSimilarity(setA, setB)

	// Weighted combination
	return math.Round((cosine*0.6 + jaccard*0.4) * 1000) / 10
}
