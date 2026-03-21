"""
AXAR Python Config Manager — Hierarchical configuration with environments
From PRD.md: "Layered configuration management for deployment environments"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
import copy
import os


# ============================================================================
# Environment
# ============================================================================

class Environment(Enum):
    DEVELOPMENT = "development"
    TESTING = "testing"
    STAGING = "staging"
    PRODUCTION = "production"
    CI = "ci"

    @property
    def emoji(self):
        return {
            "development": "🛠️", "testing": "🧪", "staging": "📦",
            "production": "🚀", "ci": "⚙️",
        }.get(self.value, "❓")

    @property
    def is_prod(self):
        return self == Environment.PRODUCTION


# ============================================================================
# Config Source
# ============================================================================

class ConfigSource(Enum):
    DEFAULT = "default"
    FILE = "file"
    ENV_VAR = "env_var"
    CLI = "cli"
    REMOTE = "remote"
    OVERRIDE = "override"


@dataclass
class ConfigEntry:
    key: str
    value: Any
    source: ConfigSource
    env: Optional[Environment] = None
    secret: bool = False
    description: str = ""
    validator: Optional[Callable] = None
    default: Any = None
    required: bool = False

    def display_value(self) -> str:
        if self.secret:
            return "***REDACTED***"
        return str(self.value)

    def validate(self) -> tuple:
        if self.required and self.value is None:
            return False, f"Required config '{self.key}' is not set"
        if self.validator and self.value is not None:
            try:
                result = self.validator(self.value)
                if result is False:
                    return False, f"Validation failed for '{self.key}'"
                return True, None
            except Exception as e:
                return False, f"Validation error for '{self.key}': {e}"
        return True, None


# ============================================================================
# Config Layer
# ============================================================================

@dataclass
class ConfigLayer:
    name: str
    source: ConfigSource
    priority: int
    entries: dict = field(default_factory=dict)

    def set(self, key: str, value: Any, **kwargs):
        self.entries[key] = ConfigEntry(
            key=key, value=value, source=self.source, **kwargs
        )

    def get(self, key: str) -> Optional[ConfigEntry]:
        return self.entries.get(key)

    def keys(self) -> list:
        return list(self.entries.keys())


# ============================================================================
# Config Manager
# ============================================================================

class ConfigManager:
    def __init__(self, env: Environment = Environment.DEVELOPMENT):
        self.env = env
        self.layers: list = []
        self.watchers: list = []
        self.access_log: list = []
        self.total_gets = 0
        self.total_sets = 0
        self.cache: dict = {}

        # Add default layer
        self.add_layer("defaults", ConfigSource.DEFAULT, priority=0)

    def add_layer(self, name: str, source: ConfigSource, priority: int) -> ConfigLayer:
        layer = ConfigLayer(name=name, source=source, priority=priority)
        self.layers.append(layer)
        self.layers.sort(key=lambda l: l.priority, reverse=True)
        self.cache.clear()
        return layer

    def get_layer(self, name: str) -> Optional[ConfigLayer]:
        for layer in self.layers:
            if layer.name == name:
                return layer
        return None

    def set(self, key: str, value: Any, layer_name: str = "defaults", **kwargs):
        self.total_sets += 1
        layer = self.get_layer(layer_name)
        if layer:
            layer.set(key, value, **kwargs)
            self.cache.pop(key, None)
            self._notify_watchers(key, value)

    def get(self, key: str, default: Any = None) -> Any:
        self.total_gets += 1

        if key in self.cache:
            return self.cache[key]

        # Search layers by priority (highest first)
        for layer in self.layers:
            entry = layer.get(key)
            if entry is not None and entry.value is not None:
                self.cache[key] = entry.value
                return entry.value

        return default

    def get_entry(self, key: str) -> Optional[ConfigEntry]:
        for layer in self.layers:
            entry = layer.get(key)
            if entry is not None:
                return entry
        return None

    def get_int(self, key: str, default: int = 0) -> int:
        val = self.get(key, default)
        return int(val) if val is not None else default

    def get_float(self, key: str, default: float = 0.0) -> float:
        val = self.get(key, default)
        return float(val) if val is not None else default

    def get_bool(self, key: str, default: bool = False) -> bool:
        val = self.get(key, default)
        if isinstance(val, str):
            return val.lower() in ("true", "1", "yes", "on")
        return bool(val) if val is not None else default

    def get_str(self, key: str, default: str = "") -> str:
        val = self.get(key, default)
        return str(val) if val is not None else default

    def has(self, key: str) -> bool:
        return self.get(key) is not None

    def all_keys(self) -> list:
        keys = set()
        for layer in self.layers:
            keys.update(layer.keys())
        return sorted(keys)

    def load_env_vars(self, prefix: str = "AXAR_", layer_name: str = None):
        if layer_name is None:
            layer_name = "env_vars"
            if not self.get_layer(layer_name):
                self.add_layer(layer_name, ConfigSource.ENV_VAR, priority=50)

        for key, value in os.environ.items():
            if key.startswith(prefix):
                config_key = key[len(prefix):].lower()
                self.set(config_key, value, layer_name=layer_name)

    def load_dict(self, data: dict, layer_name: str = "dict", priority: int = 30):
        if not self.get_layer(layer_name):
            self.add_layer(layer_name, ConfigSource.FILE, priority=priority)
        for key, value in data.items():
            self.set(key, value, layer_name=layer_name)

    def validate_all(self) -> list:
        errors = []
        seen = set()
        for layer in self.layers:
            for key, entry in layer.entries.items():
                if key in seen:
                    continue
                seen.add(key)
                valid, err = entry.validate()
                if not valid:
                    errors.append({"key": key, "error": err, "layer": layer.name})
        return errors

    def watch(self, key: str, callback: Callable):
        self.watchers.append({"key": key, "callback": callback})

    def _notify_watchers(self, key: str, value: Any):
        for w in self.watchers:
            if w["key"] == key or w["key"] == "*":
                try:
                    w["callback"](key, value)
                except Exception:
                    pass

    def snapshot(self) -> dict:
        result = {}
        for key in self.all_keys():
            entry = self.get_entry(key)
            if entry:
                result[key] = {
                    "value": entry.display_value(),
                    "source": entry.source.value,
                    "secret": entry.secret,
                }
        return result

    def stats(self) -> dict:
        return {
            "environment": self.env.value,
            "layers": len(self.layers),
            "total_keys": len(self.all_keys()),
            "total_gets": self.total_gets,
            "total_sets": self.total_sets,
            "watchers": len(self.watchers),
            "cache_size": len(self.cache),
        }


# ============================================================================
# Report
# ============================================================================

def format_config_report(cm: ConfigManager) -> str:
    s = cm.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR CONFIG MANAGER REPORT")
    lines.append("=" * 50)
    lines.append(f"  Environment: {cm.env.emoji} {cm.env.value}")
    lines.append(f"  Layers:      {s['layers']}")
    lines.append(f"  Keys:        {s['total_keys']}")
    lines.append(f"  Gets:        {s['total_gets']}")
    lines.append(f"  Sets:        {s['total_sets']}")
    lines.append(f"  Watchers:    {s['watchers']}")
    lines.append(f"  Cache:       {s['cache_size']}")
    lines.append("")
    for layer in cm.layers:
        lines.append(f"    [{layer.priority:3d}] {layer.name} ({layer.source.value}) — {len(layer.entries)} keys")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    cm = ConfigManager(Environment.DEVELOPMENT)

    # Basic set/get
    cm.set("app_name", "AXAR")
    assert cm.get("app_name") == "AXAR"

    # Default value
    assert cm.get("missing", "default") == "default"

    # Typed getters
    cm.set("port", "8080")
    assert cm.get_int("port") == 8080
    cm.set("debug", "true")
    assert cm.get_bool("debug") is True
    cm.set("rate", "1.5")
    assert cm.get_float("rate") == 1.5

    # Layer priority
    low = cm.add_layer("low", ConfigSource.FILE, priority=10)
    high = cm.add_layer("high", ConfigSource.OVERRIDE, priority=100)
    low.set("color", "red")
    high.set("color", "blue")
    assert cm.get("color") == "blue"  # Higher priority wins

    # has
    assert cm.has("app_name")
    assert not cm.has("nonexistent")

    # all_keys
    keys = cm.all_keys()
    assert "app_name" in keys

    # Load dict
    cm.load_dict({"db_host": "localhost", "db_port": "5432"})
    assert cm.get("db_host") == "localhost"

    # Secret/display
    cm.set("api_key", "secret123", secret=True)
    entry = cm.get_entry("api_key")
    assert entry.display_value() == "***REDACTED***"

    # Validation
    cm.set("required_field", None, required=True)
    errors = cm.validate_all()
    found = any(e["key"] == "required_field" for e in errors)
    assert found

    # Watcher
    watched = {}
    cm.watch("watched_key", lambda k, v: watched.update({k: v}))
    cm.set("watched_key", "new_value")
    assert watched.get("watched_key") == "new_value"

    # Snapshot
    snap = cm.snapshot()
    assert "app_name" in snap

    # Stats
    s = cm.stats()
    assert s["total_gets"] > 0
    assert s["environment"] == "development"

    # Report
    report = format_config_report(cm)
    assert "CONFIG MANAGER" in report

    # Environment properties
    assert Environment.PRODUCTION.is_prod
    assert not Environment.DEVELOPMENT.is_prod
    assert Environment.PRODUCTION.emoji == "🚀"

    # ConfigSource values
    assert ConfigSource.FILE.value == "file"

    # Validator
    cm2 = ConfigManager()
    cm2.set("port", 99999, validator=lambda v: 1 <= v <= 65535)
    entry2 = cm2.get_entry("port")
    valid, err = entry2.validate()
    assert not valid

    print("All Python config manager tests passed!")


if __name__ == "__main__":
    _run_tests()
