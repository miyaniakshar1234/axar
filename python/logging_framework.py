"""
AXAR Python Logging Framework — Structured logging with handlers and formatters
From PRD.md: "Comprehensive logging for diagnostics and audit trails"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import IntEnum
from typing import Callable, Optional
import time
import os


# ============================================================================
# Log Level
# ============================================================================

class LogLevel(IntEnum):
    TRACE = 0
    DEBUG = 10
    INFO = 20
    WARN = 30
    ERROR = 40
    FATAL = 50

    @property
    def icon(self) -> str:
        icons = {0: "🔍", 10: "🐛", 20: "ℹ️", 30: "⚠️", 40: "❌", 50: "💀"}
        return icons.get(self.value, "❓")

    @property
    def label(self) -> str:
        return self.name.upper()


# ============================================================================
# Log Record
# ============================================================================

@dataclass
class LogRecord:
    level: LogLevel
    message: str
    timestamp: float = 0.0
    logger_name: str = ""
    module: str = ""
    function: str = ""
    line: int = 0
    extra: dict = field(default_factory=dict)
    tags: list = field(default_factory=list)
    trace_id: str = ""
    span_id: str = ""

    def __post_init__(self):
        if self.timestamp == 0.0:
            self.timestamp = time.time()

    def formatted_time(self) -> str:
        t = time.localtime(self.timestamp)
        return time.strftime("%Y-%m-%d %H:%M:%S", t)

    def to_dict(self) -> dict:
        return {
            "level": self.level.label,
            "message": self.message,
            "timestamp": self.formatted_time(),
            "logger": self.logger_name,
            "module": self.module,
            "extra": self.extra,
            "tags": self.tags,
        }


# ============================================================================
# Log Formatter
# ============================================================================

class LogFormatter:
    def __init__(self, fmt: str = "", include_extra: bool = False):
        self.fmt = fmt or "[{time}] {icon} {level:5s} | {name}: {message}"
        self.include_extra = include_extra

    def format(self, record: LogRecord) -> str:
        result = self.fmt.format(
            time=record.formatted_time(),
            icon=record.level.icon,
            level=record.level.label,
            name=record.logger_name or "root",
            message=record.message,
            module=record.module,
            function=record.function,
            line=record.line,
        )
        if self.include_extra and record.extra:
            extra_str = " | ".join(f"{k}={v}" for k, v in record.extra.items())
            result += f" [{extra_str}]"
        if record.tags:
            result += f" #{' #'.join(record.tags)}"
        return result


class JsonFormatter(LogFormatter):
    def format(self, record: LogRecord) -> str:
        d = record.to_dict()
        parts = []
        for k, v in d.items():
            if isinstance(v, str):
                parts.append(f'"{k}":"{v}"')
            elif isinstance(v, (list, dict)):
                parts.append(f'"{k}":{v}')
            else:
                parts.append(f'"{k}":{v}')
        return "{" + ",".join(parts) + "}"


# ============================================================================
# Log Handler
# ============================================================================

class LogHandler:
    def __init__(self, name: str = "console", min_level: LogLevel = LogLevel.DEBUG):
        self.name = name
        self.min_level = min_level
        self.formatter = LogFormatter()
        self.record_count = 0
        self.is_active = True

    def set_formatter(self, formatter: LogFormatter):
        self.formatter = formatter

    def should_handle(self, record: LogRecord) -> bool:
        return self.is_active and record.level >= self.min_level

    def handle(self, record: LogRecord):
        if not self.should_handle(record):
            return
        self.record_count += 1
        self.emit(record)

    def emit(self, record: LogRecord):
        print(self.formatter.format(record))

    def close(self):
        self.is_active = False


class MemoryHandler(LogHandler):
    def __init__(self, name: str = "memory", max_records: int = 500, **kwargs):
        super().__init__(name=name, **kwargs)
        self.records: list = []
        self.max_records = max_records

    def emit(self, record: LogRecord):
        if len(self.records) >= self.max_records:
            self.records.pop(0)
        self.records.append(record)

    def get_records(self, level: Optional[LogLevel] = None) -> list:
        if level is None:
            return list(self.records)
        return [r for r in self.records if r.level >= level]

    def clear(self):
        self.records.clear()

    def search(self, query: str) -> list:
        return [r for r in self.records if query.lower() in r.message.lower()]


class FilterHandler(LogHandler):
    def __init__(self, name: str = "filter", **kwargs):
        super().__init__(name=name, **kwargs)
        self.filters: list = []
        self.inner_handler: Optional[LogHandler] = None

    def add_filter(self, fn: Callable):
        self.filters.append(fn)

    def set_inner(self, handler: LogHandler):
        self.inner_handler = handler

    def emit(self, record: LogRecord):
        for f in self.filters:
            if not f(record):
                return
        if self.inner_handler:
            self.inner_handler.handle(record)


# ============================================================================
# Logger
# ============================================================================

class Logger:
    def __init__(self, name: str = "root", level: LogLevel = LogLevel.DEBUG):
        self.name = name
        self.level = level
        self.handlers: list = []
        self.children: dict = {}
        self.parent: Optional['Logger'] = None
        self.enabled = True
        self.total_records = 0

    def add_handler(self, handler: LogHandler):
        self.handlers.append(handler)

    def get_child(self, name: str) -> 'Logger':
        if name not in self.children:
            child = Logger(name=f"{self.name}.{name}", level=self.level)
            child.parent = self
            child.handlers = list(self.handlers)
            self.children[name] = child
        return self.children[name]

    def log(self, level: LogLevel, message: str, **kwargs):
        if not self.enabled or level < self.level:
            return

        record = LogRecord(
            level=level,
            message=message,
            logger_name=self.name,
            extra=kwargs.get("extra", {}),
            tags=kwargs.get("tags", []),
            module=kwargs.get("module", ""),
            trace_id=kwargs.get("trace_id", ""),
        )

        self.total_records += 1
        for handler in self.handlers:
            handler.handle(record)

    def trace(self, msg: str, **kw): self.log(LogLevel.TRACE, msg, **kw)
    def debug(self, msg: str, **kw): self.log(LogLevel.DEBUG, msg, **kw)
    def info(self, msg: str, **kw): self.log(LogLevel.INFO, msg, **kw)
    def warn(self, msg: str, **kw): self.log(LogLevel.WARN, msg, **kw)
    def error(self, msg: str, **kw): self.log(LogLevel.ERROR, msg, **kw)
    def fatal(self, msg: str, **kw): self.log(LogLevel.FATAL, msg, **kw)

    def set_level(self, level: LogLevel):
        self.level = level
        for child in self.children.values():
            child.level = level

    def stats(self) -> dict:
        return {
            "name": self.name,
            "level": self.level.label,
            "handlers": len(self.handlers),
            "children": len(self.children),
            "total_records": self.total_records,
        }


# ============================================================================
# Logger Manager
# ============================================================================

class LoggerManager:
    def __init__(self):
        self.loggers: dict = {}
        self.root = Logger(name="root")
        self.loggers["root"] = self.root

    def get_logger(self, name: str) -> Logger:
        if name not in self.loggers:
            logger = Logger(name=name)
            self.loggers[name] = logger
        return self.loggers[name]

    def set_global_level(self, level: LogLevel):
        for logger in self.loggers.values():
            logger.set_level(level)

    def add_global_handler(self, handler: LogHandler):
        for logger in self.loggers.values():
            logger.add_handler(handler)

    def stats(self) -> dict:
        total = sum(l.total_records for l in self.loggers.values())
        return {
            "loggers": len(self.loggers),
            "total_records": total,
        }


# ============================================================================
# Report
# ============================================================================

def format_logging_report(mgr: LoggerManager) -> str:
    s = mgr.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR LOGGING FRAMEWORK REPORT")
    lines.append("=" * 50)
    lines.append(f"  Loggers: {s['loggers']}")
    lines.append(f"  Total Records: {s['total_records']}")
    lines.append("")
    for name, logger in mgr.loggers.items():
        st = logger.stats()
        lines.append(f"  {name}: level={st['level']} handlers={st['handlers']} records={st['total_records']}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # LogLevel
    assert LogLevel.DEBUG < LogLevel.ERROR
    assert LogLevel.INFO.label == "INFO"
    assert LogLevel.WARN.icon == "⚠️"

    # LogRecord
    r = LogRecord(level=LogLevel.INFO, message="test")
    assert r.formatted_time() != ""
    d = r.to_dict()
    assert d["level"] == "INFO"
    assert d["message"] == "test"

    # LogFormatter
    fmt = LogFormatter()
    line = fmt.format(r)
    assert "INFO" in line
    assert "test" in line

    # Extra formatter
    r2 = LogRecord(level=LogLevel.DEBUG, message="with extra", extra={"key": "val"}, tags=["tag1"])
    fmt2 = LogFormatter(include_extra=True)
    line2 = fmt2.format(r2)
    assert "key=val" in line2
    assert "#tag1" in line2

    # JsonFormatter
    jfmt = JsonFormatter()
    json_line = jfmt.format(r)
    assert '"level":"INFO"' in json_line

    # MemoryHandler
    mem = MemoryHandler(max_records=3)
    for i in range(5):
        mem.handle(LogRecord(level=LogLevel.INFO, message=f"msg{i}"))
    assert len(mem.records) == 3  # max=3
    assert mem.record_count == 5

    # Search
    mem2 = MemoryHandler()
    mem2.handle(LogRecord(level=LogLevel.INFO, message="hello world"))
    mem2.handle(LogRecord(level=LogLevel.ERROR, message="error happened"))
    results = mem2.search("hello")
    assert len(results) == 1

    # Filter by level
    by_error = mem2.get_records(LogLevel.ERROR)
    assert len(by_error) == 1

    # Logger
    logger = Logger(name="test")
    mem3 = MemoryHandler()
    logger.add_handler(mem3)
    logger.info("info message")
    logger.error("error message")
    logger.debug("debug message")
    assert logger.total_records == 3
    assert len(mem3.records) == 3

    # Level filtering
    logger2 = Logger(name="filtered", level=LogLevel.WARN)
    mem4 = MemoryHandler()
    logger2.add_handler(mem4)
    logger2.debug("should be filtered")
    logger2.warn("should show")
    assert len(mem4.records) == 1

    # Child logger
    child = logger.get_child("sub")
    assert child.name == "test.sub"
    assert child.parent == logger

    # LoggerManager
    mgr = LoggerManager()
    log = mgr.get_logger("app")
    mem5 = MemoryHandler()
    log.add_handler(mem5)
    log.info("app started")
    assert mgr.stats()["total_records"] == 1

    # Report
    report = format_logging_report(mgr)
    assert "LOGGING FRAMEWORK" in report

    # FilterHandler
    fh = FilterHandler()
    inner = MemoryHandler()
    fh.set_inner(inner)
    fh.add_filter(lambda r: r.level >= LogLevel.WARN)
    fh.handle(LogRecord(level=LogLevel.INFO, message="filtered out"))
    fh.handle(LogRecord(level=LogLevel.WARN, message="passes"))
    assert len(inner.records) == 1

    print("All Python logging framework tests passed!")


if __name__ == "__main__":
    _run_tests()
