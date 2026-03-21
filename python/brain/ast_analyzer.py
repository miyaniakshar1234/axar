"""
AXAR Python AST Analyzer — Source code structure analysis and metrics
From PRD.md: "Code intelligence for scanner and quality tooling"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional


# ============================================================================
# AST Node Types
# ============================================================================

class NodeType(Enum):
    MODULE = "module"
    CLASS = "class"
    FUNCTION = "function"
    METHOD = "method"
    PROPERTY = "property"
    IMPORT = "import"
    VARIABLE = "variable"
    CONSTANT = "constant"
    DECORATOR = "decorator"
    COMMENT = "comment"
    DOCSTRING = "docstring"
    LOOP = "loop"
    CONDITIONAL = "conditional"
    EXCEPTION = "exception"
    ASSIGNMENT = "assignment"
    RETURN = "return"
    YIELD = "yield"
    LAMBDA = "lambda"


# ============================================================================
# Complexity Level
# ============================================================================

class ComplexityLevel(Enum):
    LOW = "low"
    MODERATE = "moderate"
    HIGH = "high"
    VERY_HIGH = "very_high"
    CRITICAL = "critical"

    @classmethod
    def from_score(cls, score: int) -> 'ComplexityLevel':
        if score <= 5: return cls.LOW
        if score <= 10: return cls.MODERATE
        if score <= 20: return cls.HIGH
        if score <= 40: return cls.VERY_HIGH
        return cls.CRITICAL


# ============================================================================
# AST Node
# ============================================================================

@dataclass
class ASTNode:
    name: str
    node_type: NodeType
    line_start: int
    line_end: int
    depth: int = 0
    parent: Optional[str] = None
    children: list = field(default_factory=list)
    decorators: list = field(default_factory=list)
    params: list = field(default_factory=list)
    return_type: str = ""
    docstring: str = ""
    is_async: bool = False
    is_static: bool = False
    is_private: bool = False
    complexity: int = 1

    def line_count(self) -> int:
        return self.line_end - self.line_start + 1

    def add_child(self, child: 'ASTNode'):
        child.parent = self.name
        child.depth = self.depth + 1
        self.children.append(child)

    def find_child(self, name: str) -> Optional['ASTNode']:
        for child in self.children:
            if child.name == name:
                return child
        return None

    def all_descendants(self) -> list:
        result = []
        for child in self.children:
            result.append(child)
            result.extend(child.all_descendants())
        return result

    def methods(self) -> list:
        return [c for c in self.children if c.node_type in (NodeType.METHOD, NodeType.FUNCTION)]

    def properties(self) -> list:
        return [c for c in self.children if c.node_type == NodeType.PROPERTY]


# ============================================================================
# Source File
# ============================================================================

@dataclass
class SourceFile:
    path: str
    language: str
    lines: list = field(default_factory=list)
    nodes: list = field(default_factory=list)
    imports: list = field(default_factory=list)
    errors: list = field(default_factory=list)

    def total_lines(self) -> int:
        return len(self.lines)

    def blank_lines(self) -> int:
        return sum(1 for line in self.lines if not line.strip())

    def comment_lines(self) -> int:
        return sum(1 for line in self.lines if line.strip().startswith('#'))

    def code_lines(self) -> int:
        return self.total_lines() - self.blank_lines() - self.comment_lines()

    def add_node(self, node: ASTNode):
        self.nodes.append(node)

    def classes(self) -> list:
        return [n for n in self.nodes if n.node_type == NodeType.CLASS]

    def functions(self) -> list:
        return [n for n in self.nodes if n.node_type == NodeType.FUNCTION]

    def all_methods(self) -> list:
        methods = []
        for cls in self.classes():
            methods.extend(cls.methods())
        return methods


# ============================================================================
# Code Metrics
# ============================================================================

@dataclass
class CodeMetrics:
    total_lines: int = 0
    code_lines: int = 0
    blank_lines: int = 0
    comment_lines: int = 0
    classes: int = 0
    functions: int = 0
    methods: int = 0
    imports: int = 0
    avg_function_length: float = 0.0
    max_function_length: int = 0
    avg_complexity: float = 0.0
    max_complexity: int = 0
    complexity_level: ComplexityLevel = ComplexityLevel.LOW
    maintainability_index: float = 100.0
    comment_ratio: float = 0.0
    duplicate_ratio: float = 0.0

    def health_score(self) -> int:
        score = 100
        if self.avg_complexity > 10: score -= 20
        if self.max_complexity > 25: score -= 15
        if self.comment_ratio < 0.1: score -= 10
        if self.avg_function_length > 50: score -= 15
        if self.max_function_length > 100: score -= 10
        if self.duplicate_ratio > 0.15: score -= 15
        return max(0, min(100, score))

    def grade(self) -> str:
        s = self.health_score()
        if s >= 90: return "A"
        if s >= 80: return "B"
        if s >= 70: return "C"
        if s >= 60: return "D"
        return "F"


# ============================================================================
# Analyzer
# ============================================================================

class ASTAnalyzer:
    def __init__(self):
        self.files: list = []
        self.analysis_count: int = 0

    def analyze_source(self, path: str, source: str, language: str = "python") -> SourceFile:
        self.analysis_count += 1
        lines = source.split('\n')
        sf = SourceFile(path=path, language=language, lines=lines)

        current_class = None
        indent_stack = []

        for i, line in enumerate(lines):
            stripped = line.strip()

            # Imports
            if stripped.startswith('import ') or stripped.startswith('from '):
                sf.imports.append(stripped)
                sf.add_node(ASTNode(
                    name=stripped, node_type=NodeType.IMPORT,
                    line_start=i+1, line_end=i+1
                ))
                continue

            # Class definition
            if stripped.startswith('class '):
                name = stripped[6:].split('(')[0].split(':')[0].strip()
                cls_node = ASTNode(
                    name=name, node_type=NodeType.CLASS,
                    line_start=i+1, line_end=i+1,
                    is_private=name.startswith('_')
                )
                current_class = cls_node
                sf.add_node(cls_node)
                continue

            # Function/method definition
            if stripped.startswith('def ') or stripped.startswith('async def '):
                is_async = stripped.startswith('async ')
                func_text = stripped[10:] if is_async else stripped[4:]
                name = func_text.split('(')[0].strip()

                # Extract params
                params = []
                if '(' in stripped and ')' in stripped:
                    param_str = stripped[stripped.index('(')+1:stripped.rindex(')')]
                    params = [p.strip() for p in param_str.split(',') if p.strip()]

                # Return type
                return_type = ""
                if '->' in stripped:
                    return_type = stripped.split('->')[1].split(':')[0].strip()

                indent = len(line) - len(line.lstrip())
                node_type = NodeType.METHOD if indent > 0 and current_class else NodeType.FUNCTION

                func_node = ASTNode(
                    name=name, node_type=node_type,
                    line_start=i+1, line_end=i+1,
                    params=params, return_type=return_type,
                    is_async=is_async,
                    is_private=name.startswith('_'),
                    is_static='@staticmethod' in '\n'.join(lines[max(0,i-2):i])
                )

                if current_class and indent > 0:
                    current_class.add_child(func_node)
                else:
                    sf.add_node(func_node)
                continue

            # Decorators
            if stripped.startswith('@'):
                dec_name = stripped[1:].split('(')[0]
                sf.add_node(ASTNode(
                    name=dec_name, node_type=NodeType.DECORATOR,
                    line_start=i+1, line_end=i+1
                ))

        # Update line_end for all nodes
        for j, node in enumerate(sf.nodes):
            if j + 1 < len(sf.nodes):
                node.line_end = sf.nodes[j+1].line_start - 1
            else:
                node.line_end = len(lines)

        self.files.append(sf)
        return sf

    def compute_metrics(self, sf: SourceFile) -> CodeMetrics:
        metrics = CodeMetrics(
            total_lines=sf.total_lines(),
            code_lines=sf.code_lines(),
            blank_lines=sf.blank_lines(),
            comment_lines=sf.comment_lines(),
            classes=len(sf.classes()),
            functions=len(sf.functions()),
            methods=len(sf.all_methods()),
            imports=len(sf.imports),
        )

        # Comment ratio
        if metrics.total_lines > 0:
            metrics.comment_ratio = metrics.comment_lines / metrics.total_lines

        # Function lengths
        all_funcs = sf.functions() + sf.all_methods()
        if all_funcs:
            lengths = [f.line_count() for f in all_funcs]
            metrics.avg_function_length = sum(lengths) / len(lengths)
            metrics.max_function_length = max(lengths)

            complexities = [f.complexity for f in all_funcs]
            metrics.avg_complexity = sum(complexities) / len(complexities)
            metrics.max_complexity = max(complexities)
            metrics.complexity_level = ComplexityLevel.from_score(int(metrics.avg_complexity))

        # Maintainability index (simplified)
        if metrics.code_lines > 0:
            vol = metrics.code_lines * 2
            cc = metrics.avg_complexity
            loc = metrics.code_lines
            mi = max(0, (171 - 5.2 * len(str(vol)) - 0.23 * cc - 16.2 * len(str(loc))) * 100 / 171)
            metrics.maintainability_index = round(mi, 1)

        return metrics


# ============================================================================
# Report
# ============================================================================

def format_analysis_report(sf: SourceFile, metrics: CodeMetrics) -> str:
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR AST ANALYSIS REPORT")
    lines.append("=" * 50)
    lines.append(f"  File:      {sf.path}")
    lines.append(f"  Language:  {sf.language}")
    lines.append(f"  Grade:     {metrics.grade()} (health: {metrics.health_score()}%)")
    lines.append("")
    lines.append(f"  Total Lines:    {metrics.total_lines}")
    lines.append(f"  Code Lines:     {metrics.code_lines}")
    lines.append(f"  Blank Lines:    {metrics.blank_lines}")
    lines.append(f"  Comment Lines:  {metrics.comment_lines} ({metrics.comment_ratio:.1%})")
    lines.append("")
    lines.append(f"  Classes:    {metrics.classes}")
    lines.append(f"  Functions:  {metrics.functions}")
    lines.append(f"  Methods:    {metrics.methods}")
    lines.append(f"  Imports:    {metrics.imports}")
    lines.append("")
    lines.append(f"  Avg Func Length:   {metrics.avg_function_length:.1f} lines")
    lines.append(f"  Max Func Length:   {metrics.max_function_length} lines")
    lines.append(f"  Avg Complexity:    {metrics.avg_complexity:.1f}")
    lines.append(f"  Max Complexity:    {metrics.max_complexity}")
    lines.append(f"  Complexity Level:  {metrics.complexity_level.value}")
    lines.append(f"  Maintainability:   {metrics.maintainability_index}")
    lines.append("")

    if sf.classes():
        lines.append("  -- Classes --------")
        for cls in sf.classes():
            lines.append(f"    {cls.name} ({cls.line_count()} lines, {len(cls.methods())} methods)")
    if sf.functions():
        lines.append("  -- Functions ------")
        for fn in sf.functions():
            async_tag = " [async]" if fn.is_async else ""
            lines.append(f"    {fn.name}({', '.join(fn.params)}){async_tag}")

    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # ASTNode
    node = ASTNode(name="MyClass", node_type=NodeType.CLASS, line_start=1, line_end=20)
    assert node.line_count() == 20
    child = ASTNode(name="method", node_type=NodeType.METHOD, line_start=5, line_end=10)
    node.add_child(child)
    assert len(node.children) == 1
    assert child.parent == "MyClass"
    assert child.depth == 1
    assert node.find_child("method") is not None
    assert node.find_child("missing") is None
    assert len(node.methods()) == 1
    assert len(node.all_descendants()) == 1

    # ComplexityLevel
    assert ComplexityLevel.from_score(3) == ComplexityLevel.LOW
    assert ComplexityLevel.from_score(15) == ComplexityLevel.HIGH
    assert ComplexityLevel.from_score(50) == ComplexityLevel.CRITICAL

    # SourceFile
    sf = SourceFile(path="test.py", language="python")
    sf.lines = ["import os", "", "# comment", "x = 1"]
    assert sf.total_lines() == 4
    assert sf.blank_lines() == 1
    assert sf.comment_lines() == 1
    assert sf.code_lines() == 2

    # Analyzer
    analyzer = ASTAnalyzer()
    source = '''import os
import sys

class Calculator:
    def __init__(self, x):
        self.x = x

    def add(self, y):
        return self.x + y

    async def fetch(self, url):
        pass

def helper(a, b) -> int:
    return a + b

@staticmethod
def utility():
    pass
'''
    result = analyzer.analyze_source("calc.py", source)
    assert result.total_lines() > 0
    assert len(result.imports) == 2
    assert len(result.classes()) >= 1
    assert len(result.functions()) >= 1

    # Metrics
    metrics = analyzer.compute_metrics(result)
    assert metrics.total_lines > 0
    assert metrics.classes >= 1
    assert metrics.imports == 2
    assert metrics.health_score() > 0
    assert metrics.grade() in ("A", "B", "C", "D", "F")

    # Report
    report = format_analysis_report(result, metrics)
    assert "AST ANALYSIS" in report
    assert "calc.py" in report

    # CodeMetrics health
    m = CodeMetrics(avg_complexity=5, max_complexity=10, comment_ratio=0.2,
                    avg_function_length=20, max_function_length=40)
    assert m.health_score() == 100
    assert m.grade() == "A"

    m2 = CodeMetrics(avg_complexity=30, max_complexity=50, comment_ratio=0.02,
                     avg_function_length=80, max_function_length=150, duplicate_ratio=0.3)
    assert m2.health_score() < 50
    assert m2.grade() in ("D", "F")

    print("All Python AST analyzer tests passed!")


if __name__ == "__main__":
    _run_tests()
