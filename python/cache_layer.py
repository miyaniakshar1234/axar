"""
AXAR Python Caching Layer — Multi-strategy caching with TTL, LRU, LFU
From PRD.md: "High-performance data caching for scan results and metrics"
the character of your code. the character of you.
"""

import time
import threading
from collections import OrderedDict, defaultdict
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional


class CacheStrategy(Enum):
    LRU = "lru"
    LFU = "lfu"
    TTL = "ttl"
    FIFO = "fifo"


@dataclass
class CacheEntry:
    key: str
    value: Any
    created_at: float
    expires_at: Optional[float] = None
    last_accessed: float = 0.0
    access_count: int = 0
    size_bytes: int = 0
    tags: list = field(default_factory=list)

    @property
    def is_expired(self) -> bool:
        if self.expires_at is None:
            return False
        return time.time() > self.expires_at

    @property
    def age_seconds(self) -> float:
        return time.time() - self.created_at

    @property
    def ttl_remaining(self) -> Optional[float]:
        if self.expires_at is None:
            return None
        return max(0, self.expires_at - time.time())


@dataclass
class CacheStats:
    hits: int = 0
    misses: int = 0
    evictions: int = 0
    expirations: int = 0
    sets: int = 0
    deletes: int = 0

    @property
    def total_requests(self) -> int:
        return self.hits + self.misses

    @property
    def hit_rate(self) -> float:
        if self.total_requests == 0:
            return 0.0
        return self.hits / self.total_requests * 100

    @property
    def miss_rate(self) -> float:
        return 100.0 - self.hit_rate

    def to_dict(self) -> dict:
        return {
            "hits": self.hits, "misses": self.misses,
            "evictions": self.evictions, "expirations": self.expirations,
            "sets": self.sets, "deletes": self.deletes,
            "hit_rate": round(self.hit_rate, 1),
            "total_requests": self.total_requests,
        }


class LRUCache:
    def __init__(self, max_size: int = 1000, default_ttl: Optional[float] = None):
        self.max_size = max_size
        self.default_ttl = default_ttl
        self._data: OrderedDict[str, CacheEntry] = OrderedDict()
        self._lock = threading.Lock()
        self.stats = CacheStats()
        self._listeners: list = []

    def get(self, key: str, default: Any = None) -> Any:
        with self._lock:
            entry = self._data.get(key)
            if entry is None:
                self.stats.misses += 1
                return default
            if entry.is_expired:
                del self._data[key]
                self.stats.expirations += 1
                self.stats.misses += 1
                return default
            self._data.move_to_end(key)
            entry.last_accessed = time.time()
            entry.access_count += 1
            self.stats.hits += 1
            return entry.value

    def set(self, key: str, value: Any, ttl: Optional[float] = None, tags: list = None):
        with self._lock:
            ttl = ttl if ttl is not None else self.default_ttl
            expires_at = time.time() + ttl if ttl else None
            now = time.time()
            entry = CacheEntry(key=key, value=value, created_at=now,
                             expires_at=expires_at, last_accessed=now,
                             size_bytes=self._estimate_size(value),
                             tags=tags or [])
            if key in self._data:
                del self._data[key]
            self._data[key] = entry
            self.stats.sets += 1
            while len(self._data) > self.max_size:
                evicted_key, evicted = self._data.popitem(last=False)
                self.stats.evictions += 1
                self._notify("evict", evicted_key, evicted)

    def delete(self, key: str) -> bool:
        with self._lock:
            if key in self._data:
                del self._data[key]
                self.stats.deletes += 1
                return True
            return False

    def has(self, key: str) -> bool:
        with self._lock:
            entry = self._data.get(key)
            if entry is None:
                return False
            if entry.is_expired:
                del self._data[key]
                self.stats.expirations += 1
                return False
            return True

    def clear(self) -> int:
        with self._lock:
            count = len(self._data)
            self._data.clear()
            return count

    def size(self) -> int:
        return len(self._data)

    def keys(self) -> list:
        with self._lock:
            return list(self._data.keys())

    def values(self) -> list:
        with self._lock:
            return [e.value for e in self._data.values() if not e.is_expired]

    def items(self) -> list:
        with self._lock:
            return [(k, e.value) for k, e in self._data.items() if not e.is_expired]

    def find_by_tag(self, tag: str) -> list:
        with self._lock:
            return [(k, e.value) for k, e in self._data.items()
                    if tag in e.tags and not e.is_expired]

    def cleanup_expired(self) -> int:
        with self._lock:
            expired = [k for k, e in self._data.items() if e.is_expired]
            for key in expired:
                del self._data[key]
                self.stats.expirations += 1
            return len(expired)

    def get_or_set(self, key: str, factory: Callable, ttl: Optional[float] = None):
        value = self.get(key)
        if value is not None:
            return value
        value = factory()
        self.set(key, value, ttl=ttl)
        return value

    def on_event(self, callback: Callable):
        self._listeners.append(callback)

    def _notify(self, event, key, entry):
        for listener in self._listeners:
            try:
                listener(event, key, entry)
            except Exception:
                pass

    def _estimate_size(self, value) -> int:
        if isinstance(value, (str, bytes)):
            return len(value)
        if isinstance(value, (int, float)):
            return 8
        if isinstance(value, (list, tuple)):
            return sum(self._estimate_size(v) for v in value)
        if isinstance(value, dict):
            return sum(self._estimate_size(k) + self._estimate_size(v)
                      for k, v in value.items())
        return 64


class LFUCache:
    def __init__(self, max_size: int = 1000, default_ttl: Optional[float] = None):
        self.max_size = max_size
        self.default_ttl = default_ttl
        self._data: dict[str, CacheEntry] = {}
        self._freq: dict[str, int] = defaultdict(int)
        self._lock = threading.Lock()
        self.stats = CacheStats()

    def get(self, key: str, default: Any = None) -> Any:
        with self._lock:
            entry = self._data.get(key)
            if entry is None:
                self.stats.misses += 1
                return default
            if entry.is_expired:
                del self._data[key]
                del self._freq[key]
                self.stats.expirations += 1
                self.stats.misses += 1
                return default
            self._freq[key] += 1
            entry.access_count += 1
            entry.last_accessed = time.time()
            self.stats.hits += 1
            return entry.value

    def set(self, key: str, value: Any, ttl: Optional[float] = None):
        with self._lock:
            ttl = ttl if ttl is not None else self.default_ttl
            expires_at = time.time() + ttl if ttl else None
            now = time.time()
            entry = CacheEntry(key=key, value=value, created_at=now,
                             expires_at=expires_at, last_accessed=now)
            if key in self._data:
                del self._data[key]
            self._data[key] = entry
            self._freq[key] = 0
            self.stats.sets += 1
            while len(self._data) > self.max_size:
                self._evict_lfu()

    def _evict_lfu(self):
        if not self._freq:
            return
        min_key = min(self._freq, key=self._freq.get)
        del self._data[min_key]
        del self._freq[min_key]
        self.stats.evictions += 1

    def delete(self, key: str) -> bool:
        with self._lock:
            if key in self._data:
                del self._data[key]
                del self._freq[key]
                self.stats.deletes += 1
                return True
            return False

    def has(self, key: str) -> bool:
        return key in self._data and not self._data[key].is_expired

    def size(self) -> int:
        return len(self._data)

    def clear(self) -> int:
        with self._lock:
            count = len(self._data)
            self._data.clear()
            self._freq.clear()
            return count


class MultiLayerCache:
    def __init__(self, l1_size=100, l2_size=10000, l1_ttl=60, l2_ttl=3600):
        self.l1 = LRUCache(max_size=l1_size, default_ttl=l1_ttl)
        self.l2 = LRUCache(max_size=l2_size, default_ttl=l2_ttl)
        self.stats = CacheStats()

    def get(self, key: str, default: Any = None) -> Any:
        value = self.l1.get(key)
        if value is not None:
            self.stats.hits += 1
            return value
        value = self.l2.get(key)
        if value is not None:
            self.l1.set(key, value)
            self.stats.hits += 1
            return value
        self.stats.misses += 1
        return default

    def set(self, key: str, value: Any, ttl: Optional[float] = None):
        self.l1.set(key, value, ttl=ttl)
        self.l2.set(key, value, ttl=ttl)
        self.stats.sets += 1

    def delete(self, key: str) -> bool:
        r1 = self.l1.delete(key)
        r2 = self.l2.delete(key)
        if r1 or r2:
            self.stats.deletes += 1
        return r1 or r2

    def clear(self) -> int:
        return self.l1.clear() + self.l2.clear()

    def size(self) -> tuple:
        return self.l1.size(), self.l2.size()

    def get_stats(self) -> dict:
        return {"multi": self.stats.to_dict(), "l1": self.l1.stats.to_dict(),
                "l2": self.l2.stats.to_dict()}


def cached(cache: LRUCache, ttl: Optional[float] = None, key_fn=None):
    def decorator(func):
        def wrapper(*args, **kwargs):
            if key_fn:
                cache_key = key_fn(*args, **kwargs)
            else:
                cache_key = f"{func.__name__}:{hash((args, tuple(sorted(kwargs.items()))))}"
            result = cache.get(cache_key)
            if result is not None:
                return result
            result = func(*args, **kwargs)
            cache.set(cache_key, result, ttl=ttl)
            return result
        wrapper.__wrapped__ = func
        return wrapper
    return decorator


def format_cache_report(name: str, stats: CacheStats, size: int = 0) -> str:
    lines = ["═" * 50, f"        AXAR CACHE REPORT: {name}", "═" * 50, "",
             f"  Requests: {stats.total_requests}",
             f"  Hits:     {stats.hits} ({stats.hit_rate:.1f}%)",
             f"  Misses:   {stats.misses} ({stats.miss_rate:.1f}%)",
             f"  Evicts:   {stats.evictions}",
             f"  Expires:  {stats.expirations}",
             f"  Sets:     {stats.sets}",
             f"  Deletes:  {stats.deletes}",
             f"  Size:     {size}", "", "═" * 50]
    return "\n".join(lines)


def _run_tests():
    # CacheEntry
    entry = CacheEntry("k", "v", time.time(), time.time() + 100)
    assert not entry.is_expired
    assert entry.age_seconds < 1
    assert entry.ttl_remaining > 99

    expired = CacheEntry("k", "v", time.time() - 10, time.time() - 5)
    assert expired.is_expired
    assert expired.ttl_remaining == 0

    no_ttl = CacheEntry("k", "v", time.time())
    assert not no_ttl.is_expired
    assert no_ttl.ttl_remaining is None

    # CacheStats
    stats = CacheStats(hits=80, misses=20)
    assert stats.total_requests == 100
    assert stats.hit_rate == 80.0
    assert stats.miss_rate == 20.0
    d = stats.to_dict()
    assert d["hit_rate"] == 80.0
    assert CacheStats().hit_rate == 0.0

    # LRU basic
    cache = LRUCache(max_size=3)
    cache.set("a", 1)
    cache.set("b", 2)
    cache.set("c", 3)
    assert cache.get("a") == 1
    assert cache.get("b") == 2
    assert cache.size() == 3

    # LRU eviction
    cache.set("d", 4)
    assert cache.size() == 3
    assert cache.get("d") == 4

    # LRU miss
    assert cache.get("missing") is None
    assert cache.get("missing", "default") == "default"

    # LRU has/delete
    assert cache.has("a")
    assert cache.delete("a")
    assert not cache.has("a")
    assert not cache.delete("nonexistent")

    # LRU TTL
    ttl_cache = LRUCache(default_ttl=0.1)
    ttl_cache.set("temp", "value")
    assert ttl_cache.get("temp") == "value"
    time.sleep(0.15)
    assert ttl_cache.get("temp") is None

    # LRU clear
    c2 = LRUCache()
    c2.set("x", 1)
    c2.set("y", 2)
    assert c2.clear() == 2
    assert c2.size() == 0

    # LRU keys/values/items
    c3 = LRUCache()
    c3.set("a", 1)
    c3.set("b", 2)
    assert set(c3.keys()) == {"a", "b"}
    assert sorted(c3.values()) == [1, 2]
    assert len(c3.items()) == 2

    # LRU tags
    c4 = LRUCache()
    c4.set("x", 1, tags=["test"])
    c4.set("y", 2, tags=["prod"])
    tagged = c4.find_by_tag("test")
    assert len(tagged) == 1 and tagged[0][0] == "x"

    # LRU get_or_set
    c5 = LRUCache()
    val = c5.get_or_set("computed", lambda: 42)
    assert val == 42
    val2 = c5.get_or_set("computed", lambda: 99)
    assert val2 == 42

    # LRU cleanup
    tc2 = LRUCache()
    tc2.set("e1", 1, ttl=0.05)
    tc2.set("e2", 2, ttl=0.05)
    tc2.set("e3", 3, ttl=100)
    time.sleep(0.1)
    assert tc2.cleanup_expired() == 2
    assert tc2.size() == 1

    # LRU events
    events = []
    c6 = LRUCache(max_size=2)
    c6.on_event(lambda ev, k, e: events.append(ev))
    c6.set("a", 1)
    c6.set("b", 2)
    c6.set("c", 3)
    assert len(events) == 1 and events[0] == "evict"

    # LFU
    lfu = LFUCache(max_size=3)
    lfu.set("a", 1)
    lfu.set("b", 2)
    lfu.set("c", 3)
    lfu.get("a")
    lfu.get("a")
    lfu.get("b")
    lfu.set("d", 4)
    assert lfu.get("a") == 1
    assert lfu.get("b") == 2
    assert lfu.get("d") == 4
    assert lfu.size() == 3
    assert lfu.delete("a")
    assert not lfu.has("a")
    assert lfu.clear() > 0
    assert lfu.size() == 0

    # MultiLayer
    ml = MultiLayerCache(l1_size=2, l2_size=10, l1_ttl=10, l2_ttl=100)
    ml.set("x", 100)
    assert ml.get("x") == 100
    assert ml.get("missing") is None
    ml.set("y", 200)
    ml.set("z", 300)
    assert ml.delete("x")
    assert ml.get("x") is None
    assert isinstance(ml.size(), tuple)
    ms = ml.get_stats()
    assert "l1" in ms and "l2" in ms and "multi" in ms
    ml.clear()

    # Decorator
    call_count = 0
    dec_cache = LRUCache()

    @cached(dec_cache)
    def expensive(n):
        nonlocal call_count
        call_count += 1
        return n * 2

    assert expensive(5) == 10
    assert call_count == 1
    assert expensive(5) == 10
    assert call_count == 1
    assert expensive(10) == 20
    assert call_count == 2

    # Report
    report = format_cache_report("test", cache.stats, cache.size())
    assert "CACHE REPORT" in report

    print("All Python caching tests passed!")


if __name__ == "__main__":
    _run_tests()
