// ============================================================================
// AXAR Go Rate Limiter — Token bucket and sliding window rate limiting
// From PRD.md: "API protection with configurable rate limits"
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
// Limiter Strategy
// ============================================================================

type LimiterStrategy int

const (
	StrategyTokenBucket  LimiterStrategy = iota
	StrategySlidingWindow
	StrategyFixedWindow
	StrategyLeakyBucket
)

func (s LimiterStrategy) String() string {
	names := [...]string{"token_bucket", "sliding_window", "fixed_window", "leaky_bucket"}
	if int(s) < len(names) {
		return names[s]
	}
	return "unknown"
}

// ============================================================================
// Rate Limit Config
// ============================================================================

type RateLimitConfig struct {
	Rate      int             // Requests per window
	Window    time.Duration   // Time window
	Burst     int             // Max burst size (token bucket)
	Strategy  LimiterStrategy
	PenaltyDuration time.Duration  // Block duration after limit exceeded
	RetryAfter      time.Duration  // Suggested retry time
}

func DefaultRateLimitConfig() RateLimitConfig {
	return RateLimitConfig{
		Rate:     100,
		Window:   time.Minute,
		Burst:    20,
		Strategy: StrategyTokenBucket,
		PenaltyDuration: 0,
		RetryAfter:      time.Second,
	}
}

// ============================================================================
// Token Bucket
// ============================================================================

type TokenBucket struct {
	mu         sync.Mutex
	tokens     float64
	maxTokens  float64
	refillRate float64 // tokens per second
	lastRefill time.Time
}

func NewTokenBucket(maxTokens float64, refillRate float64) *TokenBucket {
	return &TokenBucket{
		tokens:     maxTokens,
		maxTokens:  maxTokens,
		refillRate: refillRate,
		lastRefill: time.Now(),
	}
}

func (tb *TokenBucket) Allow() bool {
	return tb.AllowN(1)
}

func (tb *TokenBucket) AllowN(n float64) bool {
	tb.mu.Lock()
	defer tb.mu.Unlock()

	tb.refill()
	if tb.tokens >= n {
		tb.tokens -= n
		return true
	}
	return false
}

func (tb *TokenBucket) refill() {
	now := time.Now()
	elapsed := now.Sub(tb.lastRefill).Seconds()
	tb.tokens += elapsed * tb.refillRate
	if tb.tokens > tb.maxTokens {
		tb.tokens = tb.maxTokens
	}
	tb.lastRefill = now
}

func (tb *TokenBucket) Available() float64 {
	tb.mu.Lock()
	defer tb.mu.Unlock()
	tb.refill()
	return tb.tokens
}

func (tb *TokenBucket) Reset() {
	tb.mu.Lock()
	defer tb.mu.Unlock()
	tb.tokens = tb.maxTokens
	tb.lastRefill = time.Now()
}

// ============================================================================
// Sliding Window Counter
// ============================================================================

type SlidingWindowCounter struct {
	mu         sync.Mutex
	requests   []time.Time
	maxReqs    int
	window     time.Duration
}

func NewSlidingWindowCounter(maxReqs int, window time.Duration) *SlidingWindowCounter {
	return &SlidingWindowCounter{
		requests: make([]time.Time, 0, maxReqs),
		maxReqs:  maxReqs,
		window:   window,
	}
}

func (swc *SlidingWindowCounter) Allow() bool {
	swc.mu.Lock()
	defer swc.mu.Unlock()

	swc.cleanup()
	if len(swc.requests) < swc.maxReqs {
		swc.requests = append(swc.requests, time.Now())
		return true
	}
	return false
}

func (swc *SlidingWindowCounter) cleanup() {
	cutoff := time.Now().Add(-swc.window)
	i := 0
	for i < len(swc.requests) && swc.requests[i].Before(cutoff) {
		i++
	}
	if i > 0 {
		swc.requests = swc.requests[i:]
	}
}

func (swc *SlidingWindowCounter) Count() int {
	swc.mu.Lock()
	defer swc.mu.Unlock()
	swc.cleanup()
	return len(swc.requests)
}

func (swc *SlidingWindowCounter) Remaining() int {
	return swc.maxReqs - swc.Count()
}

func (swc *SlidingWindowCounter) Reset() {
	swc.mu.Lock()
	defer swc.mu.Unlock()
	swc.requests = swc.requests[:0]
}

// ============================================================================
// Per-Key Rate Limiter
// ============================================================================

type KeyedLimiter struct {
	mu       sync.RWMutex
	limiters map[string]*TokenBucket
	config   RateLimitConfig
	stats    LimiterStats
}

type LimiterStats struct {
	TotalRequests int64
	Allowed       int64
	Rejected      int64
	UniqueKeys    int
}

func NewKeyedLimiter(config RateLimitConfig) *KeyedLimiter {
	return &KeyedLimiter{
		limiters: make(map[string]*TokenBucket),
		config:   config,
	}
}

func (kl *KeyedLimiter) Allow(key string) bool {
	kl.mu.Lock()
	kl.stats.TotalRequests++

	bucket, exists := kl.limiters[key]
	if !exists {
		rate := float64(kl.config.Rate) / kl.config.Window.Seconds()
		bucket = NewTokenBucket(float64(kl.config.Burst), rate)
		kl.limiters[key] = bucket
		kl.stats.UniqueKeys++
	}
	kl.mu.Unlock()

	allowed := bucket.Allow()
	kl.mu.Lock()
	if allowed {
		kl.stats.Allowed++
	} else {
		kl.stats.Rejected++
	}
	kl.mu.Unlock()
	return allowed
}

func (kl *KeyedLimiter) GetStats() LimiterStats {
	kl.mu.RLock()
	defer kl.mu.RUnlock()
	return kl.stats
}

func (kl *KeyedLimiter) RemoveKey(key string) {
	kl.mu.Lock()
	defer kl.mu.Unlock()
	delete(kl.limiters, key)
}

func (kl *KeyedLimiter) ResetAll() {
	kl.mu.Lock()
	defer kl.mu.Unlock()
	for _, bucket := range kl.limiters {
		bucket.Reset()
	}
}

func (kl *KeyedLimiter) Keys() []string {
	kl.mu.RLock()
	defer kl.mu.RUnlock()
	keys := make([]string, 0, len(kl.limiters))
	for k := range kl.limiters {
		keys = append(keys, k)
	}
	return keys
}

func (kl *KeyedLimiter) KeyCount() int {
	kl.mu.RLock()
	defer kl.mu.RUnlock()
	return len(kl.limiters)
}

// ============================================================================
// Rate Limit Result
// ============================================================================

type RateLimitResult struct {
	Allowed    bool
	Remaining  int
	Limit      int
	RetryAfter time.Duration
	Key        string
	Timestamp  time.Time
}

func (r RateLimitResult) Headers() map[string]string {
	headers := map[string]string{
		"X-RateLimit-Limit":     fmt.Sprintf("%d", r.Limit),
		"X-RateLimit-Remaining": fmt.Sprintf("%d", r.Remaining),
	}
	if !r.Allowed {
		headers["Retry-After"] = fmt.Sprintf("%.0f", r.RetryAfter.Seconds())
	}
	return headers
}

// ============================================================================
// Report
// ============================================================================

func FormatLimiterReport(kl *KeyedLimiter) string {
	stats := kl.GetStats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("        AXAR RATE LIMITER REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")

	sb.WriteString(fmt.Sprintf("  Strategy:  %s\n", kl.config.Strategy))
	sb.WriteString(fmt.Sprintf("  Rate:      %d/%s\n", kl.config.Rate, kl.config.Window))
	sb.WriteString(fmt.Sprintf("  Burst:     %d\n\n", kl.config.Burst))

	sb.WriteString(fmt.Sprintf("  Requests:  %d\n", stats.TotalRequests))
	sb.WriteString(fmt.Sprintf("  Allowed:   %d\n", stats.Allowed))
	sb.WriteString(fmt.Sprintf("  Rejected:  %d\n", stats.Rejected))
	sb.WriteString(fmt.Sprintf("  Keys:      %d\n\n", stats.UniqueKeys))

	if stats.TotalRequests > 0 {
		rejRate := float64(stats.Rejected) / float64(stats.TotalRequests) * 100
		sb.WriteString(fmt.Sprintf("  Rejection Rate: %.1f%%\n", rejRate))
		grade := "🟢 Normal"
		if rejRate > 50 {
			grade = "🔴 High"
		} else if rejRate > 20 {
			grade = "🟡 Elevated"
		}
		sb.WriteString(fmt.Sprintf("  Health:         %s\n", grade))
	}

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
