// ============================================================================
// AXAR Go Circuit Breaker — Fault tolerance pattern for service calls
// From PRD.md: "Resilient inter-service communication with automatic fallback"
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
// Breaker State
// ============================================================================

type BreakerState int

const (
	BreakerClosed   BreakerState = iota // Normal operation
	BreakerOpen                          // Failing — reject requests
	BreakerHalfOpen                      // Testing recovery
)

func (s BreakerState) String() string {
	switch s {
	case BreakerClosed:
		return "closed"
	case BreakerOpen:
		return "open"
	case BreakerHalfOpen:
		return "half-open"
	default:
		return "unknown"
	}
}

func (s BreakerState) Emoji() string {
	switch s {
	case BreakerClosed:
		return "🟢"
	case BreakerOpen:
		return "🔴"
	case BreakerHalfOpen:
		return "🟡"
	default:
		return "⚪"
	}
}

// ============================================================================
// Breaker Config
// ============================================================================

type BreakerConfig struct {
	MaxFailures     int
	ResetTimeout    time.Duration
	HalfOpenMaxOps  int
	SuccessThreshold int
	FailureRatio    float64
	WindowSize      int
	OnStateChange   func(from, to BreakerState)
}

func DefaultBreakerConfig() BreakerConfig {
	return BreakerConfig{
		MaxFailures:     5,
		ResetTimeout:    30 * time.Second,
		HalfOpenMaxOps:  3,
		SuccessThreshold: 2,
		FailureRatio:    0.5,
		WindowSize:      10,
	}
}

// ============================================================================
// Sliding Window
// ============================================================================

type windowEntry struct {
	success   bool
	timestamp time.Time
}

type SlidingWindow struct {
	entries  []windowEntry
	maxSize  int
	total    int
	failures int
}

func NewSlidingWindow(size int) *SlidingWindow {
	return &SlidingWindow{
		entries: make([]windowEntry, 0, size),
		maxSize: size,
	}
}

func (w *SlidingWindow) Record(success bool) {
	if len(w.entries) >= w.maxSize {
		// Remove oldest
		oldest := w.entries[0]
		w.entries = w.entries[1:]
		w.total--
		if !oldest.success {
			w.failures--
		}
	}
	w.entries = append(w.entries, windowEntry{success: success, timestamp: time.Now()})
	w.total++
	if !success {
		w.failures++
	}
}

func (w *SlidingWindow) FailureRate() float64 {
	if w.total == 0 {
		return 0
	}
	return float64(w.failures) / float64(w.total)
}

func (w *SlidingWindow) SuccessRate() float64 {
	return 1.0 - w.FailureRate()
}

func (w *SlidingWindow) Reset() {
	w.entries = w.entries[:0]
	w.total = 0
	w.failures = 0
}

func (w *SlidingWindow) Size() int {
	return w.total
}

// ============================================================================
// Circuit Breaker
// ============================================================================

type CircuitBreaker struct {
	mu             sync.RWMutex
	name           string
	config         BreakerConfig
	state          BreakerState
	window         *SlidingWindow
	lastFailure    time.Time
	lastSuccess    time.Time
	lastStateChange time.Time
	halfOpenSuccesses int
	totalRequests  int64
	totalSuccesses int64
	totalFailures  int64
	totalRejected  int64
	stateChanges   int
}

func NewCircuitBreaker(name string, config BreakerConfig) *CircuitBreaker {
	return &CircuitBreaker{
		name:          name,
		config:        config,
		state:         BreakerClosed,
		window:        NewSlidingWindow(config.WindowSize),
		lastStateChange: time.Now(),
	}
}

func (cb *CircuitBreaker) Execute(fn func() error) error {
	cb.mu.Lock()
	if !cb.canExecute() {
		cb.totalRejected++
		cb.mu.Unlock()
		return fmt.Errorf("circuit breaker '%s' is open", cb.name)
	}
	cb.totalRequests++
	cb.mu.Unlock()

	// Execute the function
	err := fn()

	cb.mu.Lock()
	defer cb.mu.Unlock()

	if err != nil {
		cb.recordFailure()
	} else {
		cb.recordSuccess()
	}
	return err
}

func (cb *CircuitBreaker) canExecute() bool {
	switch cb.state {
	case BreakerClosed:
		return true
	case BreakerOpen:
		if time.Since(cb.lastStateChange) >= cb.config.ResetTimeout {
			cb.transitionTo(BreakerHalfOpen)
			return true
		}
		return false
	case BreakerHalfOpen:
		return cb.halfOpenSuccesses < cb.config.HalfOpenMaxOps
	}
	return false
}

func (cb *CircuitBreaker) recordSuccess() {
	cb.totalSuccesses++
	cb.lastSuccess = time.Now()
	cb.window.Record(true)

	switch cb.state {
	case BreakerHalfOpen:
		cb.halfOpenSuccesses++
		if cb.halfOpenSuccesses >= cb.config.SuccessThreshold {
			cb.transitionTo(BreakerClosed)
		}
	case BreakerClosed:
		// Stay closed
	default:
	}
}

func (cb *CircuitBreaker) recordFailure() {
	cb.totalFailures++
	cb.lastFailure = time.Now()
	cb.window.Record(false)

	switch cb.state {
	case BreakerClosed:
		if cb.window.FailureRate() >= cb.config.FailureRatio &&
			cb.window.Size() >= cb.config.MaxFailures {
			cb.transitionTo(BreakerOpen)
		}
	case BreakerHalfOpen:
		cb.transitionTo(BreakerOpen)
	default:
	}
}

func (cb *CircuitBreaker) transitionTo(newState BreakerState) {
	old := cb.state
	cb.state = newState
	cb.lastStateChange = time.Now()
	cb.stateChanges++

	if newState == BreakerClosed {
		cb.window.Reset()
		cb.halfOpenSuccesses = 0
	}

	if newState == BreakerHalfOpen {
		cb.halfOpenSuccesses = 0
	}

	if cb.config.OnStateChange != nil {
		cb.config.OnStateChange(old, newState)
	}
}

func (cb *CircuitBreaker) State() BreakerState {
	cb.mu.RLock()
	defer cb.mu.RUnlock()

	// Check for automatic transition from open to half-open
	if cb.state == BreakerOpen && time.Since(cb.lastStateChange) >= cb.config.ResetTimeout {
		return BreakerHalfOpen
	}
	return cb.state
}

func (cb *CircuitBreaker) Name() string {
	return cb.name
}

func (cb *CircuitBreaker) Reset() {
	cb.mu.Lock()
	defer cb.mu.Unlock()
	cb.state = BreakerClosed
	cb.window.Reset()
	cb.halfOpenSuccesses = 0
	cb.lastStateChange = time.Now()
}

func (cb *CircuitBreaker) ForceOpen() {
	cb.mu.Lock()
	defer cb.mu.Unlock()
	cb.transitionTo(BreakerOpen)
}

// ============================================================================
// Breaker Stats
// ============================================================================

type BreakerStats struct {
	Name           string
	State          BreakerState
	TotalRequests  int64
	Successes      int64
	Failures       int64
	Rejected       int64
	StateChanges   int
	FailureRate    float64
	SuccessRate    float64
	UptimeSeconds  float64
}

func (cb *CircuitBreaker) Stats() BreakerStats {
	cb.mu.RLock()
	defer cb.mu.RUnlock()
	return BreakerStats{
		Name:          cb.name,
		State:         cb.state,
		TotalRequests: cb.totalRequests,
		Successes:     cb.totalSuccesses,
		Failures:      cb.totalFailures,
		Rejected:      cb.totalRejected,
		StateChanges:  cb.stateChanges,
		FailureRate:   cb.window.FailureRate(),
		SuccessRate:   cb.window.SuccessRate(),
		UptimeSeconds: time.Since(cb.lastStateChange).Seconds(),
	}
}

// ============================================================================
// Breaker Registry — Manage multiple circuit breakers
// ============================================================================

type BreakerRegistry struct {
	mu       sync.RWMutex
	breakers map[string]*CircuitBreaker
	config   BreakerConfig
}

func NewBreakerRegistry(defaultConfig BreakerConfig) *BreakerRegistry {
	return &BreakerRegistry{
		breakers: make(map[string]*CircuitBreaker),
		config:   defaultConfig,
	}
}

func (r *BreakerRegistry) Get(name string) *CircuitBreaker {
	r.mu.RLock()
	cb, exists := r.breakers[name]
	r.mu.RUnlock()
	if exists {
		return cb
	}

	r.mu.Lock()
	defer r.mu.Unlock()

	// Double-check after lock
	if cb, exists = r.breakers[name]; exists {
		return cb
	}

	cb = NewCircuitBreaker(name, r.config)
	r.breakers[name] = cb
	return cb
}

func (r *BreakerRegistry) Remove(name string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	delete(r.breakers, name)
}

func (r *BreakerRegistry) ResetAll() {
	r.mu.Lock()
	defer r.mu.Unlock()
	for _, cb := range r.breakers {
		cb.Reset()
	}
}

func (r *BreakerRegistry) AllStats() []BreakerStats {
	r.mu.RLock()
	defer r.mu.RUnlock()
	stats := make([]BreakerStats, 0, len(r.breakers))
	for _, cb := range r.breakers {
		stats = append(stats, cb.Stats())
	}
	return stats
}

func (r *BreakerRegistry) Count() int {
	r.mu.RLock()
	defer r.mu.RUnlock()
	return len(r.breakers)
}

func (r *BreakerRegistry) Names() []string {
	r.mu.RLock()
	defer r.mu.RUnlock()
	names := make([]string, 0, len(r.breakers))
	for name := range r.breakers {
		names = append(names, name)
	}
	return names
}

// ============================================================================
// Report
// ============================================================================

func FormatBreakerReport(registry *BreakerRegistry) string {
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("        AXAR CIRCUIT BREAKER REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	allStats := registry.AllStats()
	sb.WriteString(fmt.Sprintf("  Breakers: %d\n\n", len(allStats)))

	for _, s := range allStats {
		sb.WriteString(fmt.Sprintf("  %s %s [%s]\n",
			s.State.Emoji(), s.Name, s.State))
		sb.WriteString(fmt.Sprintf("    Requests: %d | OK: %d | Fail: %d | Rejected: %d\n",
			s.TotalRequests, s.Successes, s.Failures, s.Rejected))
		sb.WriteString(fmt.Sprintf("    Failure Rate: %.1f%% | State Changes: %d\n",
			s.FailureRate*100, s.StateChanges))
		sb.WriteString("\n")
	}

	sb.WriteString(strings.Repeat("═", 50) + "\n")
	return sb.String()
}
