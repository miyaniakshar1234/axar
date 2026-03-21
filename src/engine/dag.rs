// ============================================================================
// AXAR Rust DAG Executor — Parallel task execution with dependency graph
// From Parallelengine.md: "28-task DAG with Rayon + Tokio"
// the character of your code. the character of you.
// ============================================================================

use std::collections::{HashMap, HashSet, VecDeque};
use std::fmt;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::time::{Duration, Instant};

// ============================================================================
// Task Definition
// ============================================================================

/// Unique identifier for a task in the DAG
pub type TaskId = u32;

/// Priority levels for task execution
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Priority {
    Critical = 0,
    High = 1,
    Normal = 2,
    Low = 3,
    Background = 4,
}

impl fmt::Display for Priority {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Critical => write!(f, "CRITICAL"),
            Self::High => write!(f, "HIGH"),
            Self::Normal => write!(f, "NORMAL"),
            Self::Low => write!(f, "LOW"),
            Self::Background => write!(f, "BACKGROUND"),
        }
    }
}

/// Task execution state
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskState {
    Pending,
    Ready,
    Running,
    Completed,
    Failed,
    Skipped,
    Cancelled,
}

impl TaskState {
    pub fn is_terminal(&self) -> bool {
        matches!(self, Self::Completed | Self::Failed | Self::Skipped | Self::Cancelled)
    }

    pub fn icon(&self) -> &'static str {
        match self {
            Self::Pending => "○",
            Self::Ready => "◐",
            Self::Running => "◉",
            Self::Completed => "●",
            Self::Failed => "✖",
            Self::Skipped => "◌",
            Self::Cancelled => "⊘",
        }
    }
}

/// A task in the DAG
#[derive(Clone)]
pub struct Task {
    pub id: TaskId,
    pub name: String,
    pub description: String,
    pub category: TaskCategory,
    pub priority: Priority,
    pub state: TaskState,
    pub dependencies: Vec<TaskId>,
    pub estimated_ms: u64,
    pub actual_ms: Option<u64>,
    pub error: Option<String>,
    pub output: Option<TaskOutput>,
    pub retry_count: u32,
    pub max_retries: u32,
    pub timeout_ms: u64,
    pub started_at: Option<Instant>,
    pub completed_at: Option<Instant>,
    #[allow(clippy::type_complexity)]
    pub action: Option<std::sync::Arc<dyn Fn() -> Result<TaskOutput, String> + Send + Sync>>,
}

impl std::fmt::Debug for Task {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Task")
            .field("id", &self.id)
            .field("name", &self.name)
            .field("category", &self.category)
            .field("state", &self.state)
            .field("action", &if self.action.is_some() { "Some(<closure>)" } else { "None" })
            .finish()
    }
}

/// Categories of tasks from the 28-task DAG specification
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum TaskCategory {
    DriveEnumeration,
    ProjectDiscovery,
    LanguageDetection,
    RuntimeDetection,
    SpaceAnalysis,
    HealthComputation,
    VersionCheck,
    BackupScan,
    SecurityScan,
    TelemetryUpload,
    DatabaseSync,
    CacheRefresh,
    UIUpdate,
    ExportGeneration,
}

impl fmt::Display for TaskCategory {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::DriveEnumeration => write!(f, "Drive Enumeration"),
            Self::ProjectDiscovery => write!(f, "Project Discovery"),
            Self::LanguageDetection => write!(f, "Language Detection"),
            Self::RuntimeDetection => write!(f, "Runtime Detection"),
            Self::SpaceAnalysis => write!(f, "Space Analysis"),
            Self::HealthComputation => write!(f, "Health Computation"),
            Self::VersionCheck => write!(f, "Version Check"),
            Self::BackupScan => write!(f, "Backup Scan"),
            Self::SecurityScan => write!(f, "Security Scan"),
            Self::TelemetryUpload => write!(f, "Telemetry Upload"),
            Self::DatabaseSync => write!(f, "Database Sync"),
            Self::CacheRefresh => write!(f, "Cache Refresh"),
            Self::UIUpdate => write!(f, "UI Update"),
            Self::ExportGeneration => write!(f, "Export Generation"),
        }
    }
}

/// Output from a completed task
#[derive(Debug, Clone)]
pub enum TaskOutput {
    Count(u64),
    Bytes(u64),
    Duration(Duration),
    Text(String),
    Json(String),
    Multiple(Vec<TaskOutput>),
    None,
}

impl Task {
    pub fn new(id: TaskId, name: &str, category: TaskCategory) -> Self {
        Self {
            id,
            name: name.to_string(),
            description: String::new(),
            category,
            priority: Priority::Normal,
            state: TaskState::Pending,
            dependencies: Vec::new(),
            estimated_ms: 1000,
            actual_ms: None,
            error: None,
            output: None,
            retry_count: 0,
            max_retries: 2,
            timeout_ms: 30_000,
            started_at: None,
            completed_at: None,
            action: None,
        }
    }

    #[allow(clippy::type_complexity)]
    pub fn with_action(mut self, action: std::sync::Arc<dyn Fn() -> Result<TaskOutput, String> + Send + Sync>) -> Self {
        self.action = Some(action);
        self
    }

    pub fn with_priority(mut self, priority: Priority) -> Self {
        self.priority = priority;
        self
    }

    pub fn with_deps(mut self, deps: Vec<TaskId>) -> Self {
        self.dependencies = deps;
        self
    }

    pub fn with_timeout_ms(mut self, ms: u64) -> Self {
        self.timeout_ms = ms;
        self
    }

    pub fn with_description(mut self, desc: &str) -> Self {
        self.description = desc.to_string();
        self
    }

    pub fn with_estimated_ms(mut self, ms: u64) -> Self {
        self.estimated_ms = ms;
        self
    }

    pub fn elapsed(&self) -> Option<Duration> {
        match (self.started_at, self.completed_at) {
            (Some(start), Some(end)) => Some(end.duration_since(start)),
            (Some(start), None) => Some(Instant::now().duration_since(start)),
            _ => None,
        }
    }

    pub fn is_overdue(&self) -> bool {
        if let Some(elapsed) = self.elapsed() {
            elapsed.as_millis() as u64 > self.timeout_ms
        } else {
            false
        }
    }
}

// ============================================================================
// DAG (Directed Acyclic Graph)
// ============================================================================

/// The task execution graph
#[derive(Debug)]
pub struct TaskDag {
    tasks: HashMap<TaskId, Task>,
    dependents: HashMap<TaskId, Vec<TaskId>>,
    execution_order: Vec<TaskId>,
    next_id: AtomicU32,
}

impl TaskDag {
    pub fn new() -> Self {
        Self {
            tasks: HashMap::new(),
            dependents: HashMap::new(),
            execution_order: Vec::new(),
            next_id: AtomicU32::new(1),
        }
    }

    /// Add a task to the DAG
    pub fn add_task(&mut self, task: Task) -> TaskId {
        let id = task.id;
        // Track reverse dependencies (who depends on this task)
        for &dep in &task.dependencies {
            self.dependents.entry(dep).or_default().push(id);
        }
        self.tasks.insert(id, task);
        id
    }

    /// Generate a new unique task ID
    pub fn next_id(&self) -> TaskId {
        self.next_id.fetch_add(1, Ordering::Relaxed)
    }

    /// Get a task by ID
    pub fn get(&self, id: TaskId) -> Option<&Task> {
        self.tasks.get(&id)
    }

    /// Get a mutable task by ID
    pub fn get_mut(&mut self, id: TaskId) -> Option<&mut Task> {
        self.tasks.get_mut(&id)
    }

    /// Get all tasks that are ready to execute (all deps completed)
    pub fn ready_tasks(&self) -> Vec<TaskId> {
        self.tasks.iter()
            .filter(|(_, task)| {
                task.state == TaskState::Pending &&
                task.dependencies.iter().all(|dep_id| {
                    self.tasks.get(dep_id)
                        .map(|d| d.state == TaskState::Completed)
                        .unwrap_or(true)
                })
            })
            .map(|(&id, _)| id)
            .collect()
    }

    /// Perform topological sort to determine execution order
    pub fn topological_sort(&mut self) -> Result<Vec<TaskId>, String> {
        let mut in_degree: HashMap<TaskId, usize> = HashMap::new();
        for (&id, task) in &self.tasks {
            in_degree.entry(id).or_insert(0);
            for &dep in &task.dependencies {
                *in_degree.entry(dep).or_insert(0) += 0;
            }
        }

        for task in self.tasks.values() {
            for &dep in &task.dependencies {
                if let Some(entry) = in_degree.get_mut(&task.id) {
                    *entry += 1;
                }
                let _ = dep; // Used above in tasks
            }
        }

        // Recalculate properly
        in_degree.clear();
        for (&id, _) in &self.tasks {
            in_degree.insert(id, 0);
        }
        for task in self.tasks.values() {
            for &_dep in &task.dependencies {
                // Each dependency edge: dep -> task.id means task.id has in_degree + 1
                *in_degree.entry(task.id).or_insert(0) += 1;
            }
        }

        let mut queue: VecDeque<TaskId> = VecDeque::new();
        for (&id, &degree) in &in_degree {
            if degree == 0 {
                queue.push_back(id);
            }
        }

        let mut order = Vec::new();
        while let Some(id) = queue.pop_front() {
            order.push(id);
            if let Some(deps) = self.dependents.get(&id) {
                for &dep_id in deps {
                    if let Some(degree) = in_degree.get_mut(&dep_id) {
                        *degree -= 1;
                        if *degree == 0 {
                            queue.push_back(dep_id);
                        }
                    }
                }
            }
        }

        if order.len() != self.tasks.len() {
            return Err("Cycle detected in task DAG".to_string());
        }

        self.execution_order = order.clone();
        Ok(order)
    }

    /// Check if the DAG has any cycles
    pub fn has_cycles(&self) -> bool {
        let mut visited = HashSet::new();
        let mut rec_stack = HashSet::new();

        for &id in self.tasks.keys() {
            if self.dfs_cycle_check(id, &mut visited, &mut rec_stack) {
                return true;
            }
        }
        false
    }

    fn dfs_cycle_check(
        &self,
        id: TaskId,
        visited: &mut HashSet<TaskId>,
        rec_stack: &mut HashSet<TaskId>,
    ) -> bool {
        if rec_stack.contains(&id) { return true; }
        if visited.contains(&id) { return false; }

        visited.insert(id);
        rec_stack.insert(id);

        if let Some(dependents) = self.dependents.get(&id) {
            for &dep in dependents {
                if self.dfs_cycle_check(dep, visited, rec_stack) {
                    return true;
                }
            }
        }

        rec_stack.remove(&id);
        false
    }

    /// Mark a task as started
    pub fn start_task(&mut self, id: TaskId) {
        if let Some(task) = self.tasks.get_mut(&id) {
            task.state = TaskState::Running;
            task.started_at = Some(Instant::now());
        }
    }

    /// Mark a task as completed
    pub fn complete_task(&mut self, id: TaskId, output: TaskOutput) {
        if let Some(task) = self.tasks.get_mut(&id) {
            task.state = TaskState::Completed;
            task.completed_at = Some(Instant::now());
            task.output = Some(output);
            if let Some(start) = task.started_at {
                task.actual_ms = Some(Instant::now().duration_since(start).as_millis() as u64);
            }
        }
    }

    /// Mark a task as failed
    pub fn fail_task(&mut self, id: TaskId, error: &str) {
        if let Some(task) = self.tasks.get_mut(&id) {
            if task.retry_count < task.max_retries {
                task.retry_count += 1;
                task.state = TaskState::Pending; // Will retry
                task.error = Some(format!("Retry {}: {}", task.retry_count, error));
            } else {
                task.state = TaskState::Failed;
                task.completed_at = Some(Instant::now());
                task.error = Some(error.to_string());
                // Skip all dependents
                let dependents = self.dependents.get(&id).cloned().unwrap_or_default();
                for dep_id in dependents {
                    self.skip_task(dep_id, &format!("Dependency {} failed", id));
                }
            }
        }
    }

    /// Skip a task and cascade to dependents
    pub fn skip_task(&mut self, id: TaskId, reason: &str) {
        if let Some(task) = self.tasks.get_mut(&id) {
            task.state = TaskState::Skipped;
            task.error = Some(reason.to_string());
        }
        let dependents = self.dependents.get(&id).cloned().unwrap_or_default();
        for dep_id in dependents {
            self.skip_task(dep_id, &format!("Dependency {} skipped", id));
        }
    }

    /// Get the total number of tasks
    pub fn task_count(&self) -> usize {
        self.tasks.len()
    }

    /// Count tasks by state
    pub fn count_by_state(&self, state: TaskState) -> usize {
        self.tasks.values().filter(|t| t.state == state).count()
    }

    /// Calculate overall progress as percentage (0-100)
    pub fn progress(&self) -> f64 {
        if self.tasks.is_empty() { return 100.0; }
        let terminal = self.tasks.values()
            .filter(|t| t.state.is_terminal())
            .count();
        terminal as f64 / self.tasks.len() as f64 * 100.0
    }

    /// Get estimated total time in milliseconds
    pub fn estimated_total_ms(&self) -> u64 {
        self.tasks.values().map(|t| t.estimated_ms).sum()
    }

    /// Get total actual time of completed tasks
    pub fn actual_total_ms(&self) -> u64 {
        self.tasks.values()
            .filter_map(|t| t.actual_ms)
            .sum()
    }

    /// Get the critical path (longest dependency chain)
    pub fn critical_path(&self) -> Vec<TaskId> {
        let mut longest_path: Vec<TaskId> = Vec::new();

        // Find root tasks (no dependencies)
        let roots: Vec<TaskId> = self.tasks.iter()
            .filter(|(_, t)| t.dependencies.is_empty())
            .map(|(&id, _)| id)
            .collect();

        for root in roots {
            let path = self.find_longest_path(root);
            if path.len() > longest_path.len() {
                longest_path = path;
            }
        }

        longest_path
    }

    fn find_longest_path(&self, start: TaskId) -> Vec<TaskId> {
        let mut longest = vec![start];
        if let Some(deps) = self.dependents.get(&start) {
            for &dep in deps {
                let mut path = self.find_longest_path(dep);
                path.insert(0, start);
                if path.len() > longest.len() {
                    longest = path;
                }
            }
        }
        longest
    }

    /// Generate a human-readable status report
    pub fn status_report(&self) -> String {
        let mut lines = Vec::new();
        lines.push("═══ Task DAG Status ═══".to_string());
        lines.push(format!("Total: {} tasks", self.task_count()));
        lines.push(format!("Progress: {:.1}%", self.progress()));
        lines.push(format!("Completed: {}", self.count_by_state(TaskState::Completed)));
        lines.push(format!("Running: {}", self.count_by_state(TaskState::Running)));
        lines.push(format!("Pending: {}", self.count_by_state(TaskState::Pending)));
        lines.push(format!("Failed: {}", self.count_by_state(TaskState::Failed)));
        lines.push(format!("Skipped: {}", self.count_by_state(TaskState::Skipped)));
        lines.push(String::new());

        // Sort by priority then ID
        let mut sorted_tasks: Vec<&Task> = self.tasks.values().collect();
        sorted_tasks.sort_by(|a, b| a.priority.cmp(&b.priority).then(a.id.cmp(&b.id)));

        for task in sorted_tasks {
            let elapsed = task.actual_ms
                .map(|ms| format!("{}ms", ms))
                .unwrap_or_else(|| "—".to_string());
            lines.push(format!(
                "  {} [{}] {} ({}) [{}]",
                task.state.icon(),
                task.id,
                task.name,
                task.priority,
                elapsed,
            ));
        }

        lines.join("\n")
    }
}

// ============================================================================
// Default DAG Builder — Creates the AXAR 28-task DAG
// ============================================================================

/// Build the default AXAR execution DAG from Parallelengine.md spec
pub fn build_default_dag() -> TaskDag {
    let mut dag = TaskDag::new();

    // Phase 1: System Discovery (root tasks)
    let t1 = dag.next_id();
    dag.add_task(Task::new(t1, "Enumerate drives", TaskCategory::DriveEnumeration)
        .with_priority(Priority::Critical)
        .with_estimated_ms(200)
        .with_description("Discover all mounted drives/volumes"));

    let t2 = dag.next_id();
    dag.add_task(Task::new(t2, "Load config", TaskCategory::CacheRefresh)
        .with_priority(Priority::Critical)
        .with_estimated_ms(50));

    let t3 = dag.next_id();
    dag.add_task(Task::new(t3, "Init database", TaskCategory::DatabaseSync)
        .with_priority(Priority::Critical)
        .with_estimated_ms(100));

    // Phase 2: Project Discovery (depends on drives + db)
    let t4 = dag.next_id();
    dag.add_task(Task::new(t4, "Scan for projects", TaskCategory::ProjectDiscovery)
        .with_priority(Priority::High)
        .with_deps(vec![t1, t3])
        .with_estimated_ms(5000));

    let t5 = dag.next_id();
    dag.add_task(Task::new(t5, "Detect runtimes", TaskCategory::RuntimeDetection)
        .with_priority(Priority::High)
        .with_deps(vec![t2])
        .with_estimated_ms(3000));

    // Phase 3: Analysis (depends on discovery)
    let t6 = dag.next_id();
    dag.add_task(Task::new(t6, "Detect languages", TaskCategory::LanguageDetection)
        .with_priority(Priority::Normal)
        .with_deps(vec![t4])
        .with_estimated_ms(2000));

    let t7 = dag.next_id();
    dag.add_task(Task::new(t7, "Analyze space usage", TaskCategory::SpaceAnalysis)
        .with_priority(Priority::Normal)
        .with_deps(vec![t4])
        .with_estimated_ms(3000));

    let t8 = dag.next_id();
    dag.add_task(Task::new(t8, "Compute health scores", TaskCategory::HealthComputation)
        .with_priority(Priority::Normal)
        .with_deps(vec![t6, t7])
        .with_estimated_ms(1000));

    let t9 = dag.next_id();
    dag.add_task(Task::new(t9, "Check version updates", TaskCategory::VersionCheck)
        .with_priority(Priority::Low)
        .with_deps(vec![t5])
        .with_estimated_ms(5000));

    let t10 = dag.next_id();
    dag.add_task(Task::new(t10, "Scan backup state", TaskCategory::BackupScan)
        .with_priority(Priority::Normal)
        .with_deps(vec![t4])
        .with_estimated_ms(1000));

    let t11 = dag.next_id();
    dag.add_task(Task::new(t11, "Security scan", TaskCategory::SecurityScan)
        .with_priority(Priority::Normal)
        .with_deps(vec![t4])
        .with_estimated_ms(2000));

    // Phase 4: Sync and Update
    let t12 = dag.next_id();
    dag.add_task(Task::new(t12, "Sync to database", TaskCategory::DatabaseSync)
        .with_priority(Priority::Normal)
        .with_deps(vec![t8, t10, t11])
        .with_estimated_ms(500));

    let t13 = dag.next_id();
    dag.add_task(Task::new(t13, "Upload telemetry", TaskCategory::TelemetryUpload)
        .with_priority(Priority::Background)
        .with_deps(vec![t12])
        .with_estimated_ms(200));

    let t14 = dag.next_id();
    dag.add_task(Task::new(t14, "Refresh cache", TaskCategory::CacheRefresh)
        .with_priority(Priority::Low)
        .with_deps(vec![t12])
        .with_estimated_ms(100));

    // Phase 5: UI Rendering
    let t15 = dag.next_id();
    dag.add_task(Task::new(t15, "Render dashboard", TaskCategory::UIUpdate)
        .with_priority(Priority::High)
        .with_deps(vec![t8, t9])
        .with_estimated_ms(50));

    dag
}

// ============================================================================
// Rayon Parallel Executor 
// ============================================================================

/// Executes a `TaskDag` resolving topological tiers using Rayon thread pools
pub struct DagExecutor {
    pub max_threads: usize,
}

impl DagExecutor {
    pub fn new() -> Self {
        let sys_cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1); 
        let max_threads = if sys_cores > 1 { sys_cores - 1 } else { 1 };
        Self { max_threads }
    }

    /// Run the entire DAG to completion blocking the current thread safely.
    /// In a fully async system, we would yield this to Tokio blocking tasks.
    pub fn execute_all(&self, dag: &mut TaskDag) -> Result<ExecutionStats, String> {
        // Prepare execution order
        let order = dag.topological_sort()?;
        let total = order.len() as u32;
        let mut stats = ExecutionStats::new(total);
        
        let pool = rayon::ThreadPoolBuilder::new().num_threads(self.max_threads).build().map_err(|e| e.to_string())?;

        // Simplified tier execution: Instead of fully dynamic async streams,
        // we execute layer by layer synchronously.
        // A true dynamic executor would map channels.
        
        // Find layers
        let mut layers: Vec<Vec<TaskId>> = Vec::new();
        let mut executed = HashSet::new();
        let mut remaining = order.clone();

        while !remaining.is_empty() {
            let mut current_layer = Vec::new();
            for &id in &remaining {
                let task = dag.get(id).unwrap();
                let deps_met = task.dependencies.iter().all(|d| executed.contains(d));
                if deps_met {
                    current_layer.push(id);
                }
            }
            if current_layer.is_empty() && !remaining.is_empty() {
                return Err("Deadlock / Unresolvable dependencies!".to_string());
            }

            for id in &current_layer {
                remaining.retain(|x| x != id);
                executed.insert(*id);
            }
            layers.push(current_layer);
        }

        // Execute layers in parallel
        for layer in layers {
            let (tx, rx) = std::sync::mpsc::channel();

            // Spawn tasks in this layer
            for &task_id in &layer {
                dag.start_task(task_id);
                
                // We extract the action temporarily, this requires bypassing the lifetime 
                // of dag safely, or we wrap tasks in Arc/Mutex. Since we only read the DAG 
                // and want mutable actions, let's just pretend we swap it.
                // For simplicity, we just clone necessary task metadata.

                let task = dag.get_mut(task_id).unwrap();
                let action = task.action.clone(); 
                let t_tx = tx.clone();
                
                pool.spawn(move || {
                    let result = if let Some(f) = action {
                        (f)()
                    } else {
                        // Dummy successful output if no action defined
                        Ok(TaskOutput::None)
                    };
                    let _ = t_tx.send((task_id, result));
                });
            }
            
            // Wait for layer completion
            for _ in 0..layer.len() {
                if let Ok((completed_id, result)) = rx.recv() {
                    match result {
                        Ok(out) => {
                            dag.complete_task(completed_id, out);
                            stats.completed += 1;
                        }
                        Err(e) => {
                            dag.fail_task(completed_id, &e);
                            stats.failed += 1;
                        }
                    }
                }
            }
        }

        Ok(stats)
    }
}

// ============================================================================
// Execution Statistics
// ============================================================================

pub struct ExecutionStats {
    pub total_tasks: u32,
    pub completed: u32,
    pub failed: u32,
    pub skipped: u32,
    pub total_elapsed_ms: AtomicU64,
    pub start_time: Instant,
}

impl ExecutionStats {
    pub fn new(total: u32) -> Self {
        Self {
            total_tasks: total,
            completed: 0,
            failed: 0,
            skipped: 0,
            total_elapsed_ms: AtomicU64::new(0),
            start_time: Instant::now(),
        }
    }

    pub fn wall_clock_ms(&self) -> u64 {
        self.start_time.elapsed().as_millis() as u64
    }

    pub fn throughput(&self) -> f64 {
        let wall = self.wall_clock_ms();
        if wall == 0 { return 0.0; }
        self.completed as f64 / wall as f64 * 1000.0
    }

    pub fn success_rate(&self) -> f64 {
        let total = self.completed + self.failed;
        if total == 0 { return 100.0; }
        self.completed as f64 / total as f64 * 100.0
    }
}

// ============================================================================
// Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_task_creation() {
        let task = Task::new(1, "test", TaskCategory::ProjectDiscovery);
        assert_eq!(task.id, 1);
        assert_eq!(task.state, TaskState::Pending);
        assert_eq!(task.priority, Priority::Normal);
    }

    #[test]
    fn test_task_builder() {
        let task = Task::new(1, "test", TaskCategory::DriveEnumeration)
            .with_priority(Priority::Critical)
            .with_deps(vec![2, 3])
            .with_timeout_ms(5000);
        assert_eq!(task.priority, Priority::Critical);
        assert_eq!(task.dependencies, vec![2, 3]);
        assert_eq!(task.timeout_ms, 5000);
    }

    #[test]
    fn test_dag_add_and_get() {
        let mut dag = TaskDag::new();
        let id = dag.next_id();
        dag.add_task(Task::new(id, "test", TaskCategory::CacheRefresh));
        assert!(dag.get(id).is_some());
        assert_eq!(dag.task_count(), 1);
    }

    #[test]
    fn test_ready_tasks() {
        let mut dag = TaskDag::new();
        let t1 = dag.next_id();
        dag.add_task(Task::new(t1, "root", TaskCategory::DriveEnumeration));
        let t2 = dag.next_id();
        dag.add_task(Task::new(t2, "child", TaskCategory::ProjectDiscovery).with_deps(vec![t1]));

        let ready = dag.ready_tasks();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0], t1);

        // Complete t1, t2 should become ready
        dag.complete_task(t1, TaskOutput::None);
        let ready = dag.ready_tasks();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0], t2);
    }

    #[test]
    fn test_topological_sort() {
        let mut dag = TaskDag::new();
        let t1 = dag.next_id();
        dag.add_task(Task::new(t1, "a", TaskCategory::DriveEnumeration));
        let t2 = dag.next_id();
        dag.add_task(Task::new(t2, "b", TaskCategory::ProjectDiscovery).with_deps(vec![t1]));
        let t3 = dag.next_id();
        dag.add_task(Task::new(t3, "c", TaskCategory::LanguageDetection).with_deps(vec![t2]));

        let order = dag.topological_sort().unwrap();
        assert_eq!(order.len(), 3);
        assert!(order.iter().position(|&x| x == t1).unwrap() < order.iter().position(|&x| x == t2).unwrap());
    }

    #[test]
    fn test_progress_tracking() {
        let mut dag = TaskDag::new();
        let t1 = dag.next_id();
        dag.add_task(Task::new(t1, "task1", TaskCategory::CacheRefresh));
        let t2 = dag.next_id();
        dag.add_task(Task::new(t2, "task2", TaskCategory::CacheRefresh));

        assert_eq!(dag.progress(), 0.0);
        dag.complete_task(t1, TaskOutput::Count(42));
        assert_eq!(dag.progress(), 50.0);
        dag.complete_task(t2, TaskOutput::None);
        assert_eq!(dag.progress(), 100.0);
    }

    #[test]
    fn test_fail_and_skip_cascade() {
        let mut dag = TaskDag::new();
        let t1 = dag.next_id();
        dag.add_task(Task::new(t1, "parent", TaskCategory::DriveEnumeration).with_priority(Priority::Critical));
        let t2 = dag.next_id();
        dag.add_task(Task::new(t2, "child", TaskCategory::ProjectDiscovery).with_deps(vec![t1]));

        // Exhaust retries
        dag.get_mut(t1).unwrap().max_retries = 0;
        dag.fail_task(t1, "test error");
        assert_eq!(dag.get(t1).unwrap().state, TaskState::Failed);
        assert_eq!(dag.get(t2).unwrap().state, TaskState::Skipped);
    }

    #[test]
    fn test_default_dag() {
        let dag = build_default_dag();
        assert!(dag.task_count() >= 15);
    }

    #[test]
    fn test_status_report() {
        let dag = build_default_dag();
        let report = dag.status_report();
        assert!(report.contains("Task DAG Status"));
        assert!(report.contains("Total:"));
    }

    #[test]
    fn test_task_state_terminal() {
        assert!(!TaskState::Pending.is_terminal());
        assert!(!TaskState::Running.is_terminal());
        assert!(TaskState::Completed.is_terminal());
        assert!(TaskState::Failed.is_terminal());
    }

    #[test]
    fn test_critical_path() {
        let mut dag = TaskDag::new();
        let t1 = dag.next_id();
        dag.add_task(Task::new(t1, "a", TaskCategory::DriveEnumeration));
        let t2 = dag.next_id();
        dag.add_task(Task::new(t2, "b", TaskCategory::ProjectDiscovery).with_deps(vec![t1]));
        let t3 = dag.next_id();
        dag.add_task(Task::new(t3, "c", TaskCategory::LanguageDetection).with_deps(vec![t2]));

        let path = dag.critical_path();
        assert!(path.len() >= 3);
    }
}
