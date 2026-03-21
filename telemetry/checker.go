// ============================================================================
// AXAR Go Runtime Version Checker — Detect and check runtime versions
// From PRD.md: "Runtime/SDK version checking with smart update suggestions"
// the character of your code. the character of you.
// ============================================================================

package checker

import (
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Runtime Definition
// ============================================================================

// Runtime represents a known runtime/SDK/tool that can be detected
type Runtime struct {
	Name           string   `json:"name"`
	DisplayName    string   `json:"display_name"`
	Category       string   `json:"category"`
	VersionCmd     string   `json:"version_cmd"`
	VersionArgs    []string `json:"version_args"`
	VersionRegex   string   `json:"version_regex"`
	UpdateCommand  string   `json:"update_command,omitempty"`
	Homepage       string   `json:"homepage,omitempty"`
	PackageManager string   `json:"package_manager,omitempty"`
}

// DetectedRuntime is a runtime found on the system
type DetectedRuntime struct {
	Runtime        Runtime   `json:"runtime"`
	CurrentVersion string    `json:"current_version"`
	LatestVersion  string    `json:"latest_version,omitempty"`
	IsOutdated     bool      `json:"is_outdated"`
	DetectedAt     time.Time `json:"detected_at"`
	DetectionMs    float64   `json:"detection_ms"`
	Error          string    `json:"error,omitempty"`
}

// SemVer represents a parsed semantic version
type SemVer struct {
	Major      int    `json:"major"`
	Minor      int    `json:"minor"`
	Patch      int    `json:"patch"`
	Prerelease string `json:"prerelease,omitempty"`
	Build      string `json:"build,omitempty"`
	Raw        string `json:"raw"`
}

// ParseSemVer parses a version string into SemVer components
func ParseSemVer(version string) (SemVer, error) {
	v := strings.TrimPrefix(version, "v")
	sv := SemVer{Raw: version}

	// Handle prerelease
	if idx := strings.Index(v, "-"); idx >= 0 {
		sv.Prerelease = v[idx+1:]
		v = v[:idx]
	}

	// Handle build metadata
	if idx := strings.Index(v, "+"); idx >= 0 {
		sv.Build = v[idx+1:]
		v = v[:idx]
	}

	parts := strings.Split(v, ".")
	if len(parts) < 1 {
		return sv, fmt.Errorf("invalid version: %s", version)
	}

	var err error
	sv.Major, err = strconv.Atoi(parts[0])
	if err != nil {
		return sv, fmt.Errorf("invalid major version: %s", parts[0])
	}

	if len(parts) >= 2 {
		sv.Minor, err = strconv.Atoi(parts[1])
		if err != nil {
			return sv, fmt.Errorf("invalid minor version: %s", parts[1])
		}
	}

	if len(parts) >= 3 {
		sv.Patch, err = strconv.Atoi(parts[2])
		if err != nil {
			return sv, fmt.Errorf("invalid patch version: %s", parts[2])
		}
	}

	return sv, nil
}

// Compare returns -1, 0, or 1 comparing two SemVer values
func (s SemVer) Compare(other SemVer) int {
	if s.Major != other.Major {
		if s.Major < other.Major { return -1 }
		return 1
	}
	if s.Minor != other.Minor {
		if s.Minor < other.Minor { return -1 }
		return 1
	}
	if s.Patch != other.Patch {
		if s.Patch < other.Patch { return -1 }
		return 1
	}
	// Prerelease versions have lower precedence than release
	if s.Prerelease != "" && other.Prerelease == "" { return -1 }
	if s.Prerelease == "" && other.Prerelease != "" { return 1 }
	return strings.Compare(s.Prerelease, other.Prerelease)
}

func (s SemVer) String() string {
	base := fmt.Sprintf("%d.%d.%d", s.Major, s.Minor, s.Patch)
	if s.Prerelease != "" { base += "-" + s.Prerelease }
	if s.Build != "" { base += "+" + s.Build }
	return base
}

func (s SemVer) IsPrerelease() bool { return s.Prerelease != "" }

func (s SemVer) MajorMinor() string {
	return fmt.Sprintf("%d.%d", s.Major, s.Minor)
}

// ============================================================================
// Known Runtimes Registry
// ============================================================================

// KnownRuntimes returns all runtimes AXAR can detect
func KnownRuntimes() []Runtime {
	return []Runtime{
		{
			Name: "node", DisplayName: "Node.js", Category: "runtime",
			VersionCmd: "node", VersionArgs: []string{"--version"},
			VersionRegex: `v?(\d+\.\d+\.\d+)`,
			UpdateCommand: "nvm install --lts", Homepage: "https://nodejs.org",
		},
		{
			Name: "python", DisplayName: "Python", Category: "runtime",
			VersionCmd: "python", VersionArgs: []string{"--version"},
			VersionRegex: `Python (\d+\.\d+\.\d+)`,
			UpdateCommand: "pyenv install", Homepage: "https://python.org",
		},
		{
			Name: "go", DisplayName: "Go", Category: "runtime",
			VersionCmd: "go", VersionArgs: []string{"version"},
			VersionRegex: `go(\d+\.\d+\.\d+)`,
			Homepage: "https://go.dev",
		},
		{
			Name: "rust", DisplayName: "Rust", Category: "runtime",
			VersionCmd: "rustc", VersionArgs: []string{"--version"},
			VersionRegex: `rustc (\d+\.\d+\.\d+)`,
			UpdateCommand: "rustup update", Homepage: "https://rust-lang.org",
		},
		{
			Name: "zig", DisplayName: "Zig", Category: "runtime",
			VersionCmd: "zig", VersionArgs: []string{"version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
			Homepage: "https://ziglang.org",
		},
		{
			Name: "java", DisplayName: "Java", Category: "runtime",
			VersionCmd: "java", VersionArgs: []string{"-version"},
			VersionRegex: `"(\d+\.\d+\.\d+)"`,
			Homepage: "https://adoptium.net",
		},
		{
			Name: "ruby", DisplayName: "Ruby", Category: "runtime",
			VersionCmd: "ruby", VersionArgs: []string{"--version"},
			VersionRegex: `ruby (\d+\.\d+\.\d+)`,
			UpdateCommand: "rbenv install", Homepage: "https://ruby-lang.org",
		},
		{
			Name: "dotnet", DisplayName: ".NET", Category: "runtime",
			VersionCmd: "dotnet", VersionArgs: []string{"--version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
			Homepage: "https://dot.net",
		},
		{
			Name: "php", DisplayName: "PHP", Category: "runtime",
			VersionCmd: "php", VersionArgs: []string{"--version"},
			VersionRegex: `PHP (\d+\.\d+\.\d+)`,
			Homepage: "https://php.net",
		},
		{
			Name: "swift", DisplayName: "Swift", Category: "runtime",
			VersionCmd: "swift", VersionArgs: []string{"--version"},
			VersionRegex: `Swift version (\d+\.\d+\.\d+)`,
			Homepage: "https://swift.org",
		},
		{
			Name: "kotlin", DisplayName: "Kotlin", Category: "runtime",
			VersionCmd: "kotlin", VersionArgs: []string{"-version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
			Homepage: "https://kotlinlang.org",
		},
		{
			Name: "dart", DisplayName: "Dart", Category: "runtime",
			VersionCmd: "dart", VersionArgs: []string{"--version"},
			VersionRegex: `Dart SDK version: (\d+\.\d+\.\d+)`,
			Homepage: "https://dart.dev",
		},
		// Package managers
		{
			Name: "npm", DisplayName: "npm", Category: "package_manager",
			VersionCmd: "npm", VersionArgs: []string{"--version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
		},
		{
			Name: "yarn", DisplayName: "Yarn", Category: "package_manager",
			VersionCmd: "yarn", VersionArgs: []string{"--version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
		},
		{
			Name: "pnpm", DisplayName: "pnpm", Category: "package_manager",
			VersionCmd: "pnpm", VersionArgs: []string{"--version"},
			VersionRegex: `(\d+\.\d+\.\d+)`,
		},
		{
			Name: "pip", DisplayName: "pip", Category: "package_manager",
			VersionCmd: "pip", VersionArgs: []string{"--version"},
			VersionRegex: `pip (\d+\.\d+\.\d+)`,
		},
		{
			Name: "cargo", DisplayName: "Cargo", Category: "package_manager",
			VersionCmd: "cargo", VersionArgs: []string{"--version"},
			VersionRegex: `cargo (\d+\.\d+\.\d+)`,
		},
		{
			Name: "composer", DisplayName: "Composer", Category: "package_manager",
			VersionCmd: "composer", VersionArgs: []string{"--version"},
			VersionRegex: `Composer version (\d+\.\d+\.\d+)`,
		},
		// Tools
		{
			Name: "git", DisplayName: "Git", Category: "tool",
			VersionCmd: "git", VersionArgs: []string{"--version"},
			VersionRegex: `git version (\d+\.\d+\.\d+)`,
		},
		{
			Name: "docker", DisplayName: "Docker", Category: "tool",
			VersionCmd: "docker", VersionArgs: []string{"--version"},
			VersionRegex: `Docker version (\d+\.\d+\.\d+)`,
		},
		{
			Name: "kubectl", DisplayName: "kubectl", Category: "tool",
			VersionCmd: "kubectl", VersionArgs: []string{"version", "--client", "--short"},
			VersionRegex: `v(\d+\.\d+\.\d+)`,
		},
	}
}

// ============================================================================
// Version Checker
// ============================================================================

// VersionChecker detects and checks runtime versions
type VersionChecker struct {
	mu         sync.Mutex
	runtimes   []Runtime
	results    []DetectedRuntime
	timeout    time.Duration
	maxWorkers int
}

// NewVersionChecker creates a new checker with default settings
func NewVersionChecker() *VersionChecker {
	return &VersionChecker{
		runtimes:   KnownRuntimes(),
		results:    make([]DetectedRuntime, 0),
		timeout:    5 * time.Second,
		maxWorkers: runtime.NumCPU(),
	}
}

// DetectAll runs version detection for all known runtimes concurrently
func (vc *VersionChecker) DetectAll(ctx context.Context) []DetectedRuntime {
	var wg sync.WaitGroup
	results := make([]DetectedRuntime, len(vc.runtimes))

	sem := make(chan struct{}, vc.maxWorkers)

	for i, rt := range vc.runtimes {
		wg.Add(1)
		go func(idx int, rt Runtime) {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()

			results[idx] = vc.detectOne(ctx, rt)
		}(i, rt)
	}

	wg.Wait()

	// Filter out failed detections
	var detected []DetectedRuntime
	for _, r := range results {
		if r.CurrentVersion != "" {
			detected = append(detected, r)
		}
	}

	sort.Slice(detected, func(i, j int) bool {
		if detected[i].Runtime.Category != detected[j].Runtime.Category {
			return detected[i].Runtime.Category < detected[j].Runtime.Category
		}
		return detected[i].Runtime.DisplayName < detected[j].Runtime.DisplayName
	})

	vc.mu.Lock()
	vc.results = detected
	vc.mu.Unlock()

	return detected
}

// detectOne detects a single runtime version
func (vc *VersionChecker) detectOne(ctx context.Context, rt Runtime) DetectedRuntime {
	start := time.Now()
	result := DetectedRuntime{
		Runtime:    rt,
		DetectedAt: start,
	}

	cmdCtx, cancel := context.WithTimeout(ctx, vc.timeout)
	defer cancel()

	cmd := exec.CommandContext(cmdCtx, rt.VersionCmd, rt.VersionArgs...)
	output, err := cmd.CombinedOutput()
	result.DetectionMs = float64(time.Since(start).Microseconds()) / 1000.0

	if err != nil {
		result.Error = err.Error()
		return result
	}

	// Extract version using regex
	re, err := regexp.Compile(rt.VersionRegex)
	if err != nil {
		result.Error = fmt.Sprintf("invalid regex: %s", err)
		return result
	}

	matches := re.FindStringSubmatch(string(output))
	if len(matches) >= 2 {
		result.CurrentVersion = matches[1]
	} else {
		result.Error = "version not found in output"
	}

	return result
}

// DetectByName detects a specific runtime by name
func (vc *VersionChecker) DetectByName(ctx context.Context, name string) (DetectedRuntime, bool) {
	for _, rt := range vc.runtimes {
		if rt.Name == name {
			result := vc.detectOne(ctx, rt)
			return result, result.CurrentVersion != ""
		}
	}
	return DetectedRuntime{}, false
}

// GetResults returns the last detection results
func (vc *VersionChecker) GetResults() []DetectedRuntime {
	vc.mu.Lock()
	defer vc.mu.Unlock()
	result := make([]DetectedRuntime, len(vc.results))
	copy(result, vc.results)
	return result
}

// Categorized returns results grouped by category
func (vc *VersionChecker) Categorized() map[string][]DetectedRuntime {
	vc.mu.Lock()
	defer vc.mu.Unlock()

	categories := make(map[string][]DetectedRuntime)
	for _, r := range vc.results {
		categories[r.Runtime.Category] = append(
			categories[r.Runtime.Category], r,
		)
	}
	return categories
}

// Summary returns a text summary of detected runtimes
func (vc *VersionChecker) Summary() string {
	vc.mu.Lock()
	defer vc.mu.Unlock()

	if len(vc.results) == 0 {
		return "No runtimes detected"
	}

	var sb strings.Builder
	sb.WriteString(fmt.Sprintf("Detected %d runtimes:\n", len(vc.results)))

	currentCategory := ""
	for _, r := range vc.results {
		if r.Runtime.Category != currentCategory {
			currentCategory = r.Runtime.Category
			sb.WriteString(fmt.Sprintf("\n  %s:\n", strings.Title(currentCategory)))
		}
		status := "✓"
		if r.IsOutdated { status = "↑" }
		sb.WriteString(fmt.Sprintf("    %s %s %s (%.1fms)\n",
			status, r.Runtime.DisplayName, r.CurrentVersion, r.DetectionMs))
	}

	return sb.String()
}

// ToJSON serializes results to JSON
func (vc *VersionChecker) ToJSON() ([]byte, error) {
	vc.mu.Lock()
	defer vc.mu.Unlock()
	return json.MarshalIndent(vc.results, "", "  ")
}

// ============================================================================
// Version Comparison Utilities
// ============================================================================

// CompareVersions compares two version strings
func CompareVersions(a, b string) (int, error) {
	va, err := ParseSemVer(a)
	if err != nil { return 0, err }
	vb, err := ParseSemVer(b)
	if err != nil { return 0, err }
	return va.Compare(vb), nil
}

// IsVersionSatisfied checks if version satisfies a constraint
// Supports: ">=1.0.0", ">1.0.0", "=1.0.0", "~1.0.0" (patch-level), "^1.0.0" (minor-level)
func IsVersionSatisfied(version, constraint string) (bool, error) {
	constraint = strings.TrimSpace(constraint)

	var op string
	var target string

	if strings.HasPrefix(constraint, ">=") {
		op = ">="
		target = strings.TrimPrefix(constraint, ">=")
	} else if strings.HasPrefix(constraint, "<=") {
		op = "<="
		target = strings.TrimPrefix(constraint, "<=")
	} else if strings.HasPrefix(constraint, ">") {
		op = ">"
		target = strings.TrimPrefix(constraint, ">")
	} else if strings.HasPrefix(constraint, "<") {
		op = "<"
		target = strings.TrimPrefix(constraint, "<")
	} else if strings.HasPrefix(constraint, "~") {
		op = "~"
		target = strings.TrimPrefix(constraint, "~")
	} else if strings.HasPrefix(constraint, "^") {
		op = "^"
		target = strings.TrimPrefix(constraint, "^")
	} else if strings.HasPrefix(constraint, "=") {
		op = "="
		target = strings.TrimPrefix(constraint, "=")
	} else {
		op = "="
		target = constraint
	}

	v, err := ParseSemVer(version)
	if err != nil { return false, err }
	t, err := ParseSemVer(strings.TrimSpace(target))
	if err != nil { return false, err }

	cmp := v.Compare(t)

	switch op {
	case "=":
		return cmp == 0, nil
	case ">":
		return cmp > 0, nil
	case ">=":
		return cmp >= 0, nil
	case "<":
		return cmp < 0, nil
	case "<=":
		return cmp <= 0, nil
	case "~":
		// Tilde: allows patch level changes (same major.minor)
		return v.Major == t.Major && v.Minor == t.Minor && v.Patch >= t.Patch, nil
	case "^":
		// Caret: allows minor level changes (same major)
		if t.Major == 0 {
			return v.Major == 0 && v.Minor == t.Minor && v.Patch >= t.Patch, nil
		}
		return v.Major == t.Major && (v.Minor > t.Minor || (v.Minor == t.Minor && v.Patch >= t.Patch)), nil
	}

	return false, fmt.Errorf("unknown operator: %s", op)
}

// VersionDiff describes the difference between two versions
type VersionDiff struct {
	From       SemVer `json:"from"`
	To         SemVer `json:"to"`
	Type       string `json:"type"` // "major", "minor", "patch", "none"
	Urgency    string `json:"urgency"` // "critical", "recommended", "optional"
	MajorDelta int    `json:"major_delta"`
	MinorDelta int    `json:"minor_delta"`
	PatchDelta int    `json:"patch_delta"`
}

// DiffVersions computes the difference between two versions
func DiffVersions(from, to string) (VersionDiff, error) {
	vFrom, err := ParseSemVer(from)
	if err != nil { return VersionDiff{}, err }
	vTo, err := ParseSemVer(to)
	if err != nil { return VersionDiff{}, err }

	diff := VersionDiff{
		From:       vFrom,
		To:         vTo,
		MajorDelta: vTo.Major - vFrom.Major,
		MinorDelta: vTo.Minor - vFrom.Minor,
		PatchDelta: vTo.Patch - vFrom.Patch,
	}

	if diff.MajorDelta > 0 {
		diff.Type = "major"
		diff.Urgency = "critical"
	} else if diff.MinorDelta > 0 {
		diff.Type = "minor"
		diff.Urgency = "recommended"
	} else if diff.PatchDelta > 0 {
		diff.Type = "patch"
		diff.Urgency = "optional"
	} else {
		diff.Type = "none"
		diff.Urgency = "none"
	}

	return diff, nil
}

// Ensure unused imports are used
var _ = strings.Title
