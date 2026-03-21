"""
AXAR Python Type Checker — Static type analysis and inference engine
From PRD.md: "Code intelligence with type analysis and inference"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Optional


# ============================================================================
# Type System — Core types
# ============================================================================

class TypeKind(Enum):
    INT = "int"
    FLOAT = "float"
    STRING = "str"
    BOOL = "bool"
    NONE = "None"
    LIST = "list"
    DICT = "dict"
    TUPLE = "tuple"
    SET = "set"
    FUNCTION = "function"
    CLASS = "class"
    UNION = "union"
    OPTIONAL = "optional"
    ANY = "Any"
    UNKNOWN = "unknown"
    GENERIC = "generic"
    CALLABLE = "callable"
    ITERATOR = "iterator"


@dataclass
class TypeInfo:
    kind: TypeKind
    name: str = ""
    params: list = field(default_factory=list)
    return_type: Optional['TypeInfo'] = None
    is_nullable: bool = False
    is_generic: bool = False
    generic_var: str = ""
    source: str = ""

    @property
    def is_primitive(self) -> bool:
        return self.kind in (TypeKind.INT, TypeKind.FLOAT, TypeKind.STRING,
                            TypeKind.BOOL, TypeKind.NONE)

    @property
    def is_collection(self) -> bool:
        return self.kind in (TypeKind.LIST, TypeKind.DICT, TypeKind.TUPLE,
                            TypeKind.SET)

    @property
    def is_callable(self) -> bool:
        return self.kind in (TypeKind.FUNCTION, TypeKind.CALLABLE)

    def display(self) -> str:
        if self.kind == TypeKind.LIST:
            inner = self.params[0].display() if self.params else "Any"
            return f"list[{inner}]"
        if self.kind == TypeKind.DICT:
            k = self.params[0].display() if len(self.params) > 0 else "Any"
            v = self.params[1].display() if len(self.params) > 1 else "Any"
            return f"dict[{k}, {v}]"
        if self.kind == TypeKind.TUPLE:
            inner = ", ".join(p.display() for p in self.params)
            return f"tuple[{inner}]"
        if self.kind == TypeKind.SET:
            inner = self.params[0].display() if self.params else "Any"
            return f"set[{inner}]"
        if self.kind == TypeKind.OPTIONAL:
            inner = self.params[0].display() if self.params else "Any"
            return f"Optional[{inner}]"
        if self.kind == TypeKind.UNION:
            inner = " | ".join(p.display() for p in self.params)
            return inner
        if self.kind == TypeKind.FUNCTION:
            args = ", ".join(p.display() for p in self.params)
            ret = self.return_type.display() if self.return_type else "None"
            return f"({args}) -> {ret}"
        if self.kind == TypeKind.GENERIC:
            return self.generic_var or "T"
        return self.kind.value

    def is_assignable_from(self, other: 'TypeInfo') -> bool:
        if self.kind == TypeKind.ANY or other.kind == TypeKind.ANY:
            return True
        if self.kind == TypeKind.UNKNOWN or other.kind == TypeKind.UNKNOWN:
            return True
        if self.kind == other.kind:
            return True
        if self.kind == TypeKind.FLOAT and other.kind == TypeKind.INT:
            return True
        if self.kind == TypeKind.OPTIONAL:
            if other.kind == TypeKind.NONE:
                return True
            if self.params:
                return self.params[0].is_assignable_from(other)
        if self.kind == TypeKind.UNION:
            return any(p.is_assignable_from(other) for p in self.params)
        return False


# ============================================================================
# Type Factory — Convenience constructors
# ============================================================================

class Types:
    @staticmethod
    def int_type() -> TypeInfo:
        return TypeInfo(TypeKind.INT, "int")

    @staticmethod
    def float_type() -> TypeInfo:
        return TypeInfo(TypeKind.FLOAT, "float")

    @staticmethod
    def string_type() -> TypeInfo:
        return TypeInfo(TypeKind.STRING, "str")

    @staticmethod
    def bool_type() -> TypeInfo:
        return TypeInfo(TypeKind.BOOL, "bool")

    @staticmethod
    def none_type() -> TypeInfo:
        return TypeInfo(TypeKind.NONE, "None")

    @staticmethod
    def any_type() -> TypeInfo:
        return TypeInfo(TypeKind.ANY, "Any")

    @staticmethod
    def unknown_type() -> TypeInfo:
        return TypeInfo(TypeKind.UNKNOWN, "unknown")

    @staticmethod
    def list_of(inner: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.LIST, "list", params=[inner])

    @staticmethod
    def dict_of(key: TypeInfo, value: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.DICT, "dict", params=[key, value])

    @staticmethod
    def tuple_of(*types: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.TUPLE, "tuple", params=list(types))

    @staticmethod
    def set_of(inner: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.SET, "set", params=[inner])

    @staticmethod
    def optional(inner: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.OPTIONAL, "Optional", params=[inner], is_nullable=True)

    @staticmethod
    def union(*types: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.UNION, "Union", params=list(types))

    @staticmethod
    def function(params: list, return_type: TypeInfo) -> TypeInfo:
        return TypeInfo(TypeKind.FUNCTION, "function", params=params, return_type=return_type)

    @staticmethod
    def generic(var: str) -> TypeInfo:
        return TypeInfo(TypeKind.GENERIC, var, is_generic=True, generic_var=var)


# ============================================================================
# Type Inference Engine
# ============================================================================

class TypeInferenceError:
    def __init__(self, message: str, line: int = 0, column: int = 0, severity: str = "error"):
        self.message = message
        self.line = line
        self.column = column
        self.severity = severity

    def __str__(self):
        loc = f":{self.line}" if self.line else ""
        return f"[{self.severity.upper()}]{loc} {self.message}"


class TypeEnvironment:
    def __init__(self, parent=None):
        self.bindings: dict[str, TypeInfo] = {}
        self.parent: Optional[TypeEnvironment] = parent

    def define(self, name: str, type_info: TypeInfo):
        self.bindings[name] = type_info

    def lookup(self, name: str) -> Optional[TypeInfo]:
        if name in self.bindings:
            return self.bindings[name]
        if self.parent:
            return self.parent.lookup(name)
        return None

    def has(self, name: str) -> bool:
        return self.lookup(name) is not None

    def all_bindings(self) -> dict[str, TypeInfo]:
        result = {}
        if self.parent:
            result.update(self.parent.all_bindings())
        result.update(self.bindings)
        return result

    def child(self) -> 'TypeEnvironment':
        return TypeEnvironment(parent=self)


class TypeChecker:
    def __init__(self):
        self.env = TypeEnvironment()
        self.errors: list[TypeInferenceError] = []
        self.warnings: list[TypeInferenceError] = []
        self._setup_builtins()

    def _setup_builtins(self):
        self.env.define("print", Types.function([Types.any_type()], Types.none_type()))
        self.env.define("len", Types.function([Types.any_type()], Types.int_type()))
        self.env.define("range", Types.function([Types.int_type()], Types.list_of(Types.int_type())))
        self.env.define("str", Types.function([Types.any_type()], Types.string_type()))
        self.env.define("int", Types.function([Types.any_type()], Types.int_type()))
        self.env.define("float", Types.function([Types.any_type()], Types.float_type()))
        self.env.define("bool", Types.function([Types.any_type()], Types.bool_type()))
        self.env.define("list", Types.function([], Types.list_of(Types.any_type())))
        self.env.define("dict", Types.function([], Types.dict_of(Types.any_type(), Types.any_type())))
        self.env.define("set", Types.function([], Types.set_of(Types.any_type())))
        self.env.define("type", Types.function([Types.any_type()], Types.string_type()))
        self.env.define("isinstance", Types.function([Types.any_type(), Types.any_type()], Types.bool_type()))
        self.env.define("enumerate", Types.function([Types.any_type()],
            Types.list_of(Types.tuple_of(Types.int_type(), Types.any_type()))))
        self.env.define("zip", Types.function([Types.any_type()], Types.list_of(Types.any_type())))
        self.env.define("map", Types.function([Types.any_type(), Types.any_type()], Types.list_of(Types.any_type())))
        self.env.define("filter", Types.function([Types.any_type(), Types.any_type()], Types.list_of(Types.any_type())))
        self.env.define("sorted", Types.function([Types.any_type()], Types.list_of(Types.any_type())))
        self.env.define("reversed", Types.function([Types.any_type()], Types.list_of(Types.any_type())))
        self.env.define("min", Types.function([Types.any_type()], Types.any_type()))
        self.env.define("max", Types.function([Types.any_type()], Types.any_type()))
        self.env.define("sum", Types.function([Types.any_type()], Types.int_type()))
        self.env.define("abs", Types.function([Types.any_type()], Types.float_type()))
        self.env.define("round", Types.function([Types.float_type()], Types.int_type()))
        self.env.define("hex", Types.function([Types.int_type()], Types.string_type()))
        self.env.define("oct", Types.function([Types.int_type()], Types.string_type()))
        self.env.define("bin", Types.function([Types.int_type()], Types.string_type()))
        self.env.define("ord", Types.function([Types.string_type()], Types.int_type()))
        self.env.define("chr", Types.function([Types.int_type()], Types.string_type()))
        self.env.define("hash", Types.function([Types.any_type()], Types.int_type()))
        self.env.define("id", Types.function([Types.any_type()], Types.int_type()))
        self.env.define("input", Types.function([Types.string_type()], Types.string_type()))
        self.env.define("open", Types.function([Types.string_type()], Types.any_type()))

    def infer_literal(self, value) -> TypeInfo:
        if isinstance(value, bool):
            return Types.bool_type()
        if isinstance(value, int):
            return Types.int_type()
        if isinstance(value, float):
            return Types.float_type()
        if isinstance(value, str):
            return Types.string_type()
        if value is None:
            return Types.none_type()
        if isinstance(value, list):
            if not value:
                return Types.list_of(Types.any_type())
            elem_type = self.infer_literal(value[0])
            return Types.list_of(elem_type)
        if isinstance(value, dict):
            if not value:
                return Types.dict_of(Types.any_type(), Types.any_type())
            k, v = next(iter(value.items()))
            return Types.dict_of(self.infer_literal(k), self.infer_literal(v))
        if isinstance(value, tuple):
            return Types.tuple_of(*(self.infer_literal(v) for v in value))
        if isinstance(value, set):
            if not value:
                return Types.set_of(Types.any_type())
            return Types.set_of(self.infer_literal(next(iter(value))))
        return Types.unknown_type()

    def check_assignment(self, name: str, value_type: TypeInfo, declared_type: Optional[TypeInfo] = None, line: int = 0):
        if declared_type:
            if not declared_type.is_assignable_from(value_type):
                self.errors.append(TypeInferenceError(
                    f"Cannot assign '{value_type.display()}' to '{name}: {declared_type.display()}'",
                    line=line))
            self.env.define(name, declared_type)
        else:
            self.env.define(name, value_type)

    def check_binary_op(self, op: str, left: TypeInfo, right: TypeInfo, line: int = 0) -> TypeInfo:
        if op in ("+", "-", "*", "/", "//", "%", "**"):
            if left.kind == TypeKind.INT and right.kind == TypeKind.INT:
                return Types.float_type() if op == "/" else Types.int_type()
            if left.kind in (TypeKind.INT, TypeKind.FLOAT) and right.kind in (TypeKind.INT, TypeKind.FLOAT):
                return Types.float_type()
            if op == "+" and left.kind == TypeKind.STRING and right.kind == TypeKind.STRING:
                return Types.string_type()
            if op == "+" and left.kind == TypeKind.LIST and right.kind == TypeKind.LIST:
                return left
            if op == "*" and left.kind == TypeKind.STRING and right.kind == TypeKind.INT:
                return Types.string_type()
            if op == "*" and left.kind == TypeKind.LIST and right.kind == TypeKind.INT:
                return left
            if left.kind == TypeKind.ANY or right.kind == TypeKind.ANY:
                return Types.any_type()
            self.errors.append(TypeInferenceError(
                f"Unsupported operand types for '{op}': '{left.display()}' and '{right.display()}'",
                line=line))
            return Types.unknown_type()
        if op in ("==", "!=", "<", ">", "<=", ">=", "is", "is not", "in", "not in"):
            return Types.bool_type()
        if op in ("and", "or"):
            return left
        if op in ("&", "|", "^", "<<", ">>"):
            if left.kind == TypeKind.INT and right.kind == TypeKind.INT:
                return Types.int_type()
            if left.kind == TypeKind.SET and right.kind == TypeKind.SET:
                return left
        return Types.unknown_type()

    def check_function_call(self, func_name: str, arg_types: list, line: int = 0) -> TypeInfo:
        func_type = self.env.lookup(func_name)
        if func_type is None:
            self.errors.append(TypeInferenceError(
                f"Undefined function '{func_name}'", line=line))
            return Types.unknown_type()
        if not func_type.is_callable:
            self.errors.append(TypeInferenceError(
                f"'{func_name}' is not callable (type: {func_type.display()})", line=line))
            return Types.unknown_type()
        return func_type.return_type or Types.none_type()

    def define_function(self, name: str, param_types: list, return_type: TypeInfo):
        self.env.define(name, Types.function(param_types, return_type))

    def get_stats(self) -> dict:
        bindings = self.env.all_bindings()
        return {
            "total_bindings": len(bindings),
            "errors": len(self.errors),
            "warnings": len(self.warnings),
            "functions": sum(1 for t in bindings.values() if t.is_callable),
            "primitives": sum(1 for t in bindings.values() if t.is_primitive),
            "collections": sum(1 for t in bindings.values() if t.is_collection),
        }

    def format_report(self) -> str:
        stats = self.get_stats()
        lines = []
        lines.append("═" * 50)
        lines.append("        AXAR TYPE CHECKER REPORT")
        lines.append("═" * 50)
        lines.append("")
        lines.append(f"  Bindings:    {stats['total_bindings']}")
        lines.append(f"  Functions:   {stats['functions']}")
        lines.append(f"  Primitives:  {stats['primitives']}")
        lines.append(f"  Collections: {stats['collections']}")
        lines.append(f"  Errors:      {stats['errors']}")
        lines.append(f"  Warnings:    {stats['warnings']}")
        lines.append("")
        if self.errors:
            lines.append("  ── Errors ──────────────────────────────")
            for err in self.errors[:20]:
                lines.append(f"  ❌ {err}")
            lines.append("")
        if self.warnings:
            lines.append("  ── Warnings ────────────────────────────")
            for warn in self.warnings[:10]:
                lines.append(f"  ⚠️  {warn}")
        lines.append("═" * 50)
        return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # TypeKind
    assert TypeKind.INT.value == "int"
    assert TypeKind.FUNCTION.value == "function"

    # TypeInfo basics
    t = Types.int_type()
    assert t.kind == TypeKind.INT
    assert t.is_primitive
    assert not t.is_collection
    assert not t.is_callable
    assert t.display() == "int"

    # Collections
    lst = Types.list_of(Types.string_type())
    assert lst.is_collection
    assert lst.display() == "list[str]"

    dct = Types.dict_of(Types.string_type(), Types.int_type())
    assert dct.display() == "dict[str, int]"

    tup = Types.tuple_of(Types.int_type(), Types.string_type())
    assert tup.display() == "tuple[int, str]"

    st = Types.set_of(Types.float_type())
    assert st.display() == "set[float]"

    # Optional
    opt = Types.optional(Types.string_type())
    assert opt.display() == "Optional[str]"
    assert opt.is_nullable

    # Union
    union = Types.union(Types.int_type(), Types.string_type())
    assert "int" in union.display() and "str" in union.display()

    # Function
    fn = Types.function([Types.int_type(), Types.string_type()], Types.bool_type())
    assert fn.is_callable
    assert fn.display() == "(int, str) -> bool"

    # Generic
    g = Types.generic("T")
    assert g.display() == "T"
    assert g.is_generic

    # Assignability
    assert Types.any_type().is_assignable_from(Types.int_type())
    assert Types.float_type().is_assignable_from(Types.int_type())
    assert not Types.int_type().is_assignable_from(Types.string_type())
    assert Types.optional(Types.int_type()).is_assignable_from(Types.none_type())
    assert Types.optional(Types.int_type()).is_assignable_from(Types.int_type())
    assert Types.union(Types.int_type(), Types.string_type()).is_assignable_from(Types.int_type())

    # TypeEnvironment
    env = TypeEnvironment()
    env.define("x", Types.int_type())
    assert env.has("x")
    assert env.lookup("x").kind == TypeKind.INT
    assert not env.has("y")

    child = env.child()
    child.define("y", Types.string_type())
    assert child.has("y")
    assert child.has("x")  # Inherited
    assert not env.has("y")  # Not in parent

    all_b = child.all_bindings()
    assert "x" in all_b and "y" in all_b

    # TypeChecker
    checker = TypeChecker()
    assert checker.env.has("print")
    assert checker.env.has("len")
    assert checker.env.has("range")

    # Literal inference
    assert checker.infer_literal(42).kind == TypeKind.INT
    assert checker.infer_literal(3.14).kind == TypeKind.FLOAT
    assert checker.infer_literal("hello").kind == TypeKind.STRING
    assert checker.infer_literal(True).kind == TypeKind.BOOL
    assert checker.infer_literal(None).kind == TypeKind.NONE
    assert checker.infer_literal([1, 2]).kind == TypeKind.LIST
    assert checker.infer_literal({"a": 1}).kind == TypeKind.DICT
    assert checker.infer_literal((1, "x")).kind == TypeKind.TUPLE
    assert checker.infer_literal({1, 2}).kind == TypeKind.SET
    assert checker.infer_literal([]).display() == "list[Any]"

    # Assignment checking
    checker.check_assignment("age", Types.int_type())
    assert checker.env.lookup("age").kind == TypeKind.INT

    checker.check_assignment("name", Types.int_type(), Types.string_type(), line=5)
    assert len(checker.errors) == 1  # Type mismatch

    # Binary ops
    assert checker.check_binary_op("+", Types.int_type(), Types.int_type()).kind == TypeKind.INT
    assert checker.check_binary_op("/", Types.int_type(), Types.int_type()).kind == TypeKind.FLOAT
    assert checker.check_binary_op("+", Types.float_type(), Types.int_type()).kind == TypeKind.FLOAT
    assert checker.check_binary_op("+", Types.string_type(), Types.string_type()).kind == TypeKind.STRING
    assert checker.check_binary_op("==", Types.int_type(), Types.int_type()).kind == TypeKind.BOOL
    assert checker.check_binary_op("*", Types.string_type(), Types.int_type()).kind == TypeKind.STRING

    # Function call
    ret = checker.check_function_call("len", [Types.string_type()])
    assert ret.kind == TypeKind.INT

    ret2 = checker.check_function_call("nonexistent", [])
    assert ret2.kind == TypeKind.UNKNOWN

    # Define custom function
    checker.define_function("add", [Types.int_type(), Types.int_type()], Types.int_type())
    ret3 = checker.check_function_call("add", [Types.int_type(), Types.int_type()])
    assert ret3.kind == TypeKind.INT

    # Stats
    stats = checker.get_stats()
    assert stats["total_bindings"] > 20
    assert stats["errors"] > 0

    # Report
    report = checker.format_report()
    assert "TYPE CHECKER" in report
    assert "Bindings" in report

    # TypeInferenceError
    err = TypeInferenceError("test error", line=10, severity="error")
    assert "test error" in str(err)
    assert ":10" in str(err)

    print("All Python type checker tests passed!")


if __name__ == "__main__":
    _run_tests()
