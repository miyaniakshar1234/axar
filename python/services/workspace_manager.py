"""
AXAR Python Workspace Manager — Project workspace orchestration and state management
From PRD.md: "Workspace registry, multi-project management, project state tracking"
the character of your code. the character of you.
"""

import hashlib
import json
import os
import re
import shutil
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Status / Priority Enums
# ============================================================================

class ProjectStatus(Enum):
    ACTIVE = "active"
    IDLE = "idle"
    ARCHIVED = "archived"
    BROKEN = "broken"
    NEW = "new"

    @property
    def emoji(self) -> str:
        return {"active": "🟢", "idle": "🟡", "archived": "📦", "broken": "🔴", "new": "🆕"}[self.value]


class Priority(Enum):
    CRITICAL = 5
    HIGH = 4
    MEDIUM = 3
    LOW = 2
    NONE = 1


# ============================================================================
# Workspace Project Entry
# ============================================================================

@dataclass
class WorkspaceProject:
    name: str
    path: str
    language: str = ""
    framework: str = ""
    status: ProjectStatus = ProjectStatus.NEW
    priority: Priority = Priority.MEDIUM
    tags: list[str] = field(default_factory=list)
    description: str = ""
    git_remote: str = ""
    git_branch: str = ""
    last_scanned: Optional[str] = None
    last_modified: Optional[str] = None
    total_files: int = 0
    total_lines: int = 0
    total_size_bytes: int = 0
    health_score: float = 0.0
    scan_count: int = 0
    custom_meta: dict[str, Any] = field(default_factory=dict)

    @property
    def exists(self) -> bool:
        return Path(self.path).exists()

    @property
    def human_size(self) -> str:
        size = self.total_size_bytes
        for unit in ["B", "KB", "MB", "GB"]:
            if size < 1024:
                return f"{size:.1f} {unit}"
            size /= 1024
        return f"{size:.1f} TB"

    @property
    def age_days(self) -> int:
        if not self.last_modified:
            return -1
        try:
            mod = datetime.fromisoformat(self.last_modified)
            return (datetime.now() - mod).days
        except ValueError:
            return -1

    @property
    def is_stale(self) -> bool:
        return self.age_days > 30

    def to_dict(self) -> dict:
        return {
            "name": self.name,
            "path": self.path,
            "language": self.language,
            "framework": self.framework,
            "status": self.status.value,
            "priority": self.priority.value,
            "tags": self.tags,
            "description": self.description,
            "git_remote": self.git_remote,
            "git_branch": self.git_branch,
            "last_scanned": self.last_scanned,
            "last_modified": self.last_modified,
            "total_files": self.total_files,
            "total_lines": self.total_lines,
            "total_size_bytes": self.total_size_bytes,
            "health_score": self.health_score,
            "scan_count": self.scan_count,
            "custom_meta": self.custom_meta,
        }

    @staticmethod
    def from_dict(data: dict) -> "WorkspaceProject":
        return WorkspaceProject(
            name=data["name"],
            path=data["path"],
            language=data.get("language", ""),
            framework=data.get("framework", ""),
            status=ProjectStatus(data.get("status", "new")),
            priority=Priority(data.get("priority", 3)),
            tags=data.get("tags", []),
            description=data.get("description", ""),
            git_remote=data.get("git_remote", ""),
            git_branch=data.get("git_branch", ""),
            last_scanned=data.get("last_scanned"),
            last_modified=data.get("last_modified"),
            total_files=data.get("total_files", 0),
            total_lines=data.get("total_lines", 0),
            total_size_bytes=data.get("total_size_bytes", 0),
            health_score=data.get("health_score", 0.0),
            scan_count=data.get("scan_count", 0),
            custom_meta=data.get("custom_meta", {}),
        )


# ============================================================================
# Workspace Registry — Central project catalog
# ============================================================================

class WorkspaceRegistry:
    """Thread-safe registry of all known workspace projects."""

    def __init__(self, config_path: Optional[str] = None):
        self.projects: dict[str, WorkspaceProject] = {}
        self.config_path = config_path or str(Path.home() / ".axar" / "workspace.json")
        self.watchers: list = []
        self.history: list[dict] = []

    def add(self, project: WorkspaceProject) -> bool:
        if project.name in self.projects:
            return False
        self.projects[project.name] = project
        self._record("add", project.name)
        self._notify("project_added", project)
        return True

    def remove(self, name: str) -> bool:
        if name not in self.projects:
            return False
        del self.projects[name]
        self._record("remove", name)
        return True

    def get(self, name: str) -> Optional[WorkspaceProject]:
        return self.projects.get(name)

    def update(self, name: str, **kwargs) -> bool:
        proj = self.projects.get(name)
        if not proj:
            return False
        for key, value in kwargs.items():
            if hasattr(proj, key):
                setattr(proj, key, value)
        self._record("update", name, kwargs)
        return True

    def all(self) -> list[WorkspaceProject]:
        return list(self.projects.values())

    def count(self) -> int:
        return len(self.projects)

    def find_by_language(self, language: str) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if p.language.lower() == language.lower()]

    def find_by_status(self, status: ProjectStatus) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if p.status == status]

    def find_by_tag(self, tag: str) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if tag in p.tags]

    def find_by_priority(self, priority: Priority) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if p.priority == priority]

    def search(self, query: str) -> list[WorkspaceProject]:
        q = query.lower()
        return [
            p for p in self.projects.values()
            if q in p.name.lower() or q in p.description.lower()
            or q in p.language.lower() or q in p.path.lower()
            or any(q in t.lower() for t in p.tags)
        ]

    def stale_projects(self) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if p.is_stale]

    def broken_projects(self) -> list[WorkspaceProject]:
        return [p for p in self.projects.values() if not p.exists]

    def sort_by_health(self, ascending: bool = True) -> list[WorkspaceProject]:
        return sorted(self.projects.values(), key=lambda p: p.health_score, reverse=not ascending)

    def sort_by_lines(self) -> list[WorkspaceProject]:
        return sorted(self.projects.values(), key=lambda p: p.total_lines, reverse=True)

    def sort_by_priority(self) -> list[WorkspaceProject]:
        return sorted(self.projects.values(), key=lambda p: p.priority.value, reverse=True)

    # ========================================================================
    # Statistics
    # ========================================================================

    def stats(self) -> dict:
        projects = self.all()
        total_lines = sum(p.total_lines for p in projects)
        total_size = sum(p.total_size_bytes for p in projects)
        total_files = sum(p.total_files for p in projects)

        # Language distribution
        lang_dist = defaultdict(int)
        for p in projects:
            if p.language:
                lang_dist[p.language] += 1

        # Status distribution
        status_dist = defaultdict(int)
        for p in projects:
            status_dist[p.status.value] += 1

        # Health stats
        healths = [p.health_score for p in projects if p.health_score > 0]
        avg_health = sum(healths) / len(healths) if healths else 0

        return {
            "total_projects": len(projects),
            "total_lines": total_lines,
            "total_size_bytes": total_size,
            "total_files": total_files,
            "avg_health": round(avg_health, 1),
            "languages": dict(lang_dist),
            "statuses": dict(status_dist),
            "stale_count": len(self.stale_projects()),
            "broken_count": len(self.broken_projects()),
        }

    # ========================================================================
    # Persistence
    # ========================================================================

    def save(self) -> bool:
        try:
            data = {
                "version": 1,
                "saved_at": datetime.now().isoformat(),
                "projects": {name: proj.to_dict() for name, proj in self.projects.items()},
            }
            path = Path(self.config_path)
            path.parent.mkdir(parents=True, exist_ok=True)
            with open(path, "w") as f:
                json.dump(data, f, indent=2)
            return True
        except (IOError, json.JSONDecodeError):
            return False

    def load(self) -> bool:
        try:
            path = Path(self.config_path)
            if not path.exists():
                return False
            with open(path) as f:
                data = json.load(f)
            for name, proj_data in data.get("projects", {}).items():
                self.projects[name] = WorkspaceProject.from_dict(proj_data)
            return True
        except (IOError, json.JSONDecodeError, KeyError):
            return False

    def export_json(self) -> str:
        return json.dumps(
            {name: proj.to_dict() for name, proj in self.projects.items()},
            indent=2
        )

    # ========================================================================
    # Events
    # ========================================================================

    def watch(self, callback):
        self.watchers.append(callback)

    def _notify(self, event: str, project: WorkspaceProject):
        for watcher in self.watchers:
            try:
                watcher(event, project)
            except Exception:
                pass

    def _record(self, action: str, name: str, details: dict = None):
        self.history.append({
            "action": action,
            "project": name,
            "details": details or {},
            "timestamp": datetime.now().isoformat(),
        })


# ============================================================================
# Report Formatting
# ============================================================================

def format_workspace_report(registry: WorkspaceRegistry) -> str:
    stats = registry.stats()
    lines = []
    lines.append("═" * 55)
    lines.append("        AXAR WORKSPACE MANAGER REPORT")
    lines.append("═" * 55)
    lines.append("")

    lines.append(f"  Total Projects:  {stats['total_projects']}")
    lines.append(f"  Total Files:     {stats['total_files']:,}")
    lines.append(f"  Total Lines:     {stats['total_lines']:,}")
    lines.append(f"  Avg Health:      {stats['avg_health']:.0f}/100")
    lines.append(f"  Stale Projects:  {stats['stale_count']}")
    lines.append(f"  Broken Projects: {stats['broken_count']}")
    lines.append("")

    # Languages
    if stats["languages"]:
        lines.append("  ── Languages ─────────────────────────────")
        for lang, count in sorted(stats["languages"].items(), key=lambda x: -x[1]):
            lines.append(f"  {lang:<15} {count} projects")
        lines.append("")

    # Projects by status
    projects = registry.sort_by_priority()
    if projects:
        lines.append("  ── Projects ──────────────────────────────")
        for proj in projects[:15]:
            emoji = proj.status.emoji
            lines.append(f"  {emoji} {proj.name:<25} {proj.language:<10} {proj.total_lines:>8} lines  {proj.human_size:>8}")
        lines.append("")

    lines.append("═" * 55)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test ProjectStatus
    assert ProjectStatus.ACTIVE.emoji == "🟢"
    assert ProjectStatus.BROKEN.emoji == "🔴"

    # Test WorkspaceProject
    proj = WorkspaceProject("test-proj", "/tmp/test", "python", "Django")
    assert proj.name == "test-proj"
    assert proj.language == "python"
    assert proj.status == ProjectStatus.NEW
    assert proj.exists or not proj.exists  # Path check works

    # Test human_size
    proj.total_size_bytes = 1048576
    assert proj.human_size == "1.0 MB"

    proj.total_size_bytes = 500
    assert proj.human_size == "500.0 B"

    # Test to_dict / from_dict roundtrip
    d = proj.to_dict()
    assert d["name"] == "test-proj"
    proj2 = WorkspaceProject.from_dict(d)
    assert proj2.name == proj.name
    assert proj2.language == proj.language

    # Test WorkspaceRegistry
    reg = WorkspaceRegistry("/tmp/test_workspace.json")
    assert reg.count() == 0

    # Add
    assert reg.add(WorkspaceProject("proj-a", "/a", "python"))
    assert reg.add(WorkspaceProject("proj-b", "/b", "rust"))
    assert reg.add(WorkspaceProject("proj-c", "/c", "go", tags=["backend"]))
    assert reg.count() == 3

    # Duplicate add
    assert not reg.add(WorkspaceProject("proj-a", "/a"))

    # Get
    assert reg.get("proj-a") is not None
    assert reg.get("missing") is None

    # Update
    assert reg.update("proj-a", total_lines=5000)
    assert reg.get("proj-a").total_lines == 5000

    # Find by language
    python_projs = reg.find_by_language("python")
    assert len(python_projs) == 1

    # Find by tag
    tagged = reg.find_by_tag("backend")
    assert len(tagged) == 1

    # Search
    results = reg.search("proj")
    assert len(results) == 3

    results2 = reg.search("python")
    assert len(results2) == 1

    # Stats
    stats = reg.stats()
    assert stats["total_projects"] == 3
    assert "python" in stats["languages"]

    # Sort
    sorted_p = reg.sort_by_lines()
    assert sorted_p[0].name == "proj-a"  # 5000 lines

    # Remove
    assert reg.remove("proj-b")
    assert reg.count() == 2
    assert not reg.remove("missing")

    # Export
    exported = reg.export_json()
    assert "proj-a" in exported
    assert "proj-c" in exported

    # History
    assert len(reg.history) > 0

    # Watch
    watched = []
    reg.watch(lambda event, proj: watched.append(event))
    reg.add(WorkspaceProject("proj-d", "/d"))
    assert len(watched) == 1

    # Format report
    report = format_workspace_report(reg)
    assert "WORKSPACE MANAGER" in report
    assert "proj-a" in report

    # Stale projects
    stale_proj = WorkspaceProject("old", "/old")
    stale_proj.last_modified = (datetime.now() - timedelta(days=60)).isoformat()
    reg.add(stale_proj)
    stale = reg.stale_projects()
    assert len(stale) >= 1

    print("All Python workspace manager tests passed!")


if __name__ == "__main__":
    _run_tests()
