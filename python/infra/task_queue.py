"""
AXAR Python Task Queue — Async task scheduling and execution engine
From PRD.md: "Background task processing for scan operations"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
import time


# ============================================================================
# Task Status
# ============================================================================

class TaskStatus(Enum):
    PENDING = "pending"
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"
    CANCELLED = "cancelled"
    RETRYING = "retrying"
    TIMEOUT = "timeout"

    @property
    def emoji(self):
        return {
            "pending": "⏳", "running": "🔄", "completed": "✅",
            "failed": "❌", "cancelled": "🚫", "retrying": "🔁", "timeout": "⏰",
        }.get(self.value, "❓")

    @property
    def is_terminal(self):
        return self in (TaskStatus.COMPLETED, TaskStatus.FAILED, TaskStatus.CANCELLED)


class TaskPriority(Enum):
    CRITICAL = 0
    HIGH = 1
    NORMAL = 2
    LOW = 3
    BACKGROUND = 4

    @property
    def label(self):
        return {0: "🔴", 1: "🟠", 2: "🟢", 3: "🔵", 4: "⚪"}.get(self.value, "❓")


# ============================================================================
# Task
# ============================================================================

@dataclass
class Task:
    id: str
    name: str
    handler: Callable
    args: tuple = ()
    kwargs: dict = field(default_factory=dict)
    priority: TaskPriority = TaskPriority.NORMAL
    status: TaskStatus = TaskStatus.PENDING
    result: Any = None
    error: str = ""
    retries: int = 0
    max_retries: int = 3
    timeout_seconds: float = 300.0
    created_at: float = field(default_factory=time.time)
    started_at: float = 0.0
    completed_at: float = 0.0
    attempt: int = 0
    tags: list = field(default_factory=list)

    def execute(self):
        self.status = TaskStatus.RUNNING
        self.started_at = time.time()
        self.attempt += 1
        try:
            self.result = self.handler(*self.args, **self.kwargs)
            self.status = TaskStatus.COMPLETED
            self.completed_at = time.time()
        except Exception as e:
            self.error = str(e)
            if self.attempt < self.max_retries:
                self.status = TaskStatus.RETRYING
                self.retries += 1
            else:
                self.status = TaskStatus.FAILED
                self.completed_at = time.time()

    def cancel(self):
        if not self.status.is_terminal:
            self.status = TaskStatus.CANCELLED
            self.completed_at = time.time()

    @property
    def duration(self) -> float:
        if self.started_at == 0:
            return 0.0
        end = self.completed_at if self.completed_at > 0 else time.time()
        return end - self.started_at

    @property
    def wait_time(self) -> float:
        if self.started_at == 0:
            return time.time() - self.created_at
        return self.started_at - self.created_at


# ============================================================================
# Task Queue
# ============================================================================

class TaskQueue:
    def __init__(self, name: str = "default", max_workers: int = 4):
        self.name = name
        self.max_workers = max_workers
        self.queue: list = []
        self.active: dict = {}
        self.completed: list = []
        self.failed: list = []
        self.total_enqueued = 0
        self.total_processed = 0
        self.created_at = time.time()
        self._task_counter = 0

    def enqueue(self, name: str, handler: Callable, *args,
                priority: TaskPriority = TaskPriority.NORMAL,
                max_retries: int = 3, tags: list = None, **kwargs) -> Task:
        self._task_counter += 1
        task = Task(
            id=f"task_{self._task_counter}",
            name=name,
            handler=handler,
            args=args,
            kwargs=kwargs,
            priority=priority,
            max_retries=max_retries,
            tags=tags or [],
        )
        self.queue.append(task)
        self.queue.sort(key=lambda t: t.priority.value)
        self.total_enqueued += 1
        return task

    def process_next(self) -> Optional[Task]:
        if not self.queue:
            return None
        if len(self.active) >= self.max_workers:
            return None

        task = self.queue.pop(0)
        self.active[task.id] = task
        task.execute()

        del self.active[task.id]
        self.total_processed += 1

        if task.status == TaskStatus.COMPLETED:
            self.completed.append(task)
        elif task.status == TaskStatus.RETRYING:
            self.queue.append(task)
            self.queue.sort(key=lambda t: t.priority.value)
        else:
            self.failed.append(task)

        return task

    def process_all(self) -> list:
        results = []
        while self.queue:
            result = self.process_next()
            if result:
                results.append(result)
            else:
                break
        return results

    def cancel_all(self):
        for task in self.queue:
            task.cancel()
        self.queue.clear()

    def pending_count(self) -> int:
        return len(self.queue)

    def active_count(self) -> int:
        return len(self.active)

    def completed_count(self) -> int:
        return len(self.completed)

    def failed_count(self) -> int:
        return len(self.failed)

    def success_rate(self) -> float:
        total = len(self.completed) + len(self.failed)
        if total == 0:
            return 100.0
        return len(self.completed) / total * 100

    def avg_duration(self) -> float:
        if not self.completed:
            return 0.0
        return sum(t.duration for t in self.completed) / len(self.completed)

    def find_task(self, task_id: str) -> Optional[Task]:
        for t in self.queue:
            if t.id == task_id:
                return t
        for t in self.completed:
            if t.id == task_id:
                return t
        for t in self.failed:
            if t.id == task_id:
                return t
        return self.active.get(task_id)

    def tasks_by_tag(self, tag: str) -> list:
        all_tasks = self.queue + self.completed + self.failed + list(self.active.values())
        return [t for t in all_tasks if tag in t.tags]

    def stats(self) -> dict:
        return {
            "name": self.name,
            "pending": self.pending_count(),
            "active": self.active_count(),
            "completed": self.completed_count(),
            "failed": self.failed_count(),
            "total_enqueued": self.total_enqueued,
            "total_processed": self.total_processed,
            "success_rate": self.success_rate(),
            "avg_duration": self.avg_duration(),
            "workers": self.max_workers,
        }


# ============================================================================
# Report
# ============================================================================

def format_queue_report(queue: TaskQueue) -> str:
    s = queue.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR TASK QUEUE REPORT")
    lines.append("=" * 50)
    lines.append(f"  Queue:       {s['name']}")
    lines.append(f"  Workers:     {s['workers']}")
    lines.append(f"  Pending:     {s['pending']}")
    lines.append(f"  Active:      {s['active']}")
    lines.append(f"  Completed:   {s['completed']}")
    lines.append(f"  Failed:      {s['failed']}")
    lines.append(f"  Success:     {s['success_rate']:.1f}%")
    lines.append(f"  Avg Time:    {s['avg_duration']:.3f}s")

    health = "🟢 Healthy"
    if s['success_rate'] < 90:
        health = "🟡 Degraded"
    if s['success_rate'] < 50:
        health = "🔴 Critical"
    lines.append(f"\n  Health: {health}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Basic task execution
    tq = TaskQueue("test", max_workers=2)
    tq.enqueue("add", lambda a, b: a + b, 2, 3)
    result = tq.process_next()
    assert result is not None
    assert result.status == TaskStatus.COMPLETED
    assert result.result == 5

    # Priority ordering
    tq2 = TaskQueue("prio")
    tq2.enqueue("low", lambda: "low", priority=TaskPriority.LOW)
    tq2.enqueue("high", lambda: "high", priority=TaskPriority.HIGH)
    tq2.enqueue("crit", lambda: "crit", priority=TaskPriority.CRITICAL)
    r1 = tq2.process_next()
    assert r1.name == "crit"
    r2 = tq2.process_next()
    assert r2.name == "high"

    # Failed task
    tq3 = TaskQueue("fail")
    tq3.enqueue("bad", lambda: 1/0, max_retries=1)
    r = tq3.process_next()
    assert r.status == TaskStatus.FAILED
    assert r.error

    # Retry
    counter = {"n": 0}
    def flaky():
        counter["n"] += 1
        if counter["n"] < 2:
            raise ValueError("flaky")
        return "ok"
    tq4 = TaskQueue("retry")
    tq4.enqueue("flaky", flaky, max_retries=3)
    # First attempt retries
    r1 = tq4.process_next()
    assert r1.status == TaskStatus.RETRYING
    # Second attempt succeeds
    r2 = tq4.process_next()
    assert r2.status == TaskStatus.COMPLETED

    # Cancel
    tq5 = TaskQueue("cancel")
    t = tq5.enqueue("cancel_me", lambda: None)
    tq5.cancel_all()
    assert t.status == TaskStatus.CANCELLED

    # Process all
    tq6 = TaskQueue("all")
    tq6.enqueue("a", lambda: 1)
    tq6.enqueue("b", lambda: 2)
    tq6.enqueue("c", lambda: 3)
    results = tq6.process_all()
    assert len(results) == 3

    # Stats
    s = tq6.stats()
    assert s["completed"] == 3
    assert s["success_rate"] == 100.0

    # Find task
    tq7 = TaskQueue("find")
    t7 = tq7.enqueue("findme", lambda: "found")
    tq7.process_all()
    found = tq7.find_task(t7.id)
    assert found is not None

    # Tags
    tq8 = TaskQueue("tags")
    tq8.enqueue("tagged", lambda: None, tags=["scan"])
    tq8.process_all()
    scans = tq8.tasks_by_tag("scan")
    assert len(scans) == 1

    # Report
    report = format_queue_report(tq6)
    assert "TASK QUEUE" in report

    # Duration
    tq9 = TaskQueue("dur")
    tq9.enqueue("dur", lambda: None)
    tq9.process_all()
    assert tq9.avg_duration() >= 0

    # Status properties
    assert TaskStatus.COMPLETED.is_terminal
    assert not TaskStatus.RUNNING.is_terminal
    assert TaskStatus.PENDING.emoji == "⏳"

    # Priority label
    assert TaskPriority.CRITICAL.label == "🔴"

    print("All Python task queue tests passed!")


if __name__ == "__main__":
    _run_tests()
