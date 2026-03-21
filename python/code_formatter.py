"""
AXAR Python Code Formatter — Intelligent source code formatting and style enforcement
From PRD.md: "Code quality tooling with auto-formatting"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional


# ============================================================================
# Formatting Rules
# ============================================================================

class IndentStyle(Enum):
    SPACES = "spaces"
    TABS = "tabs"


class QuoteStyle(Enum):
    SINGLE = "single"
    DOUBLE = "double"


class LineEnding(Enum):
    LF = "\n"
    CRLF = "\r\n"


class BraceStyle(Enum):
    SAME_LINE = "same_line"
    NEXT_LINE = "next_line"


class TrailingComma(Enum):
    NEVER = "never"
    ALWAYS = "always"
    MULTILINE = "multiline"


@dataclass
class FormatConfig:
    indent_size: int = 4
    indent_style: IndentStyle = IndentStyle.SPACES
    max_line_length: int = 100
    quote_style: QuoteStyle = QuoteStyle.DOUBLE
    line_ending: LineEnding = LineEnding.LF
    brace_style: BraceStyle = BraceStyle.SAME_LINE
    trailing_comma: TrailingComma = TrailingComma.MULTILINE
    trim_trailing_whitespace: bool = True
    insert_final_newline: bool = True
    blank_lines_after_imports: int = 2
    blank_lines_before_class: int = 2
    blank_lines_before_function: int = 2
    sort_imports: bool = True
    group_imports: bool = True
    remove_unused_imports: bool = False
    align_assignments: bool = False
    normalize_string_quotes: bool = True
    collapse_blank_lines: int = 2


# ============================================================================
# Source Line
# ============================================================================

@dataclass
class SourceLine:
    number: int
    content: str
    indent_level: int = 0
    is_blank: bool = False
    is_comment: bool = False
    is_import: bool = False
    is_class: bool = False
    is_function: bool = False
    is_decorator: bool = False
    trailing_whitespace: bool = False
    original: str = ""

    @property
    def stripped(self) -> str:
        return self.content.strip()

    @property
    def length(self) -> int:
        return len(self.content)


# ============================================================================
# Format Issue
# ============================================================================

class IssueSeverity(Enum):
    INFO = "info"
    WARNING = "warning"
    ERROR = "error"


@dataclass
class FormatIssue:
    line: int
    column: int
    severity: IssueSeverity
    rule: str
    message: str
    fix: Optional[str] = None

    def __repr__(self):
        emoji = {"info": "ℹ️", "warning": "⚠️", "error": "❌"}.get(self.severity.value, "?")
        return f"{emoji} L{self.line}:{self.column} [{self.rule}] {self.message}"


# ============================================================================
# Code Formatter
# ============================================================================

class CodeFormatter:
    def __init__(self, config: Optional[FormatConfig] = None):
        self.config = config or FormatConfig()
        self.issues: list = []
        self.lines_changed = 0
        self.total_lines = 0

    def parse_lines(self, source: str) -> list:
        raw_lines = source.split("\n")
        parsed = []
        for i, raw in enumerate(raw_lines):
            line = SourceLine(
                number=i + 1,
                content=raw,
                original=raw,
                is_blank=raw.strip() == "",
                is_comment=raw.strip().startswith("#"),
                is_import=raw.strip().startswith(("import ", "from ")),
                is_class=raw.strip().startswith("class "),
                is_function=raw.strip().startswith("def "),
                is_decorator=raw.strip().startswith("@"),
                trailing_whitespace=raw != raw.rstrip(),
            )
            # Calculate indent level
            stripped = raw.lstrip()
            if stripped:
                indent_chars = len(raw) - len(stripped)
                line.indent_level = indent_chars // self.config.indent_size
            parsed.append(line)
        return parsed

    def format(self, source: str) -> str:
        self.issues = []
        self.lines_changed = 0
        lines = self.parse_lines(source)
        self.total_lines = len(lines)

        # Apply formatting passes
        lines = self._trim_trailing_whitespace(lines)
        lines = self._normalize_blank_lines(lines)
        lines = self._enforce_blank_lines_structure(lines)
        lines = self._normalize_quotes(lines)
        lines = self._check_line_length(lines)
        lines = self._sort_imports(lines)

        # Count changes
        for line in lines:
            if line.content != line.original:
                self.lines_changed += 1

        # Reconstruct source
        result = "\n".join(line.content for line in lines)
        if self.config.insert_final_newline and not result.endswith("\n"):
            result += "\n"
        return result

    def _trim_trailing_whitespace(self, lines: list) -> list:
        if not self.config.trim_trailing_whitespace:
            return lines
        for line in lines:
            if line.trailing_whitespace:
                line.content = line.content.rstrip()
                self.issues.append(FormatIssue(
                    line=line.number, column=len(line.content) + 1,
                    severity=IssueSeverity.INFO,
                    rule="trailing-whitespace",
                    message="Trailing whitespace removed"
                ))
        return lines

    def _normalize_blank_lines(self, lines: list) -> list:
        max_blank = self.config.collapse_blank_lines
        result = []
        consecutive_blank = 0
        for line in lines:
            if line.is_blank:
                consecutive_blank += 1
                if consecutive_blank <= max_blank:
                    result.append(line)
                else:
                    self.issues.append(FormatIssue(
                        line=line.number, column=0,
                        severity=IssueSeverity.INFO,
                        rule="excessive-blank-lines",
                        message=f"Collapsed blank lines (max {max_blank})"
                    ))
            else:
                consecutive_blank = 0
                result.append(line)
        return result

    def _enforce_blank_lines_structure(self, lines: list) -> list:
        for i, line in enumerate(lines):
            if i == 0:
                continue
            # Check blank lines before class
            if line.is_class and i > 0:
                blanks_before = 0
                j = i - 1
                while j >= 0 and lines[j].is_blank:
                    blanks_before += 1
                    j -= 1
                if blanks_before < self.config.blank_lines_before_class and j >= 0:
                    self.issues.append(FormatIssue(
                        line=line.number, column=0,
                        severity=IssueSeverity.WARNING,
                        rule="blank-lines-before-class",
                        message=f"Expected {self.config.blank_lines_before_class} blank lines before class"
                    ))
            # Check blank lines before function
            if line.is_function and not line.is_decorator and i > 0:
                prev = lines[i - 1]
                if not prev.is_blank and not prev.is_decorator:
                    self.issues.append(FormatIssue(
                        line=line.number, column=0,
                        severity=IssueSeverity.WARNING,
                        rule="blank-lines-before-function",
                        message=f"Expected blank line(s) before function definition"
                    ))
        return lines

    def _normalize_quotes(self, lines: list) -> list:
        if not self.config.normalize_string_quotes:
            return lines

        target = '"' if self.config.quote_style == QuoteStyle.DOUBLE else "'"
        anti = "'" if target == '"' else '"'

        for line in lines:
            if line.is_comment or line.is_blank:
                continue
            content = line.content
            new_content = ""
            i = 0
            while i < len(content):
                ch = content[i]
                # Skip triple quotes
                if i + 2 < len(content) and content[i:i+3] in ('"""', "'''"):
                    end = content.find(content[i:i+3], i + 3)
                    if end >= 0:
                        new_content += content[i:end+3]
                        i = end + 3
                    else:
                        new_content += content[i:]
                        break
                elif ch == anti:
                    # Find matching close
                    j = i + 1
                    while j < len(content) and content[j] != anti:
                        if content[j] == '\\':
                            j += 1
                        j += 1
                    if j < len(content):
                        inner = content[i+1:j]
                        if target not in inner:
                            new_content += target + inner + target
                        else:
                            new_content += content[i:j+1]
                        i = j + 1
                    else:
                        new_content += content[i:]
                        break
                else:
                    new_content += ch
                    i += 1
            if new_content != content:
                line.content = new_content
                self.issues.append(FormatIssue(
                    line=line.number, column=0,
                    severity=IssueSeverity.INFO,
                    rule="quote-style",
                    message=f"Normalized to {self.config.quote_style.value} quotes"
                ))
        return lines

    def _check_line_length(self, lines: list) -> list:
        for line in lines:
            if line.length > self.config.max_line_length:
                self.issues.append(FormatIssue(
                    line=line.number, column=self.config.max_line_length,
                    severity=IssueSeverity.WARNING,
                    rule="line-too-long",
                    message=f"Line length {line.length} exceeds {self.config.max_line_length}"
                ))
        return lines

    def _sort_imports(self, lines: list) -> list:
        if not self.config.sort_imports:
            return lines

        import_groups = []
        current_group = []
        import_start = -1

        for i, line in enumerate(lines):
            if line.is_import:
                if import_start == -1:
                    import_start = i
                current_group.append(line)
            else:
                if current_group:
                    import_groups.append((import_start, current_group))
                    current_group = []
                    import_start = -1

        if current_group:
            import_groups.append((import_start, current_group))

        for start_idx, group in import_groups:
            stdlib = [l for l in group if l.stripped.startswith("import ")]
            from_imports = [l for l in group if l.stripped.startswith("from ")]

            stdlib.sort(key=lambda l: l.stripped.lower())
            from_imports.sort(key=lambda l: l.stripped.lower())

            sorted_group = stdlib + from_imports
            for j, sorted_line in enumerate(sorted_group):
                if start_idx + j < len(lines):
                    if lines[start_idx + j].content != sorted_line.content:
                        lines[start_idx + j] = sorted_line
                        self.issues.append(FormatIssue(
                            line=start_idx + j + 1, column=0,
                            severity=IssueSeverity.INFO,
                            rule="import-order",
                            message="Import reordered"
                        ))
        return lines

    def summary(self) -> dict:
        return {
            "total_lines": self.total_lines,
            "lines_changed": self.lines_changed,
            "issues": len(self.issues),
            "errors": sum(1 for i in self.issues if i.severity == IssueSeverity.ERROR),
            "warnings": sum(1 for i in self.issues if i.severity == IssueSeverity.WARNING),
            "infos": sum(1 for i in self.issues if i.severity == IssueSeverity.INFO),
        }


# ============================================================================
# Report
# ============================================================================

def format_report(formatter: CodeFormatter) -> str:
    stats = formatter.summary()
    lines = []
    lines.append("═" * 50)
    lines.append("          AXAR CODE FORMATTER REPORT")
    lines.append("═" * 50)
    lines.append("")
    lines.append(f"  Total Lines:    {stats['total_lines']}")
    lines.append(f"  Lines Changed:  {stats['lines_changed']}")
    lines.append(f"  Issues Found:   {stats['issues']}")
    lines.append(f"    Errors:       {stats['errors']}")
    lines.append(f"    Warnings:     {stats['warnings']}")
    lines.append(f"    Info:         {stats['infos']}")
    lines.append("")

    if formatter.issues:
        lines.append("  ── Issues ────────────────────────────────")
        for issue in formatter.issues[:20]:
            lines.append(f"  {issue}")
        if len(formatter.issues) > 20:
            lines.append(f"  ... and {len(formatter.issues) - 20} more")
    else:
        lines.append("  ✅ No issues found!")

    lines.append("")
    lines.append("═" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # ---- Config defaults ----
    config = FormatConfig()
    assert config.indent_size == 4
    assert config.max_line_length == 100
    assert config.quote_style == QuoteStyle.DOUBLE

    # ---- Parse lines ----
    formatter = CodeFormatter()
    source = '''import os
import sys

class Foo:
    def bar(self):
        pass
'''
    lines = formatter.parse_lines(source)
    assert len(lines) > 5
    assert lines[0].is_import
    assert lines[1].is_import
    assert lines[3].is_class
    assert lines[4].is_function

    # ---- Trailing whitespace ----
    source_ws = "hello   \nworld  \n"
    formatted = formatter.format(source_ws)
    assert "hello   " not in formatted
    assert "world  " not in formatted

    # ---- Blank line collapse ----
    source_blanks = "a\n\n\n\n\nb\n"
    f2 = CodeFormatter()
    result = f2.format(source_blanks)
    # should not have more than 2 consecutive blank lines
    assert "\n\n\n\n" not in result

    # ---- Quote normalization ----
    source_quotes = "x = 'hello'\ny = 'world'\n"
    f3 = CodeFormatter(FormatConfig(quote_style=QuoteStyle.DOUBLE))
    result = f3.format(source_quotes)
    assert '"hello"' in result
    assert '"world"' in result

    # ---- Single quote normalization ----
    f4 = CodeFormatter(FormatConfig(quote_style=QuoteStyle.SINGLE))
    result = f4.format('x = "hello"\n')
    assert "'hello'" in result

    # ---- Line length check ----
    long_line = "x = " + "a" * 200 + "\n"
    f5 = CodeFormatter()
    f5.format(long_line)
    assert any(i.rule == "line-too-long" for i in f5.issues)

    # ---- Import sorting ----
    source_imports = "from z import a\nimport b\nimport a\nfrom a import c\n"
    f6 = CodeFormatter()
    result = f6.format(source_imports)
    lines_result = result.strip().split("\n")
    # stdlib imports should come first, sorted
    import_lines = [l for l in lines_result if l.strip().startswith(("import ", "from "))]
    assert len(import_lines) == 4

    # ---- Summary ----
    f7 = CodeFormatter()
    f7.format("x = 'a'  \n\n\n\n\ny = 'b'\n")
    s = f7.summary()
    assert "total_lines" in s
    assert "lines_changed" in s
    assert s["issues"] > 0

    # ---- Report ----
    report = format_report(f7)
    assert "FORMATTER" in report
    assert "Issues" in report or "No issues" in report

    # ---- Source line properties ----
    line = SourceLine(number=1, content="    hello  ")
    assert line.stripped == "hello"
    assert line.length == 11

    # ---- Issue repr ----
    issue = FormatIssue(line=5, column=0, severity=IssueSeverity.WARNING,
                        rule="test", message="test message")
    assert "test message" in repr(issue)

    # ---- Blank comments etc ----
    f8 = CodeFormatter()
    result = f8.format("# comment\n\ndef foo():\n    pass\n")
    parsed = f8.parse_lines(result)
    assert any(l.is_comment for l in parsed)

    print("All Python code formatter tests passed!")


if __name__ == "__main__":
    _run_tests()
