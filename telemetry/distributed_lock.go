// ============================================================================
// AXAR Go Distributed Lock — Coordination primitives for concurrent access
// From PRD.md: "Mutex and semaphore for cross-service coordination"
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
// Lock State
// ============================================================================

type LockState int

const (
	LockFree     LockState = iota
	LockHeld
	LockExpired
	LockQueued
)

func (s LockState) String() string {
	names := [...]string{"free", "held", "expired", "queued"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s LockState) Emoji() string {
	emojis := [...]string{"🟢", "🔴", "⚪", "🟡"}
	if int(s) < len(emojis) { return emojis[s] }
	return "❓"
}

// ============================================================================
// Lock Entry
// ============================================================================

type LockEntry struct {
	Key        string
	Owner      string
	State      LockState
	AcquiredAt time.Time
	ExpiresAt  time.Time
	TTL        time.Duration
	Renewals   int
	WaitQueue  []string
}

func NewLockEntry(key, owner string, ttl time.Duration) *LockEntry {
	now := time.Now()
	return &LockEntry{
		Key:        key,
		Owner:      owner,
		State:      LockHeld,
		AcquiredAt: now,
		ExpiresAt:  now.Add(ttl),
		TTL:        ttl,
		WaitQueue:  make([]string, 0),
	}
}

func (le *LockEntry) IsExpired() bool {
	return time.Now().After(le.ExpiresAt)
}

func (le *LockEntry) Renew(ttl time.Duration) {
	le.ExpiresAt = time.Now().Add(ttl)
	le.Renewals++
}

func (le *LockEntry) Remaining() time.Duration {
	r := time.Until(le.ExpiresAt)
	if r < 0 { return 0 }
	return r
}

func (le *LockEntry) HeldDuration() time.Duration {
	return time.Since(le.AcquiredAt)
}

// ============================================================================
// Semaphore
// ============================================================================

type Semaphore struct {
	Name       string
	MaxPermits int
	Holders    map[string]time.Time
	WaitQueue  []string
	mu         sync.Mutex
	Acquired   int64
	Released   int64
}

func NewSemaphore(name string, permits int) *Semaphore {
	return &Semaphore{
		Name:       name,
		MaxPermits: permits,
		Holders:    make(map[string]time.Time),
		WaitQueue:  make([]string, 0),
	}
}

func (s *Semaphore) Acquire(owner string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()

	if len(s.Holders) < s.MaxPermits {
		s.Holders[owner] = time.Now()
		s.Acquired++
		return true
	}
	s.WaitQueue = append(s.WaitQueue, owner)
	return false
}

func (s *Semaphore) Release(owner string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()

	if _, exists := s.Holders[owner]; !exists { return false }
	delete(s.Holders, owner)
	s.Released++

	// Promote from wait queue
	if len(s.WaitQueue) > 0 {
		next := s.WaitQueue[0]
		s.WaitQueue = s.WaitQueue[1:]
		s.Holders[next] = time.Now()
		s.Acquired++
	}
	return true
}

func (s *Semaphore) Available() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.MaxPermits - len(s.Holders)
}

func (s *Semaphore) HolderCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.Holders)
}

// ============================================================================
// Lock Manager
// ============================================================================

type LockManager struct {
	mu          sync.RWMutex
	locks       map[string]*LockEntry
	semaphores  map[string]*Semaphore
	defaultTTL  time.Duration
	created     time.Time

	TotalAcquires int64
	TotalReleases int64
	TotalExpired  int64
	TotalDenied   int64
	TotalRenewals int64
}

func NewLockManager(defaultTTL time.Duration) *LockManager {
	return &LockManager{
		locks:      make(map[string]*LockEntry),
		semaphores: make(map[string]*Semaphore),
		defaultTTL: defaultTTL,
		created:    time.Now(),
	}
}

func (lm *LockManager) Acquire(key, owner string) bool {
	return lm.AcquireWithTTL(key, owner, lm.defaultTTL)
}

func (lm *LockManager) AcquireWithTTL(key, owner string, ttl time.Duration) bool {
	lm.mu.Lock()
	defer lm.mu.Unlock()

	existing, exists := lm.locks[key]
	if exists {
		if existing.IsExpired() {
			// Take over expired lock
			lm.TotalExpired++
		} else if existing.Owner != owner {
			existing.WaitQueue = append(existing.WaitQueue, owner)
			lm.TotalDenied++
			return false
		} else {
			// Already own it, renew
			existing.Renew(ttl)
			lm.TotalRenewals++
			return true
		}
	}

	lm.locks[key] = NewLockEntry(key, owner, ttl)
	lm.TotalAcquires++
	return true
}

func (lm *LockManager) Release(key, owner string) bool {
	lm.mu.Lock()
	defer lm.mu.Unlock()

	entry, exists := lm.locks[key]
	if !exists { return false }
	if entry.Owner != owner { return false }

	// Promote from wait queue
	if len(entry.WaitQueue) > 0 {
		next := entry.WaitQueue[0]
		entry.WaitQueue = entry.WaitQueue[1:]
		entry.Owner = next
		entry.AcquiredAt = time.Now()
		entry.ExpiresAt = time.Now().Add(entry.TTL)
		entry.Renewals = 0
	} else {
		delete(lm.locks, key)
	}
	lm.TotalReleases++
	return true
}

func (lm *LockManager) Renew(key, owner string, ttl time.Duration) bool {
	lm.mu.Lock()
	defer lm.mu.Unlock()

	entry, exists := lm.locks[key]
	if !exists || entry.Owner != owner { return false }
	entry.Renew(ttl)
	lm.TotalRenewals++
	return true
}

func (lm *LockManager) IsLocked(key string) bool {
	lm.mu.RLock()
	defer lm.mu.RUnlock()
	entry, exists := lm.locks[key]
	return exists && !entry.IsExpired()
}

func (lm *LockManager) Owner(key string) string {
	lm.mu.RLock()
	defer lm.mu.RUnlock()
	entry, exists := lm.locks[key]
	if !exists || entry.IsExpired() { return "" }
	return entry.Owner
}

func (lm *LockManager) CreateSemaphore(name string, permits int) *Semaphore {
	lm.mu.Lock()
	defer lm.mu.Unlock()
	s := NewSemaphore(name, permits)
	lm.semaphores[name] = s
	return s
}

func (lm *LockManager) GetSemaphore(name string) *Semaphore {
	lm.mu.RLock()
	defer lm.mu.RUnlock()
	return lm.semaphores[name]
}

func (lm *LockManager) CleanExpired() int {
	lm.mu.Lock()
	defer lm.mu.Unlock()
	cleaned := 0
	for key, entry := range lm.locks {
		if entry.IsExpired() {
			delete(lm.locks, key)
			cleaned++
			lm.TotalExpired++
		}
	}
	return cleaned
}

type LockManagerStats struct {
	ActiveLocks    int
	Semaphores     int
	TotalAcquires  int64
	TotalReleases  int64
	TotalExpired   int64
	TotalDenied    int64
	TotalRenewals  int64
	Uptime         time.Duration
}

func (lm *LockManager) Stats() LockManagerStats {
	lm.mu.RLock()
	defer lm.mu.RUnlock()
	return LockManagerStats{
		ActiveLocks:   len(lm.locks),
		Semaphores:    len(lm.semaphores),
		TotalAcquires: lm.TotalAcquires,
		TotalReleases: lm.TotalReleases,
		TotalExpired:  lm.TotalExpired,
		TotalDenied:   lm.TotalDenied,
		TotalRenewals: lm.TotalRenewals,
		Uptime:        time.Since(lm.created),
	}
}

func FormatLockReport(lm *LockManager) string {
	st := lm.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR LOCK MANAGER REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Active Locks:  %d\n", st.ActiveLocks))
	sb.WriteString(fmt.Sprintf("  Semaphores:    %d\n", st.Semaphores))
	sb.WriteString(fmt.Sprintf("  Acquires:      %d\n", st.TotalAcquires))
	sb.WriteString(fmt.Sprintf("  Releases:      %d\n", st.TotalReleases))
	sb.WriteString(fmt.Sprintf("  Expired:       %d\n", st.TotalExpired))
	sb.WriteString(fmt.Sprintf("  Denied:        %d\n", st.TotalDenied))
	sb.WriteString(fmt.Sprintf("  Renewals:      %d\n\n", st.TotalRenewals))

	lm.mu.RLock()
	for key, entry := range lm.locks {
		sb.WriteString(fmt.Sprintf("  %s %-20s owner=%-10s remaining=%s\n",
			entry.State.Emoji(), key, entry.Owner, entry.Remaining().Round(time.Second)))
	}
	for name, sem := range lm.semaphores {
		sb.WriteString(fmt.Sprintf("  🔓 %-20s %d/%d permits\n", name, sem.HolderCount(), sem.MaxPermits))
	}
	lm.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
