"""
AXAR Python Dependency Resolver — Package dependency graph and conflict resolution
From PRD.md: "Automated dependency management for plugin ecosystem"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional


# ============================================================================
# Version
# ============================================================================

@dataclass
class Version:
    major: int = 0
    minor: int = 0
    patch: int = 0
    prerelease: str = ""

    @classmethod
    def parse(cls, version_str: str) -> 'Version':
        parts = version_str.lstrip("v").split("-", 1)
        numbers = parts[0].split(".")
        pre = parts[1] if len(parts) > 1 else ""
        return cls(
            major=int(numbers[0]) if len(numbers) > 0 else 0,
            minor=int(numbers[1]) if len(numbers) > 1 else 0,
            patch=int(numbers[2]) if len(numbers) > 2 else 0,
            prerelease=pre
        )

    def __str__(self):
        base = f"{self.major}.{self.minor}.{self.patch}"
        return f"{base}-{self.prerelease}" if self.prerelease else base

    def __lt__(self, other):
        if self.major != other.major: return self.major < other.major
        if self.minor != other.minor: return self.minor < other.minor
        if self.patch != other.patch: return self.patch < other.patch
        if self.prerelease and not other.prerelease: return True
        if not self.prerelease and other.prerelease: return False
        return self.prerelease < other.prerelease

    def __le__(self, other): return self == other or self < other
    def __gt__(self, other): return other < self
    def __ge__(self, other): return self == other or self > other
    def __eq__(self, other): 
        return (self.major, self.minor, self.patch, self.prerelease) == \
               (other.major, other.minor, other.patch, other.prerelease)
    def __hash__(self): return hash((self.major, self.minor, self.patch, self.prerelease))

    def is_compatible(self, other: 'Version') -> bool:
        """Semver compatibility: same major, >= minor"""
        return self.major == other.major and self >= other

    def bump_major(self) -> 'Version': return Version(self.major + 1, 0, 0)
    def bump_minor(self) -> 'Version': return Version(self.major, self.minor + 1, 0)
    def bump_patch(self) -> 'Version': return Version(self.major, self.minor, self.patch + 1)


# ============================================================================
# Version Constraint
# ============================================================================

class ConstraintOp(Enum):
    EQ = "="
    GT = ">"
    GTE = ">="
    LT = "<"
    LTE = "<="
    CARET = "^"  # ^1.2.3 = >=1.2.3, <2.0.0
    TILDE = "~"  # ~1.2.3 = >=1.2.3, <1.3.0
    WILDCARD = "*"


@dataclass
class VersionConstraint:
    op: ConstraintOp
    version: Version

    @classmethod
    def parse(cls, constraint_str: str) -> 'VersionConstraint':
        s = constraint_str.strip()
        if s == "*":
            return cls(ConstraintOp.WILDCARD, Version())
        for op_str in [">=", "<=", ">", "<", "=", "^", "~"]:
            if s.startswith(op_str):
                ver = Version.parse(s[len(op_str):].strip())
                op = {
                    ">=": ConstraintOp.GTE, "<=": ConstraintOp.LTE,
                    ">": ConstraintOp.GT, "<": ConstraintOp.LT,
                    "=": ConstraintOp.EQ, "^": ConstraintOp.CARET,
                    "~": ConstraintOp.TILDE,
                }[op_str]
                return cls(op, ver)
        return cls(ConstraintOp.EQ, Version.parse(s))

    def satisfies(self, version: Version) -> bool:
        if self.op == ConstraintOp.WILDCARD: return True
        if self.op == ConstraintOp.EQ: return version == self.version
        if self.op == ConstraintOp.GT: return version > self.version
        if self.op == ConstraintOp.GTE: return version >= self.version
        if self.op == ConstraintOp.LT: return version < self.version
        if self.op == ConstraintOp.LTE: return version <= self.version
        if self.op == ConstraintOp.CARET:
            upper = self.version.bump_major()
            return version >= self.version and version < upper
        if self.op == ConstraintOp.TILDE:
            upper = self.version.bump_minor()
            return version >= self.version and version < upper
        return False


# ============================================================================
# Package
# ============================================================================

@dataclass
class Package:
    name: str
    version: Version
    dependencies: dict = field(default_factory=dict)  # name -> VersionConstraint
    description: str = ""
    license: str = ""
    author: str = ""
    tags: list = field(default_factory=list)
    is_dev: bool = False
    checksum: str = ""

    def add_dependency(self, name: str, constraint: str):
        self.dependencies[name] = VersionConstraint.parse(constraint)

    def has_dependency(self, name: str) -> bool:
        return name in self.dependencies


# ============================================================================
# Conflict
# ============================================================================

@dataclass
class Conflict:
    package_name: str
    required_by: list
    constraints: list
    message: str = ""


# ============================================================================
# Resolution Result
# ============================================================================

class ResolutionStatus(Enum):
    SUCCESS = "success"
    CONFLICT = "conflict"
    MISSING = "missing"
    CIRCULAR = "circular"


@dataclass
class ResolutionResult:
    status: ResolutionStatus
    resolved: dict = field(default_factory=dict)
    conflicts: list = field(default_factory=list)
    install_order: list = field(default_factory=list)
    warnings: list = field(default_factory=list)


# ============================================================================
# Dependency Resolver
# ============================================================================

class DependencyResolver:
    def __init__(self):
        self.registry: dict = {}  # name -> [Package]
        self.resolve_count = 0
        self.conflict_count = 0

    def register(self, package: Package):
        if package.name not in self.registry:
            self.registry[package.name] = []
        versions = self.registry[package.name]
        for existing in versions:
            if existing.version == package.version:
                return
        versions.append(package)
        versions.sort(key=lambda p: p.version, reverse=True)

    def resolve(self, requirements: dict) -> ResolutionResult:
        self.resolve_count += 1
        result = ResolutionResult(status=ResolutionStatus.SUCCESS)
        visited = set()
        in_progress = set()

        for name, constraint_str in requirements.items():
            constraint = VersionConstraint.parse(constraint_str)
            if not self._resolve_package(name, constraint, name, visited, in_progress, result):
                result.status = ResolutionStatus.CONFLICT
                self.conflict_count += 1
                break

        if result.status == ResolutionStatus.SUCCESS:
            result.install_order = self._topological_sort(result.resolved)

        return result

    def _resolve_package(self, name: str, constraint: VersionConstraint,
                         required_by: str, visited: set, in_progress: set,
                         result: ResolutionResult) -> bool:
        # Circular dependency check
        if name in in_progress:
            result.status = ResolutionStatus.CIRCULAR
            result.warnings.append(f"Circular dependency: {name}")
            return False

        # Already resolved — check compatibility
        if name in result.resolved:
            existing = result.resolved[name]
            if constraint.satisfies(existing.version):
                return True
            result.conflicts.append(Conflict(
                package_name=name,
                required_by=[required_by],
                constraints=[str(constraint.op.value) + str(constraint.version)],
                message=f"Version conflict: {name} resolved to {existing.version} but {required_by} requires {constraint.op.value}{constraint.version}"
            ))
            return False

        # Find best matching version
        candidates = self.registry.get(name, [])
        best = None
        for pkg in candidates:
            if constraint.satisfies(pkg.version):
                best = pkg
                break

        if not best:
            result.status = ResolutionStatus.MISSING
            result.warnings.append(f"Package not found: {name} {constraint.op.value}{constraint.version}")
            return False

        result.resolved[name] = best
        in_progress.add(name)

        # Resolve transitive dependencies
        for dep_name, dep_constraint in best.dependencies.items():
            if not self._resolve_package(dep_name, dep_constraint, f"{name}@{best.version}", visited, in_progress, result):
                return False

        in_progress.discard(name)
        visited.add(name)
        return True

    def _topological_sort(self, resolved: dict) -> list:
        order = []
        visited = set()

        def visit(name):
            if name in visited:
                return
            visited.add(name)
            pkg = resolved.get(name)
            if pkg:
                for dep_name in pkg.dependencies:
                    if dep_name in resolved:
                        visit(dep_name)
            order.append(name)

        for name in resolved:
            visit(name)
        return order

    def available_versions(self, name: str) -> list:
        return [pkg.version for pkg in self.registry.get(name, [])]

    def search(self, query: str) -> list:
        results = []
        q = query.lower()
        for name, versions in self.registry.items():
            if q in name.lower() or any(q in t.lower() for t in versions[0].tags):
                results.append(versions[0])
        return results

    def summary(self) -> dict:
        return {
            "packages": sum(len(v) for v in self.registry.values()),
            "unique_packages": len(self.registry),
            "resolves": self.resolve_count,
            "conflicts": self.conflict_count,
        }


# ============================================================================
# Report
# ============================================================================

def format_resolution_report(result: ResolutionResult) -> str:
    lines = []
    lines.append("═" * 50)
    lines.append("      AXAR DEPENDENCY RESOLUTION REPORT")
    lines.append("═" * 50)
    lines.append("")
    lines.append(f"  Status:    {result.status.value}")
    lines.append(f"  Resolved:  {len(result.resolved)}")
    lines.append(f"  Conflicts: {len(result.conflicts)}")
    lines.append(f"  Warnings:  {len(result.warnings)}")
    lines.append("")

    if result.install_order:
        lines.append("  ── Install Order ────────────────────────")
        for i, name in enumerate(result.install_order, 1):
            pkg = result.resolved[name]
            lines.append(f"  {i}. {name}@{pkg.version}")
        lines.append("")

    if result.conflicts:
        lines.append("  ── Conflicts ────────────────────────────")
        for conflict in result.conflicts:
            lines.append(f"  ❌ {conflict.package_name}: {conflict.message}")
        lines.append("")

    if result.warnings:
        lines.append("  ── Warnings ─────────────────────────────")
        for warn in result.warnings:
            lines.append(f"  ⚠️  {warn}")
        lines.append("")

    lines.append("═" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # ---- Version parsing ----
    v = Version.parse("1.2.3")
    assert v.major == 1 and v.minor == 2 and v.patch == 3
    assert str(v) == "1.2.3"

    v2 = Version.parse("2.0.0-beta")
    assert v2.prerelease == "beta"
    assert str(v2) == "2.0.0-beta"

    # ---- Version comparison ----
    assert Version(1, 0, 0) < Version(2, 0, 0)
    assert Version(1, 2, 0) > Version(1, 1, 0)
    assert Version(1, 0, 1) > Version(1, 0, 0)
    assert Version(1, 0, 0) == Version(1, 0, 0)
    assert Version(1, 0, 0, "alpha") < Version(1, 0, 0)

    # ---- Version bumping ----
    v3 = Version(1, 2, 3)
    assert v3.bump_major() == Version(2, 0, 0)
    assert v3.bump_minor() == Version(1, 3, 0)
    assert v3.bump_patch() == Version(1, 2, 4)

    # ---- Compatibility ----
    assert Version(1, 5, 0).is_compatible(Version(1, 2, 0))
    assert not Version(2, 0, 0).is_compatible(Version(1, 2, 0))

    # ---- Constraint parsing ----
    c = VersionConstraint.parse(">=1.0.0")
    assert c.satisfies(Version(1, 0, 0))
    assert c.satisfies(Version(2, 0, 0))
    assert not c.satisfies(Version(0, 9, 0))

    # ---- Caret constraint ----
    c2 = VersionConstraint.parse("^1.2.0")
    assert c2.satisfies(Version(1, 5, 0))
    assert not c2.satisfies(Version(2, 0, 0))

    # ---- Tilde constraint ----
    c3 = VersionConstraint.parse("~1.2.0")
    assert c3.satisfies(Version(1, 2, 5))
    assert not c3.satisfies(Version(1, 3, 0))

    # ---- Wildcard ----
    c4 = VersionConstraint.parse("*")
    assert c4.satisfies(Version(99, 99, 99))

    # ---- Package ----
    pkg = Package(name="http", version=Version(1, 0, 0))
    pkg.add_dependency("json", ">=1.0.0")
    assert pkg.has_dependency("json")
    assert not pkg.has_dependency("xml")

    # ---- Resolver basic ----
    resolver = DependencyResolver()
    resolver.register(Package(name="json", version=Version(1, 2, 0)))
    resolver.register(Package(name="json", version=Version(1, 1, 0)))
    resolver.register(Package(name="json", version=Version(2, 0, 0)))

    http = Package(name="http", version=Version(1, 0, 0))
    http.add_dependency("json", "^1.0.0")
    resolver.register(http)

    result = resolver.resolve({"http": ">=1.0.0"})
    assert result.status == ResolutionStatus.SUCCESS
    assert "http" in result.resolved
    assert "json" in result.resolved
    assert result.resolved["json"].version == Version(1, 2, 0)

    # ---- Install order ----
    assert len(result.install_order) == 2
    assert result.install_order[0] == "json"  # Dependency first

    # ---- Missing package ----
    result2 = resolver.resolve({"nonexistent": ">=1.0.0"})
    assert result2.status == ResolutionStatus.MISSING

    # ---- Available versions ----
    versions = resolver.available_versions("json")
    assert len(versions) == 3

    # ---- Search ----
    results = resolver.search("json")
    assert len(results) >= 1

    # ---- Summary ----
    s = resolver.summary()
    assert s["unique_packages"] >= 2
    assert s["resolves"] >= 2

    # ---- Report ----
    report = format_resolution_report(result)
    assert "DEPENDENCY" in report
    assert "json" in report

    # ---- Conflict detection ----
    resolver2 = DependencyResolver()
    resolver2.register(Package(name="core", version=Version(1, 0, 0)))
    resolver2.register(Package(name="core", version=Version(2, 0, 0)))

    a = Package(name="a", version=Version(1, 0, 0))
    a.add_dependency("core", "^1.0.0")
    resolver2.register(a)

    b = Package(name="b", version=Version(1, 0, 0))
    b.add_dependency("core", "^2.0.0")
    resolver2.register(b)

    result3 = resolver2.resolve({"a": ">=1.0.0", "b": ">=1.0.0"})
    assert result3.status == ResolutionStatus.CONFLICT

    print("All Python dependency resolver tests passed!")


if __name__ == "__main__":
    _run_tests()
