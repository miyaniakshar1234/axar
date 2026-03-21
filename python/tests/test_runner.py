"""
AXAR Python Test Runner — Automated test discovery, execution, and reporting
From PRD.md: "Integrated testing framework for quality assurance"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Callable, Optional
import time
import traceback


# ============================================================================
# Test Result Status
# ============================================================================

class TestStatus(Enum):
    PASSED = "passed"
    FAILED = "failed"
    SKIPPED = "skipped"
    ERROR = "error"
    TIMEOUT = "timeout"
    EXPECTED_FAILURE = "expected_failure"


# ============================================================================
# Test Result
# ============================================================================

@dataclass
class TestResult:
    name: str
    status: TestStatus
    duration: float = 0.0
    message: str = ""
    traceback_info: str = ""
    tags: list = field(default_factory=list)
    suite: str = ""
    retry_count: int = 0

    def passed(self) -> bool:
        return self.status in (TestStatus.PASSED, TestStatus.EXPECTED_FAILURE)

    def icon(self) -> str:
        icons = {
            TestStatus.PASSED: "✅",
            TestStatus.FAILED: "❌",
            TestStatus.SKIPPED: "⏭️",
            TestStatus.ERROR: "💥",
            TestStatus.TIMEOUT: "⏰",
            TestStatus.EXPECTED_FAILURE: "🟡",
        }
        return icons.get(self.status, "❓")


# ============================================================================
# Assertion Helpers
# ============================================================================

class AssertionError(Exception):
    pass


class Assert:
    @staticmethod
    def equal(actual, expected, msg=""):
        if actual != expected:
            raise AssertionError(
                msg or f"Expected {expected!r}, got {actual!r}"
            )

    @staticmethod
    def not_equal(actual, expected, msg=""):
        if actual == expected:
            raise AssertionError(
                msg or f"Expected different from {expected!r}, got same"
            )

    @staticmethod
    def true(value, msg=""):
        if not value:
            raise AssertionError(msg or f"Expected truthy, got {value!r}")

    @staticmethod
    def false(value, msg=""):
        if value:
            raise AssertionError(msg or f"Expected falsy, got {value!r}")

    @staticmethod
    def is_none(value, msg=""):
        if value is not None:
            raise AssertionError(msg or f"Expected None, got {value!r}")

    @staticmethod
    def is_not_none(value, msg=""):
        if value is None:
            raise AssertionError(msg or "Expected non-None, got None")

    @staticmethod
    def contains(container, item, msg=""):
        if item not in container:
            raise AssertionError(msg or f"{item!r} not found in {container!r}")

    @staticmethod
    def not_contains(container, item, msg=""):
        if item in container:
            raise AssertionError(msg or f"{item!r} found in {container!r}")

    @staticmethod
    def raises(exception_type, fn, *args, **kwargs):
        try:
            fn(*args, **kwargs)
            raise AssertionError(f"Expected {exception_type.__name__} to be raised")
        except exception_type:
            pass

    @staticmethod
    def instance_of(obj, cls, msg=""):
        if not isinstance(obj, cls):
            raise AssertionError(
                msg or f"Expected {cls.__name__}, got {type(obj).__name__}"
            )

    @staticmethod
    def greater(a, b, msg=""):
        if not a > b:
            raise AssertionError(msg or f"Expected {a!r} > {b!r}")

    @staticmethod
    def less(a, b, msg=""):
        if not a < b:
            raise AssertionError(msg or f"Expected {a!r} < {b!r}")

    @staticmethod
    def between(value, low, high, msg=""):
        if not (low <= value <= high):
            raise AssertionError(msg or f"Expected {low} <= {value} <= {high}")

    @staticmethod
    def approx(actual, expected, tolerance=0.001, msg=""):
        if abs(actual - expected) > tolerance:
            raise AssertionError(
                msg or f"Expected {expected} ± {tolerance}, got {actual}"
            )

    @staticmethod
    def length(collection, expected_len, msg=""):
        actual = len(collection)
        if actual != expected_len:
            raise AssertionError(
                msg or f"Expected length {expected_len}, got {actual}"
            )


# ============================================================================
# Test Case
# ============================================================================

@dataclass
class TestCase:
    name: str
    fn: Callable
    suite: str = ""
    tags: list = field(default_factory=list)
    skip: bool = False
    skip_reason: str = ""
    timeout: float = 30.0
    retries: int = 0
    expected_failure: bool = False
    setup_fn: Optional[Callable] = None
    teardown_fn: Optional[Callable] = None

    def run(self) -> TestResult:
        if self.skip:
            return TestResult(
                name=self.name, status=TestStatus.SKIPPED,
                message=self.skip_reason, suite=self.suite, tags=self.tags
            )

        for attempt in range(self.retries + 1):
            result = self._execute(attempt)
            if result.passed():
                return result

        return result

    def _execute(self, attempt: int) -> TestResult:
        start = time.time()
        try:
            if self.setup_fn:
                self.setup_fn()

            self.fn()
            duration = time.time() - start

            status = TestStatus.PASSED
            if self.expected_failure:
                status = TestStatus.EXPECTED_FAILURE

            return TestResult(
                name=self.name, status=status, duration=duration,
                suite=self.suite, tags=self.tags, retry_count=attempt
            )

        except AssertionError as e:
            duration = time.time() - start
            if self.expected_failure:
                return TestResult(
                    name=self.name, status=TestStatus.EXPECTED_FAILURE,
                    duration=duration, message=str(e),
                    suite=self.suite, tags=self.tags
                )
            return TestResult(
                name=self.name, status=TestStatus.FAILED,
                duration=duration, message=str(e),
                traceback_info=traceback.format_exc(),
                suite=self.suite, tags=self.tags, retry_count=attempt
            )

        except Exception as e:
            duration = time.time() - start
            return TestResult(
                name=self.name, status=TestStatus.ERROR,
                duration=duration, message=str(e),
                traceback_info=traceback.format_exc(),
                suite=self.suite, tags=self.tags, retry_count=attempt
            )

        finally:
            if self.teardown_fn:
                try:
                    self.teardown_fn()
                except Exception:
                    pass


# ============================================================================
# Test Suite
# ============================================================================

class TestSuite:
    def __init__(self, name: str = "default"):
        self.name = name
        self.cases: list = []
        self.setup: Optional[Callable] = None
        self.teardown: Optional[Callable] = None
        self.results: list = []

    def add(self, name: str, fn: Callable, **kwargs):
        case = TestCase(name=name, fn=fn, suite=self.name, **kwargs)
        self.cases.append(case)
        return self

    def skip(self, name: str, fn: Callable, reason: str = ""):
        return self.add(name, fn, skip=True, skip_reason=reason)

    def run(self) -> list:
        self.results = []
        if self.setup:
            try:
                self.setup()
            except Exception as e:
                self.results.append(TestResult(
                    name=f"{self.name}::setup", status=TestStatus.ERROR,
                    message=str(e), suite=self.name
                ))
                return self.results

        for case in self.cases:
            case.setup_fn = case.setup_fn or None
            case.teardown_fn = case.teardown_fn or None
            self.results.append(case.run())

        if self.teardown:
            try:
                self.teardown()
            except Exception:
                pass

        return self.results

    def count(self) -> int:
        return len(self.cases)


# ============================================================================
# Test Runner
# ============================================================================

class TestRunner:
    def __init__(self):
        self.suites: list = []
        self.results: list = []
        self.filters: dict = {}
        self.run_count: int = 0
        self.total_duration: float = 0

    def add_suite(self, suite: TestSuite):
        self.suites.append(suite)

    def filter_by_tags(self, tags: list):
        self.filters["tags"] = tags

    def filter_by_name(self, pattern: str):
        self.filters["name"] = pattern

    def run(self) -> list:
        self.run_count += 1
        self.results = []
        start = time.time()

        for suite in self.suites:
            suite_results = suite.run()
            self.results.extend(suite_results)

        self.total_duration = time.time() - start
        return self.results

    def passed_count(self) -> int:
        return sum(1 for r in self.results if r.passed())

    def failed_count(self) -> int:
        return sum(1 for r in self.results if r.status == TestStatus.FAILED)

    def error_count(self) -> int:
        return sum(1 for r in self.results if r.status == TestStatus.ERROR)

    def skipped_count(self) -> int:
        return sum(1 for r in self.results if r.status == TestStatus.SKIPPED)

    def success_rate(self) -> float:
        total = len(self.results) - self.skipped_count()
        if total == 0: return 100.0
        return (self.passed_count() / total) * 100

    def stats(self) -> dict:
        return {
            "total": len(self.results),
            "passed": self.passed_count(),
            "failed": self.failed_count(),
            "errors": self.error_count(),
            "skipped": self.skipped_count(),
            "duration": round(self.total_duration, 3),
            "success_rate": round(self.success_rate(), 1),
        }


# ============================================================================
# Report
# ============================================================================

def format_test_report(runner: TestRunner) -> str:
    s = runner.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR TEST RUNNER REPORT")
    lines.append("=" * 50)
    lines.append(f"  Total:   {s['total']}")
    lines.append(f"  Passed:  {s['passed']} ✅")
    lines.append(f"  Failed:  {s['failed']} ❌")
    lines.append(f"  Errors:  {s['errors']} 💥")
    lines.append(f"  Skipped: {s['skipped']} ⏭️")
    lines.append(f"  Rate:    {s['success_rate']}%")
    lines.append(f"  Time:    {s['duration']}s")
    lines.append("")
    for r in runner.results:
        lines.append(f"  {r.icon()} {r.suite}::{r.name} ({r.duration:.3f}s)")
        if r.message:
            lines.append(f"     └─ {r.message}")
    lines.append("")
    grade = "🟢 All Passed" if s["failed"] == 0 and s["errors"] == 0 else "🔴 Failures"
    lines.append(f"  Result: {grade}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Assert helpers
    Assert.equal(1, 1)
    Assert.not_equal(1, 2)
    Assert.true(True)
    Assert.false(False)
    Assert.is_none(None)
    Assert.is_not_none(42)
    Assert.contains([1,2,3], 2)
    Assert.not_contains([1,2,3], 4)
    Assert.instance_of("hello", str)
    Assert.greater(2, 1)
    Assert.less(1, 2)
    Assert.between(5, 1, 10)
    Assert.approx(3.14, 3.14, 0.01)
    Assert.length([1,2,3], 3)

    # Assert.raises
    Assert.raises(ValueError, int, "not_a_number")

    # TestResult
    r = TestResult(name="test1", status=TestStatus.PASSED, duration=0.001)
    assert r.passed()
    assert r.icon() == "✅"

    r2 = TestResult(name="test2", status=TestStatus.FAILED)
    assert not r2.passed()
    assert r2.icon() == "❌"

    # TestCase
    case = TestCase(name="simple", fn=lambda: None)
    result = case.run()
    assert result.passed()

    # Failing test
    def fail_fn(): raise AssertionError("oops")
    case2 = TestCase(name="fail", fn=fail_fn)
    result2 = case2.run()
    assert result2.status == TestStatus.FAILED

    # Skipped
    case3 = TestCase(name="skip", fn=lambda: None, skip=True, skip_reason="wip")
    result3 = case3.run()
    assert result3.status == TestStatus.SKIPPED

    # TestSuite
    suite = TestSuite(name="core")
    suite.add("add", lambda: Assert.equal(1+1, 2))
    suite.add("mul", lambda: Assert.equal(2*3, 6))
    suite.skip("future", lambda: None, reason="todo")
    results = suite.run()
    assert len(results) == 3
    assert results[0].passed()
    assert results[2].status == TestStatus.SKIPPED

    # TestRunner
    runner = TestRunner()
    runner.add_suite(suite)
    runner.run()
    s = runner.stats()
    assert s["total"] == 3
    assert s["passed"] == 2
    assert s["skipped"] == 1
    assert s["success_rate"] == 100.0

    # Report
    report = format_test_report(runner)
    assert "TEST RUNNER" in report
    assert "Passed" in report

    # Expected failure
    case4 = TestCase(name="xfail", fn=lambda: Assert.equal(1, 2, "known bug"),
                     expected_failure=True)
    r4 = case4.run()
    assert r4.status == TestStatus.EXPECTED_FAILURE

    print("All Python test runner tests passed!")


if __name__ == "__main__":
    _run_tests()
