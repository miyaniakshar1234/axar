// ============================================================================
// AXAR Go Task Scheduler — Distributed task queue with scheduling
// From PRD.md: "Task scheduling, work queues, and background processing"
// the character of your code. the character of you.
// ============================================================================

package scheduler

import (
	"container/heap"
	"fmt"
	"math"
	"math/rand"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ============================================================================
// Task Priority
// ============================================================================

// TaskPriority defines execution priority
type TaskPriority int

const (
	PriorityCritical TaskPriority = 0
	PriorityHigh     TaskPriority = 1
	PriorityNormal   TaskPriority = 2
	PriorityLow      TaskPriority = 3
	PriorityIdle     TaskPriority = 4
)

func (p TaskPriority) String() string {
	switch p {
	case PriorityCritical:
		return "CRITICAL"
	case PriorityHigh:
		return "HIGH"
	case PriorityNormal:
		return "NORMAL"
	case PriorityLow:
		return "LOW"
	case PriorityIdle:
		return "IDLE"
	default:
		return "UNKNOWN"
	}
}

// ============================================================================
// Task State
// ============================================================================

// TaskState tracks lifecycle state
type TaskState int

const (
	TaskPending   TaskState = 0
	TaskRunning   TaskState = 1
	TaskCompleted TaskState = 2
	TaskFailed    TaskState = 3
	TaskCancelled TaskState = 4
	TaskRetrying  TaskState = 5
	TaskTimeout   TaskState = 6
)

func (s TaskState) String() string {
	switch s {
	case TaskPending:
		return "PENDING"
	case TaskRunning:
		return "RUNNING"
	case TaskCompleted:
		return "COMPLETED"
	case TaskFailed:
		return "FAILED"
	case TaskCancelled:
		return "CANCELLED"
	case TaskRetrying:
		return "RETRYING"
	case TaskTimeout:
		return "TIMEOUT"
	default:
		return "UNKNOWN"
	}
}

func (s TaskState) IsTerminal() bool {
	return s == TaskCompleted || s == TaskFailed || s == TaskCancelled || s == TaskTimeout
}

// ============================================================================
// Task Definition
// ============================================================================

// TaskFunc is the function a task executes
type TaskFunc func(ctx *TaskContext) error

// TaskContext provides context to running tasks
type TaskContext struct {
	ID      string
	Attempt int
	Data    map[string]interface{}
	Cancel  chan struct{}
}

// Task represents a scheduled unit of work
type Task struct {
	ID          string
	Name        string
	Priority    TaskPriority
	State       TaskState
	Handler     TaskFunc
	Data        map[string]interface{}
	CreatedAt   time.Time
	StartedAt   time.Time
	CompletedAt time.Time
	Timeout     time.Duration
	MaxRetries  int
	Attempts    int
	LastError   string
	Tags        []string
	DependsOn   []string // Task IDs this depends on
	index       int      // heap index
}

// ============================================================================
// Priority Queue (min-heap)
// ============================================================================

type PriorityQueue []*Task

func (pq PriorityQueue) Len() int { return len(pq) }

func (pq PriorityQueue) Less(i, j int) bool {
	// Lower priority number = higher priority
	if pq[i].Priority != pq[j].Priority {
		return pq[i].Priority < pq[j].Priority
	}
	// Same priority: FIFO by creation time
	return pq[i].CreatedAt.Before(pq[j].CreatedAt)
}

func (pq PriorityQueue) Swap(i, j int) {
	pq[i], pq[j] = pq[j], pq[i]
	pq[i].index = i
	pq[j].index = j
}

func (pq *PriorityQueue) Push(x interface{}) {
	n := len(*pq)
	task := x.(*Task)
	task.index = n
	*pq = append(*pq, task)
}

func (pq *PriorityQueue) Pop() interface{} {
	old := *pq
	n := len(old)
	task := old[n-1]
	old[n-1] = nil
	task.index = -1
	*pq = old[0 : n-1]
	return task
}

// ============================================================================
// Scheduler — Main orchestrator
// ============================================================================

// Scheduler manages task execution
type Scheduler struct {
	mu          sync.RWMutex
	queue       PriorityQueue
	tasks       map[string]*Task
	workers     int
	running     int32
	done        chan struct{}
	taskCh      chan *Task
	handlers    map[string]TaskFunc // Named handlers
	middleware  []MiddlewareFunc
	hooks       SchedulerHooks
	stats       SchedulerStats
	maxQueue    int
	rateLimiter *RateLimiter
}

// MiddlewareFunc wraps task execution
type MiddlewareFunc func(task *Task, next TaskFunc) error

// SchedulerHooks for lifecycle events
type SchedulerHooks struct {
	OnTaskStart    func(task *Task)
	OnTaskComplete func(task *Task)
	OnTaskFail     func(task *Task, err error)
	OnTaskRetry    func(task *Task, attempt int)
}

// SchedulerStats tracks scheduler metrics
type SchedulerStats struct {
	mu            sync.Mutex
	TasksSubmitted int64
	TasksCompleted int64
	TasksFailed    int64
	TasksCancelled int64
	TasksRetried   int64
	TasksTimedOut  int64
	TotalWaitMs    int64
	TotalExecMs    int64
	PeakQueueSize  int
}

func (s *SchedulerStats) AvgWaitMs() float64 {
	total := s.TasksCompleted + s.TasksFailed
	if total == 0 {
		return 0
	}
	return float64(s.TotalWaitMs) / float64(total)
}

func (s *SchedulerStats) AvgExecMs() float64 {
	total := s.TasksCompleted + s.TasksFailed
	if total == 0 {
		return 0
	}
	return float64(s.TotalExecMs) / float64(total)
}

func (s *SchedulerStats) SuccessRate() float64 {
	total := s.TasksCompleted + s.TasksFailed
	if total == 0 {
		return 0
	}
	return float64(s.TasksCompleted) / float64(total) * 100
}

// ============================================================================
// Rate Limiter
// ============================================================================

// RateLimiter with token bucket algorithm
type RateLimiter struct {
	mu       sync.Mutex
	tokens   float64
	maxTokens float64
	refillRate float64 // tokens per second
	lastRefill time.Time
}

// NewRateLimiter creates a rate limiter
func NewRateLimiter(maxPerSecond float64, burst int) *RateLimiter {
	return &RateLimiter{
		tokens:     float64(burst),
		maxTokens:  float64(burst),
		refillRate: maxPerSecond,
		lastRefill: time.Now(),
	}
}

func (rl *RateLimiter) Acquire() bool {
	rl.mu.Lock()
	defer rl.mu.Unlock()

	now := time.Now()
	elapsed := now.Sub(rl.lastRefill).Seconds()
	rl.tokens = math.Min(rl.maxTokens, rl.tokens+elapsed*rl.refillRate)
	rl.lastRefill = now

	if rl.tokens >= 1 {
		rl.tokens--
		return true
	}
	return false
}

// ============================================================================
// Retry Strategy
// ============================================================================

// RetryStrategy calculates delay between retries
type RetryStrategy struct {
	BaseDelay   time.Duration
	MaxDelay    time.Duration
	Multiplier  float64
	Jitter      bool
}

// DefaultRetry returns a sensible retry strategy
func DefaultRetry() RetryStrategy {
	return RetryStrategy{
		BaseDelay:  100 * time.Millisecond,
		MaxDelay:   30 * time.Second,
		Multiplier: 2.0,
		Jitter:     true,
	}
}

func (rs RetryStrategy) Delay(attempt int) time.Duration {
	delay := float64(rs.BaseDelay) * math.Pow(rs.Multiplier, float64(attempt))
	if time.Duration(delay) > rs.MaxDelay {
		delay = float64(rs.MaxDelay)
	}
	if rs.Jitter {
		jitter := delay * 0.2 * (rand.Float64()*2 - 1)
		delay += jitter
	}
	return time.Duration(delay)
}

// ============================================================================
// Constructor and API
// ============================================================================

// NewScheduler creates a new task scheduler
func NewScheduler(workers int) *Scheduler {
	s := &Scheduler{
		queue:    make(PriorityQueue, 0),
		tasks:    make(map[string]*Task),
		workers:  workers,
		done:     make(chan struct{}),
		taskCh:   make(chan *Task, workers*2),
		handlers: make(map[string]TaskFunc),
		maxQueue: 10000,
	}
	heap.Init(&s.queue)
	return s
}

// RegisterHandler registers a named task handler
func (s *Scheduler) RegisterHandler(name string, handler TaskFunc) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.handlers[name] = handler
}

// Use adds middleware
func (s *Scheduler) Use(mw MiddlewareFunc) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.middleware = append(s.middleware, mw)
}

// SetRateLimit sets a rate limiter
func (s *Scheduler) SetRateLimit(maxPerSecond float64, burst int) {
	s.rateLimiter = NewRateLimiter(maxPerSecond, burst)
}

// Submit adds a task to the queue
func (s *Scheduler) Submit(task *Task) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if len(s.queue) >= s.maxQueue {
		return fmt.Errorf("queue full: max %d tasks", s.maxQueue)
	}

	task.State = TaskPending
	task.CreatedAt = time.Now()
	if task.ID == "" {
		task.ID = generateID()
	}

	s.tasks[task.ID] = task
	heap.Push(&s.queue, task)

	s.stats.mu.Lock()
	s.stats.TasksSubmitted++
	if len(s.queue) > s.stats.PeakQueueSize {
		s.stats.PeakQueueSize = len(s.queue)
	}
	s.stats.mu.Unlock()

	return nil
}

// Cancel cancels a task
func (s *Scheduler) Cancel(taskID string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()

	task, ok := s.tasks[taskID]
	if !ok || task.State.IsTerminal() {
		return false
	}

	task.State = TaskCancelled
	task.CompletedAt = time.Now()
	s.stats.mu.Lock()
	s.stats.TasksCancelled++
	s.stats.mu.Unlock()

	return true
}

// GetTask returns a task by ID
func (s *Scheduler) GetTask(id string) *Task {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.tasks[id]
}

// Start begins processing tasks
func (s *Scheduler) Start() {
	atomic.StoreInt32(&s.running, 1)

	// Start workers
	for i := 0; i < s.workers; i++ {
		go s.worker(i)
	}

	// Start dispatcher
	go s.dispatch()
}

// Stop halts the scheduler
func (s *Scheduler) Stop() {
	atomic.StoreInt32(&s.running, 0)
	close(s.done)
}

// IsRunning checks if scheduler is active
func (s *Scheduler) IsRunning() bool {
	return atomic.LoadInt32(&s.running) == 1
}

// QueueSize returns current queue depth
func (s *Scheduler) QueueSize() int {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return len(s.queue)
}

// Stats returns scheduler statistics
func (s *Scheduler) Stats() SchedulerStats {
	s.stats.mu.Lock()
	defer s.stats.mu.Unlock()
	return s.stats
}

// ============================================================================
// Internal: Dispatcher and Workers
// ============================================================================

func (s *Scheduler) dispatch() {
	for atomic.LoadInt32(&s.running) == 1 {
		s.mu.Lock()
		if len(s.queue) == 0 {
			s.mu.Unlock()
			time.Sleep(10 * time.Millisecond)
			continue
		}

		task := heap.Pop(&s.queue).(*Task)
		s.mu.Unlock()

		if task.State == TaskCancelled {
			continue
		}

		// Check rate limit
		if s.rateLimiter != nil {
			for !s.rateLimiter.Acquire() {
				time.Sleep(5 * time.Millisecond)
				if atomic.LoadInt32(&s.running) == 0 {
					return
				}
			}
		}

		// Check dependencies
		if len(task.DependsOn) > 0 && !s.depsResolved(task) {
			s.mu.Lock()
			heap.Push(&s.queue, task)
			s.mu.Unlock()
			time.Sleep(50 * time.Millisecond)
			continue
		}

		select {
		case s.taskCh <- task:
		case <-s.done:
			return
		}
	}
}

func (s *Scheduler) worker(id int) {
	for {
		select {
		case task := <-s.taskCh:
			s.executeTask(task)
		case <-s.done:
			return
		}
	}
}

func (s *Scheduler) executeTask(task *Task) {
	task.State = TaskRunning
	task.StartedAt = time.Now()
	task.Attempts++

	waitMs := task.StartedAt.Sub(task.CreatedAt).Milliseconds()
	s.stats.mu.Lock()
	s.stats.TotalWaitMs += waitMs
	s.stats.mu.Unlock()

	if s.hooks.OnTaskStart != nil {
		s.hooks.OnTaskStart(task)
	}

	// Build execution chain with middleware
	handler := task.Handler
	s.mu.RLock()
	mws := make([]MiddlewareFunc, len(s.middleware))
	copy(mws, s.middleware)
	s.mu.RUnlock()

	for i := len(mws) - 1; i >= 0; i-- {
		mw := mws[i]
		next := handler
		handler = func(ctx *TaskContext) error {
			return mw(task, func(c *TaskContext) error {
				return next(c)
			})
		}
	}

	// Execute with timeout
	ctx := &TaskContext{
		ID:      task.ID,
		Attempt: task.Attempts,
		Data:    task.Data,
		Cancel:  make(chan struct{}),
	}

	errCh := make(chan error, 1)
	go func() {
		errCh <- handler(ctx)
	}()

	var err error
	if task.Timeout > 0 {
		select {
		case err = <-errCh:
		case <-time.After(task.Timeout):
			close(ctx.Cancel)
			err = fmt.Errorf("task timed out after %s", task.Timeout)
			task.State = TaskTimeout
			s.stats.mu.Lock()
			s.stats.TasksTimedOut++
			s.stats.mu.Unlock()
		}
	} else {
		err = <-errCh
	}

	execMs := time.Since(task.StartedAt).Milliseconds()
	s.stats.mu.Lock()
	s.stats.TotalExecMs += execMs
	s.stats.mu.Unlock()

	if err != nil {
		task.LastError = err.Error()

		if task.Attempts < task.MaxRetries && task.State != TaskTimeout {
			task.State = TaskRetrying
			s.stats.mu.Lock()
			s.stats.TasksRetried++
			s.stats.mu.Unlock()

			if s.hooks.OnTaskRetry != nil {
				s.hooks.OnTaskRetry(task, task.Attempts)
			}

			strategy := DefaultRetry()
			time.Sleep(strategy.Delay(task.Attempts))

			s.mu.Lock()
			heap.Push(&s.queue, task)
			s.mu.Unlock()
			return
		}

		task.State = TaskFailed
		task.CompletedAt = time.Now()
		s.stats.mu.Lock()
		s.stats.TasksFailed++
		s.stats.mu.Unlock()

		if s.hooks.OnTaskFail != nil {
			s.hooks.OnTaskFail(task, err)
		}
	} else {
		task.State = TaskCompleted
		task.CompletedAt = time.Now()
		s.stats.mu.Lock()
		s.stats.TasksCompleted++
		s.stats.mu.Unlock()

		if s.hooks.OnTaskComplete != nil {
			s.hooks.OnTaskComplete(task)
		}
	}
}

func (s *Scheduler) depsResolved(task *Task) bool {
	s.mu.RLock()
	defer s.mu.RUnlock()

	for _, depID := range task.DependsOn {
		dep, ok := s.tasks[depID]
		if !ok || dep.State != TaskCompleted {
			return false
		}
	}
	return true
}

// ============================================================================
// Report Formatting
// ============================================================================

// FormatStats formats scheduler statistics for display
func FormatStats(stats SchedulerStats) string {
	var sb strings.Builder
	sb.WriteString("═══════════════════════════════════════════\n")
	sb.WriteString("         AXAR TASK SCHEDULER STATS\n")
	sb.WriteString("═══════════════════════════════════════════\n\n")
	sb.WriteString(fmt.Sprintf("  Submitted:  %d\n", stats.TasksSubmitted))
	sb.WriteString(fmt.Sprintf("  Completed:  %d\n", stats.TasksCompleted))
	sb.WriteString(fmt.Sprintf("  Failed:     %d\n", stats.TasksFailed))
	sb.WriteString(fmt.Sprintf("  Cancelled:  %d\n", stats.TasksCancelled))
	sb.WriteString(fmt.Sprintf("  Retried:    %d\n", stats.TasksRetried))
	sb.WriteString(fmt.Sprintf("  Timed Out:  %d\n", stats.TasksTimedOut))
	sb.WriteString(fmt.Sprintf("  Peak Queue: %d\n\n", stats.PeakQueueSize))
	sb.WriteString(fmt.Sprintf("  Avg Wait:   %.1fms\n", stats.AvgWaitMs()))
	sb.WriteString(fmt.Sprintf("  Avg Exec:   %.1fms\n", stats.AvgExecMs()))
	sb.WriteString(fmt.Sprintf("  Success %%:  %.1f%%\n", stats.SuccessRate()))
	sb.WriteString("═══════════════════════════════════════════\n")
	return sb.String()
}

// ============================================================================
// Helpers
// ============================================================================

var taskCounter int64

func generateID() string {
	n := atomic.AddInt64(&taskCounter, 1)
	return fmt.Sprintf("task_%d_%d", time.Now().UnixMilli(), n)
}
