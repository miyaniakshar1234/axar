"""
AXAR Python Source Profiler — Source analysis and complexity scoring
From PRD.md: "Code complexity and quality metric extraction"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Optional
import re
import math


# ============================================================================
# Source Element Types
# ============================================================================

class ElemKind(Enum):
    MODULE = "module"
    CLASS_DEF = "class_def"
    FUNC_DEF = "func_def"
    METHOD_DEF = "method_def"
    BRANCH = "branch"
    LOOP = "loop"
    EXCEPTION = "exception"
    GUARD = "guard"
    RETURN_STMT = "return"
    IMPORT_STMT = "import"
    LAMBDA_EXPR = "lambda"
    DECORATOR_STMT = "decorator"
    COMMENT_LINE = "comment"
    DOC_BLOCK = "docblock"
    YIELD_STMT = "yield"
    ASSERT_STMT = "assert"
    RAISE_STMT = "raise"
    PASS_STMT = "pass"
    WITH_STMT = "with"
    COMPREHENSION = "comprehension"

    @property
    def icon(self):
        return {
            "module": "📦", "class_def": "🏛️", "func_def": "⚡", "method_def": "🔧",
            "branch": "❓", "loop": "🔄", "exception": "🛡️", "guard": "🔒",
            "return": "↩️", "import": "📥", "lambda": "λ",
            "decorator": "🎀", "comment": "💬", "docblock": "📝",
            "yield": "🔀", "assert": "✓", "raise": "💥", "pass": "⏭️",
            "with": "📎", "comprehension": "🔃",
        }.get(self.value, "📌")


# ============================================================================
# Source Node
# ============================================================================

@dataclass
class SourceNode:
    uid: int
    kind: ElemKind
    label: str = ""
    line_num: int = 0
    end_num: int = 0
    depth_level: int = 0
    sub_nodes: list = field(default_factory=list)
    parent_uid: int = -1
    extra: dict = field(default_factory=dict)

    def attach(self, child: 'SourceNode'):
        self.sub_nodes.append(child)

    def count_sub(self) -> int:
        return len(self.sub_nodes)

    def walk(self) -> list:
        result = []
        for child in self.sub_nodes:
            result.append(child)
            result.extend(child.walk())
        return result

    def filter_kind(self, kind: ElemKind) -> list:
        result = []
        if self.kind == kind:
            result.append(self)
        for child in self.sub_nodes:
            result.extend(child.filter_kind(kind))
        return result

    def max_depth(self) -> int:
        if not self.sub_nodes:
            return self.depth_level
        return max(c.max_depth() for c in self.sub_nodes)


# ============================================================================
# Profile Scores
# ============================================================================

@dataclass
class ProfileScores:
    cyclomatic: int = 1
    cognitive: int = 0
    nesting_peak: int = 0
    total_lines: int = 0
    source_lines: int = 0
    empty_lines: int = 0
    branches: int = 0
    loops: int = 0
    returns: int = 0
    imports: int = 0
    classes: int = 0
    functions: int = 0
    methods: int = 0
    comments: int = 0
    docblocks: int = 0
    yields: int = 0
    asserts: int = 0
    raises: int = 0
    lambdas: int = 0
    decorators: int = 0
    withs: int = 0
    comprehensions: int = 0

    @property
    def risk_tag(self) -> str:
        if self.cyclomatic > 25:
            return "🔴 Very High"
        if self.cyclomatic > 15:
            return "🟠 High"
        if self.cyclomatic > 10:
            return "🟡 Medium"
        return "🟢 Low"

    @property
    def comment_pct(self) -> float:
        if self.source_lines == 0:
            return 0.0
        return self.comments / self.source_lines * 100

    @property
    def quality_index(self) -> float:
        if self.total_lines == 0:
            return 100.0
        vol = self.total_lines * math.log2(max(self.source_lines, 1) + 1)
        mi = max(0, 171 - 5.2 * math.log(max(vol, 1)) - 0.23 * self.cyclomatic - 16.2 * math.log(max(self.total_lines, 1)))
        return round(mi / 171 * 100, 1)


# ============================================================================
# Code Scanner
# ============================================================================

class CodeScanner:
    BRANCH_KW = {"if", "elif", "else", "case", "match"}
    LOOP_KW = {"for", "while"}
    EXC_KW = {"try", "except", "finally"}

    def __init__(self):
        self._counter = 0
        self.scan_count = 0

    def _id(self) -> int:
        self._counter += 1
        return self._counter

    def scan_source(self, source: str, name: str = "module") -> SourceNode:
        self.scan_count += 1
        lines = source.split('\n')
        root = SourceNode(uid=self._id(), kind=ElemKind.MODULE, label=name, line_num=1, depth_level=0)
        root.end_num = len(lines)

        cur_class = None
        in_doc = False

        for i, line in enumerate(lines, 1):
            stripped = line.strip()
            if not stripped:
                continue

            if '"""' in stripped or "'''" in stripped:
                ct = stripped.count('"""') + stripped.count("'''")
                if ct == 1:
                    in_doc = not in_doc
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.DOC_BLOCK, line_num=i, depth_level=1))
                continue

            if in_doc:
                continue

            if stripped.startswith('#'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.COMMENT_LINE, line_num=i, depth_level=1))
                continue

            if stripped.startswith('@'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.DECORATOR_STMT, label=stripped, line_num=i, depth_level=1))
                continue

            if stripped.startswith('import ') or stripped.startswith('from '):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.IMPORT_STMT, label=stripped, line_num=i, depth_level=1))
                continue

            cls = re.match(r'^class\s+(\w+)', stripped)
            if cls:
                node = SourceNode(uid=self._id(), kind=ElemKind.CLASS_DEF, label=cls.group(1), line_num=i, depth_level=1)
                root.attach(node)
                cur_class = node
                continue

            fn = re.match(r'^(\s*)def\s+(\w+)', line)
            if fn:
                indent = len(fn.group(1))
                fn_name = fn.group(2)
                kind = ElemKind.METHOD_DEF if indent > 0 and cur_class else ElemKind.FUNC_DEF
                depth = 2 if kind == ElemKind.METHOD_DEF else 1
                node = SourceNode(uid=self._id(), kind=kind, label=fn_name, line_num=i, depth_level=depth)
                if kind == ElemKind.METHOD_DEF and cur_class:
                    cur_class.attach(node)
                else:
                    root.attach(node)
                    cur_class = None
                continue

            for kw in self.BRANCH_KW:
                if re.match(rf'^\s*{kw}\b', stripped):
                    root.attach(SourceNode(uid=self._id(), kind=ElemKind.BRANCH, label=kw, line_num=i, depth_level=2))
                    break

            for kw in self.LOOP_KW:
                if re.match(rf'^\s*{kw}\b', stripped):
                    root.attach(SourceNode(uid=self._id(), kind=ElemKind.LOOP, label=kw, line_num=i, depth_level=2))
                    break

            for kw in self.EXC_KW:
                if stripped.startswith(kw):
                    root.attach(SourceNode(uid=self._id(), kind=ElemKind.EXCEPTION, label=kw, line_num=i, depth_level=2))
                    break

            if stripped.startswith('return'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.RETURN_STMT, line_num=i, depth_level=3))
            if stripped.startswith('yield'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.YIELD_STMT, line_num=i, depth_level=3))
            if stripped.startswith('assert'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.ASSERT_STMT, line_num=i, depth_level=3))
            if stripped.startswith('raise'):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.RAISE_STMT, line_num=i, depth_level=3))
            if stripped.startswith('with '):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.WITH_STMT, line_num=i, depth_level=2))
            if 'lambda ' in stripped:
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.LAMBDA_EXPR, line_num=i, depth_level=2))
            if re.search(r'\[.*for\s+', stripped):
                root.attach(SourceNode(uid=self._id(), kind=ElemKind.COMPREHENSION, line_num=i, depth_level=2))

        return root


# ============================================================================
# Source Profiler
# ============================================================================

class SourceProfiler:
    def __init__(self):
        self.scanner = CodeScanner()
        self.profiles_done = 0

    def profile(self, source: str, name: str = "module") -> tuple:
        self.profiles_done += 1
        tree = self.scanner.scan_source(source, name)
        scores = self._score(tree, source)
        return tree, scores

    def _score(self, tree: SourceNode, source: str) -> ProfileScores:
        all_elems = [tree] + tree.walk()
        lines = source.split('\n')
        s = ProfileScores()
        s.total_lines = len(lines)
        s.nesting_peak = tree.max_depth()

        for line in lines:
            stripped = line.strip()
            if not stripped:
                s.empty_lines += 1
            elif not stripped.startswith('#'):
                s.source_lines += 1

        for elem in all_elems:
            match elem.kind:
                case ElemKind.BRANCH: s.cyclomatic += 1; s.cognitive += 1; s.branches += 1
                case ElemKind.LOOP: s.cyclomatic += 1; s.cognitive += 2; s.loops += 1
                case ElemKind.EXCEPTION:
                    if elem.label in ("try", "except"): s.cyclomatic += 1; s.cognitive += 1
                case ElemKind.RETURN_STMT: s.returns += 1
                case ElemKind.IMPORT_STMT: s.imports += 1
                case ElemKind.CLASS_DEF: s.classes += 1
                case ElemKind.FUNC_DEF: s.functions += 1
                case ElemKind.METHOD_DEF: s.methods += 1
                case ElemKind.COMMENT_LINE: s.comments += 1
                case ElemKind.DOC_BLOCK: s.docblocks += 1
                case ElemKind.YIELD_STMT: s.yields += 1
                case ElemKind.ASSERT_STMT: s.asserts += 1
                case ElemKind.RAISE_STMT: s.raises += 1
                case ElemKind.LAMBDA_EXPR: s.lambdas += 1
                case ElemKind.DECORATOR_STMT: s.decorators += 1
                case ElemKind.WITH_STMT: s.withs += 1
                case ElemKind.COMPREHENSION: s.comprehensions += 1
                case _: pass
        return s

    def build_report(self, tree: SourceNode, scores: ProfileScores) -> str:
        lines = []
        lines.append("=" * 55)
        lines.append("       AXAR SOURCE PROFILER REPORT")
        lines.append("=" * 55)
        lines.append(f"  Module:       {tree.label}")
        lines.append(f"  Total Lines:  {scores.total_lines}")
        lines.append(f"  Source Lines: {scores.source_lines}")
        lines.append(f"  Empty Lines:  {scores.empty_lines}")
        lines.append(f"  Max Nesting:  {scores.nesting_peak}")
        lines.append("")
        lines.append(f"  Complexity:")
        lines.append(f"    Cyclomatic:  {scores.cyclomatic}  {scores.risk_tag}")
        lines.append(f"    Cognitive:   {scores.cognitive}")
        lines.append(f"    Quality:     {scores.quality_index}%")
        lines.append(f"    Comments:    {scores.comment_pct:.1f}%")
        lines.append("")
        lines.append(f"  Structure:")
        lines.append(f"    Classes: {scores.classes}  Functions: {scores.functions}  Methods: {scores.methods}")
        lines.append(f"    Imports: {scores.imports}  Decorators: {scores.decorators}")
        lines.append(f"    Lambdas: {scores.lambdas}  Comprehensions: {scores.comprehensions}")
        lines.append("")
        lines.append(f"  Flow:")
        lines.append(f"    Branches: {scores.branches}  Loops: {scores.loops}  Returns: {scores.returns}")
        lines.append(f"    Yields: {scores.yields}  Asserts: {scores.asserts}  Raises: {scores.raises}")
        lines.append(f"    Withs: {scores.withs}")
        lines.append("=" * 55)
        return "\n".join(lines)


def _run_tests():
    src = '''
"""Module doc"""
import os
from pathlib import Path

class Scanner:
    """Scanner class"""
    def __init__(self, path):
        self.path = path
    def scan(self):
        # Scan files
        for f in os.listdir(self.path):
            if f.endswith('.py'):
                try:
                    self.process(f)
                except Exception as e:
                    print(e)
        return self.results
    def process(self, filename):
        with open(filename) as fh:
            for line in fh:
                if 'TODO' in line:
                    self.results.append(line)

def main():
    scanner = Scanner(".")
    results = scanner.scan()
    if results:
        for r in results:
            print(r)
    else:
        print("No issues")
    return results
    items = [x for x in range(10) if x > 5]
    fn = lambda x: x + 1
    assert len(items) > 0
    raise ValueError("done")
'''

    p = SourceProfiler()
    tree, scores = p.profile(src, "scanner.py")
    assert tree.kind == ElemKind.MODULE
    assert scores.cyclomatic > 1
    assert scores.branches > 0
    assert scores.loops > 0
    assert scores.classes > 0
    assert scores.returns > 0
    assert "🟢" in scores.risk_tag or "🟡" in scores.risk_tag
    assert 0 <= scores.quality_index <= 100

    report = p.build_report(tree, scores)
    assert "SOURCE PROFILER" in report

    _, e = p.profile("", "e.py")
    assert e.cyclomatic == 1

    _, c = p.profile("# c1\n# c2", "c.py")
    assert c.comments >= 2

    assert scores.comprehensions >= 1
    assert scores.lambdas >= 1
    assert scores.asserts >= 1
    assert scores.raises >= 1

    print("All Python source profiler tests passed!")


if __name__ == "__main__":
    _run_tests()
