// ============================================================================
// AXAR Go Connection Pool — Database connection pooling and lifecycle
// From PRD.md: "Efficient database resource management with pooling"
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
// Connection State
// ============================================================================

type ConnState int

const (
	ConnIdle   ConnState = iota
	ConnInUse
	ConnClosed
	ConnFailed
)

func (s ConnState) String() string {
	names := [...]string{"idle", "in_use", "closed", "failed"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s ConnState) Emoji() string {
	emojis := [...]string{"🟢", "🔵", "⚫", "🔴"}
	if int(s) < len(emojis) { return emojis[s] }
	return "⚪"
}

// ============================================================================
// Connection
// ============================================================================

type Connection struct {
	ID            string
	State         ConnState
	DSN           string
	CreatedAt     time.Time
	LastUsedAt    time.Time
	LastCheckedAt time.Time
	UseCount      int64
	ErrorCount    int64
	TotalQueryMs  float64
	IsStale       bool
}

func NewConnection(id, dsn string) *Connection {
	now := time.Now()
	return &Connection{
		ID:            id,
		State:         ConnIdle,
		DSN:           dsn,
		CreatedAt:     now,
		LastUsedAt:    now,
		LastCheckedAt: now,
	}
}

func (c *Connection) Acquire() bool {
	if c.State != ConnIdle { return false }
	c.State = ConnInUse
	c.LastUsedAt = time.Now()
	c.UseCount++
	return true
}

func (c *Connection) Release() {
	if c.State == ConnInUse {
		c.State = ConnIdle
	}
}

func (c *Connection) Close() {
	c.State = ConnClosed
}

func (c *Connection) MarkFailed(err string) {
	c.State = ConnFailed
	c.ErrorCount++
}

func (c *Connection) IsHealthy() bool {
	return c.State != ConnClosed && c.State != ConnFailed
}

func (c *Connection) IdleTime() time.Duration {
	if c.State != ConnIdle { return 0 }
	return time.Since(c.LastUsedAt)
}

func (c *Connection) Age() time.Duration {
	return time.Since(c.CreatedAt)
}

func (c *Connection) AvgQueryMs() float64 {
	if c.UseCount == 0 { return 0 }
	return c.TotalQueryMs / float64(c.UseCount)
}

func (c *Connection) RecordQuery(durationMs float64) {
	c.TotalQueryMs += durationMs
}

// ============================================================================
// Pool Config
// ============================================================================

type PoolConfig struct {
	DSN              string
	MinConns         int
	MaxConns         int
	MaxIdleTime      time.Duration
	MaxLifetime      time.Duration
	HealthCheckInterval time.Duration
	AcquireTimeout   time.Duration
}

func DefaultPoolConfig(dsn string) PoolConfig {
	return PoolConfig{
		DSN:                dsn,
		MinConns:           2,
		MaxConns:           10,
		MaxIdleTime:        5 * time.Minute,
		MaxLifetime:        30 * time.Minute,
		HealthCheckInterval: time.Minute,
		AcquireTimeout:     5 * time.Second,
	}
}

// ============================================================================
// Connection Pool
// ============================================================================

type ConnectionPool struct {
	mu         sync.Mutex
	config     PoolConfig
	conns      []*Connection
	nextID     int
	created    time.Time

	// Stats
	Acquires     int64
	Releases     int64
	Timeouts     int64
	Evictions    int64
	HealthChecks int64
}

func NewConnectionPool(config PoolConfig) *ConnectionPool {
	pool := &ConnectionPool{
		config:  config,
		conns:   make([]*Connection, 0, config.MaxConns),
		created: time.Now(),
	}

	// Pre-create min connections
	for i := 0; i < config.MinConns; i++ {
		pool.createConn()
	}

	return pool
}

func (p *ConnectionPool) createConn() *Connection {
	p.nextID++
	id := fmt.Sprintf("conn-%04d", p.nextID)
	conn := NewConnection(id, p.config.DSN)
	p.conns = append(p.conns, conn)
	return conn
}

func (p *ConnectionPool) Acquire() *Connection {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.Acquires++

	// Find idle connection
	for _, conn := range p.conns {
		if conn.State == ConnIdle && conn.IsHealthy() {
			conn.Acquire()
			return conn
		}
	}

	// Create new if under max
	if len(p.conns) < p.config.MaxConns {
		conn := p.createConn()
		conn.Acquire()
		return conn
	}

	p.Timeouts++
	return nil
}

func (p *ConnectionPool) Release(conn *Connection) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.Releases++

	conn.Release()

	// Check if connection should be evicted
	if conn.Age() > p.config.MaxLifetime {
		conn.Close()
		conn.IsStale = true
		p.Evictions++
	}
}

func (p *ConnectionPool) Close(connID string) {
	p.mu.Lock()
	defer p.mu.Unlock()

	for _, conn := range p.conns {
		if conn.ID == connID {
			conn.Close()
			return
		}
	}
}

func (p *ConnectionPool) HealthCheck() {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.HealthChecks++

	for _, conn := range p.conns {
		conn.LastCheckedAt = time.Now()

		// Evict stale idle connections
		if conn.State == ConnIdle && conn.IdleTime() > p.config.MaxIdleTime {
			if p.activeCount() > p.config.MinConns {
				conn.Close()
				conn.IsStale = true
				p.Evictions++
			}
		}

		// Evict connections that exceeded max lifetime
		if conn.Age() > p.config.MaxLifetime && conn.State == ConnIdle {
			conn.Close()
			conn.IsStale = true
			p.Evictions++
		}
	}

	// Ensure minimum connections
	healthy := p.healthyCount()
	for healthy < p.config.MinConns {
		p.createConn()
		healthy++
	}
}

func (p *ConnectionPool) activeCount() int {
	count := 0
	for _, conn := range p.conns {
		if conn.IsHealthy() { count++ }
	}
	return count
}

func (p *ConnectionPool) healthyCount() int {
	return p.activeCount()
}

func (p *ConnectionPool) Size() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	return len(p.conns)
}

func (p *ConnectionPool) IdleCount() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	count := 0
	for _, conn := range p.conns {
		if conn.State == ConnIdle { count++ }
	}
	return count
}

func (p *ConnectionPool) InUseCount() int {
	p.mu.Lock()
	defer p.mu.Unlock()
	count := 0
	for _, conn := range p.conns {
		if conn.State == ConnInUse { count++ }
	}
	return count
}

type PoolStats struct {
	Total       int
	Idle        int
	InUse       int
	Closed      int
	Failed      int
	Acquires    int64
	Releases    int64
	Timeouts    int64
	Evictions   int64
	Uptime      time.Duration
}

func (p *ConnectionPool) Stats() PoolStats {
	p.mu.Lock()
	defer p.mu.Unlock()

	stats := PoolStats{
		Total:     len(p.conns),
		Acquires:  p.Acquires,
		Releases:  p.Releases,
		Timeouts:  p.Timeouts,
		Evictions: p.Evictions,
		Uptime:    time.Since(p.created),
	}
	for _, conn := range p.conns {
		switch conn.State {
		case ConnIdle: stats.Idle++
		case ConnInUse: stats.InUse++
		case ConnClosed: stats.Closed++
		case ConnFailed: stats.Failed++
		}
	}
	return stats
}

func FormatPoolReport(p *ConnectionPool) string {
	stats := p.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR CONNECTION POOL REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  DSN:       %s\n", p.config.DSN))
	sb.WriteString(fmt.Sprintf("  Min/Max:   %d / %d\n", p.config.MinConns, p.config.MaxConns))
	sb.WriteString(fmt.Sprintf("  Uptime:    %s\n\n", stats.Uptime.Round(time.Second)))

	sb.WriteString(fmt.Sprintf("  Total:     %d\n", stats.Total))
	sb.WriteString(fmt.Sprintf("  Idle:      %d 🟢\n", stats.Idle))
	sb.WriteString(fmt.Sprintf("  In Use:    %d 🔵\n", stats.InUse))
	sb.WriteString(fmt.Sprintf("  Closed:    %d ⚫\n", stats.Closed))
	sb.WriteString(fmt.Sprintf("  Failed:    %d 🔴\n\n", stats.Failed))

	sb.WriteString(fmt.Sprintf("  Acquires:  %d\n", stats.Acquires))
	sb.WriteString(fmt.Sprintf("  Releases:  %d\n", stats.Releases))
	sb.WriteString(fmt.Sprintf("  Timeouts:  %d\n", stats.Timeouts))
	sb.WriteString(fmt.Sprintf("  Evictions: %d\n\n", stats.Evictions))

	health := "🟢 Healthy"
	if stats.Failed > 0 { health = "🔴 Degraded" }
	if stats.Timeouts > 0 { health = "🟡 Timeouts" }
	sb.WriteString(fmt.Sprintf("  Health: %s\n", health))
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	return sb.String()
}
