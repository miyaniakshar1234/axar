"""
AXAR Python Code Metrics Engine — Comprehensive code quality analysis
From PRD.md: "Code quality metrics, complexity, maintainability scoring"
the character of your code. the character of you.
"""

import hashlib
import json
import math
import os
import re
import statistics
from collections import Counter, defaultdict
from dataclasses import asdict, dataclass, field
from datetime import datetime
from enum import Enum
from pathlib import Path
from typing import Optional


# ============================================================================
# Metric Types
# ============================================================================

class ComplexityLevel(Enum):
    LOW = "low"
    MODERATE = "moderate"
    HIGH = "high"
    VERY_HIGH = "very_high"
    CRITICAL = "critical"


class CodeSmell(Enum):
    LONG_METHOD = "long_method"
    LONG_FILE = "long_file"
    DEEP_NESTING = "deep_nesting"
    GOD_CLASS = "god_class"
    DEAD_CODE = "dead_code"
    MAGIC_NUMBER = "magic_number"
    DUPLICATE_CODE = "duplicate_code"
    TOO_MANY_PARAMS = "too_many_params"
    COMPLEX_CONDITION = "complex_condition"
    LONG_LINE = "long_line"
    MISSING_DOCSTRING = "missing_docstring"
    EXCESSIVE_COMMENTS = "excessive_comments"
    UNUSED_IMPORT = "unused_import"
    WILDCARD_IMPORT = "wildcard_import"
    GLOBAL_VARIABLE = "global_variable"


# ============================================================================
# Data Structures
# ============================================================================

@dataclass
class FunctionMetrics:
    name: str
    start_line: int
    end_line: int
    line_count: int
    param_count: int
    cyclomatic_complexity: int
    cognitive_complexity: int
    max_nesting: int
    return_count: int
    has_docstring: bool
    is_async: bool
    decorator_count: int
    local_var_count: int
    complexity_level: str = ""

    def __post_init__(self):
        cc = self.cyclomatic_complexity
        if cc <= 5:
            self.complexity_level = ComplexityLevel.LOW.value
        elif cc <= 10:
            self.complexity_level = ComplexityLevel.MODERATE.value
        elif cc <= 20:
            self.complexity_level = ComplexityLevel.HIGH.value
        elif cc <= 50:
            self.complexity_level = ComplexityLevel.VERY_HIGH.value
        else:
            self.complexity_level = ComplexityLevel.CRITICAL.value


@dataclass
class ClassMetrics:
    name: str
    start_line: int
    end_line: int
    line_count: int
    method_count: int
    attribute_count: int
    parent_classes: int
    has_docstring: bool
    average_method_complexity: float
    max_method_complexity: int
    cohesion_score: float  # 0-1


@dataclass
class FileMetrics:
    path: str
    language: str
    total_lines: int
    code_lines: int
    comment_lines: int
    blank_lines: int
    import_count: int
    function_count: int
    class_count: int
    avg_line_length: float
    max_line_length: int
    cyclomatic_complexity: int
    cognitive_complexity: int
    halstead_volume: float
    maintainability_index: float
    functions: list[FunctionMetrics] = field(default_factory=list)
    classes: list[ClassMetrics] = field(default_factory=list)
    smells: list[str] = field(default_factory=list)
    checksum: str = ""


@dataclass
class ProjectMetrics:
    path: str
    name: str
    file_count: int = 0
    total_lines: int = 0
    total_code_lines: int = 0
    total_comment_lines: int = 0
    total_blank_lines: int = 0
    avg_complexity: float = 0
    max_complexity: int = 0
    total_functions: int = 0
    total_classes: int = 0
    language_distribution: dict[str, int] = field(default_factory=dict)
    smell_distribution: dict[str, int] = field(default_factory=dict)
    maintainability_grade: str = ""
    files: list[FileMetrics] = field(default_factory=list)
    analyzed_at: str = field(default_factory=lambda: datetime.now().isoformat())


# ============================================================================
# Code Analyzer
# ============================================================================

class CodeAnalyzer:
    """Analyzes source code files for quality metrics."""

    # Language comment patterns
    COMMENT_PATTERNS = {
        "python": {"single": "#", "multi_start": '"""', "multi_end": '"""'},
        "rust": {"single": "//", "multi_start": "/*", "multi_end": "*/"},
        "go": {"single": "//", "multi_start": "/*", "multi_end": "*/"},
        "javascript": {"single": "//", "multi_start": "/*", "multi_end": "*/"},
        "typescript": {"single": "//", "multi_start": "/*", "multi_end": "*/"},
        "lua": {"single": "--", "multi_start": "--[[", "multi_end": "]]"},
        "zig": {"single": "//", "multi_start": None, "multi_end": None},
        "sql": {"single": "--", "multi_start": "/*", "multi_end": "*/"},
    }

    # Extension to language mapping
    EXT_TO_LANG = {
        ".py": "python", ".rs": "rust", ".go": "go",
        ".js": "javascript", ".ts": "typescript", ".tsx": "typescript",
        ".lua": "lua", ".zig": "zig", ".sql": "sql",
        ".rb": "ruby", ".java": "java", ".c": "c", ".cpp": "cpp",
        ".cs": "csharp", ".swift": "swift", ".kt": "kotlin",
        ".php": "php", ".ex": "elixir", ".hs": "haskell",
    }

    # Control flow keywords per language (for complexity)
    CONTROL_FLOW = {
        "python": ["if", "elif", "else", "for", "while", "except", "with",
                     "and", "or", "match", "case"],
        "rust": ["if", "else", "for", "while", "loop", "match", "&&", "||"],
        "go": ["if", "else", "for", "switch", "case", "select", "&&", "||"],
        "javascript": ["if", "else", "for", "while", "switch", "case",
                         "catch", "&&", "||", "??"],
        "lua": ["if", "elseif", "else", "for", "while", "repeat", "and", "or"],
        "zig": ["if", "else", "for", "while", "switch", "catch"],
        "sql": ["CASE", "WHEN", "IF", "ELSE", "AND", "OR"],
    }

    def __init__(self, config: Optional[dict] = None):
        self.config = config or {}
        self.thresholds = self.config.get("thresholds", {
            "max_line_length": 120,
            "max_function_lines": 50,
            "max_file_lines": 500,
            "max_complexity": 10,
            "max_params": 5,
            "max_nesting": 4,
            "min_comment_ratio": 0.05,
        })

    def detect_language(self, path: Path) -> str:
        ext = path.suffix.lower()
        return self.EXT_TO_LANG.get(ext, "unknown")

    def analyze_file(self, path: Path) -> FileMetrics:
        """Analyze a single source code file."""
        try:
            content = path.read_text(encoding="utf-8", errors="replace")
        except Exception:
            return self._empty_file_metrics(str(path))

        lines = content.split("\n")
        language = self.detect_language(path)

        # Basic line counts
        total = len(lines)
        code_lines = 0
        comment_lines = 0
        blank_lines = 0
        line_lengths = []

        comment_patterns = self.COMMENT_PATTERNS.get(language, {})
        single_comment = comment_patterns.get("single", "")
        in_multiline = False

        for line in lines:
            stripped = line.strip()
            if not stripped:
                blank_lines += 1
                continue

            if in_multiline:
                comment_lines += 1
                multi_end = comment_patterns.get("multi_end", "")
                if multi_end and multi_end in stripped:
                    in_multiline = False
                continue

            multi_start = comment_patterns.get("multi_start", "")
            if multi_start and stripped.startswith(multi_start):
                comment_lines += 1
                multi_end = comment_patterns.get("multi_end", "")
                if multi_end and multi_end not in stripped[len(multi_start):]:
                    in_multiline = True
                continue

            if single_comment and stripped.startswith(single_comment):
                comment_lines += 1
            else:
                code_lines += 1

            line_lengths.append(len(line))

        avg_line_length = statistics.mean(line_lengths) if line_lengths else 0
        max_line_length = max(line_lengths) if line_lengths else 0

        # Count imports
        import_count = self._count_imports(lines, language)

        # Extract functions
        functions = self._extract_functions(lines, language)
        function_count = len(functions)

        # Extract classes
        classes = self._extract_classes(lines, language)
        class_count = len(classes)

        # Compute complexity
        cyclomatic = self._cyclomatic_complexity(content, language)
        cognitive = self._cognitive_complexity(content, language)

        # Halstead volume approximation
        halstead_volume = self._halstead_volume(content, language)

        # Maintainability index
        mi = self._maintainability_index(halstead_volume, cyclomatic, total)

        # Detect smells
        smells = self._detect_smells(
            lines, functions, classes, language,
            total, code_lines, comment_lines, max_line_length,
        )

        # Compute checksum
        checksum = hashlib.sha256(content.encode()).hexdigest()[:16]

        return FileMetrics(
            path=str(path),
            language=language,
            total_lines=total,
            code_lines=code_lines,
            comment_lines=comment_lines,
            blank_lines=blank_lines,
            import_count=import_count,
            function_count=function_count,
            class_count=class_count,
            avg_line_length=round(avg_line_length, 1),
            max_line_length=max_line_length,
            cyclomatic_complexity=cyclomatic,
            cognitive_complexity=cognitive,
            halstead_volume=round(halstead_volume, 1),
            maintainability_index=round(mi, 1),
            functions=functions,
            classes=classes,
            smells=smells,
            checksum=checksum,
        )

    def analyze_project(self, root: Path) -> ProjectMetrics:
        """Analyze an entire project directory."""
        name = root.name
        metrics = ProjectMetrics(path=str(root), name=name)
        lang_lines: dict[str, int] = defaultdict(int)
        smell_counts: dict[str, int] = defaultdict(int)
        complexities: list[int] = []

        for path in root.rglob("*"):
            if not path.is_file():
                continue
            lang = self.detect_language(path)
            if lang == "unknown":
                continue
            # Skip common non-source dirs
            parts = set(path.parts)
            skip_dirs = {"node_modules", ".git", "__pycache__", ".venv",
                          "target", "build", "dist", "vendor", "zig-cache"}
            if parts & skip_dirs:
                continue

            file_metrics = self.analyze_file(path)
            metrics.files.append(file_metrics)
            metrics.file_count += 1
            metrics.total_lines += file_metrics.total_lines
            metrics.total_code_lines += file_metrics.code_lines
            metrics.total_comment_lines += file_metrics.comment_lines
            metrics.total_blank_lines += file_metrics.blank_lines
            metrics.total_functions += file_metrics.function_count
            metrics.total_classes += file_metrics.class_count

            lang_lines[file_metrics.language] += file_metrics.code_lines
            for smell in file_metrics.smells:
                smell_counts[smell] += 1
            complexities.append(file_metrics.cyclomatic_complexity)

        if complexities:
            metrics.avg_complexity = round(statistics.mean(complexities), 1)
            metrics.max_complexity = max(complexities)

        metrics.language_distribution = dict(lang_lines)
        metrics.smell_distribution = dict(smell_counts)

        # Maintainability grade
        avg_mi = 0
        if metrics.files:
            avg_mi = statistics.mean(f.maintainability_index for f in metrics.files)
        if avg_mi >= 80:
            metrics.maintainability_grade = "A"
        elif avg_mi >= 60:
            metrics.maintainability_grade = "B"
        elif avg_mi >= 40:
            metrics.maintainability_grade = "C"
        elif avg_mi >= 20:
            metrics.maintainability_grade = "D"
        else:
            metrics.maintainability_grade = "F"

        return metrics

    # ========================================================================
    # Private Helpers
    # ========================================================================

    def _empty_file_metrics(self, path: str) -> FileMetrics:
        return FileMetrics(
            path=path, language="unknown", total_lines=0,
            code_lines=0, comment_lines=0, blank_lines=0,
            import_count=0, function_count=0, class_count=0,
            avg_line_length=0, max_line_length=0,
            cyclomatic_complexity=0, cognitive_complexity=0,
            halstead_volume=0, maintainability_index=0,
        )

    def _count_imports(self, lines: list[str], lang: str) -> int:
        count = 0
        for line in lines:
            s = line.strip()
            if lang == "python" and (s.startswith("import ") or s.startswith("from ")):
                count += 1
            elif lang in ("rust",) and s.startswith("use "):
                count += 1
            elif lang == "go" and s.startswith("import"):
                count += 1
            elif lang in ("javascript", "typescript") and ("import " in s or "require(" in s):
                count += 1
        return count

    def _extract_functions(self, lines: list[str], lang: str) -> list[FunctionMetrics]:
        functions = []
        func_pattern = self._get_func_pattern(lang)
        if not func_pattern:
            return functions

        i = 0
        while i < len(lines):
            match = re.match(func_pattern, lines[i])
            if match:
                name = match.group(1)
                start = i + 1
                params = self._count_params(lines[i], lang)
                nesting = 0
                max_nesting = 0
                returns = 0
                has_doc = False
                decorators = 0
                local_vars = 0
                is_async = "async" in lines[i]

                # Look back for decorators
                j = i - 1
                while j >= 0 and lines[j].strip().startswith("@"):
                    decorators += 1
                    j -= 1

                # Find end (simplified: count indentation for Python, braces for others)
                end = i + 1
                if lang == "python":
                    base_indent = len(lines[i]) - len(lines[i].lstrip())
                    while end < len(lines):
                        if lines[end].strip() and (len(lines[end]) - len(lines[end].lstrip())) <= base_indent:
                            break
                        current_indent = len(lines[end]) - len(lines[end].lstrip())
                        depth = (current_indent - base_indent) // 4
                        if depth > max_nesting:
                            max_nesting = depth
                        if "return " in lines[end]:
                            returns += 1
                        end += 1

                    # Check docstring
                    if i + 1 < len(lines) and ('"""' in lines[i + 1] or "'''" in lines[i + 1]):
                        has_doc = True
                else:
                    brace_depth = 0
                    started = False
                    while end < len(lines):
                        for ch in lines[end]:
                            if ch == '{':
                                brace_depth += 1
                                started = True
                            elif ch == '}':
                                brace_depth -= 1
                        if brace_depth > max_nesting:
                            max_nesting = brace_depth
                        if "return " in lines[end] or "return;" in lines[end]:
                            returns += 1
                        if started and brace_depth <= 0:
                            break
                        end += 1

                line_count = end - i
                cc = self._function_complexity(lines[i:end], lang)

                functions.append(FunctionMetrics(
                    name=name,
                    start_line=start,
                    end_line=end,
                    line_count=line_count,
                    param_count=params,
                    cyclomatic_complexity=cc,
                    cognitive_complexity=cc,  # simplified
                    max_nesting=max_nesting,
                    return_count=returns,
                    has_docstring=has_doc,
                    is_async=is_async,
                    decorator_count=decorators,
                    local_var_count=local_vars,
                ))

            i += 1

        return functions

    def _extract_classes(self, lines: list[str], lang: str) -> list[ClassMetrics]:
        classes = []
        if lang == "python":
            pattern = re.compile(r"^class\s+(\w+)")
        elif lang == "rust":
            pattern = re.compile(r"^(?:pub\s+)?struct\s+(\w+)")
        elif lang in ("javascript", "typescript"):
            pattern = re.compile(r"^(?:export\s+)?class\s+(\w+)")
        else:
            return classes

        for i, line in enumerate(lines):
            match = pattern.match(line.strip())
            if match:
                name = match.group(1)
                parents = line.count("(") - line.count(")")
                classes.append(ClassMetrics(
                    name=name, start_line=i + 1, end_line=i + 1,
                    line_count=0, method_count=0, attribute_count=0,
                    parent_classes=max(0, parents),
                    has_docstring=False,
                    average_method_complexity=0,
                    max_method_complexity=0,
                    cohesion_score=0.5,
                ))

        return classes

    def _get_func_pattern(self, lang: str) -> Optional[str]:
        patterns = {
            "python": r"^\s*(?:async\s+)?def\s+(\w+)",
            "rust": r"^\s*(?:pub\s+)?(?:async\s+)?fn\s+(\w+)",
            "go": r"^\s*func\s+(?:\([^)]+\)\s+)?(\w+)",
            "javascript": r"^\s*(?:async\s+)?function\s+(\w+)",
            "typescript": r"^\s*(?:async\s+)?function\s+(\w+)",
            "lua": r"^\s*(?:local\s+)?function\s+(\w+)",
        }
        return patterns.get(lang)

    def _count_params(self, line: str, lang: str) -> int:
        match = re.search(r"\(([^)]*)\)", line)
        if not match:
            return 0
        params = match.group(1).strip()
        if not params:
            return 0
        if lang == "python" and params == "self":
            return 0
        return len([p for p in params.split(",") if p.strip()])

    def _cyclomatic_complexity(self, content: str, lang: str) -> int:
        keywords = self.CONTROL_FLOW.get(lang, [])
        cc = 1
        for kw in keywords:
            cc += len(re.findall(r"\b" + re.escape(kw) + r"\b", content))
        return cc

    def _cognitive_complexity(self, content: str, lang: str) -> int:
        nesting = 0
        total = 0
        for line in content.split("\n"):
            stripped = line.strip()
            if any(stripped.startswith(kw) for kw in ["if ", "for ", "while ", "match "]):
                total += 1 + nesting
                nesting += 1
            elif stripped in ("}", "end", "fi"):
                nesting = max(0, nesting - 1)
        return total

    def _function_complexity(self, lines: list[str], lang: str) -> int:
        text = "\n".join(lines)
        return self._cyclomatic_complexity(text, lang)

    def _halstead_volume(self, content: str, lang: str) -> float:
        tokens = re.findall(r"\b\w+\b", content)
        if not tokens:
            return 0.0
        n1 = len(set(tokens))  # unique operators (approximation)
        n2 = len(tokens)  # total operands
        if n1 == 0:
            return 0.0
        return n2 * math.log2(max(n1, 1))

    def _maintainability_index(self, halstead_vol: float, cc: int, loc: int) -> float:
        if loc == 0:
            return 100.0
        hv = max(halstead_vol, 1)
        mi = 171 - 5.2 * math.log(hv) - 0.23 * cc - 16.2 * math.log(max(loc, 1))
        return max(0, min(100, mi))

    def _detect_smells(self, lines: list[str], functions: list[FunctionMetrics],
                        classes: list[ClassMetrics], lang: str,
                        total_lines: int, code_lines: int,
                        comment_lines: int, max_line_len: int) -> list[str]:
        smells = []

        # File-level smells
        if total_lines > self.thresholds["max_file_lines"]:
            smells.append(CodeSmell.LONG_FILE.value)
        if max_line_len > self.thresholds["max_line_length"]:
            smells.append(CodeSmell.LONG_LINE.value)
        if code_lines > 0 and comment_lines / code_lines < self.thresholds["min_comment_ratio"]:
            smells.append(CodeSmell.MISSING_DOCSTRING.value)
        if code_lines > 0 and comment_lines / code_lines > 0.5:
            smells.append(CodeSmell.EXCESSIVE_COMMENTS.value)

        # Check for wildcard imports
        for line in lines:
            s = line.strip()
            if "import *" in s or "from * import" in s:
                smells.append(CodeSmell.WILDCARD_IMPORT.value)
                break

        # Check for magic numbers
        magic_count = 0
        for line in lines:
            nums = re.findall(r"\b(\d{2,})\b", line)
            for n in nums:
                if n not in ("100", "1000", "1024", "255", "256", "360"):
                    magic_count += 1
        if magic_count > 5:
            smells.append(CodeSmell.MAGIC_NUMBER.value)

        # Function-level smells
        for fn in functions:
            if fn.line_count > self.thresholds["max_function_lines"]:
                smells.append(CodeSmell.LONG_METHOD.value)
            if fn.param_count > self.thresholds["max_params"]:
                smells.append(CodeSmell.TOO_MANY_PARAMS.value)
            if fn.max_nesting > self.thresholds["max_nesting"]:
                smells.append(CodeSmell.DEEP_NESTING.value)
            if fn.cyclomatic_complexity > self.thresholds["max_complexity"]:
                smells.append(CodeSmell.COMPLEX_CONDITION.value)

        return list(set(smells))  # Deduplicate


# ============================================================================
# Report Generator
# ============================================================================

class MetricsReporter:
    """Generates reports from metrics data."""

    def to_markdown(self, metrics: ProjectMetrics) -> str:
        lines = []
        lines.append(f"# Code Metrics Report: {metrics.name}")
        lines.append(f"**Analyzed at:** {metrics.analyzed_at}")
        lines.append(f"**Maintainability Grade:** {metrics.maintainability_grade}")
        lines.append("")
        lines.append("## Summary")
        lines.append(f"| Metric | Value |")
        lines.append(f"| --- | --- |")
        lines.append(f"| Files | {metrics.file_count} |")
        lines.append(f"| Total Lines | {metrics.total_lines:,} |")
        lines.append(f"| Code Lines | {metrics.total_code_lines:,} |")
        lines.append(f"| Comment Lines | {metrics.total_comment_lines:,} |")
        lines.append(f"| Functions | {metrics.total_functions} |")
        lines.append(f"| Classes | {metrics.total_classes} |")
        lines.append(f"| Avg Complexity | {metrics.avg_complexity} |")
        lines.append(f"| Max Complexity | {metrics.max_complexity} |")
        lines.append("")

        if metrics.language_distribution:
            lines.append("## Language Distribution")
            total = sum(metrics.language_distribution.values())
            for lang, count in sorted(metrics.language_distribution.items(),
                                        key=lambda x: -x[1]):
                pct = count / total * 100 if total else 0
                bar = "█" * int(pct / 2)
                lines.append(f"  {lang:15s} {count:>6,} lines ({pct:5.1f}%) {bar}")
            lines.append("")

        if metrics.smell_distribution:
            lines.append("## Code Smells")
            for smell, count in sorted(metrics.smell_distribution.items(),
                                         key=lambda x: -x[1]):
                lines.append(f"  - **{smell}**: {count} occurrence(s)")
            lines.append("")

        return "\n".join(lines)

    def to_json(self, metrics: ProjectMetrics) -> str:
        data = {
            "name": metrics.name,
            "path": metrics.path,
            "analyzed_at": metrics.analyzed_at,
            "summary": {
                "files": metrics.file_count,
                "total_lines": metrics.total_lines,
                "code_lines": metrics.total_code_lines,
                "functions": metrics.total_functions,
                "classes": metrics.total_classes,
                "avg_complexity": metrics.avg_complexity,
                "grade": metrics.maintainability_grade,
            },
            "languages": metrics.language_distribution,
            "smells": metrics.smell_distribution,
        }
        return json.dumps(data, indent=2)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    analyzer = CodeAnalyzer()

    # Test language detection
    assert analyzer.detect_language(Path("main.py")) == "python"
    assert analyzer.detect_language(Path("main.rs")) == "rust"
    assert analyzer.detect_language(Path("main.go")) == "go"
    assert analyzer.detect_language(Path("app.js")) == "javascript"
    assert analyzer.detect_language(Path("index.ts")) == "typescript"
    assert analyzer.detect_language(Path("pool.zig")) == "zig"
    assert analyzer.detect_language(Path("schema.sql")) == "sql"
    assert analyzer.detect_language(Path("plugin.lua")) == "lua"
    assert analyzer.detect_language(Path("data.csv")) == "unknown"

    # Test complexity
    simple_code = "x = 1\ny = 2"
    cc = analyzer._cyclomatic_complexity(simple_code, "python")
    assert cc >= 1

    complex_code = """
if a:
    for x in items:
        if b:
            while c:
                pass
"""
    cc2 = analyzer._cyclomatic_complexity(complex_code, "python")
    assert cc2 > cc

    # Test maintainability index
    mi_good = analyzer._maintainability_index(100, 5, 50)
    mi_bad = analyzer._maintainability_index(10000, 50, 5000)
    assert mi_good > mi_bad

    # Test halstead volume
    vol = analyzer._halstead_volume("def foo(): return 1 + 2", "python")
    assert vol > 0

    # Test import counting
    py_lines = ["import os", "from pathlib import Path", "x = 1"]
    assert analyzer._count_imports(py_lines, "python") == 2

    rs_lines = ["use std::io;", "use crate::config;", "fn main() {}"]
    assert analyzer._count_imports(rs_lines, "rust") == 2

    # Test smell detection
    long_lines = ["x" * 200] + ["y = 1"] * 10
    smells = analyzer._detect_smells(long_lines, [], [], "python", 11, 11, 0, 200)
    assert CodeSmell.LONG_LINE.value in smells

    # Test FunctionMetrics complexity level
    fn = FunctionMetrics(
        name="test", start_line=1, end_line=10, line_count=10,
        param_count=2, cyclomatic_complexity=3, cognitive_complexity=3,
        max_nesting=1, return_count=1, has_docstring=True,
        is_async=False, decorator_count=0, local_var_count=2,
    )
    assert fn.complexity_level == ComplexityLevel.LOW.value

    fn_complex = FunctionMetrics(
        name="complex", start_line=1, end_line=100, line_count=100,
        param_count=8, cyclomatic_complexity=25, cognitive_complexity=30,
        max_nesting=5, return_count=8, has_docstring=False,
        is_async=True, decorator_count=2, local_var_count=15,
    )
    assert fn_complex.complexity_level == ComplexityLevel.VERY_HIGH.value

    # Test reporter
    reporter = MetricsReporter()
    pm = ProjectMetrics(
        path="/test", name="test-project",
        file_count=5, total_lines=1000, total_code_lines=700,
        total_comment_lines=100, total_blank_lines=200,
        avg_complexity=8.5, max_complexity=25,
        total_functions=30, total_classes=5,
        language_distribution={"python": 500, "rust": 200},
        smell_distribution={"long_method": 3, "magic_number": 2},
        maintainability_grade="B",
    )
    md = reporter.to_markdown(pm)
    assert "test-project" in md
    assert "python" in md
    assert "Maintainability Grade" in md

    json_out = reporter.to_json(pm)
    parsed = json.loads(json_out)
    assert parsed["summary"]["files"] == 5

    print("All Python code metrics engine tests passed!")


if __name__ == "__main__":
    _run_tests()
