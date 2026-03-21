"""
AXAR Python Dependency Analyzer — Package dependency analysis and vulnerability scanning
From PRD.md: "Dependency health monitoring, vulnerability detection"
the character of your code. the character of you.
"""

import hashlib
import json
import os
import re
from collections import defaultdict, deque
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from enum import Enum
from pathlib import Path
from typing import Any, Optional


# ============================================================================
# Data Types
# ============================================================================

class DependencyType(Enum):
    DIRECT = "direct"
    DEV = "dev"
    PEER = "peer"
    OPTIONAL = "optional"
    TRANSITIVE = "transitive"


class VulnSeverity(Enum):
    CRITICAL = "critical"
    HIGH = "high"
    MEDIUM = "medium"
    LOW = "low"
    INFO = "info"

    @property
    def score(self) -> float:
        return {"critical": 9.5, "high": 7.5, "medium": 5.0, "low": 2.5, "info": 0.5}[self.value]

    @property
    def emoji(self) -> str:
        return {"critical": "🔴", "high": "🟠", "medium": "🟡", "low": "🟢", "info": "ℹ️"}[self.value]


class LicenseRisk(Enum):
    COPYLEFT = "copyleft"      # GPL, AGPL - High risk
    WEAK_COPYLEFT = "weak_copyleft"  # LGPL, MPL - Medium risk
    PERMISSIVE = "permissive"  # MIT, Apache, BSD - Low risk
    PROPRIETARY = "proprietary"  # Commercial - Varies
    UNKNOWN = "unknown"


# ============================================================================
# Dependency
# ============================================================================

@dataclass
class Dependency:
    name: str
    version: str
    dep_type: DependencyType = DependencyType.DIRECT
    language: str = ""
    license: str = ""
    license_risk: LicenseRisk = LicenseRisk.UNKNOWN
    latest_version: str = ""
    description: str = ""
    homepage: str = ""
    dependencies: list[str] = field(default_factory=list)
    vulnerabilities: list["Vulnerability"] = field(default_factory=list)
    size_bytes: int = 0
    install_date: Optional[str] = None
    deprecated: bool = False

    @property
    def is_outdated(self) -> bool:
        return self.latest_version != "" and self.version != self.latest_version

    @property
    def is_vulnerable(self) -> bool:
        return len(self.vulnerabilities) > 0

    @property
    def max_severity(self) -> Optional[VulnSeverity]:
        if not self.vulnerabilities:
            return None
        return max(self.vulnerabilities, key=lambda v: v.severity.score).severity

    @property
    def health_score(self) -> float:
        score = 100.0
        if self.is_outdated:
            score -= 15
        if self.deprecated:
            score -= 30
        if self.license_risk == LicenseRisk.COPYLEFT:
            score -= 10
        if self.license_risk == LicenseRisk.UNKNOWN:
            score -= 20
        for vuln in self.vulnerabilities:
            score -= vuln.severity.score * 3
        return max(0, min(100, score))


@dataclass
class Vulnerability:
    id: str  # CVE ID
    severity: VulnSeverity
    title: str
    description: str = ""
    affected_versions: str = ""
    patched_version: str = ""
    references: list[str] = field(default_factory=list)
    published_at: str = ""


# ============================================================================
# Dependency Graph
# ============================================================================

class DependencyGraph:
    """Directed acyclic graph of dependencies."""

    def __init__(self):
        self.nodes: dict[str, Dependency] = {}
        self.edges: dict[str, set[str]] = defaultdict(set)  # parent -> children
        self.reverse_edges: dict[str, set[str]] = defaultdict(set)  # child -> parents

    def add_dependency(self, dep: Dependency):
        self.nodes[dep.name] = dep

    def add_edge(self, parent: str, child: str):
        self.edges[parent].add(child)
        self.reverse_edges[child].add(parent)

    def get_dependency(self, name: str) -> Optional[Dependency]:
        return self.nodes.get(name)

    def direct_dependencies(self) -> list[Dependency]:
        return [d for d in self.nodes.values() if d.dep_type == DependencyType.DIRECT]

    def transitive_dependencies(self) -> list[Dependency]:
        return [d for d in self.nodes.values() if d.dep_type == DependencyType.TRANSITIVE]

    def dependents_of(self, name: str) -> list[str]:
        """What depends on this package?"""
        return list(self.reverse_edges.get(name, set()))

    def dependencies_of(self, name: str) -> list[str]:
        """What does this package depend on?"""
        return list(self.edges.get(name, set()))

    def depth_of(self, name: str) -> int:
        """How deep is this dependency in the tree?"""
        if name not in self.reverse_edges or not self.reverse_edges[name]:
            return 0
        return 1 + max(self.depth_of(parent) for parent in self.reverse_edges[name])

    def all_transitive_deps(self, name: str) -> set[str]:
        """Get all transitive dependencies (BFS)."""
        visited = set()
        queue = deque([name])
        while queue:
            current = queue.popleft()
            if current in visited:
                continue
            visited.add(current)
            for child in self.edges.get(current, set()):
                queue.append(child)
        visited.discard(name)
        return visited

    def has_cycles(self) -> list[list[str]]:
        """Detect dependency cycles using DFS."""
        cycles = []
        visited = set()
        rec_stack = set()
        path = []

        def dfs(node):
            visited.add(node)
            rec_stack.add(node)
            path.append(node)

            for neighbor in self.edges.get(node, set()):
                if neighbor not in visited:
                    dfs(neighbor)
                elif neighbor in rec_stack:
                    # Found a cycle
                    idx = path.index(neighbor)
                    cycles.append(path[idx:] + [neighbor])

            path.pop()
            rec_stack.discard(node)

        for node in self.nodes:
            if node not in visited:
                dfs(node)

        return cycles

    def topological_sort(self) -> list[str]:
        """Kahn's algorithm for topological sort."""
        in_degree = defaultdict(int)
        for node in self.nodes:
            in_degree[node] = len(self.reverse_edges.get(node, set()))

        queue = deque([n for n in self.nodes if in_degree[n] == 0])
        result = []

        while queue:
            node = queue.popleft()
            result.append(node)
            for child in self.edges.get(node, set()):
                in_degree[child] -= 1
                if in_degree[child] == 0:
                    queue.append(child)

        return result


# ============================================================================
# Parsers — Extract dependencies from project files
# ============================================================================

class DependencyParser:
    """Parse dependencies from various package manager files."""

    @staticmethod
    def parse_package_json(path: Path) -> list[Dependency]:
        """Parse Node.js package.json."""
        deps = []
        try:
            with open(path) as f:
                data = json.load(f)

            for name, version in data.get("dependencies", {}).items():
                deps.append(Dependency(
                    name=name,
                    version=version.lstrip("^~>=<"),
                    dep_type=DependencyType.DIRECT,
                    language="javascript",
                ))

            for name, version in data.get("devDependencies", {}).items():
                deps.append(Dependency(
                    name=name,
                    version=version.lstrip("^~>=<"),
                    dep_type=DependencyType.DEV,
                    language="javascript",
                ))

            for name, version in data.get("peerDependencies", {}).items():
                deps.append(Dependency(
                    name=name,
                    version=version.lstrip("^~>=<"),
                    dep_type=DependencyType.PEER,
                    language="javascript",
                ))
        except (json.JSONDecodeError, IOError):
            pass
        return deps

    @staticmethod
    def parse_requirements_txt(path: Path) -> list[Dependency]:
        """Parse Python requirements.txt."""
        deps = []
        try:
            with open(path) as f:
                for line in f:
                    line = line.strip()
                    if not line or line.startswith("#") or line.startswith("-"):
                        continue

                    # Parse name==version, name>=version, etc.
                    match = re.match(r'^([a-zA-Z0-9_-]+)\s*([><=!~]+)?\s*([\d.]*)', line)
                    if match:
                        deps.append(Dependency(
                            name=match.group(1),
                            version=match.group(3) or "latest",
                            dep_type=DependencyType.DIRECT,
                            language="python",
                        ))
        except IOError:
            pass
        return deps

    @staticmethod
    def parse_cargo_toml(path: Path) -> list[Dependency]:
        """Parse Rust Cargo.toml (simple parser)."""
        deps = []
        try:
            with open(path) as f:
                content = f.read()

            in_deps = False
            in_dev_deps = False
            for line in content.split("\n"):
                line = line.strip()
                if line == "[dependencies]":
                    in_deps = True
                    in_dev_deps = False
                    continue
                elif line == "[dev-dependencies]":
                    in_deps = False
                    in_dev_deps = True
                    continue
                elif line.startswith("["):
                    in_deps = False
                    in_dev_deps = False
                    continue

                if in_deps or in_dev_deps:
                    match = re.match(r'^(\w[\w-]*)\s*=\s*"([^"]+)"', line)
                    if match:
                        deps.append(Dependency(
                            name=match.group(1),
                            version=match.group(2),
                            dep_type=DependencyType.DEV if in_dev_deps else DependencyType.DIRECT,
                            language="rust",
                        ))

                    match2 = re.match(r'^(\w[\w-]*)\s*=\s*\{.*version\s*=\s*"([^"]+)"', line)
                    if match2:
                        deps.append(Dependency(
                            name=match2.group(1),
                            version=match2.group(2),
                            dep_type=DependencyType.DEV if in_dev_deps else DependencyType.DIRECT,
                            language="rust",
                        ))
        except IOError:
            pass
        return deps

    @staticmethod
    def parse_go_mod(path: Path) -> list[Dependency]:
        """Parse Go go.mod."""
        deps = []
        try:
            with open(path) as f:
                in_require = False
                for line in f:
                    line = line.strip()
                    if line == "require (":
                        in_require = True
                        continue
                    elif line == ")":
                        in_require = False
                        continue

                    if in_require or line.startswith("require "):
                        match = re.match(r'^(?:require\s+)?(\S+)\s+(v[\d.]+)', line)
                        if match:
                            deps.append(Dependency(
                                name=match.group(1),
                                version=match.group(2),
                                dep_type=DependencyType.DIRECT,
                                language="go",
                            ))
        except IOError:
            pass
        return deps


# ============================================================================
# License Classifier
# ============================================================================

class LicenseClassifier:
    """Classify license risk level."""

    LICENSE_MAP: dict[str, LicenseRisk] = {
        "mit": LicenseRisk.PERMISSIVE,
        "apache-2.0": LicenseRisk.PERMISSIVE,
        "bsd-2-clause": LicenseRisk.PERMISSIVE,
        "bsd-3-clause": LicenseRisk.PERMISSIVE,
        "isc": LicenseRisk.PERMISSIVE,
        "unlicense": LicenseRisk.PERMISSIVE,
        "0bsd": LicenseRisk.PERMISSIVE,
        "zlib": LicenseRisk.PERMISSIVE,
        "gpl-2.0": LicenseRisk.COPYLEFT,
        "gpl-3.0": LicenseRisk.COPYLEFT,
        "agpl-3.0": LicenseRisk.COPYLEFT,
        "lgpl-2.1": LicenseRisk.WEAK_COPYLEFT,
        "lgpl-3.0": LicenseRisk.WEAK_COPYLEFT,
        "mpl-2.0": LicenseRisk.WEAK_COPYLEFT,
        "eupl-1.2": LicenseRisk.WEAK_COPYLEFT,
    }

    @classmethod
    def classify(cls, license_str: str) -> LicenseRisk:
        if not license_str:
            return LicenseRisk.UNKNOWN
        normalized = license_str.lower().strip()
        for key, risk in cls.LICENSE_MAP.items():
            if key in normalized:
                return risk
        return LicenseRisk.UNKNOWN


# ============================================================================
# Analyzer — Orchestrate full dependency analysis
# ============================================================================

@dataclass
class AnalysisResult:
    total_deps: int = 0
    direct_deps: int = 0
    dev_deps: int = 0
    transitive_deps: int = 0
    outdated_deps: int = 0
    vulnerable_deps: int = 0
    deprecated_deps: int = 0
    total_vulns: int = 0
    critical_vulns: int = 0
    high_vulns: int = 0
    medium_vulns: int = 0
    low_vulns: int = 0
    license_issues: int = 0
    has_cycles: bool = False
    health_score: float = 100.0
    languages: dict[str, int] = field(default_factory=dict)
    risk_level: str = "low"

    def compute_health(self):
        score = 100.0
        score -= self.critical_vulns * 15
        score -= self.high_vulns * 10
        score -= self.medium_vulns * 5
        score -= self.deprecated_deps * 10
        score -= self.license_issues * 5
        if self.total_deps > 0:
            outdated_ratio = self.outdated_deps / self.total_deps
            score -= outdated_ratio * 20
        if self.has_cycles:
            score -= 20
        self.health_score = max(0, min(100, score))

        if self.health_score >= 80:
            self.risk_level = "low"
        elif self.health_score >= 60:
            self.risk_level = "medium"
        elif self.health_score >= 40:
            self.risk_level = "high"
        else:
            self.risk_level = "critical"


class DependencyAnalyzer:
    """Full dependency analysis engine."""

    PARSERS = {
        "package.json": DependencyParser.parse_package_json,
        "requirements.txt": DependencyParser.parse_requirements_txt,
        "Cargo.toml": DependencyParser.parse_cargo_toml,
        "go.mod": DependencyParser.parse_go_mod,
    }

    def __init__(self):
        self.graph = DependencyGraph()
        self.license_classifier = LicenseClassifier()

    def scan_directory(self, root: Path) -> list[Dependency]:
        """Scan a directory for dependency files."""
        all_deps = []
        for filename, parser in self.PARSERS.items():
            dep_file = root / filename
            if dep_file.exists():
                deps = parser(dep_file)
                all_deps.extend(deps)
                for dep in deps:
                    dep.license_risk = LicenseClassifier.classify(dep.license)
                    self.graph.add_dependency(dep)

        return all_deps

    def analyze(self, deps: list[Dependency]) -> AnalysisResult:
        """Run full analysis."""
        result = AnalysisResult()
        result.total_deps = len(deps)

        for dep in deps:
            # Count by type
            if dep.dep_type == DependencyType.DIRECT:
                result.direct_deps += 1
            elif dep.dep_type == DependencyType.DEV:
                result.dev_deps += 1
            elif dep.dep_type == DependencyType.TRANSITIVE:
                result.transitive_deps += 1

            # Track languages
            result.languages[dep.language] = result.languages.get(dep.language, 0) + 1

            # Count issues
            if dep.is_outdated:
                result.outdated_deps += 1
            if dep.deprecated:
                result.deprecated_deps += 1
            if dep.is_vulnerable:
                result.vulnerable_deps += 1
                for vuln in dep.vulnerabilities:
                    result.total_vulns += 1
                    if vuln.severity == VulnSeverity.CRITICAL:
                        result.critical_vulns += 1
                    elif vuln.severity == VulnSeverity.HIGH:
                        result.high_vulns += 1
                    elif vuln.severity == VulnSeverity.MEDIUM:
                        result.medium_vulns += 1
                    elif vuln.severity == VulnSeverity.LOW:
                        result.low_vulns += 1

            if dep.license_risk in (LicenseRisk.COPYLEFT, LicenseRisk.UNKNOWN):
                result.license_issues += 1

        cycles = self.graph.has_cycles()
        result.has_cycles = len(cycles) > 0
        result.compute_health()

        return result


# ============================================================================
# Report Formatter
# ============================================================================

def format_analysis_report(result: AnalysisResult, deps: list[Dependency]) -> str:
    lines = []
    lines.append("═" * 50)
    lines.append("     AXAR DEPENDENCY ANALYSIS REPORT")
    lines.append("═" * 50)
    lines.append("")

    # Health score
    emoji = "🟢" if result.health_score >= 80 else "🟡" if result.health_score >= 60 else "🟠" if result.health_score >= 40 else "🔴"
    lines.append(f"  Health Score: {emoji} {result.health_score:.0f}/100 ({result.risk_level.upper()})")
    lines.append("")

    # Overview
    lines.append("  ── Overview ──────────────────────────")
    lines.append(f"  Total Dependencies:    {result.total_deps}")
    lines.append(f"  Direct:                {result.direct_deps}")
    lines.append(f"  Dev:                   {result.dev_deps}")
    lines.append(f"  Transitive:            {result.transitive_deps}")
    lines.append("")

    # Issues
    lines.append("  ── Issues ────────────────────────────")
    lines.append(f"  Outdated:              {result.outdated_deps}")
    lines.append(f"  Deprecated:            {result.deprecated_deps}")
    lines.append(f"  Vulnerable:            {result.vulnerable_deps}")
    lines.append(f"  License Issues:        {result.license_issues}")
    lines.append(f"  Has Cycles:            {'Yes ⚠️' if result.has_cycles else 'No ✅'}")
    lines.append("")

    # Vulnerabilities
    if result.total_vulns > 0:
        lines.append("  ── Vulnerabilities ───────────────────")
        lines.append(f"  🔴 Critical: {result.critical_vulns}")
        lines.append(f"  🟠 High:     {result.high_vulns}")
        lines.append(f"  🟡 Medium:   {result.medium_vulns}")
        lines.append(f"  🟢 Low:      {result.low_vulns}")
        lines.append("")

    # Languages
    if result.languages:
        lines.append("  ── Languages ─────────────────────────")
        for lang, count in sorted(result.languages.items(), key=lambda x: -x[1]):
            lines.append(f"  {lang}: {count}")
        lines.append("")

    # Top risky deps
    risky = sorted(deps, key=lambda d: d.health_score)[:5]
    if risky:
        lines.append("  ── Riskiest Dependencies ─────────────")
        for dep in risky:
            emoji = "🔴" if dep.health_score < 40 else "🟡" if dep.health_score < 70 else "🟢"
            lines.append(f"  {emoji} {dep.name}@{dep.version} — {dep.health_score:.0f}/100")

    lines.append("")
    lines.append("═" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Test Dependency
    dep = Dependency("react", "18.2.0", DependencyType.DIRECT, "javascript")
    assert dep.name == "react"
    assert dep.dep_type == DependencyType.DIRECT
    assert not dep.is_outdated
    assert not dep.is_vulnerable
    assert dep.health_score == 80.0  # Unknown license penalty

    # Test outdated
    dep2 = Dependency("lodash", "4.17.20", DependencyType.DIRECT, "javascript")
    dep2.latest_version = "4.17.21"
    assert dep2.is_outdated

    # Test deprecated
    dep3 = Dependency("old-pkg", "1.0.0", DependencyType.DIRECT)
    dep3.deprecated = True
    assert dep3.health_score < 80

    # Test Vulnerability
    vuln = Vulnerability("CVE-2024-001", VulnSeverity.CRITICAL, "RCE vulnerability")
    assert vuln.severity.score == 9.5
    assert vuln.severity.emoji == "🔴"

    dep4 = Dependency("vulnerable-pkg", "1.0.0")
    dep4.vulnerabilities = [vuln]
    assert dep4.is_vulnerable
    assert dep4.max_severity == VulnSeverity.CRITICAL

    # Test DependencyGraph
    graph = DependencyGraph()
    graph.add_dependency(Dependency("A", "1.0"))
    graph.add_dependency(Dependency("B", "1.0"))
    graph.add_dependency(Dependency("C", "1.0"))
    graph.add_edge("A", "B")
    graph.add_edge("B", "C")

    assert graph.dependents_of("B") == ["A"]
    assert "B" in graph.dependencies_of("A")
    assert graph.depth_of("C") == 2
    assert "C" in graph.all_transitive_deps("A")

    # Test cycle detection
    cyclic = DependencyGraph()
    cyclic.add_dependency(Dependency("X", "1.0"))
    cyclic.add_dependency(Dependency("Y", "1.0"))
    cyclic.add_dependency(Dependency("Z", "1.0"))
    cyclic.add_edge("X", "Y")
    cyclic.add_edge("Y", "Z")
    cyclic.add_edge("Z", "X")
    cycles = cyclic.has_cycles()
    assert len(cycles) > 0

    # Test topological sort
    topo = graph.topological_sort()
    assert topo.index("A") < topo.index("B")
    assert topo.index("B") < topo.index("C")

    # Test LicenseClassifier
    assert LicenseClassifier.classify("MIT") == LicenseRisk.PERMISSIVE
    assert LicenseClassifier.classify("GPL-3.0") == LicenseRisk.COPYLEFT
    assert LicenseClassifier.classify("Apache-2.0") == LicenseRisk.PERMISSIVE
    assert LicenseClassifier.classify("") == LicenseRisk.UNKNOWN
    assert LicenseClassifier.classify("LGPL-2.1") == LicenseRisk.WEAK_COPYLEFT

    # Test AnalysisResult
    result = AnalysisResult(
        total_deps=10, direct_deps=5, dev_deps=3, transitive_deps=2,
        outdated_deps=2, vulnerable_deps=1, critical_vulns=1,
    )
    result.compute_health()
    assert result.health_score < 100
    assert result.risk_level in ("low", "medium", "high", "critical")

    # Test DependencyAnalyzer
    analyzer = DependencyAnalyzer()
    test_deps = [
        Dependency("pkg-a", "1.0.0", DependencyType.DIRECT, "python"),
        Dependency("pkg-b", "2.0.0", DependencyType.DEV, "python"),
        Dependency("pkg-c", "3.0.0", DependencyType.TRANSITIVE, "javascript"),
    ]
    analysis = analyzer.analyze(test_deps)
    assert analysis.total_deps == 3
    assert analysis.direct_deps == 1
    assert analysis.dev_deps == 1
    assert "python" in analysis.languages
    assert "javascript" in analysis.languages

    # Test format report
    report = format_analysis_report(result, [dep, dep2, dep3])
    assert "DEPENDENCY ANALYSIS" in report
    assert "Health Score" in report

    print("All Python dependency analyzer tests passed!")


if __name__ == "__main__":
    _run_tests()
