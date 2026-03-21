"""
AXAR Python Plugin Manager — Dynamic plugin loading and lifecycle management
From PRD.md: "Extensible plugin architecture with hooks and middleware"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Any, Callable, Optional
import importlib
import os
import time


# ============================================================================
# Plugin State
# ============================================================================

class PluginState(Enum):
    UNLOADED = "unloaded"
    LOADING = "loading"
    ACTIVE = "active"
    DISABLED = "disabled"
    ERROR = "error"
    UPDATING = "updating"


# ============================================================================
# Plugin Priority
# ============================================================================

class PluginPriority(Enum):
    CRITICAL = 0
    HIGH = 1
    NORMAL = 2
    LOW = 3
    OPTIONAL = 4


# ============================================================================
# Hook
# ============================================================================

@dataclass
class Hook:
    name: str
    callbacks: list = field(default_factory=list)
    fire_count: int = 0
    last_fired: float = 0

    def register(self, callback: Callable, priority: int = 0):
        self.callbacks.append({"fn": callback, "priority": priority})
        self.callbacks.sort(key=lambda x: x["priority"])

    def fire(self, *args, **kwargs) -> list:
        self.fire_count += 1
        self.last_fired = time.time()
        results = []
        for cb in self.callbacks:
            try:
                result = cb["fn"](*args, **kwargs)
                results.append({"success": True, "result": result})
            except Exception as e:
                results.append({"success": False, "error": str(e)})
        return results

    def clear(self):
        self.callbacks.clear()
        self.fire_count = 0


# ============================================================================
# Plugin Metadata
# ============================================================================

@dataclass
class PluginMeta:
    name: str
    version: str
    description: str = ""
    author: str = ""
    license: str = ""
    homepage: str = ""
    tags: list = field(default_factory=list)
    dependencies: list = field(default_factory=list)
    priority: PluginPriority = PluginPriority.NORMAL
    min_api_version: str = "1.0.0"
    config_schema: dict = field(default_factory=dict)


# ============================================================================
# Plugin
# ============================================================================

@dataclass
class Plugin:
    meta: PluginMeta
    state: PluginState = PluginState.UNLOADED
    config: dict = field(default_factory=dict)
    hooks: dict = field(default_factory=dict)
    loaded_at: float = 0
    error_message: str = ""
    load_count: int = 0
    hook_calls: int = 0

    def activate(self):
        self.state = PluginState.ACTIVE
        self.loaded_at = time.time()
        self.load_count += 1

    def deactivate(self):
        self.state = PluginState.DISABLED

    def set_error(self, msg: str):
        self.state = PluginState.ERROR
        self.error_message = msg

    def register_hook(self, name: str, callback: Callable, priority: int = 0):
        if name not in self.hooks:
            self.hooks[name] = Hook(name=name)
        self.hooks[name].register(callback, priority)

    def fire_hook(self, name: str, *args, **kwargs) -> list:
        if name not in self.hooks:
            return []
        self.hook_calls += 1
        return self.hooks[name].fire(*args, **kwargs)

    def get_config(self, key: str, default: Any = None) -> Any:
        return self.config.get(key, default)

    def set_config(self, key: str, value: Any):
        self.config[key] = value

    def uptime_seconds(self) -> float:
        if self.loaded_at <= 0:
            return 0
        return time.time() - self.loaded_at

    def to_dict(self) -> dict:
        return {
            "name": self.meta.name,
            "version": self.meta.version,
            "state": self.state.value,
            "priority": self.meta.priority.name,
            "hooks": len(self.hooks),
            "load_count": self.load_count,
            "hook_calls": self.hook_calls,
        }


# ============================================================================
# Middleware Chain
# ============================================================================

class MiddlewareChain:
    def __init__(self):
        self.middlewares: list = []
        self.execution_count: int = 0

    def use(self, middleware: Callable, priority: int = 0):
        self.middlewares.append({"fn": middleware, "priority": priority})
        self.middlewares.sort(key=lambda x: x["priority"])

    def execute(self, context: dict) -> dict:
        self.execution_count += 1
        for mw in self.middlewares:
            try:
                result = mw["fn"](context)
                if result is not None:
                    context = result
                if context.get("_abort"):
                    break
            except Exception as e:
                context["_error"] = str(e)
                break
        return context

    def clear(self):
        self.middlewares.clear()

    def count(self) -> int:
        return len(self.middlewares)


# ============================================================================
# Plugin Manager
# ============================================================================

class PluginManager:
    def __init__(self, api_version: str = "1.0.0"):
        self.api_version = api_version
        self.plugins: dict = {}
        self.load_order: list = []
        self.global_hooks: dict = {}
        self.middleware: dict = {}
        self.plugin_paths: list = []
        self.event_log: list = []
        self.max_log: int = 200

    def register(self, plugin: Plugin) -> bool:
        if plugin.meta.name in self.plugins:
            self._log("register_duplicate", plugin.meta.name)
            return False

        # Check dependencies
        for dep in plugin.meta.dependencies:
            if dep not in self.plugins:
                plugin.set_error(f"Missing dependency: {dep}")
                self._log("missing_dep", f"{plugin.meta.name} -> {dep}")
                return False

        self.plugins[plugin.meta.name] = plugin
        self.load_order.append(plugin.meta.name)
        self._log("registered", plugin.meta.name)
        return True

    def activate(self, name: str) -> bool:
        plugin = self.plugins.get(name)
        if not plugin:
            return False

        plugin.activate()
        self._log("activated", name)
        self._fire_global("plugin:activated", name=name)
        return True

    def deactivate(self, name: str) -> bool:
        plugin = self.plugins.get(name)
        if not plugin:
            return False

        plugin.deactivate()
        self._log("deactivated", name)
        self._fire_global("plugin:deactivated", name=name)
        return True

    def unregister(self, name: str) -> bool:
        if name not in self.plugins:
            return False

        # Check if other plugins depend on this
        for other_name, other in self.plugins.items():
            if name in other.meta.dependencies:
                self._log("unregister_blocked", f"{name} <- {other_name}")
                return False

        del self.plugins[name]
        if name in self.load_order:
            self.load_order.remove(name)
        self._log("unregistered", name)
        return True

    def get(self, name: str) -> Optional[Plugin]:
        return self.plugins.get(name)

    def active_plugins(self) -> list:
        return [p for p in self.plugins.values() if p.state == PluginState.ACTIVE]

    def by_state(self, state: PluginState) -> list:
        return [p for p in self.plugins.values() if p.state == state]

    def by_priority(self, priority: PluginPriority) -> list:
        return [p for p in self.plugins.values() if p.meta.priority == priority]

    def register_global_hook(self, name: str, callback: Callable, priority: int = 0):
        if name not in self.global_hooks:
            self.global_hooks[name] = Hook(name=name)
        self.global_hooks[name].register(callback, priority)

    def _fire_global(self, name: str, **kwargs):
        if name in self.global_hooks:
            self.global_hooks[name].fire(**kwargs)

    def add_middleware(self, chain_name: str, middleware: Callable, priority: int = 0):
        if chain_name not in self.middleware:
            self.middleware[chain_name] = MiddlewareChain()
        self.middleware[chain_name].use(middleware, priority)

    def run_middleware(self, chain_name: str, context: dict) -> dict:
        chain = self.middleware.get(chain_name)
        if not chain:
            return context
        return chain.execute(context)

    def activate_all(self):
        for name in self.load_order:
            self.activate(name)

    def deactivate_all(self):
        for name in reversed(self.load_order):
            self.deactivate(name)

    def _log(self, action: str, detail: str):
        if len(self.event_log) >= self.max_log:
            self.event_log.pop(0)
        self.event_log.append({
            "time": time.time(),
            "action": action,
            "detail": detail,
        })

    def stats(self) -> dict:
        return {
            "total": len(self.plugins),
            "active": len(self.active_plugins()),
            "disabled": len(self.by_state(PluginState.DISABLED)),
            "error": len(self.by_state(PluginState.ERROR)),
            "hooks": sum(len(p.hooks) for p in self.plugins.values()),
            "global_hooks": len(self.global_hooks),
            "middleware_chains": len(self.middleware),
            "events": len(self.event_log),
        }


# ============================================================================
# Report
# ============================================================================

def format_plugin_report(manager: PluginManager) -> str:
    s = manager.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("        AXAR PLUGIN MANAGER REPORT")
    lines.append("=" * 50)
    lines.append(f"  Plugins: {s['total']} (active: {s['active']}, error: {s['error']})")
    lines.append(f"  Hooks: {s['hooks']} plugin + {s['global_hooks']} global")
    lines.append(f"  Middleware: {s['middleware_chains']} chains")
    lines.append("")
    for name in manager.load_order:
        p = manager.plugins.get(name)
        if p:
            icon = {"active": "🟢", "disabled": "⚪", "error": "🔴"}.get(p.state.value, "🟡")
            lines.append(f"  {icon} {name} v{p.meta.version} [{p.state.value}]")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Hook
    h = Hook(name="test")
    results_captured = []
    h.register(lambda x: results_captured.append(x) or x * 2)
    h.fire(5)
    assert h.fire_count == 1
    assert 5 in results_captured

    # Plugin
    meta = PluginMeta(name="test-plugin", version="1.0.0", description="Test")
    plugin = Plugin(meta=meta)
    assert plugin.state == PluginState.UNLOADED
    plugin.activate()
    assert plugin.state == PluginState.ACTIVE
    plugin.deactivate()
    assert plugin.state == PluginState.DISABLED

    # Config
    plugin.set_config("key", "value")
    assert plugin.get_config("key") == "value"
    assert plugin.get_config("missing", "default") == "default"

    # Hooks on plugin
    plugin.register_hook("on_save", lambda: "saved")
    results = plugin.fire_hook("on_save")
    assert len(results) == 1 and results[0]["success"]

    # MiddlewareChain
    chain = MiddlewareChain()
    chain.use(lambda ctx: {**ctx, "step1": True})
    chain.use(lambda ctx: {**ctx, "step2": True})
    result = chain.execute({"data": 1})
    assert result.get("step1") and result.get("step2")

    # PluginManager
    mgr = PluginManager()
    p1 = Plugin(meta=PluginMeta(name="core", version="1.0.0"))
    p2 = Plugin(meta=PluginMeta(name="ui", version="1.0.0", dependencies=["core"]))

    assert mgr.register(p1)
    assert mgr.register(p2)
    assert mgr.activate("core")
    assert mgr.activate("ui")
    assert len(mgr.active_plugins()) == 2

    # Can't unregister core (ui depends on it)
    assert not mgr.unregister("core")

    # Deactivate
    mgr.deactivate("ui")
    assert mgr.get("ui").state == PluginState.DISABLED

    # Stats
    stats = mgr.stats()
    assert stats["total"] == 2
    assert stats["active"] == 1

    # Report
    report = format_plugin_report(mgr)
    assert "PLUGIN MANAGER" in report

    # Global hooks
    hook_fired = [False]
    mgr.register_global_hook("plugin:activated", lambda **kw: hook_fired.__setitem__(0, True))

    # Middleware
    mgr.add_middleware("request", lambda ctx: {**ctx, "auth": True})
    result = mgr.run_middleware("request", {"path": "/api"})
    assert result.get("auth")

    print("All Python plugin manager tests passed!")


if __name__ == "__main__":
    _run_tests()
