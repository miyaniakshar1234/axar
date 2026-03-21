"""
AXAR Python Project Scanner — File system scanning and project detection engine
From PRD.md: "Recursive project discovery with language detection"
the character of your code. the character of you.
"""

import hashlib
import json
import os
import re
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Project Language Enum
# ============================================================================

class ProjectLanguage(Enum):
    PYTHON = "python"
    JAVASCRIPT = "javascript"
    TYPESCRIPT = "typescript"
    RUST = "rust"
    GO = "go"
    JAVA = "java"
    CSHARP = "csharp"
    CPP = "cpp"
    C = "c"
    ZIG = "zig"
    LUA = "lua"
    RUBY = "ruby"
    PHP = "php"
    SWIFT = "swift"
    KOTLIN = "kotlin"
    DART = "dart"
    ELIXIR = "elixir"
    UNKNOWN = "unknown"

    @property
    def emoji(self) -> str:
        return {
            "python": "🐍", "javascript": "💛", "typescript": "💙",
            "rust": "🦀", "go": "🐹", "java": "☕", "csharp": "🟣",
            "cpp": "⚡", "c": "🔧", "zig": "⚡", "lua": "🌙",
            "ruby": "💎", "php": "🐘", "swift": "🍎", "kotlin": "🟠",
            "dart": "🎯", "elixir": "💜", "unknown": "❓"
        }.get(self.value, "❓")


# ============================================================================
# File Extension Mapping
# ============================================================================

LANGUAGE_EXTENSIONS: dict[str, ProjectLanguage] = {
    ".py": ProjectLanguage.PYTHON,
    ".js": ProjectLanguage.JAVASCRIPT,
    ".jsx": ProjectLanguage.JAVASCRIPT,
    ".ts": ProjectLanguage.TYPESCRIPT,
    ".tsx": ProjectLanguage.TYPESCRIPT,
    ".rs": ProjectLanguage.RUST,
    ".go": ProjectLanguage.GO,
    ".java": ProjectLanguage.JAVA,
    ".cs": ProjectLanguage.CSHARP,
    ".cpp": ProjectLanguage.CPP,
    ".cc": ProjectLanguage.CPP,
    ".cxx": ProjectLanguage.CPP,
    ".c": ProjectLanguage.C,
    ".h": ProjectLanguage.C,
    ".zig": ProjectLanguage.ZIG,
    ".lua": ProjectLanguage.LUA,
    ".rb": ProjectLanguage.RUBY,
    ".php": ProjectLanguage.PHP,
    ".swift": ProjectLanguage.SWIFT,
    ".kt": ProjectLanguage.KOTLIN,
    ".dart": ProjectLanguage.DART,
    ".ex": ProjectLanguage.ELIXIR,
    ".exs": ProjectLanguage.ELIXIR,
}

PROJECT_MARKERS: dict[str, str] = {
    "Cargo.toml": "rust",
    "go.mod": "go",
    "package.json": "javascript",
    "requirements.txt": "python",
    "setup.py": "python",
    "pyproject.toml": "python",
    "Gemfile": "ruby",
    "pom.xml": "java",
    "build.gradle": "java",
    "composer.json": "php",
    "CMakeLists.txt": "cpp",
    "Makefile": "c",
    "build.zig": "zig",
    "pubspec.yaml": "dart",
    "mix.exs": "elixir",
    "Package.swift": "swift",
}

SKIP_DIRS: set[str] = {
    "node_modules", ".git", ".svn", "__pycache__", ".venv", "venv",
    "target", "build", "dist", "out", ".next", ".nuxt", "vendor",
    ".idea", ".vscode", ".cache", "coverage", ".tox", "zig-cache",
    ".mypy_cache", ".pytest_cache", ".eggs", "*.egg-info",
    "bin", "obj", ".gradle", ".dart_tool", "_build", "deps",
}


# ============================================================================
# Scan Configuration
# ============================================================================

@dataclass
class ScanConfig:
    max_depth: int = 10
    max_files_per_project: int = 50000
    skip_dirs: set[str] = field(default_factory=lambda: SKIP_DIRS.copy())
    include_hidden: bool = False
    follow_symlinks: bool = False
    min_project_files: int = 2
    count_lines: bool = True
    compute_hashes: bool = False
    file_size_limit_mb: float = 10.0
    timeout_seconds: float = 300.0


# ============================================================================
# Scan Results
# ============================================================================

@dataclass
class FileInfo:
    path: str
    name: str
    extension: str
    language: ProjectLanguage
    size_bytes: int = 0
    line_count: int = 0
    is_test: bool = False
    is_config: bool = False
    hash_sha256: str = ""
    modified_at: str = ""


@dataclass
class ProjectInfo:
    name: str
    path: str
    language: ProjectLanguage
    framework: str = ""
    files: list[FileInfo] = field(default_factory=list)
    total_lines: int = 0
    total_files: int = 0
    total_size_bytes: int = 0
    test_files: int = 0
    config_files: int = 0
    language_distribution: dict[str, int] = field(default_factory=dict)
    markers: list[str] = field(default_factory=list)
    git_url: str = ""
    last_commit: str = ""
    health_score: float = 0.0

    @property
    def human_size(self) -> str:
        size = self.total_size_bytes
        for unit in ["B", "KB", "MB", "GB"]:
            if size < 1024:
                return f"{size:.1f} {unit}"
            size /= 1024
        return f"{size:.1f} TB"

    @property
    def test_ratio(self) -> float:
        if self.total_files == 0:
            return 0.0
        return self.test_files / self.total_files * 100


@dataclass
class ScanResult:
    root_path: str
    projects: list[ProjectInfo] = field(default_factory=list)
    total_files_scanned: int = 0
    total_dirs_scanned: int = 0
    total_lines: int = 0
    total_size_bytes: int = 0
    duration_seconds: float = 0.0
    errors: list[str] = field(default_factory=list)
    language_stats: dict[str, int] = field(default_factory=dict)
    scan_config: ScanConfig = field(default_factory=ScanConfig)

    @property
    def projects_per_second(self) -> float:
        if self.duration_seconds == 0:
            return 0
        return len(self.projects) / self.duration_seconds

    @property
    def files_per_second(self) -> float:
        if self.duration_seconds == 0:
            return 0
        return self.total_files_scanned / self.duration_seconds


# ============================================================================
# Framework Detection
# ============================================================================

class FrameworkDetector:
    """Detect project frameworks from markers and config files."""

    FRAMEWORK_MARKERS: dict[str, dict[str, str]] = {
        "javascript": {
            "next.config.js": "Next.js",
            "next.config.mjs": "Next.js",
            "nuxt.config.ts": "Nuxt",
            "vue.config.js": "Vue",
            "angular.json": "Angular",
            "svelte.config.js": "Svelte",
            "vite.config.ts": "Vite",
            "vite.config.js": "Vite",
            "remix.config.js": "Remix",
            "astro.config.mjs": "Astro",
            "gatsby-config.js": "Gatsby",
            "electron-builder.yml": "Electron",
        },
        "python": {
            "manage.py": "Django",
            "app.py": "Flask",
            "fastapi": "FastAPI",
            "streamlit": "Streamlit",
        },
        "rust": {
            "rocket.toml": "Rocket",
            "actix": "Actix",
        },
        "ruby": {
            "config/routes.rb": "Rails",
            "Rakefile": "Rake",
        },
        "java": {
            "pom.xml": "Maven",
            "build.gradle": "Gradle",
        },
    }

    @classmethod
    def detect(cls, project_path: Path, language: str) -> str:
        markers = cls.FRAMEWORK_MARKERS.get(language, {})
        for marker, framework in markers.items():
            if (project_path / marker).exists():
                return framework

        # Check package.json for dependencies
        pkg_json = project_path / "package.json"
        if pkg_json.exists():
            try:
                with open(pkg_json) as f:
                    data = json.load(f)
                deps = {**data.get("dependencies", {}), **data.get("devDependencies", {})}
                if "react" in deps:
                    if "next" in deps:
                        return "Next.js"
                    return "React"
                if "vue" in deps:
                    return "Vue"
                if "@angular/core" in deps:
                    return "Angular"
                if "svelte" in deps:
                    return "Svelte"
                if "express" in deps:
                    return "Express"
            except (json.JSONDecodeError, IOError):
                pass

        return ""


# ============================================================================
# Project Scanner Engine
# ============================================================================

class ProjectScanner:
    """Recursively scan directories to discover and analyze projects."""

    def __init__(self, config: ScanConfig | None = None):
        self.config = config or ScanConfig()
        self.errors: list[str] = []

    def scan(self, root: str | Path) -> ScanResult:
        root_path = Path(root).resolve()
        start_time = datetime.now()
        result = ScanResult(root_path=str(root_path), scan_config=self.config)

        if not root_path.exists():
            result.errors.append(f"Path does not exist: {root_path}")
            return result

        # Discover projects
        projects = self._discover_projects(root_path)
        result.projects = projects

        # Aggregate stats
        for proj in projects:
            result.total_lines += proj.total_lines
            result.total_size_bytes += proj.total_size_bytes
            result.total_files_scanned += proj.total_files
            for lang, count in proj.language_distribution.items():
                result.language_stats[lang] = result.language_stats.get(lang, 0) + count

        result.duration_seconds = (datetime.now() - start_time).total_seconds()
        result.errors = self.errors
        return result

    def _discover_projects(self, root: Path, depth: int = 0) -> list[ProjectInfo]:
        if depth > self.config.max_depth:
            return []

        projects = []

        # Check if current directory is a project
        detected_language = self._detect_project(root)
        if detected_language:
            project = self._analyze_project(root, detected_language)
            if project and project.total_files >= self.config.min_project_files:
                projects.append(project)
            return projects  # Don't recurse into project subdirs

        # Recurse into subdirectories
        try:
            for entry in sorted(root.iterdir()):
                if not entry.is_dir():
                    continue
                if entry.name in self.config.skip_dirs:
                    continue
                if not self.config.include_hidden and entry.name.startswith("."):
                    continue
                if entry.is_symlink() and not self.config.follow_symlinks:
                    continue

                sub_projects = self._discover_projects(entry, depth + 1)
                projects.extend(sub_projects)
        except PermissionError:
            self.errors.append(f"Permission denied: {root}")
        except OSError as e:
            self.errors.append(f"OS error scanning {root}: {e}")

        return projects

    def _detect_project(self, path: Path) -> str:
        """Check for project marker files."""
        for marker, language in PROJECT_MARKERS.items():
            if (path / marker).exists():
                return language
        return ""

    def _analyze_project(self, path: Path, language: str) -> Optional[ProjectInfo]:
        """Deep-analyze a detected project."""
        try:
            lang_enum = ProjectLanguage(language)
        except ValueError:
            lang_enum = ProjectLanguage.UNKNOWN

        project = ProjectInfo(
            name=path.name,
            path=str(path),
            language=lang_enum,
        )

        # Detect markers
        for marker in PROJECT_MARKERS:
            if (path / marker).exists():
                project.markers.append(marker)

        # Detect framework
        project.framework = FrameworkDetector.detect(path, language)

        # Scan files
        files = self._scan_files(path)
        project.files = files
        project.total_files = len(files)
        project.total_size_bytes = sum(f.size_bytes for f in files)
        project.total_lines = sum(f.line_count for f in files)
        project.test_files = sum(1 for f in files if f.is_test)
        project.config_files = sum(1 for f in files if f.is_config)

        # Language distribution
        lang_counter = Counter(f.language.value for f in files if f.language != ProjectLanguage.UNKNOWN)
        project.language_distribution = dict(lang_counter)

        # Health score
        project.health_score = self._compute_health(project)

        return project

    def _scan_files(self, project_path: Path) -> list[FileInfo]:
        """Scan all files in a project."""
        files = []
        file_count = 0

        try:
            for root, dirs, filenames in os.walk(project_path):
                # Filter skip dirs
                dirs[:] = [
                    d for d in dirs
                    if d not in self.config.skip_dirs
                    and (self.config.include_hidden or not d.startswith("."))
                ]

                for filename in filenames:
                    if file_count >= self.config.max_files_per_project:
                        break

                    filepath = Path(root) / filename
                    ext = filepath.suffix.lower()
                    language = LANGUAGE_EXTENSIONS.get(ext, ProjectLanguage.UNKNOWN)

                    try:
                        stat = filepath.stat()
                        size_bytes = stat.st_size

                        # Skip very large files
                        if size_bytes > self.config.file_size_limit_mb * 1024 * 1024:
                            continue

                        line_count = 0
                        if self.config.count_lines and language != ProjectLanguage.UNKNOWN:
                            line_count = self._count_lines(filepath)

                        file_hash = ""
                        if self.config.compute_hashes and language != ProjectLanguage.UNKNOWN:
                            file_hash = self._compute_hash(filepath)

                        is_test = self._is_test_file(filename, str(filepath))
                        is_config = self._is_config_file(filename)

                        files.append(FileInfo(
                            path=str(filepath),
                            name=filename,
                            extension=ext,
                            language=language,
                            size_bytes=size_bytes,
                            line_count=line_count,
                            is_test=is_test,
                            is_config=is_config,
                            hash_sha256=file_hash,
                            modified_at=datetime.fromtimestamp(stat.st_mtime).isoformat(),
                        ))
                        file_count += 1
                    except (OSError, PermissionError):
                        continue
        except (OSError, PermissionError) as e:
            self.errors.append(f"Error scanning {project_path}: {e}")

        return files

    @staticmethod
    def _count_lines(filepath: Path) -> int:
        try:
            with open(filepath, "r", encoding="utf-8", errors="replace") as f:
                return sum(1 for _ in f)
        except (IOError, UnicodeDecodeError):
            return 0

    @staticmethod
    def _compute_hash(filepath: Path) -> str:
        try:
            sha = hashlib.sha256()
            with open(filepath, "rb") as f:
                for chunk in iter(lambda: f.read(8192), b""):
                    sha.update(chunk)
            return sha.hexdigest()[:16]
        except IOError:
            return ""

    @staticmethod
    def _is_test_file(filename: str, filepath: str) -> bool:
        name_lower = filename.lower()
        patterns = ["test_", "_test.", ".test.", ".spec.", "tests/", "test/", "__tests__"]
        return any(p in name_lower or p in filepath.lower() for p in patterns)

    @staticmethod
    def _is_config_file(filename: str) -> bool:
        config_names = {
            ".gitignore", ".env", ".env.example", "Dockerfile", "docker-compose.yml",
            ".eslintrc", ".prettierrc", "tsconfig.json", "jest.config.js",
            ".editorconfig", ".babelrc", "webpack.config.js", "rollup.config.js",
        }
        return filename in config_names or filename.endswith((".toml", ".yml", ".yaml", ".ini", ".cfg"))

    @staticmethod
    def _compute_health(project: ProjectInfo) -> float:
        score = 50.0
        # Has tests
        if project.test_ratio > 10:
            score += 15
        elif project.test_ratio > 5:
            score += 10
        # Has config
        if project.config_files > 0:
            score += 5
        # Has framework
        if project.framework:
            score += 10
        # Not too small
        if project.total_lines > 1000:
            score += 10
        elif project.total_lines > 100:
            score += 5
        # Multi-language
        if len(project.language_distribution) > 1:
            score += 5
        # Has markers
        if len(project.markers) > 1:
            score += 5

        return min(100.0, score)


# ============================================================================
# Report Formatting
# ============================================================================

def format_scan_report(result: ScanResult) -> str:
    lines = []
    lines.append("═" * 55)
    lines.append("          AXAR PROJECT SCAN REPORT")
    lines.append("═" * 55)
    lines.append("")
    lines.append(f"  Root:     {result.root_path}")
    lines.append(f"  Duration: {result.duration_seconds:.1f}s")
    lines.append(f"  Projects: {len(result.projects)}")
    lines.append(f"  Files:    {result.total_files_scanned}")
    lines.append(f"  Lines:    {result.total_lines:,}")
    lines.append(f"  Speed:    {result.files_per_second:.0f} files/s")
    lines.append("")

    if result.language_stats:
        lines.append("  ── Languages ─────────────────────────────")
        total = sum(result.language_stats.values())
        for lang, count in sorted(result.language_stats.items(), key=lambda x: -x[1]):
            pct = count / total * 100 if total else 0
            bar = "█" * int(pct / 3) + "░" * (33 - int(pct / 3))
            lines.append(f"  {lang:<12} {bar} {count:>6} ({pct:.0f}%)")
        lines.append("")

    if result.projects:
        lines.append("  ── Projects ──────────────────────────────")
        for proj in sorted(result.projects, key=lambda p: -p.total_lines)[:20]:
            emoji = proj.language.emoji
            fw = f" ({proj.framework})" if proj.framework else ""
            lines.append(f"  {emoji} {proj.name:<25} {proj.total_lines:>8} lines  {proj.human_size:>8}{fw}")
        lines.append("")

    if result.errors:
        lines.append(f"  ⚠️ Errors: {len(result.errors)}")

    lines.append("═" * 55)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test ProjectLanguage
    assert ProjectLanguage.PYTHON.emoji == "🐍"
    assert ProjectLanguage.RUST.emoji == "🦀"
    assert ProjectLanguage.UNKNOWN.emoji == "❓"

    # Test language extensions
    assert LANGUAGE_EXTENSIONS[".py"] == ProjectLanguage.PYTHON
    assert LANGUAGE_EXTENSIONS[".rs"] == ProjectLanguage.RUST
    assert LANGUAGE_EXTENSIONS[".go"] == ProjectLanguage.GO
    assert LANGUAGE_EXTENSIONS[".zig"] == ProjectLanguage.ZIG

    # Test ScanConfig
    config = ScanConfig()
    assert config.max_depth == 10
    assert "node_modules" in config.skip_dirs
    assert config.count_lines

    # Test FileInfo
    fi = FileInfo(
        path="/test/file.py", name="file.py", extension=".py",
        language=ProjectLanguage.PYTHON, size_bytes=1024, line_count=50
    )
    assert fi.language == ProjectLanguage.PYTHON
    assert fi.size_bytes == 1024

    # Test ProjectInfo
    proj = ProjectInfo(
        name="test-project", path="/test", language=ProjectLanguage.PYTHON,
        total_lines=5000, total_files=100, total_size_bytes=1024 * 1024,
        test_files=10
    )
    assert proj.human_size == "1.0 MB"
    assert proj.test_ratio == 10.0

    # Test small project size
    small = ProjectInfo(name="s", path="/s", language=ProjectLanguage.PYTHON,
                        total_size_bytes=500)
    assert small.human_size == "500.0 B"

    # Test is_test_file
    assert ProjectScanner._is_test_file("test_main.py", "/test_main.py")
    assert ProjectScanner._is_test_file("app.test.js", "/app.test.js")
    assert not ProjectScanner._is_test_file("main.py", "/main.py")

    # Test is_config_file
    assert ProjectScanner._is_config_file(".gitignore")
    assert ProjectScanner._is_config_file("config.toml")
    assert not ProjectScanner._is_config_file("main.py")

    # Test health score
    healthy = ProjectInfo(
        name="h", path="/h", language=ProjectLanguage.PYTHON,
        total_lines=5000, total_files=100, test_files=15,
        config_files=5, framework="Django", markers=["requirements.txt", "setup.py"],
        language_distribution={"python": 80, "javascript": 20}
    )
    score = ProjectScanner._compute_health(healthy)
    assert score > 70

    # Test ScanResult
    result = ScanResult(root_path="/test", duration_seconds=2.5)
    result.projects = [proj]
    result.total_files_scanned = 100
    result.total_lines = 5000
    assert result.files_per_second == 40.0

    # Test format report
    report = format_scan_report(result)
    assert "SCAN REPORT" in report
    assert "test-project" in report or "Projects" in report

    # Test ProjectScanner creation
    scanner = ProjectScanner()
    assert scanner.config.max_depth == 10

    # Test custom config
    custom = ScanConfig(max_depth=5, count_lines=False)
    scanner2 = ProjectScanner(custom)
    assert scanner2.config.max_depth == 5
    assert not scanner2.config.count_lines

    print("All Python project scanner tests passed!")


if __name__ == "__main__":
    _run_tests()
