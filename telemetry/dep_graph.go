// ============================================================================
// AXAR Go Dependency Graph — Package and module dependency analysis
// From PRD.md: "Smart dependency tracking and circular detection"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
	"time"
)

// ============================================================================
// Dependency Kinds
// ============================================================================

type DepKind string

const (
	DepDirect     DepKind = "direct"
	DepTransitive DepKind = "transitive"
	DepDev        DepKind = "dev"
	DepOptional   DepKind = "optional"
	DepPeer       DepKind = "peer"
)

// ============================================================================
// Dependency Node
// ============================================================================

type DepNode struct {
	Name        string            `json:"name"`
	Version     string            `json:"version"`
	Language    string            `json:"language"`
	Path        string            `json:"path"`
	Deps        []string          `json:"deps"`
	DevDeps     []string          `json:"dev_deps,omitempty"`
	Metadata    map[string]string `json:"metadata,omitempty"`
	Size        int64             `json:"size"`
	License     string            `json:"license,omitempty"`
	Deprecated  bool              `json:"deprecated,omitempty"`
	LastUpdated time.Time         `json:"last_updated,omitempty"`
}

func NewDepNode(name, version, language string) *DepNode {
	return &DepNode{
		Name:     name,
		Version:  version,
		Language: language,
		Deps:     make([]string, 0),
		DevDeps:  make([]string, 0),
		Metadata: make(map[string]string),
	}
}

func (n *DepNode) AddDep(dep string) {
	for _, d := range n.Deps {
		if d == dep {
			return
		}
	}
	n.Deps = append(n.Deps, dep)
}

func (n *DepNode) AddDevDep(dep string) {
	for _, d := range n.DevDeps {
		if d == dep {
			return
		}
	}
	n.DevDeps = append(n.DevDeps, dep)
}

func (n *DepNode) AllDeps() []string {
	all := make([]string, 0, len(n.Deps)+len(n.DevDeps))
	all = append(all, n.Deps...)
	all = append(all, n.DevDeps...)
	return all
}

func (n *DepNode) DependsOn(name string) bool {
	for _, d := range n.Deps {
		if d == name {
			return true
		}
	}
	return false
}

func (n *DepNode) TotalDeps() int {
	return len(n.Deps) + len(n.DevDeps)
}

// ============================================================================
// Dependency Graph
// ============================================================================

type DepGraph struct {
	nodes     map[string]*DepNode
	edges     map[string]map[string]DepKind
	nodeOrder []string
}

func NewDepGraph() *DepGraph {
	return &DepGraph{
		nodes:     make(map[string]*DepNode),
		edges:     make(map[string]map[string]DepKind),
		nodeOrder: make([]string, 0),
	}
}

func (g *DepGraph) AddNode(node *DepNode) {
	if _, exists := g.nodes[node.Name]; !exists {
		g.nodes[node.Name] = node
		g.nodeOrder = append(g.nodeOrder, node.Name)
	}
}

func (g *DepGraph) AddEdge(from, to string, kind DepKind) {
	if _, ok := g.edges[from]; !ok {
		g.edges[from] = make(map[string]DepKind)
	}
	g.edges[from][to] = kind
}

func (g *DepGraph) GetNode(name string) *DepNode {
	return g.nodes[name]
}

func (g *DepGraph) HasNode(name string) bool {
	_, ok := g.nodes[name]
	return ok
}

func (g *DepGraph) NodeCount() int {
	return len(g.nodes)
}

func (g *DepGraph) EdgeCount() int {
	total := 0
	for _, targets := range g.edges {
		total += len(targets)
	}
	return total
}

func (g *DepGraph) DirectDeps(name string) []string {
	result := make([]string, 0)
	if edges, ok := g.edges[name]; ok {
		for target := range edges {
			result = append(result, target)
		}
	}
	sort.Strings(result)
	return result
}

func (g *DepGraph) Dependents(name string) []string {
	result := make([]string, 0)
	for from, targets := range g.edges {
		for target := range targets {
			if target == name {
				result = append(result, from)
			}
		}
	}
	sort.Strings(result)
	return result
}

func (g *DepGraph) TransitiveDeps(name string) []string {
	visited := make(map[string]bool)
	var dfs func(n string)
	dfs = func(n string) {
		if visited[n] {
			return
		}
		visited[n] = true
		for _, dep := range g.DirectDeps(n) {
			dfs(dep)
		}
	}
	dfs(name)
	delete(visited, name)
	result := make([]string, 0, len(visited))
	for dep := range visited {
		result = append(result, dep)
	}
	sort.Strings(result)
	return result
}

// ============================================================================
// Cycle Detection — Detect circular dependencies
// ============================================================================

func (g *DepGraph) DetectCycles() [][]string {
	var cycles [][]string
	visited := make(map[string]bool)
	inStack := make(map[string]bool)
	path := make([]string, 0)

	var dfs func(node string)
	dfs = func(node string) {
		visited[node] = true
		inStack[node] = true
		path = append(path, node)

		for _, dep := range g.DirectDeps(node) {
			if !visited[dep] {
				dfs(dep)
			} else if inStack[dep] {
				// Found cycle — extract it
				cycleStart := -1
				for i, p := range path {
					if p == dep {
						cycleStart = i
						break
					}
				}
				if cycleStart >= 0 {
					cycle := make([]string, len(path)-cycleStart)
					copy(cycle, path[cycleStart:])
					cycles = append(cycles, cycle)
				}
			}
		}

		path = path[:len(path)-1]
		inStack[node] = false
	}

	for name := range g.nodes {
		if !visited[name] {
			dfs(name)
		}
	}
	return cycles
}

// ============================================================================
// Topological Sort
// ============================================================================

func (g *DepGraph) TopologicalSort() ([]string, error) {
	inDegree := make(map[string]int)
	for name := range g.nodes {
		inDegree[name] = 0
	}
	for from, targets := range g.edges {
		_ = from
		for target := range targets {
			inDegree[target]++
		}
	}
	queue := make([]string, 0)
	for name, degree := range inDegree {
		if degree == 0 {
			queue = append(queue, name)
		}
	}
	sort.Strings(queue)
	var result []string
	for len(queue) > 0 {
		node := queue[0]
		queue = queue[1:]
		result = append(result, node)
		for _, dep := range g.DirectDeps(node) {
			inDegree[dep]--
			if inDegree[dep] == 0 {
				queue = append(queue, dep)
			}
		}
	}
	if len(result) != len(g.nodes) {
		return result, fmt.Errorf("cycle detected: sorted %d of %d nodes", len(result), len(g.nodes))
	}
	return result, nil
}

// ============================================================================
// Graph Analysis
// ============================================================================

type GraphStats struct {
	TotalNodes     int                `json:"total_nodes"`
	TotalEdges     int                `json:"total_edges"`
	AvgDeps        float64            `json:"avg_deps"`
	MaxDeps        int                `json:"max_deps"`
	MaxDepsNode    string             `json:"max_deps_node"`
	Roots          []string           `json:"roots"`
	Leaves         []string           `json:"leaves"`
	CycleCount     int                `json:"cycle_count"`
	MostDepended   string             `json:"most_depended"`
	ByLanguage     map[string]int     `json:"by_language"`
	DeprecatedDeps []string           `json:"deprecated_deps,omitempty"`
}

func (g *DepGraph) Analyze() GraphStats {
	stats := GraphStats{
		TotalNodes: g.NodeCount(),
		TotalEdges: g.EdgeCount(),
		ByLanguage: make(map[string]int),
	}
	roots := make([]string, 0)
	leaves := make([]string, 0)
	maxDeps := 0
	dependentCount := make(map[string]int)
	totalDeps := 0

	for name, node := range g.nodes {
		deps := g.DirectDeps(name)
		totalDeps += len(deps)
		if len(deps) > maxDeps {
			maxDeps = len(deps)
			stats.MaxDepsNode = name
		}
		if len(deps) == 0 {
			leaves = append(leaves, name)
		}
		if len(g.Dependents(name)) == 0 {
			roots = append(roots, name)
		}
		for _, dep := range deps {
			dependentCount[dep]++
		}
		if node.Language != "" {
			stats.ByLanguage[node.Language]++
		}
		if node.Deprecated {
			stats.DeprecatedDeps = append(stats.DeprecatedDeps, name)
		}
	}

	sort.Strings(roots)
	sort.Strings(leaves)
	stats.Roots = roots
	stats.Leaves = leaves
	stats.MaxDeps = maxDeps

	if stats.TotalNodes > 0 {
		stats.AvgDeps = float64(totalDeps) / float64(stats.TotalNodes)
	}

	maxDep := 0
	for name, count := range dependentCount {
		if count > maxDep {
			maxDep = count
			stats.MostDepended = name
		}
	}

	cycles := g.DetectCycles()
	stats.CycleCount = len(cycles)

	return stats
}

// ============================================================================
// Report
// ============================================================================

func FormatDepReport(g *DepGraph) string {
	stats := g.Analyze()
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════════\n")
	sb.WriteString("         AXAR DEPENDENCY GRAPH REPORT\n")
	sb.WriteString("═══════════════════════════════════════════════\n\n")

	sb.WriteString(fmt.Sprintf("  Packages:     %d\n", stats.TotalNodes))
	sb.WriteString(fmt.Sprintf("  Dependencies: %d\n", stats.TotalEdges))
	sb.WriteString(fmt.Sprintf("  Avg Deps:     %.1f\n", stats.AvgDeps))
	sb.WriteString(fmt.Sprintf("  Max Deps:     %d (%s)\n", stats.MaxDeps, stats.MaxDepsNode))
	sb.WriteString(fmt.Sprintf("  Cycles:       %d\n\n", stats.CycleCount))

	if len(stats.ByLanguage) > 0 {
		sb.WriteString("  ── By Language ──────────────────────────\n")
		for lang, count := range stats.ByLanguage {
			sb.WriteString(fmt.Sprintf("    %-10s %d\n", lang, count))
		}
		sb.WriteString("\n")
	}

	if len(stats.Roots) > 0 {
		sb.WriteString("  ── Root Packages (no dependents) ────────\n")
		for _, r := range stats.Roots {
			sb.WriteString(fmt.Sprintf("    📦 %s\n", r))
		}
		sb.WriteString("\n")
	}

	if len(stats.Leaves) > 0 {
		sb.WriteString("  ── Leaf Packages (no dependencies) ─────\n")
		for _, l := range stats.Leaves {
			sb.WriteString(fmt.Sprintf("    🍃 %s\n", l))
		}
		sb.WriteString("\n")
	}

	if stats.MostDepended != "" {
		sb.WriteString(fmt.Sprintf("  Most Depended: 🏆 %s\n\n", stats.MostDepended))
	}

	if len(stats.DeprecatedDeps) > 0 {
		sb.WriteString("  ── Deprecated ⚠️ ───────────────────────\n")
		for _, d := range stats.DeprecatedDeps {
			sb.WriteString(fmt.Sprintf("    ⚠️  %s\n", d))
		}
		sb.WriteString("\n")
	}

	sb.WriteString("═══════════════════════════════════════════════\n")
	return sb.String()
}

func FormatDepJSON(g *DepGraph) (string, error) {
	stats := g.Analyze()
	data, err := json.MarshalIndent(stats, "", "  ")
	if err != nil {
		return "", err
	}
	return string(data), nil
}
