// ============================================================================
// AXAR Go Service Registry — Service discovery, routing, and load balancing
// From PRD.md: "Service registry for microservice communication"
// the character of your code. the character of you.
// ============================================================================

package telemetry

import (
	"fmt"
	"math/rand"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Instance Health
// ============================================================================

type InstanceHealth int

const (
	InstHealthy    InstanceHealth = iota
	InstDegraded
	InstUnhealthy
	InstUnknown
)

func (h InstanceHealth) String() string {
	names := [...]string{"healthy", "degraded", "unhealthy", "unknown"}
	if int(h) < len(names) { return names[h] }
	return "unknown"
}

func (h InstanceHealth) Emoji() string {
	emojis := [...]string{"🟢", "🟡", "🔴", "⚪"}
	if int(h) < len(emojis) { return emojis[h] }
	return "❓"
}

// ============================================================================
// Balance Strategy
// ============================================================================

type BalanceStrategy int

const (
	BalRoundRobin   BalanceStrategy = iota
	BalRandom
	BalLeastConn
	BalWeighted
)

func (s BalanceStrategy) String() string {
	names := [...]string{"round_robin", "random", "least_conn", "weighted"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

// ============================================================================
// Service Endpoint
// ============================================================================

type ServiceEndpoint struct {
	ID       string
	Host     string
	Port     int
	Health   InstanceHealth
	Weight   int
	Active   int
	Reqs     int64
	Fails    int64
	AvgMs    float64
	LastPing time.Time
	Labels   map[string]string
	mu       sync.Mutex
}

func NewServiceEndpoint(id, host string, port int) *ServiceEndpoint {
	return &ServiceEndpoint{
		ID:     id,
		Host:   host,
		Port:   port,
		Health: InstHealthy,
		Weight: 100,
		Labels: make(map[string]string),
	}
}

func (ep *ServiceEndpoint) Addr() string {
	return fmt.Sprintf("%s:%d", ep.Host, ep.Port)
}

func (ep *ServiceEndpoint) RecordCall(latMs float64, failed bool) {
	ep.mu.Lock()
	defer ep.mu.Unlock()
	ep.Reqs++
	if failed { ep.Fails++ }
	ep.AvgMs = (ep.AvgMs*float64(ep.Reqs-1) + latMs) / float64(ep.Reqs)
}

func (ep *ServiceEndpoint) FailRate() float64 {
	if ep.Reqs == 0 { return 0 }
	return float64(ep.Fails) / float64(ep.Reqs) * 100
}

func (ep *ServiceEndpoint) Up() bool {
	return ep.Health == InstHealthy || ep.Health == InstDegraded
}

// ============================================================================
// Service Entry
// ============================================================================

type ServiceEntry struct {
	Name      string
	Ver       string
	Endpoints []*ServiceEndpoint
	Strategy  BalanceStrategy
	rrIdx     int
	mu        sync.Mutex
}

func NewServiceEntry(name, ver string, strategy BalanceStrategy) *ServiceEntry {
	return &ServiceEntry{
		Name:      name,
		Ver:       ver,
		Endpoints: make([]*ServiceEndpoint, 0),
		Strategy:  strategy,
	}
}

func (se *ServiceEntry) AddEndpoint(ep *ServiceEndpoint) {
	se.mu.Lock()
	defer se.mu.Unlock()
	se.Endpoints = append(se.Endpoints, ep)
}

func (se *ServiceEntry) RemoveEndpoint(id string) bool {
	se.mu.Lock()
	defer se.mu.Unlock()
	for i, ep := range se.Endpoints {
		if ep.ID == id {
			se.Endpoints = append(se.Endpoints[:i], se.Endpoints[i+1:]...)
			return true
		}
	}
	return false
}

func (se *ServiceEntry) Available() []*ServiceEndpoint {
	se.mu.Lock()
	defer se.mu.Unlock()
	avail := make([]*ServiceEndpoint, 0)
	for _, ep := range se.Endpoints {
		if ep.Up() { avail = append(avail, ep) }
	}
	return avail
}

func (se *ServiceEntry) Pick() *ServiceEndpoint {
	avail := se.Available()
	if len(avail) == 0 { return nil }
	se.mu.Lock()
	defer se.mu.Unlock()

	switch se.Strategy {
	case BalRoundRobin:
		se.rrIdx = (se.rrIdx + 1) % len(avail)
		return avail[se.rrIdx]
	case BalRandom:
		return avail[rand.Intn(len(avail))]
	case BalLeastConn:
		best := avail[0]
		for _, ep := range avail[1:] {
			if ep.Active < best.Active { best = ep }
		}
		return best
	case BalWeighted:
		tw := 0
		for _, ep := range avail { tw += ep.Weight }
		r := rand.Intn(tw + 1)
		for _, ep := range avail {
			r -= ep.Weight
			if r <= 0 { return ep }
		}
		return avail[0]
	}
	return avail[0]
}

func (se *ServiceEntry) HealthyCount() int {
	c := 0
	for _, ep := range se.Endpoints { if ep.Health == InstHealthy { c++ } }
	return c
}

func (se *ServiceEntry) Total() int { return len(se.Endpoints) }

// ============================================================================
// Route Binding
// ============================================================================

type RouteBinding struct {
	Path    string
	Method  string
	Service string
	Active  bool
}

// ============================================================================
// Service Registry
// ============================================================================

type ServiceRegistry struct {
	mu       sync.RWMutex
	entries  map[string]*ServiceEntry
	bindings []*RouteBinding
	created  time.Time
}

func NewServiceRegistry() *ServiceRegistry {
	return &ServiceRegistry{
		entries:  make(map[string]*ServiceEntry),
		bindings: make([]*RouteBinding, 0),
		created:  time.Now(),
	}
}

func (sr *ServiceRegistry) Register(entry *ServiceEntry) {
	sr.mu.Lock()
	defer sr.mu.Unlock()
	sr.entries[entry.Name] = entry
}

func (sr *ServiceRegistry) Lookup(name string) *ServiceEntry {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	return sr.entries[name]
}

func (sr *ServiceRegistry) Bind(binding *RouteBinding) {
	sr.mu.Lock()
	defer sr.mu.Unlock()
	sr.bindings = append(sr.bindings, binding)
}

func (sr *ServiceRegistry) Resolve(path, method string) *ServiceEndpoint {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	for _, b := range sr.bindings {
		if b.Path == path && b.Method == method && b.Active {
			if entry, ok := sr.entries[b.Service]; ok {
				return entry.Pick()
			}
		}
	}
	return nil
}

func (sr *ServiceRegistry) Names() []string {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	names := make([]string, 0, len(sr.entries))
	for n := range sr.entries { names = append(names, n) }
	return names
}

type RegistryStats struct {
	Services  int
	Endpoints int
	Healthy   int
	Routes    int
	Uptime    time.Duration
}

func (sr *ServiceRegistry) Stats() RegistryStats {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	stats := RegistryStats{
		Services: len(sr.entries),
		Routes:   len(sr.bindings),
		Uptime:   time.Since(sr.created),
	}
	for _, e := range sr.entries {
		stats.Endpoints += e.Total()
		stats.Healthy += e.HealthyCount()
	}
	return stats
}

func FormatRegistryReport(sr *ServiceRegistry) string {
	st := sr.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR SERVICE REGISTRY REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Services:   %d\n", st.Services))
	sb.WriteString(fmt.Sprintf("  Endpoints:  %d\n", st.Endpoints))
	sb.WriteString(fmt.Sprintf("  Healthy:    %d\n", st.Healthy))
	sb.WriteString(fmt.Sprintf("  Routes:     %d\n\n", st.Routes))

	sr.mu.RLock()
	for _, entry := range sr.entries {
		sb.WriteString(fmt.Sprintf("  📡 %-20s v%s  %s  %d/%d healthy\n",
			entry.Name, entry.Ver, entry.Strategy, entry.HealthyCount(), entry.Total()))
		for _, ep := range entry.Endpoints {
			sb.WriteString(fmt.Sprintf("     %s %-15s  reqs=%d  fail=%.1f%%  avg=%.1fms\n",
				ep.Health.Emoji(), ep.Addr(), ep.Reqs, ep.FailRate(), ep.AvgMs))
		}
	}
	sr.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
