"""
AXAR Python Async Runtime — Task scheduler, promise system, event bus
From Parallelengine.md: "Concurrent task execution with priority scheduling"
the character of your code. the character of you.
"""

import heapq
import threading
import time
import traceback
import uuid
from collections import defaultdict, deque
from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Any, Callable, Optional


# ============================================================================
# Task State Machine
# ============================================================================

class TaskState(Enum):
    PENDING = "pending"
    QUEUED = "queued"
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"
    CANCELLED = "cancelled"
    TIMEOUT = "timeout"

    def is_terminal(self) -> bool:
        return self in (TaskState.COMPLETED, TaskState.FAILED,
                        TaskState.CANCELLED, TaskState.TIMEOUT)


class TaskPriority(Enum):
    CRITICAL = 0
    HIGH = 1
    NORMAL = 2
    LOW = 3
    BACKGROUND = 4


# ============================================================================
# Task Definition
# ============================================================================

@dataclass
class Task:
    id: str = field(default_factory=lambda: str(uuid.uuid4())[:8])
    name: str = ""
    func: Optional[Callable] = None
    args: tuple = ()
    kwargs: dict = field(default_factory=dict)
    priority: TaskPriority = TaskPriority.NORMAL
    state: TaskState = TaskState.PENDING
    result: Any = None
    error: Optional[Exception] = None
    timeout_sec: float = 0
    retries: int = 0
    max_retries: int = 0
    retry_delay_sec: float = 1.0
    depends_on: list[str] = field(default_factory=list)
    callbacks: list[Callable] = field(default_factory=list)
    error_callbacks: list[Callable] = field(default_factory=list)
    created_at: float = field(default_factory=time.monotonic)
    started_at: float = 0
    completed_at: float = 0
    metadata: dict = field(default_factory=dict)

    def __lt__(self, other):
        """For heapq priority comparison."""
        if self.priority.value != other.priority.value:
            return self.priority.value < other.priority.value
        return self.created_at < other.created_at

    def duration_ms(self) -> float:
        if self.started_at and self.completed_at:
            return (self.completed_at - self.started_at) * 1000
        return 0

    def is_ready(self, completed_ids: set[str]) -> bool:
        return all(dep in completed_ids for dep in self.depends_on)


# ============================================================================
# Promise — Represents eventual result
# ============================================================================

class Promise:
    def __init__(self):
        self._value = None
        self._error = None
        self._resolved = False
        self._rejected = False
        self._then_cbs: list[Callable] = []
        self._catch_cbs: list[Callable] = []
        self._finally_cbs: list[Callable] = []
        self._lock = threading.Lock()
        self._event = threading.Event()

    def resolve(self, value: Any):
        with self._lock:
            if self._resolved or self._rejected:
                return
            self._value = value
            self._resolved = True
            self._event.set()
        for cb in self._then_cbs:
            try:
                cb(value)
            except Exception:
                pass
        for cb in self._finally_cbs:
            try:
                cb()
            except Exception:
                pass

    def reject(self, error: Exception):
        with self._lock:
            if self._resolved or self._rejected:
                return
            self._error = error
            self._rejected = True
            self._event.set()
        for cb in self._catch_cbs:
            try:
                cb(error)
            except Exception:
                pass
        for cb in self._finally_cbs:
            try:
                cb()
            except Exception:
                pass

    def then(self, callback: Callable) -> "Promise":
        with self._lock:
            if self._resolved:
                callback(self._value)
            else:
                self._then_cbs.append(callback)
        return self

    def catch(self, callback: Callable) -> "Promise":
        with self._lock:
            if self._rejected:
                callback(self._error)
            else:
                self._catch_cbs.append(callback)
        return self

    def finally_(self, callback: Callable) -> "Promise":
        with self._lock:
            if self._resolved or self._rejected:
                callback()
            else:
                self._finally_cbs.append(callback)
        return self

    def wait(self, timeout: float = None) -> Any:
        self._event.wait(timeout=timeout)
        if self._rejected:
            raise self._error
        return self._value

    @property
    def is_pending(self) -> bool:
        return not self._resolved and not self._rejected

    @property
    def is_resolved(self) -> bool:
        return self._resolved

    @property
    def is_rejected(self) -> bool:
        return self._rejected

    @staticmethod
    def all(promises: list["Promise"], timeout: float = None) -> list[Any]:
        results = []
        for p in promises:
            results.append(p.wait(timeout=timeout))
        return results

    @staticmethod
    def race(promises: list["Promise"], timeout: float = None) -> Any:
        event = threading.Event()
        result = [None]
        error = [None]
        for p in promises:
            p.then(lambda v: (result.__setitem__(0, v), event.set()))
            p.catch(lambda e: (error.__setitem__(0, e), event.set()))
        event.wait(timeout=timeout)
        if error[0]:
            raise error[0]
        return result[0]


# ============================================================================
# Event Bus — Pub/Sub message passing
# ============================================================================

class EventBus:
    def __init__(self):
        self._handlers: dict[str, list[Callable]] = defaultdict(list)
        self._once_handlers: dict[str, list[Callable]] = defaultdict(list)
        self._lock = threading.Lock()
        self._history: deque[tuple[str, Any, float]] = deque(maxlen=1000)
        self._stats: dict[str, int] = defaultdict(int)

    def on(self, event: str, handler: Callable):
        with self._lock:
            self._handlers[event].append(handler)

    def once(self, event: str, handler: Callable):
        with self._lock:
            self._once_handlers[event].append(handler)

    def off(self, event: str, handler: Callable = None):
        with self._lock:
            if handler:
                if event in self._handlers:
                    self._handlers[event] = [h for h in self._handlers[event] if h != handler]
            else:
                self._handlers.pop(event, None)
                self._once_handlers.pop(event, None)

    def emit(self, event: str, data: Any = None):
        self._stats[event] += 1
        self._history.append((event, data, time.monotonic()))

        handlers = []
        once_handlers = []
        with self._lock:
            handlers = list(self._handlers.get(event, []))
            once_handlers = list(self._once_handlers.get(event, []))
            self._once_handlers.pop(event, None)

        for handler in handlers + once_handlers:
            try:
                handler(data)
            except Exception as e:
                self._emit_error(event, e)

    def _emit_error(self, event: str, error: Exception):
        error_handlers = self._handlers.get("error", [])
        for handler in error_handlers:
            try:
                handler({"event": event, "error": error})
            except Exception:
                pass

    def event_names(self) -> list[str]:
        with self._lock:
            return list(set(list(self._handlers.keys()) + list(self._once_handlers.keys())))

    def listener_count(self, event: str) -> int:
        with self._lock:
            return len(self._handlers.get(event, [])) + len(self._once_handlers.get(event, []))

    def stats(self) -> dict[str, int]:
        return dict(self._stats)

    def history(self, limit: int = 50) -> list[tuple[str, Any, float]]:
        return list(self._history)[-limit:]

    def clear(self):
        with self._lock:
            self._handlers.clear()
            self._once_handlers.clear()


# ============================================================================
# Task Scheduler — Priority-based concurrent execution
# ============================================================================

class TaskScheduler:
    def __init__(self, max_workers: int = 4, event_bus: EventBus = None):
        self._queue: list[Task] = []  # heapq
        self._tasks: dict[str, Task] = {}
        self._completed_ids: set[str] = set()
        self._running: dict[str, threading.Thread] = {}
        self._lock = threading.Lock()
        self._max_workers = max_workers
        self._event_bus = event_bus or EventBus()
        self._shutdown = False
        self._scheduler_thread: Optional[threading.Thread] = None
        self._stats = SchedulerStats()

    def submit(self, task: Task) -> Promise:
        promise = Promise()
        task.state = TaskState.QUEUED

        def on_complete(result):
            promise.resolve(result)

        def on_error(error):
            promise.reject(error)

        task.callbacks.append(on_complete)
        task.error_callbacks.append(on_error)

        with self._lock:
            self._tasks[task.id] = task
            heapq.heappush(self._queue, task)
            self._stats.tasks_submitted += 1

        self._event_bus.emit("task.queued", {"task_id": task.id, "name": task.name})
        return promise

    def submit_func(self, func: Callable, *args, name: str = "",
                     priority: TaskPriority = TaskPriority.NORMAL,
                     timeout: float = 0, **kwargs) -> Promise:
        task = Task(
            name=name or func.__name__,
            func=func,
            args=args,
            kwargs=kwargs,
            priority=priority,
            timeout_sec=timeout,
        )
        return self.submit(task)

    def start(self):
        self._shutdown = False
        self._scheduler_thread = threading.Thread(target=self._run_scheduler, daemon=True)
        self._scheduler_thread.start()
        self._event_bus.emit("scheduler.started", {"max_workers": self._max_workers})

    def stop(self, wait: bool = True):
        self._shutdown = True
        if wait and self._scheduler_thread:
            self._scheduler_thread.join(timeout=10)
        self._event_bus.emit("scheduler.stopped", {})

    def _run_scheduler(self):
        while not self._shutdown:
            self._tick()
            time.sleep(0.01)  # 10ms tick

    def _tick(self):
        with self._lock:
            # Clean finished threads
            finished = [tid for tid, t in self._running.items() if not t.is_alive()]
            for tid in finished:
                del self._running[tid]

            # Start new tasks if workers available
            while len(self._running) < self._max_workers and self._queue:
                task = heapq.heappop(self._queue)

                # Check dependencies
                if not task.is_ready(self._completed_ids):
                    heapq.heappush(self._queue, task)
                    break

                if task.state == TaskState.CANCELLED:
                    continue

                thread = threading.Thread(target=self._execute_task, args=(task,), daemon=True)
                self._running[task.id] = thread
                thread.start()

    def _execute_task(self, task: Task):
        task.state = TaskState.RUNNING
        task.started_at = time.monotonic()
        self._stats.tasks_started += 1
        self._event_bus.emit("task.started", {"task_id": task.id, "name": task.name})

        try:
            if task.timeout_sec > 0:
                result = self._execute_with_timeout(task)
            else:
                result = task.func(*task.args, **task.kwargs)

            task.result = result
            task.state = TaskState.COMPLETED
            task.completed_at = time.monotonic()
            self._stats.tasks_completed += 1

            with self._lock:
                self._completed_ids.add(task.id)

            for cb in task.callbacks:
                try:
                    cb(result)
                except Exception:
                    pass

            self._event_bus.emit("task.completed", {
                "task_id": task.id, "name": task.name,
                "duration_ms": task.duration_ms(),
            })

        except Exception as e:
            task.error = e
            task.completed_at = time.monotonic()

            # Retry logic
            if task.retries < task.max_retries:
                task.retries += 1
                task.state = TaskState.QUEUED
                time.sleep(task.retry_delay_sec)
                with self._lock:
                    heapq.heappush(self._queue, task)
                self._stats.retries += 1
                self._event_bus.emit("task.retry", {
                    "task_id": task.id, "attempt": task.retries,
                })
                return

            task.state = TaskState.FAILED
            self._stats.tasks_failed += 1

            for cb in task.error_callbacks:
                try:
                    cb(e)
                except Exception:
                    pass

            self._event_bus.emit("task.failed", {
                "task_id": task.id, "name": task.name,
                "error": str(e),
            })

    def _execute_with_timeout(self, task: Task) -> Any:
        result = [None]
        error = [None]
        done = threading.Event()

        def target():
            try:
                result[0] = task.func(*task.args, **task.kwargs)
            except Exception as e:
                error[0] = e
            finally:
                done.set()

        thread = threading.Thread(target=target, daemon=True)
        thread.start()

        if not done.wait(timeout=task.timeout_sec):
            task.state = TaskState.TIMEOUT
            raise TimeoutError(f"Task {task.id} timed out after {task.timeout_sec}s")

        if error[0]:
            raise error[0]
        return result[0]

    def cancel(self, task_id: str) -> bool:
        with self._lock:
            if task_id in self._tasks:
                task = self._tasks[task_id]
                if not task.state.is_terminal():
                    task.state = TaskState.CANCELLED
                    self._stats.tasks_cancelled += 1
                    self._event_bus.emit("task.cancelled", {"task_id": task_id})
                    return True
        return False

    def task_status(self, task_id: str) -> Optional[dict]:
        with self._lock:
            task = self._tasks.get(task_id)
            if task:
                return {
                    "id": task.id,
                    "name": task.name,
                    "state": task.state.value,
                    "priority": task.priority.name,
                    "duration_ms": task.duration_ms(),
                    "retries": task.retries,
                }
        return None

    def pending_count(self) -> int:
        with self._lock:
            return len(self._queue)

    def running_count(self) -> int:
        with self._lock:
            return len(self._running)

    @property
    def stats(self) -> "SchedulerStats":
        return self._stats

    @property
    def event_bus(self) -> EventBus:
        return self._event_bus


@dataclass
class SchedulerStats:
    tasks_submitted: int = 0
    tasks_started: int = 0
    tasks_completed: int = 0
    tasks_failed: int = 0
    tasks_cancelled: int = 0
    retries: int = 0

    @property
    def success_rate(self) -> float:
        total = self.tasks_completed + self.tasks_failed
        if total == 0:
            return 0.0
        return self.tasks_completed / total * 100

    def to_dict(self) -> dict:
        return {
            "submitted": self.tasks_submitted,
            "started": self.tasks_started,
            "completed": self.tasks_completed,
            "failed": self.tasks_failed,
            "cancelled": self.tasks_cancelled,
            "retries": self.retries,
            "success_rate": round(self.success_rate, 1),
        }


# ============================================================================
# Rate Limiter
# ============================================================================

class RateLimiter:
    """Token bucket rate limiter."""

    def __init__(self, rate: float, burst: int = 1):
        self._rate = rate  # tokens per second
        self._burst = burst
        self._tokens = float(burst)
        self._last_fill = time.monotonic()
        self._lock = threading.Lock()
        self._total_requests = 0
        self._total_limited = 0

    def acquire(self, tokens: int = 1) -> bool:
        with self._lock:
            now = time.monotonic()
            elapsed = now - self._last_fill
            self._tokens = min(self._burst, self._tokens + elapsed * self._rate)
            self._last_fill = now
            self._total_requests += 1

            if self._tokens >= tokens:
                self._tokens -= tokens
                return True
            else:
                self._total_limited += 1
                return False

    def wait(self, tokens: int = 1) -> float:
        wait_time = 0.0
        while not self.acquire(tokens):
            time.sleep(0.01)
            wait_time += 0.01
        return wait_time

    @property
    def stats(self) -> dict:
        return {
            "total_requests": self._total_requests,
            "total_limited": self._total_limited,
            "limit_rate": (self._total_limited / max(self._total_requests, 1)) * 100,
        }


# ============================================================================
# Circuit Breaker
# ============================================================================

class CircuitState(Enum):
    CLOSED = "closed"
    OPEN = "open"
    HALF_OPEN = "half_open"


class CircuitBreaker:
    """Circuit breaker pattern for fault tolerance."""

    def __init__(self, failure_threshold: int = 5, recovery_timeout: float = 30,
                 success_threshold: int = 3):
        self._failure_threshold = failure_threshold
        self._recovery_timeout = recovery_timeout
        self._success_threshold = success_threshold
        self._state = CircuitState.CLOSED
        self._failures = 0
        self._successes = 0
        self._last_failure_at = 0.0
        self._lock = threading.Lock()
        self._total_calls = 0
        self._total_failures = 0
        self._total_blocked = 0

    def call(self, func: Callable, *args, **kwargs) -> Any:
        with self._lock:
            self._total_calls += 1

            if self._state == CircuitState.OPEN:
                if time.monotonic() - self._last_failure_at >= self._recovery_timeout:
                    self._state = CircuitState.HALF_OPEN
                    self._successes = 0
                else:
                    self._total_blocked += 1
                    raise RuntimeError(f"Circuit breaker is OPEN (failures: {self._failures})")

        try:
            result = func(*args, **kwargs)
            with self._lock:
                if self._state == CircuitState.HALF_OPEN:
                    self._successes += 1
                    if self._successes >= self._success_threshold:
                        self._state = CircuitState.CLOSED
                        self._failures = 0
                elif self._state == CircuitState.CLOSED:
                    self._failures = 0
            return result
        except Exception as e:
            with self._lock:
                self._failures += 1
                self._total_failures += 1
                self._last_failure_at = time.monotonic()
                if self._failures >= self._failure_threshold:
                    self._state = CircuitState.OPEN
            raise

    @property
    def state(self) -> CircuitState:
        return self._state

    @property
    def stats(self) -> dict:
        return {
            "state": self._state.value,
            "failures": self._failures,
            "total_calls": self._total_calls,
            "total_failures": self._total_failures,
            "total_blocked": self._total_blocked,
        }


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test TaskState
    assert TaskState.COMPLETED.is_terminal()
    assert TaskState.FAILED.is_terminal()
    assert not TaskState.RUNNING.is_terminal()
    assert not TaskState.PENDING.is_terminal()

    # Test Task ordering
    t1 = Task(priority=TaskPriority.HIGH)
    t2 = Task(priority=TaskPriority.LOW)
    assert t1 < t2

    # Test Promise
    p = Promise()
    results = []
    p.then(lambda v: results.append(v))
    p.resolve(42)
    assert p.is_resolved
    assert not p.is_pending
    assert p.wait() == 42
    assert results == [42]

    # Test Promise reject
    p2 = Promise()
    errors = []
    p2.catch(lambda e: errors.append(str(e)))
    p2.reject(ValueError("test error"))
    assert p2.is_rejected
    assert len(errors) == 1

    # Test Promise.all
    p3 = Promise()
    p4 = Promise()
    p3.resolve(1)
    p4.resolve(2)
    assert Promise.all([p3, p4]) == [1, 2]

    # Test EventBus
    bus = EventBus()
    received = []
    bus.on("test", lambda d: received.append(d))
    bus.emit("test", "hello")
    assert received == ["hello"]
    bus.emit("test", "world")
    assert received == ["hello", "world"]

    # Test EventBus.once
    once_received = []
    bus.once("once_event", lambda d: once_received.append(d))
    bus.emit("once_event", 1)
    bus.emit("once_event", 2)
    assert once_received == [1]  # Only fired once

    # Test EventBus.off
    bus.off("test")
    bus.emit("test", "after_off")
    assert len(received) == 2  # No new item

    # Test EventBus stats
    stats = bus.stats()
    assert stats["test"] >= 2

    # Test TaskScheduler
    scheduler = TaskScheduler(max_workers=2)
    scheduler.start()

    promise = scheduler.submit_func(lambda x: x * 2, 21, name="double")
    result = promise.wait(timeout=5)
    assert result == 42

    # Test multiple tasks
    promises = []
    for i in range(5):
        p = scheduler.submit_func(lambda x: x ** 2, i, name=f"square_{i}")
        promises.append(p)

    results = [p.wait(timeout=5) for p in promises]
    assert sorted(results) == [0, 1, 4, 9, 16]

    scheduler.stop()

    # Test scheduler stats
    s = scheduler.stats
    assert s.tasks_submitted >= 6
    assert s.tasks_completed >= 6

    # Test RateLimiter
    limiter = RateLimiter(rate=100, burst=5)
    assert limiter.acquire()
    assert limiter.acquire()
    stats = limiter.stats
    assert stats["total_requests"] >= 2

    # Test CircuitBreaker
    breaker = CircuitBreaker(failure_threshold=2, recovery_timeout=0.1)
    assert breaker.state == CircuitState.CLOSED

    # Succeed first
    result = breaker.call(lambda: 42)
    assert result == 42

    # Fail twice to trip breaker
    for _ in range(2):
        try:
            breaker.call(lambda: (_ for _ in ()).throw(ValueError("fail")))
        except (ValueError, RuntimeError):
            pass

    assert breaker.state == CircuitState.OPEN

    # Wait for recovery
    time.sleep(0.15)
    result = breaker.call(lambda: 99)
    assert result == 99

    print("All Python async runtime tests passed!")


if __name__ == "__main__":
    _run_tests()
