"""
AXAR Python AST Visitor — Abstract syntax tree analysis and transformation
From PRD.md: "Deep code analysis with AST-level intelligence"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional, Callable


# ============================================================================
# AST Node Types
# ============================================================================

class NodeKind(Enum):
    MODULE = "module"
    FUNCTION = "function"
    CLASS = "class"
    METHOD = "method"
    VARIABLE = "variable"
    ASSIGNMENT = "assignment"
    IF_STMT = "if"
    FOR_LOOP = "for"
    WHILE_LOOP = "while"
    RETURN = "return"
    IMPORT = "import"
    CALL = "call"
    BINARY_OP = "binary_op"
    UNARY_OP = "unary_op"
    LITERAL = "literal"
    IDENTIFIER = "identifier"
    ATTRIBUTE = "attribute"
    SUBSCRIPT = "subscript"
    LIST_EXPR = "list"
    DICT_EXPR = "dict"
    TUPLE_EXPR = "tuple"
    SET_EXPR = "set"
    LAMBDA = "lambda"
    COMPREHENSION = "comprehension"
    TRY_EXCEPT = "try_except"
    WITH_STMT = "with"
    YIELD = "yield"
    ASSERT = "assert"
    RAISE = "raise"
    PASS = "pass"
    BREAK = "break"
    CONTINUE = "continue"
    DECORATOR = "decorator"
    COMMENT = "comment"
    DOCSTRING = "docstring"
    EXPRESSION = "expression"


# ============================================================================
# AST Node
# ============================================================================

@dataclass
class ASTNode:
    kind: NodeKind
    name: str = ""
    value: str = ""
    line: int = 0
    column: int = 0
    end_line: int = 0
    children: list = field(default_factory=list)
    parent: Optional['ASTNode'] = None
    metadata: dict = field(default_factory=dict)

    @property
    def depth(self) -> int:
        d = 0
        node = self.parent
        while node:
            d += 1
            node = node.parent
        return d

    @property
    def span(self) -> int:
        return max(0, self.end_line - self.line + 1) if self.end_line else 1

    @property
    def child_count(self) -> int:
        return len(self.children)

    @property
    def is_leaf(self) -> bool:
        return len(self.children) == 0

    @property
    def is_root(self) -> bool:
        return self.parent is None

    def add_child(self, child: 'ASTNode') -> 'ASTNode':
        child.parent = self
        self.children.append(child)
        return child

    def remove_child(self, child: 'ASTNode') -> bool:
        if child in self.children:
            self.children.remove(child)
            child.parent = None
            return True
        return False

    def find_by_kind(self, kind: NodeKind) -> list:
        results = []
        if self.kind == kind:
            results.append(self)
        for child in self.children:
            results.extend(child.find_by_kind(kind))
        return results

    def find_by_name(self, name: str) -> list:
        results = []
        if self.name == name:
            results.append(self)
        for child in self.children:
            results.extend(child.find_by_name(name))
        return results

    def descendants(self) -> list:
        result = []
        for child in self.children:
            result.append(child)
            result.extend(child.descendants())
        return result

    def ancestors(self) -> list:
        result = []
        node = self.parent
        while node:
            result.append(node)
            node = node.parent
        return result

    def path(self) -> str:
        parts = []
        node = self
        while node:
            parts.insert(0, f"{node.kind.value}:{node.name}" if node.name else node.kind.value)
            node = node.parent
        return " > ".join(parts)

    def clone(self) -> 'ASTNode':
        new_node = ASTNode(
            kind=self.kind, name=self.name, value=self.value,
            line=self.line, column=self.column, end_line=self.end_line,
            metadata=dict(self.metadata)
        )
        for child in self.children:
            new_node.add_child(child.clone())
        return new_node

    def __repr__(self):
        name = f" '{self.name}'" if self.name else ""
        return f"<{self.kind.value}{name} L{self.line}>"


# ============================================================================
# Visitor — Walk the AST with callbacks
# ============================================================================

class ASTVisitor:
    def __init__(self):
        self._enter_handlers: dict = {}
        self._exit_handlers: dict = {}
        self._generic_enter: Optional[Callable] = None
        self._generic_exit: Optional[Callable] = None
        self.depth = 0
        self.visited = 0

    def on_enter(self, kind: NodeKind, handler: Callable):
        self._enter_handlers[kind] = handler
        return self

    def on_exit(self, kind: NodeKind, handler: Callable):
        self._exit_handlers[kind] = handler
        return self

    def on_any_enter(self, handler: Callable):
        self._generic_enter = handler
        return self

    def on_any_exit(self, handler: Callable):
        self._generic_exit = handler
        return self

    def visit(self, node: ASTNode):
        self.visited += 1
        self.depth += 1

        # Generic enter
        if self._generic_enter:
            self._generic_enter(node, self.depth)

        # Specific enter
        if node.kind in self._enter_handlers:
            self._enter_handlers[node.kind](node, self.depth)

        # Visit children
        for child in node.children:
            self.visit(child)

        # Specific exit
        if node.kind in self._exit_handlers:
            self._exit_handlers[node.kind](node, self.depth)

        # Generic exit
        if self._generic_exit:
            self._generic_exit(node, self.depth)

        self.depth -= 1

    def reset(self):
        self.depth = 0
        self.visited = 0


# ============================================================================
# Analyzer — Compute metrics from AST
# ============================================================================

class ASTAnalyzer:
    def __init__(self, root: ASTNode):
        self.root = root

    def complexity(self) -> int:
        score = 0
        branching = {NodeKind.IF_STMT, NodeKind.FOR_LOOP, NodeKind.WHILE_LOOP,
                     NodeKind.TRY_EXCEPT, NodeKind.COMPREHENSION}
        for node in self.root.descendants():
            if node.kind in branching:
                score += 1
            if node.kind == NodeKind.BINARY_OP and node.value in ("and", "or"):
                score += 1
        return score + 1  # Base complexity

    def function_count(self) -> int:
        return len(self.root.find_by_kind(NodeKind.FUNCTION))

    def class_count(self) -> int:
        return len(self.root.find_by_kind(NodeKind.CLASS))

    def import_count(self) -> int:
        return len(self.root.find_by_kind(NodeKind.IMPORT))

    def max_depth(self) -> int:
        return max((n.depth for n in self.root.descendants()), default=0)

    def max_nesting(self) -> int:
        nesting = {NodeKind.IF_STMT, NodeKind.FOR_LOOP, NodeKind.WHILE_LOOP,
                   NodeKind.TRY_EXCEPT, NodeKind.WITH_STMT}
        depths = [n.depth for n in self.root.descendants() if n.kind in nesting]
        return max(depths, default=0)

    def node_count(self) -> int:
        return len(self.root.descendants()) + 1

    def leaf_count(self) -> int:
        return sum(1 for n in self.root.descendants() if n.is_leaf)

    def comment_ratio(self) -> float:
        total = self.node_count()
        comments = len(self.root.find_by_kind(NodeKind.COMMENT))
        docstrings = len(self.root.find_by_kind(NodeKind.DOCSTRING))
        if total == 0:
            return 0.0
        return (comments + docstrings) / total

    def largest_function(self) -> Optional[ASTNode]:
        functions = self.root.find_by_kind(NodeKind.FUNCTION)
        if not functions:
            return None
        return max(functions, key=lambda f: f.span)

    def unused_imports(self, used_names: set) -> list:
        imports = self.root.find_by_kind(NodeKind.IMPORT)
        return [imp for imp in imports if imp.name not in used_names]

    def summary(self) -> dict:
        return {
            "total_nodes": self.node_count(),
            "functions": self.function_count(),
            "classes": self.class_count(),
            "imports": self.import_count(),
            "complexity": self.complexity(),
            "max_depth": self.max_depth(),
            "max_nesting": self.max_nesting(),
            "leaf_nodes": self.leaf_count(),
            "comment_ratio": round(self.comment_ratio(), 3),
        }


# ============================================================================
# Transformer — Modify AST nodes
# ============================================================================

class ASTTransformer:
    def __init__(self):
        self._transforms: dict = {}
        self.transformed_count = 0

    def register(self, kind: NodeKind, transform: Callable):
        self._transforms[kind] = transform
        return self

    def apply(self, node: ASTNode) -> ASTNode:
        # Apply transform to current node
        if node.kind in self._transforms:
            node = self._transforms[node.kind](node)
            self.transformed_count += 1

        # Apply to children
        new_children = []
        for child in node.children:
            transformed = self.apply(child)
            if transformed is not None:
                new_children.append(transformed)
        node.children = new_children

        return node


# ============================================================================
# Report
# ============================================================================

def format_ast_report(analyzer: ASTAnalyzer) -> str:
    stats = analyzer.summary()
    lines = []
    lines.append("═" * 50)
    lines.append("         AXAR AST ANALYSIS REPORT")
    lines.append("═" * 50)
    lines.append("")
    lines.append(f"  Nodes:       {stats['total_nodes']}")
    lines.append(f"  Functions:   {stats['functions']}")
    lines.append(f"  Classes:     {stats['classes']}")
    lines.append(f"  Imports:     {stats['imports']}")
    lines.append(f"  Complexity:  {stats['complexity']}")
    lines.append(f"  Max Depth:   {stats['max_depth']}")
    lines.append(f"  Max Nesting: {stats['max_nesting']}")
    lines.append(f"  Leaf Nodes:  {stats['leaf_nodes']}")
    lines.append(f"  Comment %:   {stats['comment_ratio']:.1%}")
    lines.append("")

    # Grade
    cx = stats['complexity']
    if cx <= 5:
        grade = "A — Excellent"
    elif cx <= 10:
        grade = "B — Good"
    elif cx <= 20:
        grade = "C — Moderate"
    else:
        grade = "D — Complex"
    lines.append(f"  Grade:       {grade}")

    # Largest function
    largest = analyzer.largest_function()
    if largest:
        lines.append(f"  Largest Fn:  {largest.name} ({largest.span} lines)")

    lines.append("")
    lines.append("═" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Node basics
    root = ASTNode(NodeKind.MODULE, "main", line=1)
    assert root.kind == NodeKind.MODULE
    assert root.name == "main"
    assert root.is_root
    assert root.is_leaf
    assert root.depth == 0

    # Children
    func = root.add_child(ASTNode(NodeKind.FUNCTION, "add", line=2, end_line=10))
    assert func.parent == root
    assert not root.is_leaf
    assert root.child_count == 1
    assert func.depth == 1
    assert func.span == 9

    # Nested children
    if_node = func.add_child(ASTNode(NodeKind.IF_STMT, line=3))
    ret = if_node.add_child(ASTNode(NodeKind.RETURN, value="x + y", line=4))
    assert ret.depth == 3
    assert len(root.descendants()) == 3

    # Find by kind
    funcs = root.find_by_kind(NodeKind.FUNCTION)
    assert len(funcs) == 1
    assert funcs[0].name == "add"

    ifs = root.find_by_kind(NodeKind.IF_STMT)
    assert len(ifs) == 1

    # Find by name
    found = root.find_by_name("add")
    assert len(found) == 1

    # Ancestors
    ancestors = ret.ancestors()
    assert len(ancestors) == 3
    assert ancestors[0] == if_node
    assert ancestors[1] == func
    assert ancestors[2] == root

    # Path
    path = ret.path()
    assert "module" in path
    assert "return" in path

    # Clone
    cloned = root.clone()
    assert cloned.kind == NodeKind.MODULE
    assert cloned.child_count == 1
    assert cloned.children[0].name == "add"
    assert cloned is not root

    # Remove child
    root.add_child(ASTNode(NodeKind.COMMENT, value="# test"))
    assert root.child_count == 2
    root.remove_child(root.children[1])
    assert root.child_count == 1

    # Visitor
    visited_kinds = []
    visitor = ASTVisitor()
    visitor.on_any_enter(lambda node, depth: visited_kinds.append(node.kind))
    visitor.visit(root)
    assert len(visited_kinds) == 4  # module, function, if, return
    assert visitor.visited == 4

    # Specific handler
    func_names = []
    v2 = ASTVisitor()
    v2.on_enter(NodeKind.FUNCTION, lambda n, d: func_names.append(n.name))
    v2.visit(root)
    assert func_names == ["add"]

    # Analyzer
    # Build a richer tree
    mod = ASTNode(NodeKind.MODULE, "test_module", line=1)
    imp1 = mod.add_child(ASTNode(NodeKind.IMPORT, "os", line=1))
    imp2 = mod.add_child(ASTNode(NodeKind.IMPORT, "sys", line=2))
    cls = mod.add_child(ASTNode(NodeKind.CLASS, "Calculator", line=4, end_line=30))
    m1 = cls.add_child(ASTNode(NodeKind.METHOD, "__init__", line=5, end_line=8))
    m2 = cls.add_child(ASTNode(NodeKind.METHOD, "compute", line=10, end_line=25))
    for_loop = m2.add_child(ASTNode(NodeKind.FOR_LOOP, line=12))
    if_inner = for_loop.add_child(ASTNode(NodeKind.IF_STMT, line=13))
    doc = cls.add_child(ASTNode(NodeKind.DOCSTRING, value="Calculator class", line=4))
    fn = mod.add_child(ASTNode(NodeKind.FUNCTION, "main", line=32, end_line=50))
    fn.add_child(ASTNode(NodeKind.IF_STMT, line=35))
    fn.add_child(ASTNode(NodeKind.RETURN, line=40))

    analyzer = ASTAnalyzer(mod)
    assert analyzer.function_count() == 1
    assert analyzer.class_count() == 1
    assert analyzer.import_count() == 2
    assert analyzer.complexity() >= 3  # for + if + if
    assert analyzer.node_count() > 10
    assert analyzer.max_depth() > 2
    assert analyzer.leaf_count() > 3

    # Summary
    summary = analyzer.summary()
    assert "total_nodes" in summary
    assert "complexity" in summary
    assert "functions" in summary

    # Largest function
    largest = analyzer.largest_function()
    assert largest is not None
    assert largest.name == "main"

    # Unused imports
    unused = analyzer.unused_imports({"os"})
    assert any(u.name == "sys" for u in unused)

    # Comment ratio (1 docstring out of many nodes)
    ratio = analyzer.comment_ratio()
    assert 0 <= ratio <= 1

    # Transformer
    transformer = ASTTransformer()
    transformer.register(NodeKind.COMMENT, lambda n: None)  # Remove comments

    test_tree = ASTNode(NodeKind.MODULE, "t")
    test_tree.add_child(ASTNode(NodeKind.FUNCTION, "fn"))
    test_tree.add_child(ASTNode(NodeKind.COMMENT, value="# remove me"))
    assert test_tree.child_count == 2
    transformed = transformer.apply(test_tree)
    assert len(transformed.children) == 1  # Comment removed

    # Report
    report = format_ast_report(analyzer)
    assert "AST ANALYSIS" in report
    assert "Complexity" in report

    # NodeKind enum
    assert NodeKind.FUNCTION.value == "function"
    assert NodeKind.CLASS.value == "class"

    print("All Python AST visitor tests passed!")


if __name__ == "__main__":
    _run_tests()
