// ============================================================================
// AXAR Go Resilience Engine — Circuit breaker and bulkhead patterns
// From PRD.md: "Resilience patterns for fault-tolerant service communication"
// the character of your code. the character of you.
// ============================================================================

package resilience

import (
	"fmt"
	"strings"
	"sync"
	"time"
)

// ============================================================================
// Resilience State
// ============================================================================

type ResilienceState int

const (
	ResilienceClosed   ResilienceState = iota
	ResilienceOpen
	ResilienceHalfOpen
)

func (s ResilienceState) String() string {
	names := [...]string{"closed", "open", "half_open"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s ResilienceState) Emoji() string {
	emojis := [...]string{"🟢", "🔴", "🟡"}
	if int(s) < len(emojis) { return emojis[s] }
	return "❓"
}

// ============================================================================
// Breaker
// ============================================================================

type Breaker struct {
	Name           string
	State          ResilienceState
	FailThreshold  int
	RecoverThresh  int
	CooldownPeriod time.Duration
	ConsecFails    int
	ConsecSuccess  int
	LastFail       time.Time
	LastSuccess    time.Time
	OpenedAt       time.Time
	Calls          int64
	Successes      int64
	Failures       int64
	Rejects        int64
	mu             sync.Mutex
}

func NewBreaker(name string, failThresh int, cooldown time.Duration) *Breaker {
	return &Breaker{
		Name:           name,
		State:          ResilienceClosed,
		FailThreshold:  failThresh,
		RecoverThresh:  2,
		CooldownPeriod: cooldown,
	}
}

func (b *Breaker) Execute(fn func() error) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.Calls++

	switch b.State {
	case ResilienceOpen:
		if time.Since(b.OpenedAt) > b.CooldownPeriod {
			b.State = ResilienceHalfOpen
		} else {
			b.Rejects++
			return fmt.Errorf("breaker %s is open", b.Name)
		}
	}

	b.mu.Unlock()
	err := fn()
	b.mu.Lock()

	if err != nil {
		b.onFail()
		return err
	}
	b.onSuccess()
	return nil
}

func (b *Breaker) onSuccess() {
	b.Successes++
	b.ConsecFails = 0
	b.ConsecSuccess++
	b.LastSuccess = time.Now()

	if b.State == ResilienceHalfOpen && b.ConsecSuccess >= b.RecoverThresh {
		b.State = ResilienceClosed
		b.ConsecSuccess = 0
	}
}

func (b *Breaker) onFail() {
	b.Failures++
	b.ConsecFails++
	b.ConsecSuccess = 0
	b.LastFail = time.Now()

	if b.ConsecFails >= b.FailThreshold {
		b.State = ResilienceOpen
		b.OpenedAt = time.Now()
	}
}

func (b *Breaker) IsReady() bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.State == ResilienceOpen {
		return time.Since(b.OpenedAt) > b.CooldownPeriod
	}
	return true
}

func (b *Breaker) ForceClose() {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.State = ResilienceClosed
	b.ConsecFails = 0
	b.ConsecSuccess = 0
}

func (b *Breaker) FailRate() float64 {
	total := b.Successes + b.Failures
	if total == 0 { return 0 }
	return float64(b.Failures) / float64(total) * 100
}

// ============================================================================
// Bulkhead
// ============================================================================

type Bulkhead struct {
	Name        string
	MaxConcurrent int
	Active      int
	Queued      int
	MaxQueue    int
	Accepted    int64
	Rejected    int64
	mu          sync.Mutex
}

func NewBulkhead(name string, maxConcurrent, maxQueue int) *Bulkhead {
	return &Bulkhead{
		Name:          name,
		MaxConcurrent: maxConcurrent,
		MaxQueue:      maxQueue,
	}
}

func (bh *Bulkhead) TryAcquire() bool {
	bh.mu.Lock()
	defer bh.mu.Unlock()
	if bh.Active < bh.MaxConcurrent {
		bh.Active++
		bh.Accepted++
		return true
	}
	if bh.Queued < bh.MaxQueue {
		bh.Queued++
		bh.Accepted++
		return true
	}
	bh.Rejected++
	return false
}

func (bh *Bulkhead) Release() {
	bh.mu.Lock()
	defer bh.mu.Unlock()
	if bh.Queued > 0 {
		bh.Queued--
	} else if bh.Active > 0 {
		bh.Active--
	}
}

func (bh *Bulkhead) Utilization() float64 {
	bh.mu.Lock()
	defer bh.mu.Unlock()
	return float64(bh.Active) / float64(bh.MaxConcurrent) * 100
}

// ============================================================================
// Resilience Manager
// ============================================================================

type ResilienceManager struct {
	mu        sync.RWMutex
	breakers  map[string]*Breaker
	bulkheads map[string]*Bulkhead
	created   time.Time
}

func NewResilienceManager() *ResilienceManager {
	return &ResilienceManager{
		breakers:  make(map[string]*Breaker),
		bulkheads: make(map[string]*Bulkhead),
		created:   time.Now(),
	}
}

func (rm *ResilienceManager) AddBreaker(b *Breaker) {
	rm.mu.Lock()
	defer rm.mu.Unlock()
	rm.breakers[b.Name] = b
}

func (rm *ResilienceManager) AddBulkhead(bh *Bulkhead) {
	rm.mu.Lock()
	defer rm.mu.Unlock()
	rm.bulkheads[bh.Name] = bh
}

func (rm *ResilienceManager) GetBreaker(name string) *Breaker {
	rm.mu.RLock()
	defer rm.mu.RUnlock()
	return rm.breakers[name]
}

func (rm *ResilienceManager) GetBulkhead(name string) *Bulkhead {
	rm.mu.RLock()
	defer rm.mu.RUnlock()
	return rm.bulkheads[name]
}

func (rm *ResilienceManager) CloseAll() {
	rm.mu.Lock()
	defer rm.mu.Unlock()
	for _, b := range rm.breakers {
		b.ForceClose()
	}
}

type ResilienceStats struct {
	Breakers   int
	Bulkheads  int
	Closed     int
	Open       int
	HalfOpen   int
	Uptime     time.Duration
}

func (rm *ResilienceManager) Stats() ResilienceStats {
	rm.mu.RLock()
	defer rm.mu.RUnlock()
	stats := ResilienceStats{
		Breakers:  len(rm.breakers),
		Bulkheads: len(rm.bulkheads),
		Uptime:    time.Since(rm.created),
	}
	for _, b := range rm.breakers {
		switch b.State {
		case ResilienceClosed:  stats.Closed++
		case ResilienceOpen:    stats.Open++
		case ResilienceHalfOpen: stats.HalfOpen++
		}
	}
	return stats
}

func FormatResilienceReport(rm *ResilienceManager) string {
	st := rm.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR RESILIENCE ENGINE REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Breakers:    %d\n", st.Breakers))
	sb.WriteString(fmt.Sprintf("  Bulkheads:   %d\n", st.Bulkheads))
	sb.WriteString(fmt.Sprintf("  🟢 Closed:    %d\n", st.Closed))
	sb.WriteString(fmt.Sprintf("  🔴 Open:      %d\n", st.Open))
	sb.WriteString(fmt.Sprintf("  🟡 HalfOpen:  %d\n\n", st.HalfOpen))

	rm.mu.RLock()
	for _, b := range rm.breakers {
		sb.WriteString(fmt.Sprintf("  %s %-20s calls=%d fail=%.1f%% cfails=%d\n",
			b.State.Emoji(), b.Name, b.Calls, b.FailRate(), b.ConsecFails))
	}
	for _, bh := range rm.bulkheads {
		sb.WriteString(fmt.Sprintf("  🔧 %-20s %d/%d active  util=%.0f%%\n",
			bh.Name, bh.Active, bh.MaxConcurrent, bh.Utilization()))
	}
	rm.mu.RUnlock()
	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
