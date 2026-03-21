// ============================================================================
// AXAR Go Task Orchestrator — DAG-based task execution engine
// From PRD.md: "Directed acyclic graph task scheduling with dependencies"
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
// Task State
// ============================================================================

type TaskState int

const (
	TaskPending   TaskState = iota
	TaskQueued
	TaskRunning
	TaskCompleted
	TaskFailed
	TaskSkipped
	TaskCancelled
)

func (s TaskState) String() string {
	names := [...]string{"pending", "queued", "running", "completed", "failed", "skipped", "cancelled"}
	if int(s) < len(names) { return names[s] }
	return "unknown"
}

func (s TaskState) Emoji() string {
	emojis := [...]string{"⏳", "📋", "🔄", "✅", "❌", "⏭️", "🚫"}
	if int(s) < len(emojis) { return emojis[s] }
	return "❓"
}

func (s TaskState) IsFinal() bool {
	return s == TaskCompleted || s == TaskFailed || s == TaskSkipped || s == TaskCancelled
}

// ============================================================================
// Task
// ============================================================================

type OrchestratorTask struct {
	ID          string
	Name        string
	Description string
	State       TaskState
	Priority    int
	Dependencies []string
	Handler     func() error
	Result      interface{}
	Error       error
	StartedAt   time.Time
	CompletedAt time.Time
	Duration    time.Duration
	RetryCount  int
	MaxRetries  int
	Timeout     time.Duration
	Tags        []string
	Metadata    map[string]string
}

func NewOrchestratorTask(id, name string, handler func() error) *OrchestratorTask {
	return &OrchestratorTask{
		ID:           id,
		Name:         name,
		State:        TaskPending,
		Handler:      handler,
		Dependencies: make([]string, 0),
		MaxRetries:   0,
		Tags:         make([]string, 0),
		Metadata:     make(map[string]string),
	}
}

func (t *OrchestratorTask) DependsOn(ids ...string) *OrchestratorTask {
	t.Dependencies = append(t.Dependencies, ids...)
	return t
}

func (t *OrchestratorTask) WithPriority(p int) *OrchestratorTask { t.Priority = p; return t }
func (t *OrchestratorTask) WithRetries(n int) *OrchestratorTask { t.MaxRetries = n; return t }
func (t *OrchestratorTask) WithTimeout(d time.Duration) *OrchestratorTask { t.Timeout = d; return t }
func (t *OrchestratorTask) WithTag(tag string) *OrchestratorTask { t.Tags = append(t.Tags, tag); return t }

func (t *OrchestratorTask) IsReady(states map[string]TaskState) bool {
	for _, dep := range t.Dependencies {
		state, exists := states[dep]
		if !exists || state != TaskCompleted {
			return false
		}
	}
	return true
}

func (t *OrchestratorTask) Execute() error {
	t.State = TaskRunning
	t.StartedAt = time.Now()

	err := t.Handler()
	t.CompletedAt = time.Now()
	t.Duration = t.CompletedAt.Sub(t.StartedAt)

	if err != nil {
		t.Error = err
		if t.RetryCount < t.MaxRetries {
			t.RetryCount++
			t.State = TaskQueued
			return err
		}
		t.State = TaskFailed
		return err
	}

	t.State = TaskCompleted
	return nil
}

// ============================================================================
// DAG Orchestrator
// ============================================================================

type DAGOrchestrator struct {
	mu         sync.RWMutex
	tasks      map[string]*OrchestratorTask
	order      []string
	created    time.Time
	completed  int
	failed     int
	totalRuns  int
}

func NewDAGOrchestrator() *DAGOrchestrator {
	return &DAGOrchestrator{
		tasks:   make(map[string]*OrchestratorTask),
		order:   make([]string, 0),
		created: time.Now(),
	}
}

func (o *DAGOrchestrator) AddTask(task *OrchestratorTask) {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.tasks[task.ID] = task
	o.order = append(o.order, task.ID)
}

func (o *DAGOrchestrator) GetTask(id string) *OrchestratorTask {
	o.mu.RLock()
	defer o.mu.RUnlock()
	return o.tasks[id]
}

func (o *DAGOrchestrator) HasCycle() bool {
	visited := make(map[string]bool)
	inStack := make(map[string]bool)

	var dfs func(id string) bool
	dfs = func(id string) bool {
		visited[id] = true
		inStack[id] = true
		task := o.tasks[id]
		if task != nil {
			for _, dep := range task.Dependencies {
				if !visited[dep] { if dfs(dep) { return true } }
				if inStack[dep] { return true }
			}
		}
		inStack[id] = false
		return false
	}

	for id := range o.tasks {
		if !visited[id] { if dfs(id) { return true } }
	}
	return false
}

func (o *DAGOrchestrator) TopologicalOrder() []string {
	visited := make(map[string]bool)
	result := make([]string, 0)

	var visit func(id string)
	visit = func(id string) {
		if visited[id] { return }
		visited[id] = true
		task := o.tasks[id]
		if task != nil {
			for _, dep := range task.Dependencies {
				visit(dep)
			}
		}
		result = append(result, id)
	}

	for _, id := range o.order {
		visit(id)
	}
	return result
}

func (o *DAGOrchestrator) Execute() error {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.totalRuns++

	if o.HasCycle() {
		return fmt.Errorf("DAG contains a cycle")
	}

	order := o.TopologicalOrder()
	states := make(map[string]TaskState)
	for id := range o.tasks { states[id] = TaskPending }

	for _, id := range order {
		task := o.tasks[id]
		if task == nil { continue }

		if !task.IsReady(states) {
			task.State = TaskSkipped
			states[id] = TaskSkipped
			continue
		}

		err := task.Execute()
		states[id] = task.State

		if err != nil && task.State == TaskFailed {
			o.failed++
			// Skip downstream tasks
			for _, downID := range order {
				downTask := o.tasks[downID]
				if downTask != nil {
					for _, dep := range downTask.Dependencies {
						if dep == id {
							downTask.State = TaskSkipped
							states[downID] = TaskSkipped
						}
					}
				}
			}
		} else if task.State == TaskCompleted {
			o.completed++
		}
	}
	return nil
}

func (o *DAGOrchestrator) Reset() {
	o.mu.Lock()
	defer o.mu.Unlock()
	for _, task := range o.tasks {
		task.State = TaskPending
		task.Error = nil
		task.RetryCount = 0
	}
}

type OrchestratorStats struct {
	Total     int
	Completed int
	Failed    int
	Skipped   int
	Pending   int
	TotalRuns int
	Uptime    time.Duration
}

func (o *DAGOrchestrator) Stats() OrchestratorStats {
	o.mu.RLock()
	defer o.mu.RUnlock()
	stats := OrchestratorStats{
		Total:     len(o.tasks),
		TotalRuns: o.totalRuns,
		Uptime:    time.Since(o.created),
	}
	for _, t := range o.tasks {
		switch t.State {
		case TaskCompleted: stats.Completed++
		case TaskFailed:    stats.Failed++
		case TaskSkipped:   stats.Skipped++
		case TaskPending:   stats.Pending++
		}
	}
	return stats
}

func FormatOrchestratorReport(o *DAGOrchestrator) string {
	stats := o.Stats()
	var sb strings.Builder
	sb.WriteString(strings.Repeat("═", 50) + "\n")
	sb.WriteString("       AXAR TASK ORCHESTRATOR REPORT\n")
	sb.WriteString(strings.Repeat("═", 50) + "\n\n")
	sb.WriteString(fmt.Sprintf("  Tasks:     %d\n", stats.Total))
	sb.WriteString(fmt.Sprintf("  ✅ Done:    %d\n", stats.Completed))
	sb.WriteString(fmt.Sprintf("  ❌ Failed:  %d\n", stats.Failed))
	sb.WriteString(fmt.Sprintf("  ⏭️ Skipped: %d\n", stats.Skipped))
	sb.WriteString(fmt.Sprintf("  ⏳ Pending: %d\n", stats.Pending))
	sb.WriteString(fmt.Sprintf("  Runs:      %d\n\n", stats.TotalRuns))

	o.mu.RLock()
	order := o.TopologicalOrder()
	for _, id := range order {
		t := o.tasks[id]
		deps := ""
		if len(t.Dependencies) > 0 { deps = " ← " + strings.Join(t.Dependencies, ", ") }
		sb.WriteString(fmt.Sprintf("  %s %-15s %s%s\n", t.State.Emoji(), t.ID, t.Name, deps))
	}
	o.mu.RUnlock()

	sb.WriteString("\n" + strings.Repeat("═", 50) + "\n")
	return sb.String()
}
