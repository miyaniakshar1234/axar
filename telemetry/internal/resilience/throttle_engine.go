// ============================================================================
// AXAR Go Throttle Engine — Token bucket and sliding window rate limiting
// From PRD.md: "API rate limiting for fair usage and abuse prevention"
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
// Throttle Strategy
// ============================================================================

type ThrottleStrategy int

const (
	ThrottleTokenBucket  ThrottleStrategy = iota
	ThrottleSlidingWindow
	ThrottleFixedWindow
	ThrottleLeakyBucket
)

func (s ThrottleStrategy) String() string {
	names := [...]string{"token_bucket", "sliding_window", "fixed_window", "leaky_bucket"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

// ============================================================================
// Token Reservoir (Token Bucket)
// ============================================================================

type TokenReservoir struct {
	MaxTokens     float64
	RefillRate    float64
	CurrentTokens float64
	LastRefill    time.Time
	mu            sync.Mutex
}

func NewTokenReservoir(maxTokens, refillPerSecond float64) *TokenReservoir {
	return &TokenReservoir{
		MaxTokens:     maxTokens,
		RefillRate:    refillPerSecond,
		CurrentTokens: maxTokens,
		LastRefill:    time.Now(),
	}
}

func (tr *TokenReservoir) refill() {
	now := time.Now()
	elapsed := now.Sub(tr.LastRefill).Seconds()
	tr.CurrentTokens += elapsed * tr.RefillRate
	if tr.CurrentTokens > tr.MaxTokens {
		tr.CurrentTokens = tr.MaxTokens
	}
	tr.LastRefill = now
}

func (tr *TokenReservoir) Consume(tokens float64) bool {
	tr.mu.Lock()
	defer tr.mu.Unlock()
	tr.refill()
	if tr.CurrentTokens >= tokens {
		tr.CurrentTokens -= tokens
		return true
	}
	return false
}

func (tr *TokenReservoir) Available() float64 {
	tr.mu.Lock()
	defer tr.mu.Unlock()
	tr.refill()
	return tr.CurrentTokens
}

// ============================================================================
// Sliding Counter (Sliding Window)
// ============================================================================

type SlidingCounter struct {
	WindowSize  time.Duration
	MaxRequests int
	Requests    []time.Time
	mu          sync.Mutex
}

func NewSlidingCounter(window time.Duration, maxReq int) *SlidingCounter {
	return &SlidingCounter{
		WindowSize:  window,
		MaxRequests: maxReq,
		Requests:    make([]time.Time, 0),
	}
}

func (sc *SlidingCounter) prune() {
	cutoff := time.Now().Add(-sc.WindowSize)
	pruned := make([]time.Time, 0, len(sc.Requests))
	for _, t := range sc.Requests {
		if t.After(cutoff) {
			pruned = append(pruned, t)
		}
	}
	sc.Requests = pruned
}

func (sc *SlidingCounter) TryAcquire() bool {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	sc.prune()
	if len(sc.Requests) < sc.MaxRequests {
		sc.Requests = append(sc.Requests, time.Now())
		return true
	}
	return false
}

func (sc *SlidingCounter) Count() int {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	sc.prune()
	return len(sc.Requests)
}

func (sc *SlidingCounter) Remaining() int {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	sc.prune()
	r := sc.MaxRequests - len(sc.Requests)
	if r < 0 { return 0 }
	return r
}

// ============================================================================
// Throttle Rule
// ============================================================================

type ThrottleRule struct {
	Name       string
	Key        string
	Strategy   ThrottleStrategy
	Limit      int
	Window     time.Duration
	Reservoir  *TokenReservoir
	Counter    *SlidingCounter
	Allowed    int64
	Denied     int64
}

func NewThrottleRule(name, key string, strategy ThrottleStrategy, limit int, window time.Duration) *ThrottleRule {
	rule := &ThrottleRule{
		Name:     name,
		Key:      key,
		Strategy: strategy,
		Limit:    limit,
		Window:   window,
	}
	switch strategy {
	case ThrottleTokenBucket:
		rate := float64(limit) / window.Seconds()
		rule.Reservoir = NewTokenReservoir(float64(limit), rate)
	case ThrottleSlidingWindow:
		rule.Counter = NewSlidingCounter(window, limit)
	}
	return rule
}

func (r *ThrottleRule) TryAllow() bool {
	var allowed bool
	switch r.Strategy {
	case ThrottleTokenBucket:
		allowed = r.Reservoir.Consume(1)
	case ThrottleSlidingWindow:
		allowed = r.Counter.TryAcquire()
	default:
		allowed = true
	}
	if allowed { r.Allowed++ } else { r.Denied++ }
	return allowed
}

// ============================================================================
// Throttle Engine
// ============================================================================

type ThrottleEngine struct {
	mu      sync.RWMutex
	rules   map[string]*ThrottleRule
	created time.Time
}

func NewThrottleEngine() *ThrottleEngine {
	return &ThrottleEngine{
		rules:   make(map[string]*ThrottleRule),
		created: time.Now(),
	}
}

func (te *ThrottleEngine) AddRule(rule *ThrottleRule) {
	te.mu.Lock()
	defer te.mu.Unlock()
	te.rules[rule.Key] = rule
}

func (te *ThrottleEngine) TryAllow(key string) bool {
	te.mu.RLock()
	rule, exists := te.rules[key]
	te.mu.RUnlock()
	if !exists { return true }
	return rule.TryAllow()
}

func (te *ThrottleEngine) GetRule(key string) *ThrottleRule {
	te.mu.RLock()
	defer te.mu.RUnlock()
	return te.rules[key]
}

type ThrottleStats struct {
	Rules        int
	TotalAllowed int64
	TotalDenied  int64
	Uptime       time.Duration
}

func (te *ThrottleEngine) Stats() ThrottleStats {
	te.mu.RLock()
	defer te.mu.RUnlock()
	stats := ThrottleStats{
		Rules:  len(te.rules),
		Uptime: time.Since(te.created),
	}
	for _, r := range te.rules {
		stats.TotalAllowed += r.Allowed
		stats.TotalDenied += r.Denied
	}
	return stats
}

func FormatThrottleReport(te *ThrottleEngine) string {
	st := te.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR THROTTLE ENGINE REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Rules:     %d\n", st.Rules))
	sb.WriteString(fmt.Sprintf("  Allowed:   %d\n", st.TotalAllowed))
	sb.WriteString(fmt.Sprintf("  Denied:    %d\n\n", st.TotalDenied))

	te.mu.RLock()
	for _, rule := range te.rules {
		total := rule.Allowed + rule.Denied
		rate := float64(0)
		if total > 0 { rate = float64(rule.Denied) / float64(total) * 100 }
		emoji := "🟢"
		if rate > 10 { emoji = "🟡" }
		if rate > 30 { emoji = "🔴" }
		sb.WriteString(fmt.Sprintf("  %s %-20s %s  limit=%d/%s  allow=%d deny=%d (%.1f%%)\n",
			emoji, rule.Name, rule.Strategy, rule.Limit, rule.Window, rule.Allowed, rule.Denied, rate))
	}
	te.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
