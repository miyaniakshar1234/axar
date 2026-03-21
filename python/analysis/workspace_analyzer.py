"""
AXAR Python Workspace Analyzer — Deep project analysis and health scoring
From PRD.md: "Project health metrics, language statistics, activity tracking"
the character of your code. the character of you.
"""

import hashlib
import json
import math
import os
import re
import time
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from enum import Enum, auto
from pathlib import Path
from typing import Any, Optional, Iterator


# ============================================================================
# Project Status Classification
# ============================================================================

class ProjectStatus(Enum):
    ACTIVE = "active"
    RECENT = "recent"
    DORMANT = "dormant"
    ABANDONED = "abandoned"
    ARCHIVED = "archived"

    @classmethod
    def from_days_inactive(cls, days: int) -> "ProjectStatus":
        if days <= 7:
            return cls.ACTIVE
        if days <= 30:
            return cls.RECENT
        if days <= 180:
            return cls.DORMANT
        if days <= 365:
            return cls.ABANDONED
        return cls.ARCHIVED


class HealthGrade(Enum):
    A_PLUS = "A+"
    A = "A"
    B = "B"
    C = "C"
    D = "D"
    F = "F"

    @classmethod
    def from_score(cls, score: float) -> "HealthGrade":
        if score >= 95: return cls.A_PLUS
        if score >= 80: return cls.A
        if score >= 65: return cls.B
        if score >= 50: return cls.C
        if score >= 35: return cls.D
        return cls.F


class ProjectType(Enum):
    APPLICATION = "application"
    LIBRARY = "library"
    FRAMEWORK = "framework"
    CLI_TOOL = "cli_tool"
    API_SERVICE = "api_service"
    STATIC_SITE = "static_site"
    MONOREPO = "monorepo"
    UNKNOWN = "unknown"


# ============================================================================
# Data Models
# ============================================================================

@dataclass
class FileStats:
    path: str
    relative_path: str
    language: str
    lines: int
    size_bytes: int
    last_modified: float
    is_test: bool = False
    is_config: bool = False
    is_documentation: bool = False
    complexity_estimate: float = 0.0


@dataclass
class LanguageBreakdown:
    name: str
    files: int = 0
    lines: int = 0
    size_bytes: int = 0
    percentage: float = 0.0
    test_files: int = 0
    test_lines: int = 0
    avg_file_size: float = 0.0
    largest_file: str = ""
    largest_file_lines: int = 0


@dataclass
class DependencyInfo:
    name: str
    version: str = ""
    dep_type: str = "runtime"  # runtime, dev, peer, optional
    source: str = ""  # package.json, Cargo.toml, etc.


@dataclass
class HealthComponent:
    name: str
    score: float
    weight: float
    details: str = ""
    suggestions: list[str] = field(default_factory=list)


@dataclass
class ProjectAnalysis:
    """Complete analysis result for a single project."""
    path: str
    name: str
    project_type: ProjectType
    status: ProjectStatus
    health_score: float
    health_grade: HealthGrade
    health_components: list[HealthComponent]

    # Statistics
    total_files: int = 0
    total_lines: int = 0
    total_size_bytes: int = 0
    code_files: int = 0
    code_lines: int = 0
    test_files: int = 0
    test_lines: int = 0
    config_files: int = 0
    doc_files: int = 0

    # Language breakdown
    primary_language: str = ""
    languages: list[LanguageBreakdown] = field(default_factory=list)
    language_count: int = 0

    # Project metadata
    has_git: bool = False
    has_readme: bool = False
    has_license: bool = False
    has_tests: bool = False
    has_ci: bool = False
    has_docker: bool = False
    has_docs: bool = False
    has_changelog: bool = False
    has_contributing: bool = False
    has_gitignore: bool = False

    # Dependencies
    dependencies: list[DependencyInfo] = field(default_factory=list)
    dependency_count: int = 0

    # Activity
    last_activity: Optional[datetime] = None
    days_inactive: int = 0
    estimated_age_days: int = 0

    # Fingerprint
    fingerprint: str = ""
    analyzed_at: str = ""

    # Issues and suggestions
    issues: list[str] = field(default_factory=list)
    suggestions: list[str] = field(default_factory=list)


# ============================================================================
# Language Detection
# ============================================================================

EXTENSION_MAP: dict[str, str] = {
    ".py": "Python", ".pyw": "Python", ".pyi": "Python",
    ".rs": "Rust", ".go": "Go", ".zig": "Zig",
    ".js": "JavaScript", ".mjs": "JavaScript", ".cjs": "JavaScript",
    ".jsx": "JavaScript", ".ts": "TypeScript", ".tsx": "TypeScript",
    ".java": "Java", ".kt": "Kotlin", ".kts": "Kotlin",
    ".rb": "Ruby", ".erb": "Ruby",
    ".php": "PHP",
    ".swift": "Swift",
    ".c": "C", ".h": "C",
    ".cpp": "C++", ".cc": "C++", ".cxx": "C++", ".hpp": "C++",
    ".cs": "C#",
    ".lua": "Lua",
    ".sql": "SQL",
    ".r": "R", ".R": "R",
    ".jl": "Julia",
    ".ex": "Elixir", ".exs": "Elixir",
    ".hs": "Haskell",
    ".scala": "Scala", ".sc": "Scala",
    ".dart": "Dart",
    ".ml": "OCaml", ".mli": "OCaml",
    ".sh": "Shell", ".bash": "Shell", ".zsh": "Shell",
    ".ps1": "PowerShell", ".psm1": "PowerShell",
    ".html": "HTML", ".htm": "HTML",
    ".css": "CSS", ".scss": "SCSS", ".sass": "SASS", ".less": "LESS",
    ".xml": "XML", ".xsl": "XML",
    ".json": "JSON", ".jsonc": "JSON",
    ".yaml": "YAML", ".yml": "YAML",
    ".toml": "TOML",
    ".md": "Markdown", ".mdx": "Markdown",
    ".vue": "Vue", ".svelte": "Svelte",
}

LANGUAGE_COLORS: dict[str, str] = {
    "Python": "#4B8BBE", "Rust": "#CE422B", "Go": "#00ADD8",
    "JavaScript": "#F7DF1E", "TypeScript": "#3178C6", "Java": "#E76F00",
    "Ruby": "#CC342D", "PHP": "#8892BF", "Swift": "#FA7343",
    "Kotlin": "#7F52FF", "Zig": "#F7A41D", "Lua": "#000080",
    "C": "#555555", "C++": "#00599C", "C#": "#68217A",
    "SQL": "#E38C00", "Shell": "#4EAA25", "Dart": "#54C5F8",
    "HTML": "#E34C26", "CSS": "#563D7C", "Vue": "#42B883",
}

# Directories to always skip
SKIP_DIRS: set[str] = {
    "node_modules", ".git", "__pycache__", ".venv", "venv", "env",
    ".tox", ".mypy_cache", ".pytest_cache", "target", "build", "dist",
    ".next", ".nuxt", "vendor", ".gradle", ".idea", ".vscode",
    "coverage", ".coverage", "htmlcov", "eggs", ".eggs",
    "bower_components", ".cargo", "zig-cache", "zig-out",
}

# Test file patterns
TEST_PATTERNS: list[re.Pattern] = [
    re.compile(r"test[_\-].*\.(py|js|ts|go|rs|rb|java|kt)$", re.IGNORECASE),
    re.compile(r".*[_\-]test\.(py|js|ts|go|rs|rb|java|kt)$", re.IGNORECASE),
    re.compile(r".*\.spec\.(js|ts|jsx|tsx)$", re.IGNORECASE),
    re.compile(r".*tests?\.(py|js|ts)$", re.IGNORECASE),
]

# Config file patterns
CONFIG_FILES: set[str] = {
    "package.json", "Cargo.toml", "go.mod", "build.zig", "pyproject.toml",
    "setup.py", "setup.cfg", "requirements.txt", "Gemfile", "composer.json",
    "pom.xml", "build.gradle", "build.gradle.kts", "Makefile", "CMakeLists.txt",
    "tsconfig.json", "webpack.config.js", "vite.config.ts", "vite.config.js",
    ".eslintrc.js", ".prettierrc", "jest.config.js", "babel.config.js",
    "Dockerfile", "docker-compose.yml", ".env", ".env.example",
    "tox.ini", "mypy.ini", ".flake8", "rustfmt.toml", "clippy.toml",
}


def detect_language(filepath: str) -> str:
    """Detect language from file extension."""
    ext = os.path.splitext(filepath)[1].lower()
    return EXTENSION_MAP.get(ext, "")


def is_test_file(filepath: str) -> bool:
    """Check if a file is a test file."""
    basename = os.path.basename(filepath)
    return any(p.match(basename) for p in TEST_PATTERNS)


def is_config_file(filepath: str) -> bool:
    """Check if a file is a configuration file."""
    return os.path.basename(filepath) in CONFIG_FILES


# ============================================================================
# File Scanner
# ============================================================================

class FileScanner:
    """Recursively scan a project directory."""

    def __init__(self, max_depth: int = 15, max_file_size: int = 5 * 1024 * 1024):
        self.max_depth = max_depth
        self.max_file_size = max_file_size
        self._dirs_scanned = 0
        self._files_scanned = 0
        self._bytes_scanned = 0

    def scan(self, root: str) -> Iterator[FileStats]:
        """Yield FileStats for each file in the project."""
        root_path = Path(root).resolve()
        self._dirs_scanned = 0
        self._files_scanned = 0
        self._bytes_scanned = 0

        yield from self._scan_recursive(root_path, root_path, 0)

    def _scan_recursive(self, root: Path, current: Path, depth: int) -> Iterator[FileStats]:
        if depth > self.max_depth:
            return

        try:
            entries = sorted(current.iterdir(), key=lambda e: (not e.is_dir(), e.name.lower()))
        except PermissionError:
            return

        for entry in entries:
            if entry.is_dir():
                if entry.name in SKIP_DIRS or entry.name.startswith("."):
                    continue
                self._dirs_scanned += 1
                yield from self._scan_recursive(root, entry, depth + 1)
            elif entry.is_file():
                if entry.stat().st_size > self.max_file_size:
                    continue
                language = detect_language(str(entry))
                if not language:
                    continue

                self._files_scanned += 1
                size = entry.stat().st_size
                self._bytes_scanned += size

                try:
                    lines = entry.read_text(errors="ignore").count("\n") + 1
                except (OSError, UnicodeDecodeError):
                    lines = 0

                yield FileStats(
                    path=str(entry),
                    relative_path=str(entry.relative_to(root)),
                    language=language,
                    lines=lines,
                    size_bytes=size,
                    last_modified=entry.stat().st_mtime,
                    is_test=is_test_file(str(entry)),
                    is_config=is_config_file(str(entry)),
                    is_documentation=language in ("Markdown", "reStructuredText"),
                )

    @property
    def stats(self) -> dict:
        return {
            "dirs_scanned": self._dirs_scanned,
            "files_scanned": self._files_scanned,
            "bytes_scanned": self._bytes_scanned,
        }


# ============================================================================
# Health Scorer
# ============================================================================

class HealthScorer:
    """Score project health across multiple dimensions."""

    WEIGHTS = {
        "version_control": 0.15,
        "documentation": 0.15,
        "testing": 0.15,
        "ci_cd": 0.10,
        "code_quality": 0.15,
        "activity": 0.15,
        "structure": 0.10,
        "security": 0.05,
    }

    def score(self, analysis: ProjectAnalysis) -> tuple[float, list[HealthComponent]]:
        """Compute overall health score and individual components."""
        components = [
            self._score_version_control(analysis),
            self._score_documentation(analysis),
            self._score_testing(analysis),
            self._score_ci_cd(analysis),
            self._score_code_quality(analysis),
            self._score_activity(analysis),
            self._score_structure(analysis),
            self._score_security(analysis),
        ]

        total = sum(c.score * c.weight for c in components)
        return round(total, 1), components

    def _score_version_control(self, a: ProjectAnalysis) -> HealthComponent:
        score = 0.0
        suggestions = []

        if a.has_git:
            score += 60
        else:
            suggestions.append("Initialize a Git repository for version control")

        if a.has_gitignore:
            score += 20
        else:
            suggestions.append("Add a .gitignore file")

        if a.has_changelog:
            score += 20
        else:
            suggestions.append("Consider maintaining a CHANGELOG.md")

        return HealthComponent(
            name="Version Control", score=min(score, 100),
            weight=self.WEIGHTS["version_control"],
            details=f"Git: {'✓' if a.has_git else '✗'}, .gitignore: {'✓' if a.has_gitignore else '✗'}",
            suggestions=suggestions,
        )

    def _score_documentation(self, a: ProjectAnalysis) -> HealthComponent:
        score = 0.0
        suggestions = []

        if a.has_readme:
            score += 40
        else:
            suggestions.append("Add a README.md file describing the project")

        if a.has_license:
            score += 20
        else:
            suggestions.append("Add a LICENSE file")

        if a.has_contributing:
            score += 15

        if a.has_docs:
            score += 15

        doc_ratio = a.doc_files / max(a.code_files, 1)
        if doc_ratio > 0.05:
            score += 10

        return HealthComponent(
            name="Documentation", score=min(score, 100),
            weight=self.WEIGHTS["documentation"],
            details=f"README: {'✓' if a.has_readme else '✗'}, License: {'✓' if a.has_license else '✗'}, Docs: {a.doc_files} files",
            suggestions=suggestions,
        )

    def _score_testing(self, a: ProjectAnalysis) -> HealthComponent:
        score = 0.0
        suggestions = []

        if a.test_files > 0:
            score += 30
            test_ratio = a.test_files / max(a.code_files, 1)
            score += min(40, test_ratio * 200)
            line_ratio = a.test_lines / max(a.code_lines, 1)
            score += min(30, line_ratio * 100)
        else:
            suggestions.append("Add unit tests for critical functionality")
            suggestions.append("Consider using a testing framework appropriate for your language")

        return HealthComponent(
            name="Testing", score=min(score, 100),
            weight=self.WEIGHTS["testing"],
            details=f"Test files: {a.test_files}, Test lines: {a.test_lines}",
            suggestions=suggestions,
        )

    def _score_ci_cd(self, a: ProjectAnalysis) -> HealthComponent:
        score = 0.0
        suggestions = []

        if a.has_ci:
            score += 70
        else:
            suggestions.append("Set up CI/CD with GitHub Actions, GitLab CI, or similar")

        if a.has_docker:
            score += 30
        else:
            suggestions.append("Consider containerizing with Docker for consistent environments")

        return HealthComponent(
            name="CI/CD", score=min(score, 100),
            weight=self.WEIGHTS["ci_cd"],
            details=f"CI: {'✓' if a.has_ci else '✗'}, Docker: {'✓' if a.has_docker else '✗'}",
            suggestions=suggestions,
        )

    def _score_code_quality(self, a: ProjectAnalysis) -> HealthComponent:
        score = 60.0  # Base score
        suggestions = []

        if a.code_lines > 0:
            avg_file_size = a.code_lines / max(a.code_files, 1)
            if avg_file_size > 500:
                score -= 20
                suggestions.append("Average file size is high; consider splitting large files")
            elif avg_file_size < 200:
                score += 10

        for lang in a.languages:
            if lang.largest_file_lines > 1000:
                score -= 10
                suggestions.append(f"File '{lang.largest_file}' has {lang.largest_file_lines} lines; consider refactoring")
                break

        if a.config_files > 0:
            score += 10

        return HealthComponent(
            name="Code Quality", score=max(0, min(score, 100)),
            weight=self.WEIGHTS["code_quality"],
            details=f"Avg file: {a.code_lines // max(a.code_files, 1)} lines, {a.config_files} config files",
            suggestions=suggestions,
        )

    def _score_activity(self, a: ProjectAnalysis) -> HealthComponent:
        score = 0.0
        suggestions = []

        if a.days_inactive <= 7:
            score = 100
        elif a.days_inactive <= 30:
            score = 80
        elif a.days_inactive <= 90:
            score = 50
            suggestions.append("Project hasn't been updated in over a month")
        elif a.days_inactive <= 365:
            score = 20
            suggestions.append("Project appears dormant; consider archiving if abandoned")
        else:
            suggestions.append("Project hasn't been touched in over a year")

        return HealthComponent(
            name="Activity", score=score,
            weight=self.WEIGHTS["activity"],
            details=f"Last activity: {a.days_inactive} days ago",
            suggestions=suggestions,
        )

    def _score_structure(self, a: ProjectAnalysis) -> HealthComponent:
        score = 50.0

        if a.language_count >= 2:
            score += 10

        if a.total_files > 5:
            score += 10

        if a.dependency_count > 0:
            score += 10

        if a.code_files > 20:
            score += 10
        elif a.code_files > 5:
            score += 5

        if a.has_docker or a.has_ci:
            score += 10

        return HealthComponent(
            name="Structure", score=min(score, 100),
            weight=self.WEIGHTS["structure"],
            details=f"{a.language_count} languages, {a.total_files} files, {a.dependency_count} dependencies",
        )

    def _score_security(self, a: ProjectAnalysis) -> HealthComponent:
        score = 50.0
        suggestions = []

        if a.has_gitignore:
            score += 25
        else:
            suggestions.append("Add .gitignore to prevent committing sensitive files")

        if a.has_license:
            score += 15

        if any(d.dep_type == "dev" for d in a.dependencies):
            score += 10

        return HealthComponent(
            name="Security", score=min(score, 100),
            weight=self.WEIGHTS["security"],
            details=f"gitignore: {'✓' if a.has_gitignore else '✗'}",
            suggestions=suggestions,
        )


# ============================================================================
# Dependency Detector
# ============================================================================

class DependencyDetector:
    """Detect project dependencies from manifest files."""

    def detect(self, root: str) -> list[DependencyInfo]:
        """Detect all dependencies in a project."""
        deps: list[DependencyInfo] = []
        root_path = Path(root)

        # package.json (Node.js)
        pkg = root_path / "package.json"
        if pkg.exists():
            deps.extend(self._parse_package_json(pkg))

        # requirements.txt (Python)
        req = root_path / "requirements.txt"
        if req.exists():
            deps.extend(self._parse_requirements(req))

        # Cargo.toml (Rust)
        cargo = root_path / "Cargo.toml"
        if cargo.exists():
            deps.extend(self._parse_cargo_toml(cargo))

        # go.mod (Go)
        gomod = root_path / "go.mod"
        if gomod.exists():
            deps.extend(self._parse_go_mod(gomod))

        # pyproject.toml (Python)
        pyproj = root_path / "pyproject.toml"
        if pyproj.exists():
            deps.extend(self._parse_pyproject(pyproj))

        return deps

    def _parse_package_json(self, path: Path) -> list[DependencyInfo]:
        deps = []
        try:
            data = json.loads(path.read_text())
            for name, ver in data.get("dependencies", {}).items():
                deps.append(DependencyInfo(name=name, version=ver, dep_type="runtime", source="package.json"))
            for name, ver in data.get("devDependencies", {}).items():
                deps.append(DependencyInfo(name=name, version=ver, dep_type="dev", source="package.json"))
            for name, ver in data.get("peerDependencies", {}).items():
                deps.append(DependencyInfo(name=name, version=ver, dep_type="peer", source="package.json"))
        except (json.JSONDecodeError, OSError):
            pass
        return deps

    def _parse_requirements(self, path: Path) -> list[DependencyInfo]:
        deps = []
        try:
            for line in path.read_text().splitlines():
                line = line.strip()
                if not line or line.startswith("#") or line.startswith("-"):
                    continue
                parts = re.split(r"[><=!~;]", line, maxsplit=1)
                name = parts[0].strip()
                version = line[len(name):].strip() if len(parts) > 1 else ""
                if name:
                    deps.append(DependencyInfo(name=name, version=version, source="requirements.txt"))
        except OSError:
            pass
        return deps

    def _parse_cargo_toml(self, path: Path) -> list[DependencyInfo]:
        deps = []
        try:
            content = path.read_text()
            in_deps = False
            for line in content.splitlines():
                stripped = line.strip()
                if stripped.startswith("[dependencies]") or stripped.startswith("[dev-dependencies]"):
                    in_deps = True
                    dep_type = "dev" if "dev" in stripped else "runtime"
                    continue
                if stripped.startswith("[") and in_deps:
                    in_deps = False
                    continue
                if in_deps and "=" in stripped:
                    parts = stripped.split("=", 1)
                    name = parts[0].strip()
                    version = parts[1].strip().strip('"').strip("'")
                    if name and not name.startswith("#"):
                        deps.append(DependencyInfo(name=name, version=version, dep_type=dep_type, source="Cargo.toml"))
        except OSError:
            pass
        return deps

    def _parse_go_mod(self, path: Path) -> list[DependencyInfo]:
        deps = []
        try:
            in_require = False
            for line in path.read_text().splitlines():
                stripped = line.strip()
                if stripped.startswith("require ("):
                    in_require = True
                    continue
                if stripped == ")" and in_require:
                    in_require = False
                    continue
                if in_require:
                    parts = stripped.split()
                    if len(parts) >= 2:
                        deps.append(DependencyInfo(name=parts[0], version=parts[1], source="go.mod"))
                elif stripped.startswith("require "):
                    parts = stripped[8:].split()
                    if len(parts) >= 2:
                        deps.append(DependencyInfo(name=parts[0], version=parts[1], source="go.mod"))
        except OSError:
            pass
        return deps

    def _parse_pyproject(self, path: Path) -> list[DependencyInfo]:
        deps = []
        try:
            in_deps = False
            for line in path.read_text().splitlines():
                stripped = line.strip()
                if "dependencies" in stripped and "=" in stripped:
                    in_deps = True
                    continue
                if stripped.startswith("[") and in_deps:
                    in_deps = False
                    continue
                if in_deps and stripped.startswith('"'):
                    dep = stripped.strip('",')
                    parts = re.split(r"[><=!~]", dep, maxsplit=1)
                    name = parts[0].strip()
                    if name:
                        deps.append(DependencyInfo(name=name, source="pyproject.toml"))
        except OSError:
            pass
        return deps


# ============================================================================
# Workspace Analyzer (orchestrator)
# ============================================================================

class WorkspaceAnalyzer:
    """Analyze a workspace containing multiple projects."""

    def __init__(self):
        self.scanner = FileScanner()
        self.scorer = HealthScorer()
        self.dep_detector = DependencyDetector()

    def analyze_project(self, path: str) -> ProjectAnalysis:
        """Perform a complete analysis of a single project."""
        root = Path(path).resolve()
        name = root.name

        analysis = ProjectAnalysis(
            path=str(root),
            name=name,
            project_type=ProjectType.UNKNOWN,
            status=ProjectStatus.ACTIVE,
            health_score=0,
            health_grade=HealthGrade.F,
            health_components=[],
            analyzed_at=datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        )

        # Check metadata files
        analysis.has_git = (root / ".git").is_dir()
        analysis.has_gitignore = (root / ".gitignore").exists()
        analysis.has_readme = any((root / f).exists() for f in ["README.md", "README.rst", "README.txt", "README"])
        analysis.has_license = any((root / f).exists() for f in ["LICENSE", "LICENSE.md", "LICENSE.txt", "LICENCE"])
        analysis.has_changelog = any((root / f).exists() for f in ["CHANGELOG.md", "CHANGES.md", "HISTORY.md"])
        analysis.has_contributing = (root / "CONTRIBUTING.md").exists()
        analysis.has_docs = (root / "docs").is_dir() or (root / "doc").is_dir()
        analysis.has_docker = (root / "Dockerfile").exists() or (root / "docker-compose.yml").exists()
        analysis.has_ci = any((root / f).exists() for f in [
            ".github/workflows", ".gitlab-ci.yml", ".circleci", "Jenkinsfile",
            ".travis.yml", "azure-pipelines.yml",
        ])

        # Scan files
        lang_stats: dict[str, LanguageBreakdown] = {}
        latest_mtime = 0.0
        earliest_mtime = float("inf")

        for file_stat in self.scanner.scan(str(root)):
            analysis.total_files += 1
            analysis.total_lines += file_stat.lines
            analysis.total_size_bytes += file_stat.size_bytes

            if file_stat.is_test:
                analysis.test_files += 1
                analysis.test_lines += file_stat.lines
            elif file_stat.is_config:
                analysis.config_files += 1
            elif file_stat.is_documentation:
                analysis.doc_files += 1
            else:
                analysis.code_files += 1
                analysis.code_lines += file_stat.lines

            # Track last/earliest modification
            if file_stat.last_modified > latest_mtime:
                latest_mtime = file_stat.last_modified
            if file_stat.last_modified < earliest_mtime:
                earliest_mtime = file_stat.last_modified

            # Accumulate language stats
            lang = file_stat.language
            if lang not in lang_stats:
                lang_stats[lang] = LanguageBreakdown(name=lang)
            lb = lang_stats[lang]
            lb.files += 1
            lb.lines += file_stat.lines
            lb.size_bytes += file_stat.size_bytes
            if file_stat.is_test:
                lb.test_files += 1
                lb.test_lines += file_stat.lines
            if file_stat.lines > lb.largest_file_lines:
                lb.largest_file_lines = file_stat.lines
                lb.largest_file = file_stat.relative_path

        # Compute language percentages and sort
        total_lines = max(analysis.total_lines, 1)
        for lb in lang_stats.values():
            lb.percentage = round(lb.lines / total_lines * 100, 1)
            lb.avg_file_size = round(lb.lines / max(lb.files, 1), 1)

        analysis.languages = sorted(lang_stats.values(), key=lambda l: l.lines, reverse=True)
        analysis.language_count = len(analysis.languages)
        if analysis.languages:
            analysis.primary_language = analysis.languages[0].name
        analysis.has_tests = analysis.test_files > 0

        # Activity
        if latest_mtime > 0:
            analysis.last_activity = datetime.fromtimestamp(latest_mtime)
            analysis.days_inactive = (datetime.now() - analysis.last_activity).days
        if earliest_mtime < float("inf") and earliest_mtime > 0:
            analysis.estimated_age_days = (datetime.now() - datetime.fromtimestamp(earliest_mtime)).days

        analysis.status = ProjectStatus.from_days_inactive(analysis.days_inactive)

        # Detect project type
        analysis.project_type = self._detect_project_type(root, analysis)

        # Dependencies
        analysis.dependencies = self.dep_detector.detect(str(root))
        analysis.dependency_count = len(analysis.dependencies)

        # Health scoring
        analysis.health_score, analysis.health_components = self.scorer.score(analysis)
        analysis.health_grade = HealthGrade.from_score(analysis.health_score)

        # Collect all suggestions
        for comp in analysis.health_components:
            analysis.suggestions.extend(comp.suggestions)

        # Fingerprint
        fp_data = f"{analysis.name}:{analysis.total_lines}:{analysis.primary_language}:{analysis.language_count}"
        analysis.fingerprint = hashlib.sha256(fp_data.encode()).hexdigest()[:16]

        return analysis

    def _detect_project_type(self, root: Path, analysis: ProjectAnalysis) -> ProjectType:
        """Detect the type of project."""
        if (root / "package.json").exists():
            try:
                pkg = json.loads((root / "package.json").read_text())
                if "bin" in pkg:
                    return ProjectType.CLI_TOOL
                if "main" in pkg or "module" in pkg:
                    return ProjectType.LIBRARY
            except (json.JSONDecodeError, OSError):
                pass

        if (root / "Cargo.toml").exists():
            if (root / "src" / "main.rs").exists():
                return ProjectType.APPLICATION
            if (root / "src" / "lib.rs").exists():
                return ProjectType.LIBRARY

        if (root / "setup.py").exists() or (root / "pyproject.toml").exists():
            return ProjectType.LIBRARY

        # Check for multiple sub-projects (monorepo)
        sub_markers = ["packages", "apps", "services", "crates", "modules"]
        for marker in sub_markers:
            if (root / marker).is_dir():
                return ProjectType.MONOREPO

        if analysis.primary_language in ("HTML", "CSS"):
            return ProjectType.STATIC_SITE

        return ProjectType.APPLICATION

    def analyze_workspace(self, root: str, max_depth: int = 3) -> list[ProjectAnalysis]:
        """Analyze all projects in a workspace directory."""
        results = []
        root_path = Path(root).resolve()

        # Find project roots (dirs containing a known marker)
        markers = {"package.json", "Cargo.toml", "go.mod", "pyproject.toml",
                    "setup.py", "build.zig", "Gemfile", "pom.xml", "build.gradle"}

        for dirpath, dirnames, filenames in os.walk(str(root_path)):
            # Skip common non-project dirs
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS and not d.startswith(".")]

            depth = str(dirpath).count(os.sep) - str(root_path).count(os.sep)
            if depth > max_depth:
                dirnames.clear()
                continue

            if markers & set(filenames):
                analysis = self.analyze_project(dirpath)
                results.append(analysis)
                dirnames.clear()  # Don't recurse into project

        return sorted(results, key=lambda a: a.total_lines, reverse=True)

    def generate_report(self, analyses: list[ProjectAnalysis]) -> str:
        """Generate a comprehensive workspace report."""
        lines = ["# AXAR Workspace Analysis Report", ""]
        lines.append(f"**Projects analyzed:** {len(analyses)}")

        total_lines = sum(a.total_lines for a in analyses)
        total_files = sum(a.total_files for a in analyses)
        lines.append(f"**Total lines:** {_fmt_num(total_lines)}")
        lines.append(f"**Total files:** {total_files}")
        lines.append("")

        # Summary table
        lines.append("| # | Project | Language | Lines | Health | Status |")
        lines.append("|---|---------|----------|-------|--------|--------|")
        for i, a in enumerate(analyses, 1):
            lines.append(f"| {i} | {a.name} | {a.primary_language} | {_fmt_num(a.total_lines)} | {a.health_grade.value} ({a.health_score:.0f}) | {a.status.value} |")

        # Language distribution
        lines.append("")
        lines.append("## Language Distribution")
        lang_totals: Counter[str] = Counter()
        for a in analyses:
            for lb in a.languages:
                lang_totals[lb.name] += lb.lines

        grand_total = sum(lang_totals.values()) or 1
        for lang, count in lang_totals.most_common(10):
            pct = count / grand_total * 100
            bar_len = int(pct / 5)
            bar = "█" * bar_len + "░" * (20 - bar_len)
            lines.append(f"- **{lang}** {bar} {pct:.1f}%")

        lines.append("")
        lines.append(f"*Generated at {datetime.now().strftime('%Y-%m-%d %H:%M')} by AXAR*")
        return "\n".join(lines)


# ============================================================================
# Utility
# ============================================================================

def _fmt_num(n: int) -> str:
    if n < 1000:
        return str(n)
    if n < 1_000_000:
        return f"{n / 1000:.1f}K"
    return f"{n / 1_000_000:.1f}M"


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test ProjectStatus
    assert ProjectStatus.from_days_inactive(3) == ProjectStatus.ACTIVE
    assert ProjectStatus.from_days_inactive(15) == ProjectStatus.RECENT
    assert ProjectStatus.from_days_inactive(100) == ProjectStatus.DORMANT
    assert ProjectStatus.from_days_inactive(500) == ProjectStatus.ARCHIVED

    # Test HealthGrade
    assert HealthGrade.from_score(97) == HealthGrade.A_PLUS
    assert HealthGrade.from_score(85) == HealthGrade.A
    assert HealthGrade.from_score(70) == HealthGrade.B
    assert HealthGrade.from_score(55) == HealthGrade.C
    assert HealthGrade.from_score(40) == HealthGrade.D
    assert HealthGrade.from_score(20) == HealthGrade.F

    # Test language detection
    assert detect_language("test.py") == "Python"
    assert detect_language("main.rs") == "Rust"
    assert detect_language("app.go") == "Go"
    assert detect_language("index.js") == "JavaScript"
    assert detect_language("build.zig") == "Zig"
    assert detect_language("plugin.lua") == "Lua"
    assert detect_language("unknown.xyz") == ""

    # Test test file detection
    assert is_test_file("test_main.py")
    assert is_test_file("main_test.go")
    assert is_test_file("App.spec.tsx")
    assert not is_test_file("main.py")

    # Test config file detection
    assert is_config_file("package.json")
    assert is_config_file("Cargo.toml")
    assert not is_config_file("main.py")

    # Test DependencyDetector
    detector = DependencyDetector()
    assert isinstance(detector.detect("."), list)

    # Test HealthScorer
    scorer = HealthScorer()
    mock_analysis = ProjectAnalysis(
        path="/tmp/test", name="test", project_type=ProjectType.APPLICATION,
        status=ProjectStatus.ACTIVE, health_score=0, health_grade=HealthGrade.F,
        health_components=[], has_git=True, has_readme=True, has_gitignore=True,
        code_files=50, code_lines=5000, test_files=10, test_lines=1000,
        total_files=60, total_lines=6000, days_inactive=5,
    )
    score, components = scorer.score(mock_analysis)
    assert 0 <= score <= 100
    assert len(components) == 8

    # Test format
    assert _fmt_num(500) == "500"
    assert _fmt_num(1500) == "1.5K"
    assert _fmt_num(1500000) == "1.5M"

    print("All Python workspace analyzer tests passed!")


if __name__ == "__main__":
    _run_tests()
