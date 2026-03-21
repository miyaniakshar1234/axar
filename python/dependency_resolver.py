"""
AXAR Python Dependency Resolver — Package dependency graph with conflict detection
From PRD.md: "Dependency analysis for project module management"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional


# ============================================================================
# Version
# ============================================================================

@dataclass(frozen=True)
class Version:
    major: int
    minor: int
    patch: int
    prerelease: str = ""

    @classmethod
    def parse(cls, s: str) -> 'Version':
        parts = s.replace("-", ".").split(".")
        major = int(parts[0]) if len(parts) > 0 else 0
        minor = int(parts[1]) if len(parts) > 1 else 0
        patch = int(parts[2]) if len(parts) > 2 else 0
        pre = parts[3] if len(parts) > 3 else ""
        return cls(major=major, minor=minor, patch=patch, prerelease=pre)

    def __str__(self):
        s = f"{self.major}.{self.minor}.{self.patch}"
        if self.prerelease:
            s += f"-{self.prerelease}"
        return s

    def __lt__(self, other):
        return (self.major, self.minor, self.patch) < (other.major, other.minor, other.patch)

    def __le__(self, other):
        return (self.major, self.minor, self.patch) <= (other.major, other.minor, other.patch)

    def satisfies(self, constraint: str) -> bool:
        if constraint.startswith(">="):
            return self >= Version.parse(constraint[2:])
        if constraint.startswith("<="):
            return self <= Version.parse(constraint[2:])
        if constraint.startswith(">"):
            return self > Version.parse(constraint[1:])
        if constraint.startswith("<"):
            return self < Version.parse(constraint[1:])
        if constraint.startswith("^"):
            target = Version.parse(constraint[1:])
            return self.major == target.major and self >= target
        if constraint.startswith("~"):
            target = Version.parse(constraint[1:])
            return self.major == target.major and self.minor == target.minor and self >= target
        return str(self) == constraint


# ============================================================================
# Dependency
# ============================================================================

class DepType(Enum):
    REQUIRED = "required"
    OPTIONAL = "optional"
    DEV = "dev"
    PEER = "peer"
    BUILD = "build"


@dataclass
class Dependency:
    name: str
    version_constraint: str
    dep_type: DepType = DepType.REQUIRED
    optional: bool = False


# ============================================================================
# Package
# ============================================================================

@dataclass
class Package:
    name: str
    version: Version
    dependencies: list = field(default_factory=list)
    description: str = ""
    license: str = ""
    repository: str = ""
    resolved: bool = False

    def add_dep(self, name: str, constraint: str, dep_type: DepType = DepType.REQUIRED):
        self.dependencies.append(Dependency(name=name, version_constraint=constraint, dep_type=dep_type))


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

@dataclass
class ResolutionResult:
    resolved: dict = field(default_factory=dict)
    conflicts: list = field(default_factory=list)
    install_order: list = field(default_factory=list)
    warnings: list = field(default_factory=list)

    @property
    def success(self) -> bool:
        return len(self.conflicts) == 0

    @property
    def package_count(self) -> int:
        return len(self.resolved)


# ============================================================================
# Dependency Resolver
# ============================================================================

class DependencyResolver:
    def __init__(self):
        self.registry: dict = {}
        self.resolve_count = 0
        self.conflict_count = 0
        self.cache: dict = {}

    def register(self, package: Package):
        if package.name not in self.registry:
            self.registry[package.name] = []
        self.registry[package.name].append(package)
        # Sort versions descending
        self.registry[package.name].sort(key=lambda p: (p.version.major, p.version.minor, p.version.patch), reverse=True)

    def find_best_version(self, name: str, constraint: str) -> Optional[Package]:
        packages = self.registry.get(name, [])
        for pkg in packages:
            if pkg.version.satisfies(constraint):
                return pkg
        return None

    def resolve(self, root: Package) -> ResolutionResult:
        self.resolve_count += 1
        result = ResolutionResult()
        visited = set()
        self._resolve_recursive(root, result, visited, [])
        result.install_order = self._topological_sort(result.resolved)
        return result

    def _resolve_recursive(self, package: Package, result: ResolutionResult, visited: set, path: list):
        if package.name in visited:
            # Check for circular dependency
            if package.name in path:
                result.warnings.append(f"Circular dependency detected: {' -> '.join(path)} -> {package.name}")
            return
        visited.add(package.name)
        path = path + [package.name]

        for dep in package.dependencies:
            if dep.dep_type == DepType.DEV or dep.dep_type == DepType.BUILD:
                continue

            best = self.find_best_version(dep.name, dep.version_constraint)
            if best is None:
                if dep.optional:
                    result.warnings.append(f"Optional dependency {dep.name} ({dep.version_constraint}) not found")
                    continue
                result.conflicts.append(Conflict(
                    package_name=dep.name,
                    required_by=[package.name],
                    constraints=[dep.version_constraint],
                    message=f"No version of {dep.name} satisfies {dep.version_constraint}"
                ))
                self.conflict_count += 1
                continue

            # Check version conflict
            if dep.name in result.resolved:
                existing = result.resolved[dep.name]
                if str(existing.version) != str(best.version):
                    result.conflicts.append(Conflict(
                        package_name=dep.name,
                        required_by=[package.name],
                        constraints=[dep.version_constraint],
                        message=f"Version conflict: {dep.name} {existing.version} vs {best.version}"
                    ))
                    self.conflict_count += 1
                continue

            result.resolved[dep.name] = best
            self._resolve_recursive(best, result, visited, path)

    def _topological_sort(self, resolved: dict) -> list:
        order = []
        visited = set()

        def visit(name):
            if name in visited:
                return
            visited.add(name)
            pkg = resolved.get(name)
            if pkg:
                for dep in pkg.dependencies:
                    if dep.name in resolved:
                        visit(dep.name)
            order.append(name)

        for name in resolved:
            visit(name)
        return order

    def stats(self) -> dict:
        total_packages = sum(len(versions) for versions in self.registry.values())
        return {
            "registered_names": len(self.registry),
            "total_versions": total_packages,
            "resolves": self.resolve_count,
            "conflicts": self.conflict_count,
        }


# ============================================================================
# Report
# ============================================================================

def format_resolver_report(resolver: DependencyResolver, result: ResolutionResult) -> str:
    s = resolver.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR DEPENDENCY RESOLVER REPORT")
    lines.append("=" * 50)
    lines.append(f"  Registry:    {s['registered_names']} packages, {s['total_versions']} versions")
    lines.append(f"  Resolves:    {s['resolves']}")
    lines.append(f"  Conflicts:   {s['conflicts']}")
    lines.append(f"  Result:      {'✅ Success' if result.success else '❌ Failed'}")
    lines.append(f"  Resolved:    {result.package_count} packages")
    if result.install_order:
        lines.append(f"\n  Install Order:")
        for i, name in enumerate(result.install_order):
            pkg = result.resolved.get(name)
            ver = str(pkg.version) if pkg else "?"
            lines.append(f"    {i+1}. {name} @ {ver}")
    if result.conflicts:
        lines.append(f"\n  Conflicts:")
        for c in result.conflicts:
            lines.append(f"    ❌ {c.message}")
    if result.warnings:
        lines.append(f"\n  Warnings:")
        for w in result.warnings:
            lines.append(f"    ⚠️ {w}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Version parsing
    v = Version.parse("1.2.3")
    assert v.major == 1 and v.minor == 2 and v.patch == 3
    assert str(v) == "1.2.3"

    # Version comparison
    assert Version.parse("1.0.0") < Version.parse("2.0.0")
    assert Version.parse("1.1.0") < Version.parse("1.2.0")
    assert Version.parse("1.1.1") < Version.parse("1.1.2")

    # Version constraints
    assert Version.parse("1.5.0").satisfies(">=1.0.0")
    assert Version.parse("1.5.0").satisfies("<=2.0.0")
    assert Version.parse("1.5.0").satisfies("^1.0.0")
    assert not Version.parse("2.0.0").satisfies("^1.0.0")
    assert Version.parse("1.2.5").satisfies("~1.2.0")
    assert not Version.parse("1.3.0").satisfies("~1.2.0")

    # Resolver
    resolver = DependencyResolver()

    # Register packages
    express = Package("express", Version.parse("4.18.0"))
    express.add_dep("body-parser", ">=1.0.0")
    express.add_dep("cookie-parser", ">=1.0.0")

    body_parser = Package("body-parser", Version.parse("1.20.0"))
    cookie_parser = Package("cookie-parser", Version.parse("1.4.6"))

    resolver.register(express)
    resolver.register(body_parser)
    resolver.register(cookie_parser)

    # Root project
    root = Package("my-app", Version.parse("1.0.0"))
    root.add_dep("express", "^4.0.0")

    result = resolver.resolve(root)
    assert result.success
    assert result.package_count == 3  # express + body-parser + cookie-parser
    assert len(result.install_order) == 3

    # Conflict detection
    resolver2 = DependencyResolver()
    a = Package("a", Version.parse("1.0.0"))
    a.add_dep("c", ">=2.0.0")
    b = Package("b", Version.parse("1.0.0"))  # no conflict yet
    resolver2.register(a)
    resolver2.register(b)

    root2 = Package("app", Version.parse("1.0.0"))
    root2.add_dep("a", ">=1.0.0")
    root2.add_dep("c", ">=2.0.0")

    result2 = resolver2.resolve(root2)
    # "c" not in registry, so conflict
    assert not result2.success

    # Optional deps
    resolver3 = DependencyResolver()
    opt_pkg = Package("opt", Version.parse("1.0.0"))
    opt_pkg.dependencies.append(Dependency("missing-opt", ">=1.0.0", DepType.REQUIRED, optional=True))
    resolver3.register(opt_pkg)
    root3 = Package("app3", Version.parse("1.0.0"))
    root3.add_dep("opt", ">=1.0.0")
    result3 = resolver3.resolve(root3)
    assert result3.success  # optional dep missing is OK
    assert len(result3.warnings) > 0

    # Dev deps skipped
    dev_pkg = Package("dev", Version.parse("1.0.0"))
    dev_pkg.add_dep("test-lib", ">=1.0.0", DepType.DEV)
    resolver3.register(dev_pkg)
    root4 = Package("app4", Version.parse("1.0.0"))
    root4.add_dep("dev", ">=1.0.0")
    result4 = resolver3.resolve(root4)
    assert result4.success

    # Stats
    s = resolver.stats()
    assert s["registered_names"] > 0

    # Report
    report = format_resolver_report(resolver, result)
    assert "DEPENDENCY RESOLVER" in report

    print("All Python dependency resolver tests passed!")


if __name__ == "__main__":
    _run_tests()
