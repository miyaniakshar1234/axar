"""
AXAR Python Template Engine — Variable substitution and control flow rendering
From PRD.md: "Template-based code and report generation"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional, Any
import re


# ============================================================================
# Token Types
# ============================================================================

class TokenKind(Enum):
    TEXT = "text"
    VARIABLE = "variable"
    IF_START = "if_start"
    IF_END = "if_end"
    ELSE = "else"
    ELIF = "elif"
    FOR_START = "for_start"
    FOR_END = "for_end"
    INCLUDE = "include"
    COMMENT = "comment"
    RAW = "raw"
    MACRO = "macro"
    CALL = "call"
    FILTER = "filter"
    BLOCK = "block"
    EXTENDS = "extends"


# ============================================================================
# Token
# ============================================================================

@dataclass
class Token:
    kind: TokenKind
    value: str
    line: int = 0
    expression: str = ""
    args: list = field(default_factory=list)


# ============================================================================
# Template Context — Variable scope
# ============================================================================

class TemplateContext:
    def __init__(self, data: Optional[dict] = None, parent: Optional['TemplateContext'] = None):
        self._data = data or {}
        self._parent = parent
        self._filters: dict = {}
        self._macros: dict = {}
        self._register_default_filters()

    def _register_default_filters(self):
        self._filters["upper"] = lambda v: str(v).upper()
        self._filters["lower"] = lambda v: str(v).lower()
        self._filters["title"] = lambda v: str(v).title()
        self._filters["strip"] = lambda v: str(v).strip()
        self._filters["length"] = lambda v: len(v) if hasattr(v, "__len__") else 0
        self._filters["reverse"] = lambda v: str(v)[::-1]
        self._filters["first"] = lambda v: v[0] if v else ""
        self._filters["last"] = lambda v: v[-1] if v else ""
        self._filters["join"] = lambda v, sep=", ": sep.join(str(i) for i in v) if isinstance(v, (list, tuple)) else str(v)
        self._filters["default"] = lambda v, d="": v if v else d
        self._filters["truncate"] = lambda v, n=50: str(v)[:n] + "..." if len(str(v)) > n else str(v)
        self._filters["capitalize"] = lambda v: str(v).capitalize()
        self._filters["replace"] = lambda v, old="", new="": str(v).replace(old, new)
        self._filters["count"] = lambda v: len(v) if hasattr(v, "__len__") else 0

    def get(self, key: str) -> Any:
        # Support dot notation: user.name
        parts = key.split(".")
        value = self._lookup(parts[0])
        for part in parts[1:]:
            if isinstance(value, dict):
                value = value.get(part)
            elif hasattr(value, part):
                value = getattr(value, part)
            else:
                value = None
                break
        return value

    def _lookup(self, key: str) -> Any:
        if key in self._data:
            return self._data[key]
        if self._parent:
            return self._parent._lookup(key)
        return None

    def set(self, key: str, value: Any):
        self._data[key] = value

    def child(self, extra: Optional[dict] = None) -> 'TemplateContext':
        ctx = TemplateContext(extra or {}, parent=self)
        ctx._filters = self._filters
        ctx._macros = self._macros
        return ctx

    def apply_filter(self, value: Any, filter_name: str, args: list = None) -> Any:
        fn = self._filters.get(filter_name)
        if fn:
            if args:
                return fn(value, *args)
            return fn(value)
        return value

    def register_filter(self, name: str, fn):
        self._filters[name] = fn

    def register_macro(self, name: str, params: list, body: str):
        self._macros[name] = {"params": params, "body": body}


# ============================================================================
# Tokenizer
# ============================================================================

class Tokenizer:
    VAR_PATTERN = re.compile(r'\{\{\s*(.+?)\s*\}\}')
    TAG_PATTERN = re.compile(r'\{%\s*(.+?)\s*%\}')
    COMMENT_PATTERN = re.compile(r'\{#\s*(.+?)\s*#\}')

    def __init__(self):
        self.tokens: list = []

    def tokenize(self, template: str) -> list:
        self.tokens = []
        line_num = 1
        pos = 0

        while pos < len(template):
            # Find the next tag/var/comment
            next_var = self.VAR_PATTERN.search(template, pos)
            next_tag = self.TAG_PATTERN.search(template, pos)
            next_comment = self.COMMENT_PATTERN.search(template, pos)

            # Find earliest match
            matches = [(m, m.start()) for m in [next_var, next_tag, next_comment] if m]
            if not matches:
                # Rest is plain text
                if pos < len(template):
                    self.tokens.append(Token(TokenKind.TEXT, template[pos:], line_num))
                break

            earliest = min(matches, key=lambda x: x[1])
            match = earliest[0]

            # Text before match
            if match.start() > pos:
                text = template[pos:match.start()]
                self.tokens.append(Token(TokenKind.TEXT, text, line_num))
                line_num += text.count("\n")

            # Process the match
            content = match.group(1).strip()

            if match.re == self.COMMENT_PATTERN:
                self.tokens.append(Token(TokenKind.COMMENT, content, line_num))
            elif match.re == self.VAR_PATTERN:
                self._parse_variable(content, line_num)
            elif match.re == self.TAG_PATTERN:
                self._parse_tag(content, line_num)

            pos = match.end()
            line_num += template[match.start():match.end()].count("\n")

        return self.tokens

    def _parse_variable(self, content: str, line: int):
        # Check for filters: variable|filter1|filter2
        parts = content.split("|")
        var_name = parts[0].strip()
        filters = [p.strip() for p in parts[1:]]
        token = Token(TokenKind.VARIABLE, var_name, line)
        token.args = filters
        self.tokens.append(token)

    def _parse_tag(self, content: str, line: int):
        parts = content.split(None, 1)
        keyword = parts[0]
        rest = parts[1] if len(parts) > 1 else ""

        if keyword == "if":
            self.tokens.append(Token(TokenKind.IF_START, rest, line, expression=rest))
        elif keyword == "elif":
            self.tokens.append(Token(TokenKind.ELIF, rest, line, expression=rest))
        elif keyword == "else":
            self.tokens.append(Token(TokenKind.ELSE, "", line))
        elif keyword == "endif":
            self.tokens.append(Token(TokenKind.IF_END, "", line))
        elif keyword == "for":
            self.tokens.append(Token(TokenKind.FOR_START, rest, line, expression=rest))
        elif keyword == "endfor":
            self.tokens.append(Token(TokenKind.FOR_END, "", line))
        elif keyword == "include":
            self.tokens.append(Token(TokenKind.INCLUDE, rest.strip("'\""), line))
        elif keyword == "raw":
            self.tokens.append(Token(TokenKind.RAW, rest, line))
        elif keyword == "macro":
            self.tokens.append(Token(TokenKind.MACRO, rest, line))
        elif keyword == "call":
            self.tokens.append(Token(TokenKind.CALL, rest, line))
        else:
            self.tokens.append(Token(TokenKind.TEXT, "{{% {} %}}".format(content), line))


# ============================================================================
# Template Renderer
# ============================================================================

class TemplateEngine:
    def __init__(self):
        self.tokenizer = Tokenizer()
        self.templates: dict = {}
        self.render_count = 0
        self.error_count = 0

    def register(self, name: str, source: str):
        self.templates[name] = source

    def render(self, template: str, data: dict = None) -> str:
        ctx = TemplateContext(data or {})
        tokens = self.tokenizer.tokenize(template)
        self.render_count += 1
        try:
            result = self._render_tokens(tokens, ctx, 0, len(tokens))
            return result[0]
        except Exception as e:
            self.error_count += 1
            return f"[Template Error: {e}]"

    def render_named(self, name: str, data: dict = None) -> str:
        source = self.templates.get(name)
        if not source:
            return f"[Template '{name}' not found]"
        return self.render(source, data)

    def _render_tokens(self, tokens: list, ctx: TemplateContext, start: int, end: int) -> tuple:
        output = []
        i = start

        while i < end:
            token = tokens[i]

            if token.kind == TokenKind.TEXT:
                output.append(token.value)
                i += 1

            elif token.kind == TokenKind.COMMENT:
                i += 1

            elif token.kind == TokenKind.VARIABLE:
                value = ctx.get(token.value)
                if value is None:
                    value = ""
                # Apply filters
                for filter_expr in token.args:
                    filter_parts = filter_expr.split(":", 1)
                    filter_name = filter_parts[0].strip()
                    filter_args = [a.strip().strip("'\"") for a in filter_parts[1].split(",")] if len(filter_parts) > 1 else []
                    value = ctx.apply_filter(value, filter_name, filter_args)
                output.append(str(value))
                i += 1

            elif token.kind == TokenKind.IF_START:
                result, new_i = self._render_if(tokens, ctx, i, end)
                output.append(result)
                i = new_i

            elif token.kind == TokenKind.FOR_START:
                result, new_i = self._render_for(tokens, ctx, i, end)
                output.append(result)
                i = new_i

            elif token.kind == TokenKind.INCLUDE:
                included = self.render_named(token.value, ctx._data)
                output.append(included)
                i += 1

            else:
                i += 1

        return "".join(output), i

    def _render_if(self, tokens: list, ctx: TemplateContext, start: int, end: int) -> tuple:
        # Collect branches: [(condition, start, end)]
        branches = []
        else_start = -1
        depth = 0
        branch_start = start + 1
        condition = tokens[start].expression

        i = start + 1
        while i < end:
            token = tokens[i]
            if token.kind == TokenKind.IF_START:
                depth += 1
            elif token.kind == TokenKind.IF_END:
                if depth == 0:
                    branches.append((condition, branch_start, i))
                    if else_start >= 0:
                        branches.append((None, else_start, i))
                    return self._eval_branches(tokens, ctx, branches), i + 1
                depth -= 1
            elif token.kind == TokenKind.ELIF and depth == 0:
                branches.append((condition, branch_start, i))
                condition = token.expression
                branch_start = i + 1
            elif token.kind == TokenKind.ELSE and depth == 0:
                branches.append((condition, branch_start, i))
                else_start = i + 1
                condition = None
            i += 1

        return "", end

    def _eval_branches(self, tokens: list, ctx: TemplateContext, branches: list) -> str:
        for condition, start, end in branches:
            if condition is None:
                # Else branch
                result, _ = self._render_tokens(tokens, ctx, start, end)
                return result
            if self._eval_condition(condition, ctx):
                result, _ = self._render_tokens(tokens, ctx, start, end)
                return result
        return ""

    def _render_for(self, tokens: list, ctx: TemplateContext, start: int, end: int) -> tuple:
        expr = tokens[start].expression
        # Parse "item in collection"
        match = re.match(r'(\w+)\s+in\s+(.+)', expr)
        if not match:
            return "", start + 1

        var_name = match.group(1)
        collection_name = match.group(2).strip()

        # Find endfor
        depth = 0
        body_end = start + 1
        i = start + 1
        while i < end:
            if tokens[i].kind == TokenKind.FOR_START:
                depth += 1
            elif tokens[i].kind == TokenKind.FOR_END:
                if depth == 0:
                    body_end = i
                    break
                depth -= 1
            i += 1

        collection = ctx.get(collection_name)
        if not collection or not hasattr(collection, "__iter__"):
            return "", body_end + 1

        output = []
        for idx, item in enumerate(collection):
            child = ctx.child({
                var_name: item,
                "loop": {
                    "index": idx,
                    "index1": idx + 1,
                    "first": idx == 0,
                    "last": idx == len(collection) - 1,
                    "length": len(collection),
                }
            })
            result, _ = self._render_tokens(tokens, child, start + 1, body_end)
            output.append(result)

        return "".join(output), body_end + 1

    def _eval_condition(self, expr: str, ctx: TemplateContext) -> bool:
        expr = expr.strip()

        # Handle "not" prefix
        if expr.startswith("not "):
            return not self._eval_condition(expr[4:], ctx)

        # Handle comparisons
        for op in ["==", "!=", ">=", "<=", ">", "<"]:
            if op in expr:
                parts = expr.split(op, 1)
                left = self._resolve_value(parts[0].strip(), ctx)
                right = self._resolve_value(parts[1].strip(), ctx)
                if op == "==": return left == right
                if op == "!=": return left != right
                try:
                    if op == ">": return float(left) > float(right)
                    if op == "<": return float(left) < float(right)
                    if op == ">=": return float(left) >= float(right)
                    if op == "<=": return float(left) <= float(right)
                except (ValueError, TypeError):
                    return False

        # Handle "and" / "or"
        if " and " in expr:
            parts = expr.split(" and ", 1)
            return self._eval_condition(parts[0], ctx) and self._eval_condition(parts[1], ctx)
        if " or " in expr:
            parts = expr.split(" or ", 1)
            return self._eval_condition(parts[0], ctx) or self._eval_condition(parts[1], ctx)

        # Simple truthiness
        value = self._resolve_value(expr, ctx)
        return bool(value)

    def _resolve_value(self, expr: str, ctx: TemplateContext):
        expr = expr.strip()
        # String literal
        if (expr.startswith('"') and expr.endswith('"')) or (expr.startswith("'") and expr.endswith("'")):
            return expr[1:-1]
        # Numeric
        try:
            return int(expr)
        except ValueError:
            try:
                return float(expr)
            except ValueError:
                pass
        # Boolean
        if expr == "true" or expr == "True":
            return True
        if expr == "false" or expr == "False":
            return False
        if expr == "none" or expr == "None":
            return None
        # Variable lookup
        return ctx.get(expr)

    def summary(self) -> dict:
        return {
            "templates_registered": len(self.templates),
            "total_renders": self.render_count,
            "errors": self.error_count,
        }


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    engine = TemplateEngine()

    # ---- Variable substitution ----
    result = engine.render("Hello {{ name }}!", {"name": "AXAR"})
    assert result == "Hello AXAR!", f"Got: {result}"

    # ---- Missing variable ----
    result = engine.render("Hello {{ missing }}!")
    assert result == "Hello !", f"Got: {result}"

    # ---- Dot notation ----
    result = engine.render("{{ user.name }}", {"user": {"name": "Alice"}})
    assert result == "Alice", f"Got: {result}"

    # ---- Filters ----
    result = engine.render("{{ name|upper }}", {"name": "hello"})
    assert result == "HELLO"

    result = engine.render("{{ name|lower }}", {"name": "HELLO"})
    assert result == "hello"

    result = engine.render("{{ name|title }}", {"name": "hello world"})
    assert result == "Hello World"

    result = engine.render("{{ text|truncate:10 }}", {"text": "A very long string here"})
    assert len(result) <= 13  # 10 + "..."

    # ---- If/else ----
    result = engine.render("{% if show %}YES{% else %}NO{% endif %}", {"show": True})
    assert result == "YES"

    result = engine.render("{% if show %}YES{% else %}NO{% endif %}", {"show": False})
    assert result == "NO"

    # ---- If comparisons ----
    result = engine.render("{% if x == 5 %}FIVE{% endif %}", {"x": 5})
    assert result == "FIVE"

    result = engine.render("{% if x > 3 %}BIG{% endif %}", {"x": 10})
    assert result == "BIG"

    # ---- Elif ----
    tpl = "{% if x == 1 %}ONE{% elif x == 2 %}TWO{% else %}OTHER{% endif %}"
    assert engine.render(tpl, {"x": 1}) == "ONE"
    assert engine.render(tpl, {"x": 2}) == "TWO"
    assert engine.render(tpl, {"x": 99}) == "OTHER"

    # ---- Not condition ----
    result = engine.render("{% if not empty %}HAS{% endif %}", {"empty": False})
    assert result == "HAS"

    # ---- For loop ----
    result = engine.render("{% for item in items %}{{ item }} {% endfor %}", {"items": ["a", "b", "c"]})
    assert "a" in result and "b" in result and "c" in result

    # ---- Loop variables ----
    result = engine.render("{% for x in items %}{{ loop.index1 }}{% endfor %}", {"items": [1, 2, 3]})
    assert "1" in result and "2" in result and "3" in result

    # ---- Nested structures ----
    tpl = "{% for user in users %}{{ user.name }} {% endfor %}"
    result = engine.render(tpl, {"users": [{"name": "Alice"}, {"name": "Bob"}]})
    assert "Alice" in result and "Bob" in result

    # ---- Comments ----
    result = engine.render("before{# this is hidden #}after")
    assert result == "beforeafter"

    # ---- Named templates ----
    engine.register("header", "=== {{ title }} ===")
    result = engine.render_named("header", {"title": "Test"})
    assert result == "=== Test ==="

    # ---- Include ----
    engine.register("footer", "-- End --")
    result = engine.render("Content{% include 'footer' %}")
    assert "End" in result

    # ---- Context scoping ----
    ctx = TemplateContext({"a": 1})
    child = ctx.child({"b": 2})
    assert child.get("a") == 1  # Inherited
    assert child.get("b") == 2  # Own
    assert ctx.get("b") is None  # Not in parent

    # ---- Custom filter ----
    ctx2 = TemplateContext()
    ctx2.register_filter("double", lambda v: str(v) * 2)
    assert ctx2.apply_filter("hi", "double") == "hihi"

    # ---- Summary ----
    s = engine.summary()
    assert s["total_renders"] > 0
    assert s["templates_registered"] >= 2

    # ---- And/Or conditions ----
    result = engine.render("{% if a and b %}BOTH{% endif %}", {"a": True, "b": True})
    assert result == "BOTH"

    result = engine.render("{% if a or b %}ONE{% endif %}", {"a": False, "b": True})
    assert result == "ONE"

    print("All Python template engine tests passed!")


if __name__ == "__main__":
    _run_tests()
