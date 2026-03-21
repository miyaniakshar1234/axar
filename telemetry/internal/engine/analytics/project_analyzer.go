// ============================================================================
// AXAR Go Project Analyzer — Deep project analysis and insights
// From PRD.md: "Comprehensive project analysis with quality metrics"
// the character of your code. the character of you.
// ============================================================================

package analytics

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

// ============================================================================
// Language Info
// ============================================================================

type LanguageInfo struct {
	Name       string   `json:"name"`
	Extensions []string `json:"extensions"`
	LineComment string  `json:"line_comment"`
	BlockStart  string  `json:"block_start,omitempty"`
	BlockEnd    string  `json:"block_end,omitempty"`
	Category    string  `json:"category"`
}

var KnownLanguages = map[string]LanguageInfo{
	"rs":   {Name: "Rust", Extensions: []string{".rs"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "systems"},
	"go":   {Name: "Go", Extensions: []string{".go"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "systems"},
	"py":   {Name: "Python", Extensions: []string{".py"}, LineComment: "#", BlockStart: `"""`, BlockEnd: `"""`, Category: "scripting"},
	"js":   {Name: "JavaScript", Extensions: []string{".js", ".jsx"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "web"},
	"ts":   {Name: "TypeScript", Extensions: []string{".ts", ".tsx"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "web"},
	"zig":  {Name: "Zig", Extensions: []string{".zig"}, LineComment: "//", Category: "systems"},
	"lua":  {Name: "Lua", Extensions: []string{".lua"}, LineComment: "--", BlockStart: "--[[", BlockEnd: "]]", Category: "scripting"},
	"sql":  {Name: "SQL", Extensions: []string{".sql"}, LineComment: "--", BlockStart: "/*", BlockEnd: "*/", Category: "data"},
	"c":    {Name: "C", Extensions: []string{".c", ".h"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "systems"},
	"cpp":  {Name: "C++", Extensions: []string{".cpp", ".hpp", ".cc"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "systems"},
	"java": {Name: "Java", Extensions: []string{".java"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "enterprise"},
	"rb":   {Name: "Ruby", Extensions: []string{".rb"}, LineComment: "#", Category: "scripting"},
	"swift":{Name: "Swift", Extensions: []string{".swift"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "mobile"},
	"kt":   {Name: "Kotlin", Extensions: []string{".kt"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "mobile"},
	"cs":   {Name: "C#", Extensions: []string{".cs"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "enterprise"},
	"dart": {Name: "Dart", Extensions: []string{".dart"}, LineComment: "//", BlockStart: "/*", BlockEnd: "*/", Category: "mobile"},
}

// DetectLanguage returns the language for a file extension
func DetectLanguage(ext string) (LanguageInfo, bool) {
	ext = strings.TrimPrefix(ext, ".")
	lang, ok := KnownLanguages[ext]
	return lang, ok
}

// ============================================================================
// File Analysis
// ============================================================================

type FileAnalysis struct {
	Path          string `json:"path"`
	Name          string `json:"name"`
	Extension     string `json:"extension"`
	Language      string `json:"language"`
	SizeBytes     int64  `json:"size_bytes"`
	TotalLines    int    `json:"total_lines"`
	CodeLines     int    `json:"code_lines"`
	CommentLines  int    `json:"comment_lines"`
	BlankLines    int    `json:"blank_lines"`
	Complexity    int    `json:"complexity"`
	Imports       int    `json:"imports"`
	Functions     int    `json:"functions"`
	Classes       int    `json:"classes"`
	TODOs         int    `json:"todos"`
	IsTest        bool   `json:"is_test"`
	IsGenerated   bool   `json:"is_generated"`
	Hash          string `json:"hash"`
}

// Quality score for a file (0-100)
func (fa *FileAnalysis) QualityScore() float64 {
	score := 100.0
	// Comment ratio penalty
	if fa.CodeLines > 0 {
		commentRatio := float64(fa.CommentLines) / float64(fa.CodeLines)
		if commentRatio < 0.05 { score -= 10 } // Too few comments
		if commentRatio > 0.5 { score -= 15 } // Too many comments
	}
	// Complexity penalty
	if fa.Functions > 0 {
		avgComplexity := float64(fa.Complexity) / float64(fa.Functions)
		if avgComplexity > 20 { score -= 30 }
		if avgComplexity > 10 { score -= 15 }
	}
	// File length penalty
	if fa.CodeLines > 500 { score -= 10 }
	if fa.CodeLines > 1000 { score -= 20 }
	// TODO penalty
	if fa.TODOs > 5 { score -= 10 }
	return math.Max(0, score)
}

// ============================================================================
// Project Analysis Result
// ============================================================================

type ProjectAnalysis struct {
	ProjectName    string                    `json:"project_name"`
	RootPath       string                    `json:"root_path"`
	AnalyzedAt     time.Time                 `json:"analyzed_at"`
	Duration       time.Duration             `json:"duration"`
	Files          []FileAnalysis            `json:"files"`
	LanguageStats  map[string]*LanguageStat  `json:"language_stats"`
	TotalFiles     int                       `json:"total_files"`
	TotalLines     int                       `json:"total_lines"`
	TotalCode      int                       `json:"total_code"`
	TotalComments  int                       `json:"total_comments"`
	TotalBlanks    int                       `json:"total_blanks"`
	TotalSize      int64                     `json:"total_size"`
	TestFileCount  int                       `json:"test_file_count"`
	AvgComplexity  float64                   `json:"avg_complexity"`
	HealthScore    float64                   `json:"health_score"`
	Suggestions    []string                  `json:"suggestions"`
}

type LanguageStat struct {
	Name         string  `json:"name"`
	Files        int     `json:"files"`
	CodeLines    int     `json:"code_lines"`
	CommentLines int     `json:"comment_lines"`
	BlankLines   int     `json:"blank_lines"`
	TotalLines   int     `json:"total_lines"`
	SizeBytes    int64   `json:"size_bytes"`
	TestFiles    int     `json:"test_files"`
	Functions    int     `json:"functions"`
	Complexity   int     `json:"complexity"`
	Percentage   float64 `json:"percentage"`
}

// AddFile adds a file analysis to the project
func (pa *ProjectAnalysis) AddFile(fa FileAnalysis) {
	pa.Files = append(pa.Files, fa)
	pa.TotalFiles++
	pa.TotalLines += fa.TotalLines
	pa.TotalCode += fa.CodeLines
	pa.TotalComments += fa.CommentLines
	pa.TotalBlanks += fa.BlankLines
	pa.TotalSize += fa.SizeBytes
	if fa.IsTest { pa.TestFileCount++ }

	// Update language stats
	if fa.Language != "" {
		stat, ok := pa.LanguageStats[fa.Language]
		if !ok {
			stat = &LanguageStat{Name: fa.Language}
			pa.LanguageStats[fa.Language] = stat
		}
		stat.Files++
		stat.CodeLines += fa.CodeLines
		stat.CommentLines += fa.CommentLines
		stat.BlankLines += fa.BlankLines
		stat.TotalLines += fa.TotalLines
		stat.SizeBytes += fa.SizeBytes
		stat.Functions += fa.Functions
		stat.Complexity += fa.Complexity
		if fa.IsTest { stat.TestFiles++ }
	}
}

// Finalize calculates derived metrics
func (pa *ProjectAnalysis) Finalize() {
	// Calculate percentages
	for _, stat := range pa.LanguageStats {
		if pa.TotalCode > 0 {
			stat.Percentage = float64(stat.CodeLines) / float64(pa.TotalCode) * 100
		}
	}
	// Average complexity
	totalFunctions := 0
	totalComplexity := 0
	for _, f := range pa.Files {
		totalFunctions += f.Functions
		totalComplexity += f.Complexity
	}
	if totalFunctions > 0 {
		pa.AvgComplexity = float64(totalComplexity) / float64(totalFunctions)
	}
	// Health score
	pa.HealthScore = pa.calculateHealth()
	// Generate suggestions
	pa.Suggestions = pa.generateSuggestions()
}

func (pa *ProjectAnalysis) calculateHealth() float64 {
	score := 80.0 // Base score
	// Test file coverage
	if pa.TotalFiles > 0 {
		testRatio := float64(pa.TestFileCount) / float64(pa.TotalFiles)
		if testRatio > 0.2 { score += 10 }
		if testRatio < 0.05 { score -= 15 }
	}
	// Comment ratio
	if pa.TotalCode > 0 {
		commentRatio := float64(pa.TotalComments) / float64(pa.TotalCode)
		if commentRatio >= 0.1 && commentRatio <= 0.3 { score += 5 }
	}
	// Complexity
	if pa.AvgComplexity > 15 { score -= 20 }
	if pa.AvgComplexity < 5 { score += 5 }
	// Language diversity
	if len(pa.LanguageStats) >= 3 { score += 5 }
	return math.Max(0, math.Min(100, score))
}

func (pa *ProjectAnalysis) generateSuggestions() []string {
	var suggestions []string
	if pa.TotalFiles > 0 && float64(pa.TestFileCount)/float64(pa.TotalFiles) < 0.1 {
		suggestions = append(suggestions, "Consider adding more test files (current: <10% of codebase)")
	}
	if pa.TotalCode > 0 && float64(pa.TotalComments)/float64(pa.TotalCode) < 0.05 {
		suggestions = append(suggestions, "Code could benefit from more inline documentation")
	}
	if pa.AvgComplexity > 15 {
		suggestions = append(suggestions, "High average complexity detected — consider refactoring complex functions")
	}
	if len(pa.LanguageStats) == 1 {
		suggestions = append(suggestions, "Single-language project — consider polyglot architecture for flexibility")
	}
	return suggestions
}

// TopLanguages returns languages sorted by code lines
func (pa *ProjectAnalysis) TopLanguages(n int) []*LanguageStat {
	var langs []*LanguageStat
	for _, stat := range pa.LanguageStats {
		langs = append(langs, stat)
	}
	sort.Slice(langs, func(i, j int) bool {
		return langs[i].CodeLines > langs[j].CodeLines
	})
	if n > 0 && n < len(langs) {
		langs = langs[:n]
	}
	return langs
}

// LargestFiles returns the largest files
func (pa *ProjectAnalysis) LargestFiles(n int) []FileAnalysis {
	sorted := make([]FileAnalysis, len(pa.Files))
	copy(sorted, pa.Files)
	sort.Slice(sorted, func(i, j int) bool {
		return sorted[i].SizeBytes > sorted[j].SizeBytes
	})
	if n > 0 && n < len(sorted) {
		sorted = sorted[:n]
	}
	return sorted
}

// MostComplexFiles returns files with highest complexity
func (pa *ProjectAnalysis) MostComplexFiles(n int) []FileAnalysis {
	sorted := make([]FileAnalysis, len(pa.Files))
	copy(sorted, pa.Files)
	sort.Slice(sorted, func(i, j int) bool {
		return sorted[i].Complexity > sorted[j].Complexity
	})
	if n > 0 && n < len(sorted) {
		sorted = sorted[:n]
	}
	return sorted
}

// ============================================================================
// Line Counter — Analyze source file content
// ============================================================================

type LineCounter struct{}

func NewLineCounter() *LineCounter {
	return &LineCounter{}
}

func (lc *LineCounter) Analyze(content string, lang LanguageInfo) FileAnalysis {
	fa := FileAnalysis{Language: lang.Name}
	lines := strings.Split(content, "\n")
	inBlock := false

	importPatterns := []*regexp.Regexp{
		regexp.MustCompile(`^\s*(import|use|require|include|from)\s+`),
	}
	funcPatterns := []*regexp.Regexp{
		regexp.MustCompile(`^\s*(fn|func|def|function|pub fn|pub func)\s+\w+`),
	}
	classPatterns := []*regexp.Regexp{
		regexp.MustCompile(`^\s*(class|struct|interface|trait|enum|impl)\s+\w+`),
	}
	todoPattern := regexp.MustCompile(`(?i)(TODO|FIXME|HACK|XXX|BUG)`)
	branchPattern := regexp.MustCompile(`^\s*(if|else if|elif|while|for|case|catch|when)\s+`)

	for _, line := range lines {
		fa.TotalLines++
		trimmed := strings.TrimSpace(line)

		if trimmed == "" {
			fa.BlankLines++
			continue
		}

		// Block comment handling
		if !inBlock && lang.BlockStart != "" && strings.Contains(trimmed, lang.BlockStart) {
			inBlock = true
			fa.CommentLines++
			if strings.Contains(trimmed, lang.BlockEnd) {
				inBlock = false
			}
			continue
		}
		if inBlock {
			fa.CommentLines++
			if lang.BlockEnd != "" && strings.Contains(trimmed, lang.BlockEnd) {
				inBlock = false
			}
			continue
		}

		// Line comment
		if lang.LineComment != "" && strings.HasPrefix(trimmed, lang.LineComment) {
			fa.CommentLines++
		} else {
			fa.CodeLines++
		}

		// Pattern matching
		for _, p := range importPatterns {
			if p.MatchString(trimmed) { fa.Imports++ }
		}
		for _, p := range funcPatterns {
			if p.MatchString(trimmed) { fa.Functions++ }
		}
		for _, p := range classPatterns {
			if p.MatchString(trimmed) { fa.Classes++ }
		}
		if todoPattern.MatchString(trimmed) { fa.TODOs++ }
		if branchPattern.MatchString(trimmed) { fa.Complexity++ }
	}

	// Hash
	hash := sha256.Sum256([]byte(content))
	fa.Hash = hex.EncodeToString(hash[:8])

	return fa
}

// ============================================================================
// Report Formatting
// ============================================================================

func FormatProjectReport(pa *ProjectAnalysis) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("          AXAR PROJECT ANALYSIS REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Project:     %s\n", pa.ProjectName))
	sb.WriteString(fmt.Sprintf("  Health:      %.0f/100\n", pa.HealthScore))
	sb.WriteString(fmt.Sprintf("  Files:       %d (%d tests)\n", pa.TotalFiles, pa.TestFileCount))
	sb.WriteString(fmt.Sprintf("  Lines:       %d (code: %d, comments: %d, blank: %d)\n",
		pa.TotalLines, pa.TotalCode, pa.TotalComments, pa.TotalBlanks))
	sb.WriteString(fmt.Sprintf("  Complexity:  %.1f avg\n", pa.AvgComplexity))
	sb.WriteString(fmt.Sprintf("  Size:        %s\n", FormatBytesHuman(pa.TotalSize)))
	sb.WriteString(fmt.Sprintf("  Languages:   %d\n\n", len(pa.LanguageStats)))

	// Language breakdown
	top := pa.TopLanguages(10)
	if len(top) > 0 {
		sb.WriteString("  ── Languages ─────────────────────────────\n")
		for _, lang := range top {
			bar := strings.Repeat("█", int(lang.Percentage/3))
			pad := strings.Repeat("░", 33-len(bar))
			sb.WriteString(fmt.Sprintf("  %-12s %s%s %6d (%.0f%%)\n",
				lang.Name, bar, pad, lang.CodeLines, lang.Percentage))
		}
		sb.WriteString("\n")
	}

	// Suggestions
	if len(pa.Suggestions) > 0 {
		sb.WriteString("  ── Suggestions ───────────────────────────\n")
		for _, s := range pa.Suggestions {
			sb.WriteString(fmt.Sprintf("  💡 %s\n", s))
		}
		sb.WriteString("\n")
	}

	sb.WriteString("═══════════════════════════════════════════════\n")
	return sb.String()
}

func FormatBytesHuman(b int64) string {
	units := []string{"B", "KB", "MB", "GB", "TB"}
	size := float64(b)
	for _, unit := range units {
		if size < 1024 { return fmt.Sprintf("%.1f %s", size, unit) }
		size /= 1024
	}
	return fmt.Sprintf("%.1f PB", size)
}

func FormatProjectJSON(pa *ProjectAnalysis) (string, error) {
	data, err := json.MarshalIndent(pa, "", "  ")
	if err != nil { return "", err }
	return string(data), nil
}

// Placeholder for filepath usage
var _ = filepath.Base
