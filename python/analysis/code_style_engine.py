"""
AXAR Python Code Style Engine — Source code formatting and style enforcement
From PRD.md: "Automated code formatting for consistent style across projects"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
import re


# ============================================================================
# Formatting Style
# ============================================================================

class IndentMode(Enum):
    SPACES = "spaces"
    TABS = "tabs"


class QuoteMode(Enum):
    SINGLE = "single"
    DOUBLE = "double"


class LineEnd(Enum):
    LF = "lf"
    CRLF = "crlf"
    CR = "cr"

    @property
    def char(self):
        return {"lf": "\n", "crlf": "\r\n", "cr": "\r"}[self.value]


# ============================================================================
# Style Config
# ============================================================================

@dataclass
class StyleConfig:
    indent_mode: IndentMode = IndentMode.SPACES
    indent_width: int = 4
    max_line_length: int = 120
    quote_mode: QuoteMode = QuoteMode.DOUBLE
    line_end: LineEnd = LineEnd.LF
    trim_trailing: bool = True
    ensure_final_newline: bool = True
    sort_imports: bool = True
    remove_unused_imports: bool = False
    collapse_blanks: int = 1
    align_assignments: bool = False
    bracket_spacing: bool = True
    semicolons: bool = True
    trailing_comma: bool = True

    def to_dict(self) -> dict:
        return {
            "indent_mode": self.indent_mode.value,
            "indent_width": self.indent_width,
            "max_line_length": self.max_line_length,
            "quote_mode": self.quote_mode.value,
            "line_end": self.line_end.value,
            "trim_trailing": self.trim_trailing,
            "final_newline": self.ensure_final_newline,
            "sort_imports": self.sort_imports,
            "collapse_blanks": self.collapse_blanks,
        }


# ============================================================================
# Style Rule
# ============================================================================

@dataclass
class StyleRule:
    name: str
    description: str
    transform: Callable
    enabled: bool = True
    applied_count: int = 0

    def apply(self, text: str, config: StyleConfig) -> str:
        if not self.enabled:
            return text
        result = self.transform(text, config)
        if result != text:
            self.applied_count += 1
        return result


# ============================================================================
# Built-in Rules
# ============================================================================

def _rule_trim_trailing(text: str, config: StyleConfig) -> str:
    if not config.trim_trailing:
        return text
    return "\n".join(line.rstrip() for line in text.split("\n"))


def _rule_final_newline(text: str, config: StyleConfig) -> str:
    if config.ensure_final_newline and not text.endswith("\n"):
        return text + "\n"
    return text


def _rule_normalize_endings(text: str, config: StyleConfig) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    if config.line_end == LineEnd.CRLF:
        text = text.replace("\n", "\r\n")
    elif config.line_end == LineEnd.CR:
        text = text.replace("\n", "\r")
    return text


def _rule_collapse_blanks(text: str, config: StyleConfig) -> str:
    max_blank = config.collapse_blanks
    lines = text.split("\n")
    result = []
    blank_count = 0
    for line in lines:
        if line.strip() == "":
            blank_count += 1
            if blank_count <= max_blank:
                result.append(line)
        else:
            blank_count = 0
            result.append(line)
    return "\n".join(result)


def _rule_indent_normalize(text: str, config: StyleConfig) -> str:
    lines = text.split("\n")
    result = []
    for line in lines:
        if not line.strip():
            result.append("")
            continue
        leading = len(line) - len(line.lstrip())
        content = line.lstrip()

        if config.indent_mode == IndentMode.SPACES:
            tab_count = line[:leading].count("\t")
            space_count = leading - tab_count
            indent_level = tab_count + (space_count // config.indent_width)
            indent = " " * (indent_level * config.indent_width)
        else:
            space_count = leading
            indent_level = space_count // config.indent_width
            indent = "\t" * indent_level

        result.append(indent + content)
    return "\n".join(result)


def _rule_sort_imports(text: str, config: StyleConfig) -> str:
    if not config.sort_imports:
        return text
    lines = text.split("\n")
    import_lines = []
    other_lines = []
    in_imports = False
    import_end = 0

    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("import ") or stripped.startswith("from "):
            import_lines.append(line)
            in_imports = True
            import_end = i
        elif in_imports and stripped == "":
            import_end = i
            in_imports = False
        else:
            if in_imports:
                in_imports = False

    if not import_lines:
        return text

    stdlib = sorted(l for l in import_lines if not l.strip().startswith("from ."))
    local = sorted(l for l in import_lines if l.strip().startswith("from ."))

    sorted_imports = stdlib
    if local:
        sorted_imports.append("")
        sorted_imports.extend(local)

    pre = lines[:min(i for i, l in enumerate(lines) if l.strip() in [x.strip() for x in import_lines])]
    post = lines[import_end + 1:]
    return "\n".join(pre + sorted_imports + [""] + post)


# ============================================================================
# Code Style Engine
# ============================================================================

class CodeStyleEngine:
    def __init__(self, config: StyleConfig = None):
        self.config = config or StyleConfig()
        self.rules: list = []
        self.format_count = 0
        self.total_changes = 0

        self._register_defaults()

    def _register_defaults(self):
        self.add_rule("trim_trailing", "Remove trailing whitespace", _rule_trim_trailing)
        self.add_rule("normalize_endings", "Normalize line endings", _rule_normalize_endings)
        self.add_rule("collapse_blanks", "Collapse consecutive blank lines", _rule_collapse_blanks)
        self.add_rule("indent_normalize", "Normalize indentation", _rule_indent_normalize)
        self.add_rule("sort_imports", "Sort import statements", _rule_sort_imports)
        self.add_rule("final_newline", "Ensure final newline", _rule_final_newline)

    def add_rule(self, name: str, description: str, transform: Callable, enabled: bool = True):
        self.rules.append(StyleRule(name=name, description=description, transform=transform, enabled=enabled))

    def format(self, text: str) -> str:
        self.format_count += 1
        original = text
        for rule in self.rules:
            text = rule.apply(text, self.config)
        if text != original:
            self.total_changes += 1
        return text

    def check(self, text: str) -> list:
        issues = []
        formatted = self.format(text)
        if formatted != text:
            lines_original = text.split("\n")
            lines_formatted = formatted.split("\n")
            for i, (orig, fmt) in enumerate(zip(lines_original, lines_formatted)):
                if orig != fmt:
                    issues.append({
                        "line": i + 1,
                        "message": "Line differs after formatting",
                        "original": orig[:80],
                        "formatted": fmt[:80],
                    })
        return issues

    def enable_rule(self, name: str):
        for r in self.rules:
            if r.name == name:
                r.enabled = True

    def disable_rule(self, name: str):
        for r in self.rules:
            if r.name == name:
                r.enabled = False

    def stats(self) -> dict:
        rules_applied = {r.name: r.applied_count for r in self.rules}
        return {
            "format_count": self.format_count,
            "total_changes": self.total_changes,
            "rules": len(self.rules),
            "rules_applied": rules_applied,
        }


# ============================================================================
# Report
# ============================================================================

def format_style_report(engine: CodeStyleEngine) -> str:
    s = engine.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR CODE STYLE ENGINE REPORT")
    lines.append("=" * 50)
    lines.append(f"  Config:")
    lines.append(f"    Indent: {engine.config.indent_width} {engine.config.indent_mode.value}")
    lines.append(f"    Max Line: {engine.config.max_line_length}")
    lines.append(f"    Quotes: {engine.config.quote_mode.value}")
    lines.append(f"    Line Ending: {engine.config.line_end.value}")
    lines.append(f"  Formats:  {s['format_count']}")
    lines.append(f"  Changes:  {s['total_changes']}")
    lines.append(f"  Rules:    {s['rules']}")
    lines.append("")
    for name, count in s['rules_applied'].items():
        lines.append(f"    {name:25s} applied {count}x")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    f = CodeStyleEngine()
    assert f.format("hello   \n") == "hello\n"
    assert f.format("hello").endswith("\n")
    result = f.format("a\n\n\n\n\nb\n")
    assert "\n\n\n" not in result

    cfg = StyleConfig(line_end=LineEnd.LF)
    f2 = CodeStyleEngine(cfg)
    assert "\r" not in f2.format("hello\r\nworld\r\n")

    cfg3 = StyleConfig(line_end=LineEnd.CRLF)
    f3 = CodeStyleEngine(cfg3)
    result3 = f3.format("hello\nworld\n")
    assert "\r\n" in result3

    cfg4 = StyleConfig(indent_mode=IndentMode.SPACES, indent_width=4)
    f4 = CodeStyleEngine(cfg4)
    result4 = f4.format("\tif True:\n\t\tpass\n")
    assert "    " in result4

    cfg5 = StyleConfig(indent_mode=IndentMode.TABS, indent_width=4)
    f5 = CodeStyleEngine(cfg5)
    result5 = f5.format("    if True:\n        pass\n")
    assert "\t" in result5

    f_check = CodeStyleEngine()
    issues = f_check.check("hello   ")
    assert len(issues) > 0

    f6 = CodeStyleEngine()
    f6.disable_rule("trim_trailing")
    result6 = f6.format("hello   \n")
    assert "hello   " in result6

    cfg = StyleConfig()
    d = cfg.to_dict()
    assert "indent_mode" in d

    s = f.stats()
    assert s["format_count"] > 0

    report = format_style_report(f)
    assert "CODE STYLE ENGINE" in report

    def custom_rule(text, config):
        return text.replace("TODO", "DONE")
    f8 = CodeStyleEngine()
    f8.add_rule("todo_replace", "Replace TODO with DONE", custom_rule)
    assert "DONE" in f8.format("# TODO: fix this\n")

    print("All Python code style engine tests passed!")


if __name__ == "__main__":
    _run_tests()
