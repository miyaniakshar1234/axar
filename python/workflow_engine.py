"""
AXAR Python Workflow Engine — Directed acyclic graph task orchestration
From PRD.md: "Pipeline execution for multi-step scan workflows"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
import time


# ============================================================================
# Task Status
# ============================================================================

class WFStatus(Enum):
    PENDING = "pending"
    READY = "ready"
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"
    SKIPPED = "skipped"
    CANCELLED = "cancelled"

    @property
    def emoji(self):
        return {
            "pending": "⏳", "ready": "🟢", "running": "🔄",
            "completed": "✅", "failed": "❌", "skipped": "⏭️",
            "cancelled": "🚫",
        }.get(self.value, "❓")

    @property
    def is_terminal(self):
        return self in (WFStatus.COMPLETED, WFStatus.FAILED, WFStatus.SKIPPED, WFStatus.CANCELLED)


# ============================================================================
# Task Priority
# ============================================================================

class WFPriority(Enum):
    LOW = 0
    NORMAL = 1
    HIGH = 2
    CRITICAL = 3


# ============================================================================
# Workflow Task
# ============================================================================

@dataclass
class WFTask:
    id: str
    name: str
    handler: Optional[Callable] = None
    status: WFStatus = WFStatus.PENDING
    priority: WFPriority = WFPriority.NORMAL
    depends_on: list = field(default_factory=list)
    result: Any = None
    error: str = ""
    retries: int = 0
    max_retries: int = 3
    timeout_sec: float = 60.0
    started_at: float = 0.0
    finished_at: float = 0.0
    metadata: dict = field(default_factory=dict)

    @property
    def duration(self) -> float:
        if self.started_at and self.finished_at:
            return round(self.finished_at - self.started_at, 3)
        return 0.0

    @property
    def is_ready(self) -> bool:
        return self.status == WFStatus.PENDING and not self.depends_on

    def can_run(self, completed_ids: set) -> bool:
        return (self.status == WFStatus.PENDING and
                all(dep in completed_ids for dep in self.depends_on))

    def execute(self, context: dict) -> Any:
        self.status = WFStatus.RUNNING
        self.started_at = time.time()
        try:
            if self.handler:
                self.result = self.handler(context)
            else:
                self.result = f"Task {self.id} completed (no handler)"
            self.status = WFStatus.COMPLETED
        except Exception as e:
            self.retries += 1
            if self.retries < self.max_retries:
                self.status = WFStatus.PENDING
                self.error = str(e)
            else:
                self.status = WFStatus.FAILED
                self.error = str(e)
        finally:
            self.finished_at = time.time()
        return self.result


# ============================================================================
# Workflow Definition
# ============================================================================

@dataclass
class WorkflowDef:
    id: str
    name: str
    description: str = ""
    tasks: dict = field(default_factory=dict)
    version: str = "1.0.0"
    created_at: float = field(default_factory=time.time)

    def add_task(self, task: WFTask):
        self.tasks[task.id] = task

    def remove_task(self, task_id: str) -> bool:
        if task_id in self.tasks:
            del self.tasks[task_id]
            # Clean up dependencies
            for t in self.tasks.values():
                if task_id in t.depends_on:
                    t.depends_on.remove(task_id)
            return True
        return False

    def get_task(self, task_id: str) -> Optional[WFTask]:
        return self.tasks.get(task_id)

    def task_count(self) -> int:
        return len(self.tasks)

    def execution_order(self) -> list:
        """Topological sort — Kahn's algorithm."""
        in_degree = {tid: 0 for tid in self.tasks}
        for t in self.tasks.values():
            for dep in t.depends_on:
                if dep in in_degree:
                    in_degree[t.id] = in_degree.get(t.id, 0) + 1

        queue = sorted(
            [tid for tid, deg in in_degree.items() if deg == 0],
            key=lambda x: self.tasks[x].priority.value,
            reverse=True
        )
        order = []

        while queue:
            tid = queue.pop(0)
            order.append(tid)
            for t in self.tasks.values():
                if tid in t.depends_on:
                    in_degree[t.id] -= 1
                    if in_degree[t.id] == 0:
                        queue.append(t.id)
                        queue.sort(key=lambda x: self.tasks[x].priority.value, reverse=True)

        return order

    def has_cycle(self) -> bool:
        return len(self.execution_order()) != len(self.tasks)

    def ready_tasks(self, completed: set) -> list:
        return [t for t in self.tasks.values() if t.can_run(completed)]


# ============================================================================
# Workflow Engine
# ============================================================================

class WorkflowEngine:
    def __init__(self):
        self.workflows: dict = {}
        self.runs: list = []
        self.total_runs = 0
        self.total_tasks_executed = 0

    def register(self, workflow: WorkflowDef):
        self.workflows[workflow.id] = workflow

    def get_workflow(self, wf_id: str) -> Optional[WorkflowDef]:
        return self.workflows.get(wf_id)

    def run(self, wf_id: str, context: dict = None) -> dict:
        context = context or {}
        wf = self.workflows.get(wf_id)
        if not wf:
            return {"error": f"Workflow '{wf_id}' not found"}

        if wf.has_cycle():
            return {"error": "Workflow has dependency cycle"}

        self.total_runs += 1
        run_result = {
            "workflow_id": wf_id,
            "status": "running",
            "tasks_completed": 0,
            "tasks_failed": 0,
            "tasks_skipped": 0,
            "started_at": time.time(),
            "finished_at": 0,
            "duration": 0,
            "results": {},
        }

        # Reset all tasks
        for t in wf.tasks.values():
            t.status = WFStatus.PENDING
            t.result = None
            t.error = ""
            t.retries = 0

        completed = set()
        failed = set()
        order = wf.execution_order()

        for task_id in order:
            task = wf.tasks[task_id]

            # Check if dependencies failed
            if any(dep in failed for dep in task.depends_on):
                task.status = WFStatus.SKIPPED
                run_result["tasks_skipped"] += 1
                continue

            task.execute(context)
            self.total_tasks_executed += 1

            if task.status == WFStatus.COMPLETED:
                completed.add(task_id)
                run_result["tasks_completed"] += 1
                run_result["results"][task_id] = task.result
                context[f"result_{task_id}"] = task.result
            elif task.status == WFStatus.FAILED:
                failed.add(task_id)
                run_result["tasks_failed"] += 1

        run_result["finished_at"] = time.time()
        run_result["duration"] = round(run_result["finished_at"] - run_result["started_at"], 3)
        run_result["status"] = "completed" if not failed else "partial" if completed else "failed"

        self.runs.append(run_result)
        return run_result

    def stats(self) -> dict:
        return {
            "workflows": len(self.workflows),
            "total_runs": self.total_runs,
            "total_tasks": self.total_tasks_executed,
            "history": len(self.runs),
        }


# ============================================================================
# Report
# ============================================================================

def format_workflow_report(engine: WorkflowEngine) -> str:
    s = engine.stats()
    lines = []
    lines.append("=" * 55)
    lines.append("       AXAR WORKFLOW ENGINE REPORT")
    lines.append("=" * 55)
    lines.append(f"  Workflows:   {s['workflows']}")
    lines.append(f"  Total Runs:  {s['total_runs']}")
    lines.append(f"  Total Tasks: {s['total_tasks']}")
    lines.append(f"  History:     {s['history']}")
    lines.append("")
    for wf in engine.workflows.values():
        lines.append(f"  📋 {wf.name} ({wf.id}) — {wf.task_count()} tasks")
        for tid in wf.execution_order():
            t = wf.tasks[tid]
            deps = f" → [{', '.join(t.depends_on)}]" if t.depends_on else ""
            lines.append(f"     {t.status.emoji} {t.name}{deps}")
    lines.append("=" * 55)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    engine = WorkflowEngine()

    # Build a workflow
    wf = WorkflowDef(id="scan_pipeline", name="Scan Pipeline", description="Full scan")

    t1 = WFTask(id="fetch", name="Fetch Source", handler=lambda ctx: "source_code")
    t2 = WFTask(id="parse", name="Parse AST", depends_on=["fetch"], handler=lambda ctx: "ast_tree")
    t3 = WFTask(id="analyze", name="Analyze", depends_on=["parse"], handler=lambda ctx: "results")
    t4 = WFTask(id="report", name="Generate Report", depends_on=["analyze"], handler=lambda ctx: "report_html")

    wf.add_task(t1)
    wf.add_task(t2)
    wf.add_task(t3)
    wf.add_task(t4)

    engine.register(wf)

    # Check workflow
    assert wf.task_count() == 4
    assert not wf.has_cycle()
    order = wf.execution_order()
    assert order[0] == "fetch"
    assert order[-1] == "report"

    # Run workflow
    result = engine.run("scan_pipeline")
    assert result["status"] == "completed"
    assert result["tasks_completed"] == 4
    assert result["tasks_failed"] == 0
    assert result["results"]["fetch"] == "source_code"
    assert result["results"]["report"] == "report_html"
    assert result["duration"] >= 0

    # Test failure handling
    wf2 = WorkflowDef(id="fail_wf", name="Failing WF")
    wf2.add_task(WFTask(id="fail_task", name="Fail", handler=lambda ctx: 1/0, max_retries=1))
    wf2.add_task(WFTask(id="after_fail", name="After", depends_on=["fail_task"]))
    engine.register(wf2)

    result2 = engine.run("fail_wf")
    assert result2["tasks_failed"] > 0
    assert result2["tasks_skipped"] > 0

    # No handler
    wf3 = WorkflowDef(id="no_handler", name="No Handler")
    wf3.add_task(WFTask(id="noop", name="No-op"))
    engine.register(wf3)
    result3 = engine.run("no_handler")
    assert result3["status"] == "completed"

    # Unknown workflow
    result4 = engine.run("nonexistent")
    assert "error" in result4

    # Stats
    s = engine.stats()
    assert s["workflows"] >= 3
    assert s["total_runs"] >= 3

    # Report
    report = format_workflow_report(engine)
    assert "WORKFLOW ENGINE" in report

    # Status properties
    assert WFStatus.COMPLETED.is_terminal
    assert not WFStatus.RUNNING.is_terminal
    assert WFStatus.COMPLETED.emoji == "✅"

    # Remove task
    wf.remove_task("report")
    assert wf.task_count() == 3

    # Task duration
    assert t1.duration >= 0

    # Priority
    assert WFPriority.CRITICAL.value > WFPriority.LOW.value

    print("All Python workflow engine tests passed!")


if __name__ == "__main__":
    _run_tests()
