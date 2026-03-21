// ============================================================================
// AXAR Go Scanner Service — Project scanning and indexing as a service
// From CompleteStack.md: "Go for concurrent scanning service"
// the character of your code. the character of you.
// ============================================================================

package scanner

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ============================================================================
// Project Discovery
// ============================================================================

// ProjectInfo holds information about a discovered project
type ProjectInfo struct {
	ID            string            `json:"id"`
	Name          string            `json:"name"`
	Path          string            `json:"path"`
	Language      string            `json:"language"`
	Framework     string            `json:"framework,omitempty"`
	ProjectType   string            `json:"project_type"`
	Confidence    float64           `json:"confidence"`
	MarkerFile    string            `json:"marker_file"`
	TotalFiles    int               `json:"total_files"`
	TotalSize     int64             `json:"total_size"`
	CodeFiles     int               `json:"code_files"`
	CodeLines     int64             `json:"code_lines"`
	HasGit        bool              `json:"has_git"`
	HasReadme     bool              `json:"has_readme"`
	HasLicense    bool              `json:"has_license"`
	HasTests      bool              `json:"has_tests"`
	HasCI         bool              `json:"has_ci"`
	HealthScore   int               `json:"health_score"`
	Status        string            `json:"status"`
	LastModified  time.Time         `json:"last_modified"`
	Languages     map[string]int    `json:"languages"`
	SpaceItems    []SpaceItem       `json:"space_items,omitempty"`
	Fingerprint   string            `json:"fingerprint"`
	Metadata      map[string]string `json:"metadata,omitempty"`
}

// SpaceItem represents a reclaimable directory
type SpaceItem struct {
	Path           string `json:"path"`
	DirName        string `json:"dir_name"`
	SizeBytes      int64  `json:"size_bytes"`
	CanRestore     bool   `json:"can_restore"`
	RestoreCommand string `json:"restore_command,omitempty"`
}

// ScanResult is the complete output of a directory scan
type ScanResult struct {
	RootPath       string            `json:"root_path"`
	Projects       []ProjectInfo     `json:"projects"`
	SpaceItems     []SpaceItem       `json:"space_items"`
	DirsScanned    int64             `json:"dirs_scanned"`
	FilesScanned   int64             `json:"files_scanned"`
	TotalBytes     int64             `json:"total_bytes"`
	DurationMs     float64           `json:"duration_ms"`
	LanguageStats  map[string]int    `json:"language_stats"`
	Errors         []string          `json:"errors"`
	ScannedAt      time.Time         `json:"scanned_at"`
}

// ScanConfig configures the scanner behavior
type ScanConfig struct {
	MaxDepth       int      `json:"max_depth"`
	Workers        int      `json:"workers"`
	FollowSymlinks bool     `json:"follow_symlinks"`
	IncludeHidden  bool     `json:"include_hidden"`
	ExcludePaths   []string `json:"exclude_paths"`
	CountLines     bool     `json:"count_lines"`
}

// DefaultScanConfig returns production-ready defaults
func DefaultScanConfig() ScanConfig {
	return ScanConfig{
		MaxDepth:       5,
		Workers:        4,
		FollowSymlinks: false,
		IncludeHidden:  false,
		CountLines:     false,
	}
}

// ============================================================================
// Project Markers
// ============================================================================

type projectMarker struct {
	Filename    string
	Language    string
	Framework   string
	ProjectType string
	Confidence  float64
}

var knownMarkers = []projectMarker{
	{"Cargo.toml", "Rust", "", "application", 0.95},
	{"package.json", "JavaScript", "", "application", 0.90},
	{"tsconfig.json", "TypeScript", "", "application", 0.85},
	{"go.mod", "Go", "", "application", 0.95},
	{"pyproject.toml", "Python", "", "library", 0.90},
	{"setup.py", "Python", "", "library", 0.85},
	{"requirements.txt", "Python", "", "application", 0.70},
	{"build.zig", "Zig", "", "application", 0.95},
	{"pom.xml", "Java", "Maven", "application", 0.90},
	{"build.gradle", "Java", "Gradle", "application", 0.90},
	{"Gemfile", "Ruby", "", "application", 0.85},
	{"composer.json", "PHP", "", "application", 0.85},
	{"CMakeLists.txt", "C++", "CMake", "application", 0.85},
	{"mix.exs", "Elixir", "", "application", 0.95},
	{"Package.swift", "Swift", "", "application", 0.95},
	{"pubspec.yaml", "Dart", "Flutter", "application", 0.90},
	{"next.config.js", "TypeScript", "Next.js", "website", 0.95},
	{"next.config.mjs", "TypeScript", "Next.js", "website", 0.95},
	{"angular.json", "TypeScript", "Angular", "website", 0.95},
	{"svelte.config.js", "JavaScript", "Svelte", "website", 0.95},
	{"nuxt.config.ts", "TypeScript", "Nuxt", "website", 0.95},
	{"manage.py", "Python", "Django", "website", 0.95},
	{"Makefile", "C", "", "application", 0.60},
	{"stack.yaml", "Haskell", "Stack", "application", 0.95},
}

// Extension to language map
var extLangMap = map[string]string{
	".py": "Python", ".pyw": "Python",
	".rs": "Rust",
	".js": "JavaScript", ".mjs": "JavaScript", ".jsx": "JavaScript",
	".ts": "TypeScript", ".tsx": "TypeScript",
	".go": "Go",
	".java": "Java", ".kt": "Kotlin",
	".c": "C", ".h": "C",
	".cpp": "C++", ".cc": "C++", ".hpp": "C++",
	".cs": "C#",
	".rb": "Ruby",
	".php": "PHP",
	".swift": "Swift",
	".zig": "Zig",
	".lua": "Lua",
	".dart": "Dart",
	".ex": "Elixir", ".exs": "Elixir",
	".hs": "Haskell",
	".sql": "SQL",
	".sh": "Shell", ".bash": "Shell",
}

// Space item rules
type spaceRule struct {
	DirName        string
	CanRestore     bool
	RestoreCommand string
	TypicalSizeMB  int
}

var spaceRules = []spaceRule{
	{"node_modules", true, "npm install", 200},
	{".venv", true, "python -m venv .venv", 50},
	{"venv", true, "python -m venv venv", 50},
	{"__pycache__", false, "", 5},
	{"target", true, "cargo build", 500},
	{"zig-cache", true, "zig build", 100},
	{"dist", true, "npm run build", 20},
	{"build", true, "", 50},
	{".next", true, "npm run build", 100},
	{".nuxt", true, "npm run build", 50},
	{"Pods", true, "pod install", 100},
	{".gradle", false, "", 200},
	{"obj", true, "dotnet restore", 20},
	{".tox", false, "", 100},
	{".dart_tool", false, "", 10},
}

// Excluded directories
var excludedDirs = map[string]bool{
	"node_modules": true, ".git": true, ".svn": true, ".hg": true,
	"__pycache__": true, ".tox": true, ".venv": true, "venv": true,
	"target": true, "dist": true, "build": true,
	"System Volume Information": true, "$RECYCLE.BIN": true,
	"zig-cache": true, "zig-out": true,
	".DS_Store": true, ".Trash-1000": true, "lost+found": true,
}

// ============================================================================
// Scanner
// ============================================================================

// Scanner performs filesystem scanning for projects
type Scanner struct {
	config    ScanConfig
	mu        sync.Mutex
	projects  []ProjectInfo
	spaces    []SpaceItem
	errors    []string
	langStats map[string]int
	stats     scanStats
}

type scanStats struct {
	dirsScanned  atomic.Int64
	filesScanned atomic.Int64
	totalBytes   atomic.Int64
}

// NewScanner creates a scanner with the given config
func NewScanner(config ScanConfig) *Scanner {
	return &Scanner{
		config:    config,
		projects:  make([]ProjectInfo, 0),
		spaces:    make([]SpaceItem, 0),
		errors:    make([]string, 0),
		langStats: make(map[string]int),
	}
}

// Scan performs a complete scan of the given root directory
func (s *Scanner) Scan(ctx context.Context, rootPath string) (ScanResult, error) {
	start := time.Now()

	absRoot, err := filepath.Abs(rootPath)
	if err != nil {
		return ScanResult{}, fmt.Errorf("invalid root path: %w", err)
	}

	info, err := os.Stat(absRoot)
	if err != nil {
		return ScanResult{}, fmt.Errorf("cannot access root: %w", err)
	}
	if !info.IsDir() {
		return ScanResult{}, fmt.Errorf("root path is not a directory")
	}

	// Scan recursively
	s.scanDir(ctx, absRoot, 0)

	// Compute health scores
	for i := range s.projects {
		s.projects[i].HealthScore = s.computeHealth(&s.projects[i])
		s.projects[i].Status = s.computeStatus(&s.projects[i])
		s.projects[i].Fingerprint = s.computeFingerprint(&s.projects[i])
	}

	// Sort projects by name
	sort.Slice(s.projects, func(i, j int) bool {
		return s.projects[i].Name < s.projects[j].Name
	})

	return ScanResult{
		RootPath:      absRoot,
		Projects:      s.projects,
		SpaceItems:    s.spaces,
		DirsScanned:   s.stats.dirsScanned.Load(),
		FilesScanned:  s.stats.filesScanned.Load(),
		TotalBytes:    s.stats.totalBytes.Load(),
		DurationMs:    float64(time.Since(start).Microseconds()) / 1000.0,
		LanguageStats: s.langStats,
		Errors:        s.errors,
		ScannedAt:     time.Now(),
	}, nil
}

func (s *Scanner) scanDir(ctx context.Context, dirPath string, depth int) {
	if depth > s.config.MaxDepth {
		return
	}

	select {
	case <-ctx.Done():
		return
	default:
	}

	s.stats.dirsScanned.Add(1)

	entries, err := os.ReadDir(dirPath)
	if err != nil {
		s.mu.Lock()
		s.errors = append(s.errors, fmt.Sprintf("ReadDir %s: %s", dirPath, err))
		s.mu.Unlock()
		return
	}

	entryNames := make(map[string]bool)
	for _, entry := range entries {
		name := entry.Name()
		entryNames[name] = true

		if entry.IsDir() {
			// Check space items
			for _, rule := range spaceRules {
				if name == rule.DirName {
					size := s.dirSize(filepath.Join(dirPath, name))
					s.mu.Lock()
					s.spaces = append(s.spaces, SpaceItem{
						Path:           filepath.Join(dirPath, name),
						DirName:        name,
						SizeBytes:      size,
						CanRestore:     rule.CanRestore,
						RestoreCommand: rule.RestoreCommand,
					})
					s.mu.Unlock()
				}
			}

			// Skip excluded dirs
			if excludedDirs[name] {
				continue
			}
			if !s.config.IncludeHidden && strings.HasPrefix(name, ".") && name != ".git" {
				continue
			}

			s.scanDir(ctx, filepath.Join(dirPath, name), depth+1)
		} else {
			s.stats.filesScanned.Add(1)
			ext := strings.ToLower(filepath.Ext(name))
			if lang, ok := extLangMap[ext]; ok {
				s.mu.Lock()
				s.langStats[lang]++
				s.mu.Unlock()
			}
			if info, err := entry.Info(); err == nil {
				s.stats.totalBytes.Add(info.Size())
			}
		}
	}

	// Check for project markers
	for _, marker := range knownMarkers {
		if entryNames[marker.Filename] {
			proj := ProjectInfo{
				ID:         s.computeID(dirPath),
				Name:       filepath.Base(dirPath),
				Path:       dirPath,
				Language:   marker.Language,
				Framework:  marker.Framework,
				ProjectType: marker.ProjectType,
				Confidence: marker.Confidence,
				MarkerFile: marker.Filename,
				HasGit:     entryNames[".git"],
				HasReadme:  s.hasAny(entryNames, "README.md", "readme.md", "README", "README.txt"),
				HasLicense: s.hasAny(entryNames, "LICENSE", "LICENSE.md", "LICENCE", "LICENSE.txt"),
				HasTests:   s.hasAny(entryNames, "tests", "test", "spec", "__tests__"),
				HasCI:      s.hasAny(entryNames, ".github", ".gitlab-ci.yml", ".circleci", "Jenkinsfile"),
				Languages:  make(map[string]int),
			}
			if info, err := os.Stat(dirPath); err == nil {
				proj.LastModified = info.ModTime()
			}

			s.mu.Lock()
			s.projects = append(s.projects, proj)
			s.mu.Unlock()
			break // One project per directory
		}
	}
}

func (s *Scanner) hasAny(entries map[string]bool, names ...string) bool {
	for _, n := range names {
		if entries[n] { return true }
	}
	return false
}

func (s *Scanner) dirSize(path string) int64 {
	var total int64
	filepath.WalkDir(path, func(p string, d fs.DirEntry, err error) error {
		if err != nil { return nil }
		if !d.IsDir() {
			if info, err := d.Info(); err == nil {
				total += info.Size()
			}
		}
		return nil
	})
	return total
}

func (s *Scanner) computeID(path string) string {
	hash := sha256.Sum256([]byte(path))
	return hex.EncodeToString(hash[:8])
}

func (s *Scanner) computeFingerprint(p *ProjectInfo) string {
	data := fmt.Sprintf("%s:%s:%s:%d", p.Path, p.Language, p.Framework, p.TotalFiles)
	hash := sha256.Sum256([]byte(data))
	return hex.EncodeToString(hash[:8])
}

func (s *Scanner) computeHealth(p *ProjectInfo) int {
	score := 50
	if p.HasGit { score += 15 }
	if p.HasReadme { score += 10 }
	if p.HasLicense { score += 5 }
	if p.HasTests { score += 10 }
	if p.HasCI { score += 10 }
	if p.Confidence >= 0.9 { score += 5 }

	daysSince := time.Since(p.LastModified).Hours() / 24
	if daysSince <= 7 { score += 10 }
	if daysSince <= 30 { score += 5 }
	if daysSince > 90 { score -= 5 }
	if daysSince > 365 { score -= 10 }

	if score < 0 { score = 0 }
	if score > 100 { score = 100 }
	return score
}

func (s *Scanner) computeStatus(p *ProjectInfo) string {
	days := time.Since(p.LastModified).Hours() / 24
	if days <= 7 { return "active" }
	if days <= 30 { return "recent" }
	if days <= 90 { return "dormant" }
	if days <= 365 { return "archived" }
	return "abandoned"
}

// ============================================================================
// Report Generation
// ============================================================================

// GenerateReport creates a human-readable scan report
func GenerateReport(result ScanResult) string {
	var sb strings.Builder

	sb.WriteString("═══ AXAR Scan Report ═══\n")
	sb.WriteString(fmt.Sprintf("Root: %s\n", result.RootPath))
	sb.WriteString(fmt.Sprintf("Duration: %.1fms\n", result.DurationMs))
	sb.WriteString(fmt.Sprintf("Scanned: %d dirs, %d files\n", result.DirsScanned, result.FilesScanned))
	sb.WriteString(fmt.Sprintf("Total Size: %s\n\n", FormatBytes(result.TotalBytes)))

	sb.WriteString(fmt.Sprintf("Projects Found: %d\n", len(result.Projects)))
	for _, p := range result.Projects {
		icon := map[string]string{
			"active": "●", "recent": "◐", "dormant": "○",
			"archived": "◌", "abandoned": "⊘",
		}[p.Status]
		if icon == "" { icon = "?" }
		fw := ""
		if p.Framework != "" { fw = " (" + p.Framework + ")" }
		sb.WriteString(fmt.Sprintf("  %s %-20s %s%s [%d%%]\n",
			icon, p.Name, p.Language, fw, p.HealthScore))
	}

	if len(result.SpaceItems) > 0 {
		sb.WriteString(fmt.Sprintf("\nSpace Items: %d\n", len(result.SpaceItems)))
		var totalRecoverable int64
		for _, si := range result.SpaceItems {
			totalRecoverable += si.SizeBytes
			sb.WriteString(fmt.Sprintf("  %-15s %10s %s\n",
				si.DirName, FormatBytes(si.SizeBytes),
				func() string { if si.CanRestore { return "✓ restorable" }; return "✗ cache" }()))
		}
		sb.WriteString(fmt.Sprintf("  Total recoverable: %s\n", FormatBytes(totalRecoverable)))
	}

	if len(result.LanguageStats) > 0 {
		sb.WriteString("\nLanguage Distribution:\n")
		type langCount struct{ lang string; count int }
		sorted := make([]langCount, 0)
		total := 0
		for l, c := range result.LanguageStats {
			sorted = append(sorted, langCount{l, c})
			total += c
		}
		sort.Slice(sorted, func(i, j int) bool { return sorted[i].count > sorted[j].count })
		for _, lc := range sorted {
			pct := float64(lc.count) / float64(total) * 100
			barLen := int(math.Round(pct / 5))
			bar := strings.Repeat("█", barLen) + strings.Repeat("░", 20-barLen)
			sb.WriteString(fmt.Sprintf("  %-12s %s %5.1f%%\n", lc.lang, bar, pct))
		}
	}

	if len(result.Errors) > 0 {
		sb.WriteString(fmt.Sprintf("\nErrors: %d\n", len(result.Errors)))
	}

	return sb.String()
}

// FormatBytes formats bytes into human-readable string
func FormatBytes(b int64) string {
	if b < 1024 { return fmt.Sprintf("%d B", b) }
	if b < 1024*1024 { return fmt.Sprintf("%.1f KB", float64(b)/1024) }
	if b < 1024*1024*1024 { return fmt.Sprintf("%.1f MB", float64(b)/1024/1024) }
	return fmt.Sprintf("%.1f GB", float64(b)/1024/1024/1024)
}

// ToJSON serializes scan results to JSON
func ToJSON(result ScanResult) ([]byte, error) {
	return json.MarshalIndent(result, "", "  ")
}

// Ensure unused imports are used
var _ = regexp.Compile
