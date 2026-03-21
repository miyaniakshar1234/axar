// ============================================================================
// AXAR Go Service Mesh — Service discovery and request routing
// From PRD.md: "Microservice communication layer for distributed AXAR"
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
// Service Status
// ============================================================================

type ServiceStatus int

const (
	ServiceUp      ServiceStatus = iota
	ServiceDown
	ServiceDraining
	ServiceStarting
	ServiceUnknown
)

func (s ServiceStatus) String() string {
	names := [...]string{"up", "down", "draining", "starting", "unknown"}
	if int(s) < len(names) {
		return names[s]
	}
	return "unknown"
}

func (s ServiceStatus) Emoji() string {
	emojis := [...]string{"🟢", "🔴", "🟡", "🔵", "⚪"}
	if int(s) < len(emojis) {
		return emojis[s]
	}
	return "⚪"
}

// ============================================================================
// Service Instance
// ============================================================================

type ServiceInstance struct {
	ID          string
	ServiceName string
	Host        string
	Port        int
	Status      ServiceStatus
	Weight      int
	Version     string
	Region      string
	Zone        string
	Metadata    map[string]string
	RegisteredAt time.Time
	LastHeartbeat time.Time
	RequestCount int64
	ErrorCount   int64
	ResponseTimeMs float64
}

func NewServiceInstance(id, name, host string, port int) *ServiceInstance {
	return &ServiceInstance{
		ID:            id,
		ServiceName:   name,
		Host:          host,
		Port:          port,
		Status:        ServiceStarting,
		Weight:        100,
		Version:       "1.0.0",
		Metadata:      make(map[string]string),
		RegisteredAt:  time.Now(),
		LastHeartbeat: time.Now(),
	}
}

func (si *ServiceInstance) Address() string {
	return fmt.Sprintf("%s:%d", si.Host, si.Port)
}

func (si *ServiceInstance) IsHealthy() bool {
	return si.Status == ServiceUp && time.Since(si.LastHeartbeat) < 30*time.Second
}

func (si *ServiceInstance) Heartbeat() {
	si.LastHeartbeat = time.Now()
	if si.Status == ServiceStarting {
		si.Status = ServiceUp
	}
}

func (si *ServiceInstance) RecordRequest(responseMs float64, isError bool) {
	si.RequestCount++
	if isError {
		si.ErrorCount++
	}
	// Running average
	alpha := 0.1
	si.ResponseTimeMs = si.ResponseTimeMs*(1-alpha) + responseMs*alpha
}

func (si *ServiceInstance) ErrorRate() float64 {
	if si.RequestCount == 0 {
		return 0
	}
	return float64(si.ErrorCount) / float64(si.RequestCount)
}

func (si *ServiceInstance) Score() float64 {
	// Higher is better
	score := float64(si.Weight)
	score *= (1.0 - si.ErrorRate())
	if si.ResponseTimeMs > 0 {
		score /= (si.ResponseTimeMs / 100.0)
	}
	return score
}

// ============================================================================
// Load Balancer Strategy
// ============================================================================

type LBStrategy int

const (
	LBRoundRobin LBStrategy = iota
	LBRandom
	LBWeighted
	LBLeastConn
	LBPowerOfTwo
)

func (s LBStrategy) String() string {
	names := [...]string{"round_robin", "random", "weighted", "least_conn", "power_of_two"}
	if int(s) < len(names) {
		return names[s]
	}
	return "unknown"
}

// ============================================================================
// Service Registry
// ============================================================================

type ServiceRegistry struct {
	mu        sync.RWMutex
	services  map[string][]*ServiceInstance
	strategy  LBStrategy
	rrCounters map[string]int
	lookups   int64
	registers int64
}

func NewServiceRegistry(strategy LBStrategy) *ServiceRegistry {
	return &ServiceRegistry{
		services:   make(map[string][]*ServiceInstance),
		strategy:   strategy,
		rrCounters: make(map[string]int),
	}
}

func (sr *ServiceRegistry) Register(instance *ServiceInstance) {
	sr.mu.Lock()
	defer sr.mu.Unlock()

	instances := sr.services[instance.ServiceName]
	for _, existing := range instances {
		if existing.ID == instance.ID {
			existing.Status = instance.Status
			existing.LastHeartbeat = time.Now()
			return
		}
	}
	sr.services[instance.ServiceName] = append(instances, instance)
	sr.registers++
}

func (sr *ServiceRegistry) Deregister(serviceID string) {
	sr.mu.Lock()
	defer sr.mu.Unlock()

	for name, instances := range sr.services {
		for i, inst := range instances {
			if inst.ID == serviceID {
				sr.services[name] = append(instances[:i], instances[i+1:]...)
				return
			}
		}
	}
}

func (sr *ServiceRegistry) Discover(serviceName string) *ServiceInstance {
	sr.mu.Lock()
	defer sr.mu.Unlock()
	sr.lookups++

	instances := sr.services[serviceName]
	healthy := make([]*ServiceInstance, 0)
	for _, inst := range instances {
		if inst.IsHealthy() {
			healthy = append(healthy, inst)
		}
	}

	if len(healthy) == 0 {
		return nil
	}

	switch sr.strategy {
	case LBRoundRobin:
		idx := sr.rrCounters[serviceName] % len(healthy)
		sr.rrCounters[serviceName]++
		return healthy[idx]

	case LBRandom:
		return healthy[rand.Intn(len(healthy))]

	case LBWeighted:
		totalWeight := 0
		for _, inst := range healthy {
			totalWeight += inst.Weight
		}
		r := rand.Intn(totalWeight)
		for _, inst := range healthy {
			r -= inst.Weight
			if r < 0 {
				return inst
			}
		}
		return healthy[0]

	case LBLeastConn:
		best := healthy[0]
		for _, inst := range healthy[1:] {
			if inst.RequestCount < best.RequestCount {
				best = inst
			}
		}
		return best

	case LBPowerOfTwo:
		if len(healthy) == 1 {
			return healthy[0]
		}
		a := healthy[rand.Intn(len(healthy))]
		b := healthy[rand.Intn(len(healthy))]
		if a.Score() >= b.Score() {
			return a
		}
		return b
	}

	return healthy[0]
}

func (sr *ServiceRegistry) AllInstances(serviceName string) []*ServiceInstance {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	return sr.services[serviceName]
}

func (sr *ServiceRegistry) ServiceNames() []string {
	sr.mu.RLock()
	defer sr.mu.RUnlock()
	names := make([]string, 0, len(sr.services))
	for name := range sr.services {
		names = append(names, name)
	}
	return names
}

func (sr *ServiceRegistry) HealthCheck() {
	sr.mu.Lock()
	defer sr.mu.Unlock()
	for _, instances := range sr.services {
		for _, inst := range instances {
			if !inst.IsHealthy() && inst.Status == ServiceUp {
				inst.Status = ServiceDown
			}
		}
	}
}

type MeshStats struct {
	Services    int
	Instances   int
	Healthy     int
	Unhealthy   int
	Lookups     int64
	Registers   int64
	Strategy    string
}

func (sr *ServiceRegistry) Stats() MeshStats {
	sr.mu.RLock()
	defer sr.mu.RUnlock()

	stats := MeshStats{
		Services:  len(sr.services),
		Lookups:   sr.lookups,
		Registers: sr.registers,
		Strategy:  sr.strategy.String(),
	}
	for _, instances := range sr.services {
		stats.Instances += len(instances)
		for _, inst := range instances {
			if inst.IsHealthy() {
				stats.Healthy++
			} else {
				stats.Unhealthy++
			}
		}
	}
	return stats
}

func FormatMeshReport(sr *ServiceRegistry) string {
	stats := sr.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("        AXAR SERVICE MESH REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  Strategy:   %s\n", stats.Strategy))
	sb.WriteString(fmt.Sprintf("  Services:   %d\n", stats.Services))
	sb.WriteString(fmt.Sprintf("  Instances:  %d (🟢 %d, 🔴 %d)\n",
		stats.Instances, stats.Healthy, stats.Unhealthy))
	sb.WriteString(fmt.Sprintf("  Lookups:    %d\n", stats.Lookups))
	sb.WriteString(fmt.Sprintf("  Registers:  %d\n\n", stats.Registers))

	sr.mu.RLock()
	for name, instances := range sr.services {
		sb.WriteString(fmt.Sprintf("  ── %s (%d instances) ────\n", name, len(instances)))
		for _, inst := range instances {
			sb.WriteString(fmt.Sprintf("    %s %s %s (w=%d, err=%.1f%%, rt=%.1fms)\n",
				inst.Status.Emoji(), inst.ID, inst.Address(),
				inst.Weight, inst.ErrorRate()*100, inst.ResponseTimeMs))
		}
	}
	sr.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
