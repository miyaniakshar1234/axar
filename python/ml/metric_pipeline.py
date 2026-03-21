"""
AXAR Python Metric Pipeline — Time-series metric processing and aggregation
From PRD.md: "Real-time metric ingestion, aggregation, and anomaly detection"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Callable, Optional
import time
import math


# ============================================================================
# Metric Type
# ============================================================================

class MetricType(Enum):
    COUNTER = "counter"
    GAUGE = "gauge"
    HISTOGRAM = "histogram"
    TIMER = "timer"
    RATE = "rate"
    SUMMARY = "summary"


# ============================================================================
# Metric Point
# ============================================================================

@dataclass
class MetricPoint:
    name: str
    value: float
    metric_type: MetricType
    timestamp: float = 0.0
    labels: dict = field(default_factory=dict)
    unit: str = ""

    def __post_init__(self):
        if self.timestamp == 0.0:
            self.timestamp = time.time()

    def label_key(self) -> str:
        if not self.labels:
            return self.name
        parts = sorted(f"{k}={v}" for k, v in self.labels.items())
        return f"{self.name}{{{','.join(parts)}}}"


# ============================================================================
# Time Window
# ============================================================================

class TimeWindow:
    def __init__(self, duration_sec: float):
        self.duration = duration_sec
        self.points: list = []

    def add(self, point: MetricPoint):
        self.points.append(point)
        self._prune()

    def _prune(self):
        cutoff = time.time() - self.duration
        self.points = [p for p in self.points if p.timestamp >= cutoff]

    def values(self) -> list:
        self._prune()
        return [p.value for p in self.points]

    def count(self) -> int:
        self._prune()
        return len(self.points)

    def mean(self) -> float:
        vals = self.values()
        return sum(vals) / len(vals) if vals else 0.0

    def min(self) -> float:
        vals = self.values()
        return min(vals) if vals else 0.0

    def max(self) -> float:
        vals = self.values()
        return max(vals) if vals else 0.0

    def sum(self) -> float:
        return sum(self.values())

    def stddev(self) -> float:
        vals = self.values()
        if len(vals) < 2:
            return 0.0
        m = sum(vals) / len(vals)
        variance = sum((v - m) ** 2 for v in vals) / (len(vals) - 1)
        return math.sqrt(variance)

    def percentile(self, p: float) -> float:
        vals = sorted(self.values())
        if not vals:
            return 0.0
        idx = int(len(vals) * p / 100.0)
        idx = min(idx, len(vals) - 1)
        return vals[idx]

    def rate(self) -> float:
        vals = self.values()
        if len(vals) < 2:
            return 0.0
        return (vals[-1] - vals[0]) / self.duration


# ============================================================================
# Aggregation Functions
# ============================================================================

class AggFunc(Enum):
    SUM = "sum"
    AVG = "avg"
    MIN = "min"
    MAX = "max"
    COUNT = "count"
    P50 = "p50"
    P90 = "p90"
    P95 = "p95"
    P99 = "p99"
    STDDEV = "stddev"
    RATE = "rate"


def aggregate(window: TimeWindow, func: AggFunc) -> float:
    mapping = {
        AggFunc.SUM: window.sum,
        AggFunc.AVG: window.mean,
        AggFunc.MIN: window.min,
        AggFunc.MAX: window.max,
        AggFunc.COUNT: window.count,
        AggFunc.P50: lambda: window.percentile(50),
        AggFunc.P90: lambda: window.percentile(90),
        AggFunc.P95: lambda: window.percentile(95),
        AggFunc.P99: lambda: window.percentile(99),
        AggFunc.STDDEV: window.stddev,
        AggFunc.RATE: window.rate,
    }
    fn = mapping.get(func)
    return fn() if fn else 0.0


# ============================================================================
# Anomaly Detector
# ============================================================================

class AnomalyDetector:
    def __init__(self, threshold_stddev: float = 2.0, min_samples: int = 10):
        self.threshold = threshold_stddev
        self.min_samples = min_samples
        self.anomalies: list = []

    def check(self, window: TimeWindow, current: float) -> bool:
        if window.count() < self.min_samples:
            return False
        mean = window.mean()
        std = window.stddev()
        if std == 0:
            return False
        z_score = abs(current - mean) / std
        is_anomaly = z_score > self.threshold
        if is_anomaly:
            self.anomalies.append({
                "value": current,
                "mean": mean,
                "stddev": std,
                "z_score": z_score,
                "timestamp": time.time(),
            })
        return is_anomaly


# ============================================================================
# Metric Pipeline
# ============================================================================

class MetricPipeline:
    def __init__(self, window_sec: float = 60.0):
        self.windows: dict = {}
        self.window_duration = window_sec
        self.transforms: list = []
        self.sinks: list = []
        self.detectors: dict = {}
        self.total_ingested = 0
        self.total_anomalies = 0
        self.created_at = time.time()

    def add_transform(self, fn: Callable):
        self.transforms.append(fn)

    def add_sink(self, fn: Callable):
        self.sinks.append(fn)

    def add_detector(self, metric_name: str, detector: AnomalyDetector):
        self.detectors[metric_name] = detector

    def ingest(self, point: MetricPoint):
        self.total_ingested += 1

        # Apply transforms
        for transform in self.transforms:
            point = transform(point)
            if point is None:
                return

        # Store in window
        key = point.label_key()
        if key not in self.windows:
            self.windows[key] = TimeWindow(self.window_duration)
        self.windows[key].add(point)

        # Check anomaly
        if point.name in self.detectors:
            detector = self.detectors[point.name]
            if detector.check(self.windows[key], point.value):
                self.total_anomalies += 1

        # Send to sinks
        for sink in self.sinks:
            sink(point)

    def ingest_batch(self, points: list):
        for p in points:
            self.ingest(p)

    def query(self, name: str, func: AggFunc = AggFunc.AVG, labels: dict = None) -> float:
        point = MetricPoint(name=name, value=0, metric_type=MetricType.GAUGE, labels=labels or {})
        key = point.label_key()
        window = self.windows.get(key)
        if not window:
            return 0.0
        return aggregate(window, func)

    def series_names(self) -> list:
        return list(self.windows.keys())

    def stats(self) -> dict:
        return {
            "series": len(self.windows),
            "total_ingested": self.total_ingested,
            "total_anomalies": self.total_anomalies,
            "transforms": len(self.transforms),
            "sinks": len(self.sinks),
            "uptime": time.time() - self.created_at,
        }


# ============================================================================
# Report
# ============================================================================

def format_pipeline_report(pipeline: MetricPipeline) -> str:
    s = pipeline.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR METRIC PIPELINE REPORT")
    lines.append("=" * 50)
    lines.append(f"  Series:      {s['series']}")
    lines.append(f"  Ingested:    {s['total_ingested']}")
    lines.append(f"  Anomalies:   {s['total_anomalies']}")
    lines.append(f"  Transforms:  {s['transforms']}")
    lines.append(f"  Sinks:       {s['sinks']}")
    lines.append(f"  Uptime:      {s['uptime']:.1f}s")
    lines.append("")
    for name, window in pipeline.windows.items():
        lines.append(f"  {name:30s} count={window.count()} avg={window.mean():.2f} min={window.min():.2f} max={window.max():.2f}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # MetricPoint
    p = MetricPoint(name="cpu", value=0.75, metric_type=MetricType.GAUGE, labels={"host": "a"})
    assert p.label_key() == "cpu{host=a}"
    assert p.timestamp > 0

    # TimeWindow
    w = TimeWindow(60.0)
    for i in range(10):
        w.add(MetricPoint(name="x", value=float(i), metric_type=MetricType.GAUGE))
    assert w.count() == 10
    assert w.mean() == 4.5
    assert w.min() == 0.0
    assert w.max() == 9.0
    assert w.sum() == 45.0

    # Percentile
    assert w.percentile(50) == 5.0
    assert w.percentile(90) == 9.0

    # Stddev
    assert w.stddev() > 0

    # Aggregate
    assert aggregate(w, AggFunc.AVG) == 4.5
    assert aggregate(w, AggFunc.SUM) == 45.0
    assert aggregate(w, AggFunc.COUNT) == 10
    assert aggregate(w, AggFunc.MIN) == 0.0

    # AnomalyDetector
    ad = AnomalyDetector(threshold_stddev=2.0, min_samples=5)
    w2 = TimeWindow(60.0)
    for i in range(20):
        w2.add(MetricPoint(name="y", value=10.0 + (i % 3) * 0.1, metric_type=MetricType.GAUGE))
    assert not ad.check(w2, 10.2)  # Normal
    assert ad.check(w2, 100.0)     # Anomaly

    # Pipeline
    pipe = MetricPipeline(window_sec=60.0)
    sink_values = []
    pipe.add_sink(lambda p: sink_values.append(p.value))
    pipe.add_transform(lambda p: p)  # identity

    for i in range(5):
        pipe.ingest(MetricPoint(name="latency", value=float(i * 10), metric_type=MetricType.TIMER))

    assert pipe.total_ingested == 5
    assert len(sink_values) == 5
    assert pipe.query("latency", AggFunc.AVG) == 20.0

    # Batch ingest
    pipe.ingest_batch([
        MetricPoint(name="mem", value=0.5, metric_type=MetricType.GAUGE),
        MetricPoint(name="mem", value=0.6, metric_type=MetricType.GAUGE),
    ])
    assert pipe.total_ingested == 7

    # Series names
    names = pipe.series_names()
    assert "latency" in names
    assert "mem" in names

    # With labels
    pipe.ingest(MetricPoint(name="cpu", value=0.8, metric_type=MetricType.GAUGE, labels={"host": "s1"}))
    pipe.ingest(MetricPoint(name="cpu", value=0.4, metric_type=MetricType.GAUGE, labels={"host": "s2"}))
    assert pipe.query("cpu", AggFunc.AVG, {"host": "s1"}) == 0.8

    # Stats
    s = pipe.stats()
    assert s["total_ingested"] > 0
    assert s["series"] > 0

    # Report
    report = format_pipeline_report(pipe)
    assert "METRIC PIPELINE" in report

    print("All Python metric pipeline tests passed!")


if __name__ == "__main__":
    _run_tests()
