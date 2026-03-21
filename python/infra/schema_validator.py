"""
AXAR Python Schema Validator — Data structure validation with rich error reporting
From PRD.md: "Type-safe data validation for API and configuration inputs"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum, auto
from typing import Any, Callable, Optional


# ============================================================================
# Schema Types
# ============================================================================

class SchemaType(Enum):
    STRING = "string"
    INTEGER = "integer"
    FLOAT = "float"
    BOOLEAN = "boolean"
    LIST = "list"
    DICT = "dict"
    ANY = "any"
    ENUM = "enum"
    EMAIL = "email"
    URL = "url"
    UUID = "uuid"
    DATE = "date"
    TIMESTAMP = "timestamp"

    @property
    def python_type(self):
        mapping = {
            "string": str, "integer": int, "float": float,
            "boolean": bool, "list": list, "dict": dict,
        }
        return mapping.get(self.value)


# ============================================================================
# Validation Error
# ============================================================================

class ErrorSeverity(Enum):
    ERROR = "error"
    WARNING = "warning"
    INFO = "info"


@dataclass
class ValidationError:
    path: str
    message: str
    severity: ErrorSeverity = ErrorSeverity.ERROR
    value: Any = None
    expected: str = ""
    code: str = ""

    def __str__(self):
        icons = {"error": "🔴", "warning": "🟡", "info": "🔵"}
        icon = icons.get(self.severity.value, "⚪")
        return f"{icon} {self.path}: {self.message}"


# ============================================================================
# Field Schema
# ============================================================================

@dataclass
class FieldSchema:
    name: str
    schema_type: SchemaType
    required: bool = True
    default: Any = None
    description: str = ""
    min_value: Optional[float] = None
    max_value: Optional[float] = None
    min_length: Optional[int] = None
    max_length: Optional[int] = None
    pattern: Optional[str] = None
    enum_values: list = field(default_factory=list)
    item_schema: Optional['FieldSchema'] = None
    nested_schema: Optional['ObjectSchema'] = None
    validators: list = field(default_factory=list)
    deprecated: bool = False
    deprecated_msg: str = ""
    nullable: bool = False
    read_only: bool = False
    examples: list = field(default_factory=list)

    def add_validator(self, fn: Callable) -> 'FieldSchema':
        self.validators.append(fn)
        return self


# ============================================================================
# Object Schema
# ============================================================================

@dataclass
class ObjectSchema:
    name: str
    version: str = "1.0"
    description: str = ""
    fields: dict = field(default_factory=dict)
    strict: bool = False
    allow_unknown: bool = True

    def field(self, name: str, schema_type: SchemaType, **kwargs) -> 'ObjectSchema':
        self.fields[name] = FieldSchema(name=name, schema_type=schema_type, **kwargs)
        return self

    def string(self, name: str, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.STRING, **kw)

    def integer(self, name: str, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.INTEGER, **kw)

    def float_field(self, name: str, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.FLOAT, **kw)

    def boolean(self, name: str, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.BOOLEAN, **kw)

    def list_field(self, name: str, item_schema: Optional[FieldSchema] = None, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.LIST, item_schema=item_schema, **kw)

    def dict_field(self, name: str, nested: Optional['ObjectSchema'] = None, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.DICT, nested_schema=nested, **kw)

    def enum_field(self, name: str, values: list, **kw) -> 'ObjectSchema':
        return self.field(name, SchemaType.ENUM, enum_values=values, **kw)


# ============================================================================
# Schema Validator
# ============================================================================

class SchemaValidator:
    def __init__(self, schema: ObjectSchema):
        self.schema = schema
        self.errors: list = []
        self.warnings: list = []
        self.validated_count = 0

    def validate(self, data: dict) -> list:
        self.errors = []
        self.warnings = []
        self.validated_count += 1
        self._validate_object(data, self.schema, "")
        return self.errors + self.warnings

    def is_valid(self, data: dict) -> bool:
        self.validate(data)
        return len(self.errors) == 0

    def _validate_object(self, data: dict, schema: ObjectSchema, path: str):
        if not isinstance(data, dict):
            self._add_error(path or "root", "Expected object, got " + type(data).__name__)
            return

        # Check required fields
        for name, field_schema in schema.fields.items():
            full_path = f"{path}.{name}" if path else name
            if name not in data:
                if field_schema.required and field_schema.default is None:
                    self._add_error(full_path, "Required field is missing")
                continue
            self._validate_field(data[name], field_schema, full_path)

        # Check for unknown fields
        if not schema.allow_unknown:
            for key in data:
                if key not in schema.fields:
                    full_path = f"{path}.{key}" if path else key
                    self._add_warning(full_path, "Unknown field")

    def _validate_field(self, value: Any, field_schema: FieldSchema, path: str):
        # Deprecated warning
        if field_schema.deprecated:
            msg = field_schema.deprecated_msg or "This field is deprecated"
            self._add_warning(path, msg)

        # Nullable check
        if value is None:
            if field_schema.nullable:
                return
            else:
                self._add_error(path, "Field cannot be null")
                return

        # Type check
        st = field_schema.schema_type
        if st == SchemaType.ANY:
            pass
        elif st == SchemaType.STRING:
            if not isinstance(value, str):
                self._add_error(path, f"Expected string, got {type(value).__name__}")
                return
            self._validate_string(value, field_schema, path)
        elif st == SchemaType.INTEGER:
            if not isinstance(value, int) or isinstance(value, bool):
                self._add_error(path, f"Expected integer, got {type(value).__name__}")
                return
            self._validate_number(value, field_schema, path)
        elif st == SchemaType.FLOAT:
            if not isinstance(value, (int, float)):
                self._add_error(path, f"Expected number, got {type(value).__name__}")
                return
            self._validate_number(float(value), field_schema, path)
        elif st == SchemaType.BOOLEAN:
            if not isinstance(value, bool):
                self._add_error(path, f"Expected boolean, got {type(value).__name__}")
        elif st == SchemaType.LIST:
            if not isinstance(value, list):
                self._add_error(path, f"Expected list, got {type(value).__name__}")
                return
            self._validate_list(value, field_schema, path)
        elif st == SchemaType.DICT:
            if not isinstance(value, dict):
                self._add_error(path, f"Expected dict, got {type(value).__name__}")
                return
            if field_schema.nested_schema:
                self._validate_object(value, field_schema.nested_schema, path)
        elif st == SchemaType.ENUM:
            if value not in field_schema.enum_values:
                self._add_error(path, f"Invalid value. Allowed: {field_schema.enum_values}")
        elif st == SchemaType.EMAIL:
            if not isinstance(value, str) or "@" not in value or "." not in value.split("@")[-1]:
                self._add_error(path, "Invalid email format")
        elif st == SchemaType.URL:
            if not isinstance(value, str) or not (value.startswith("http://") or value.startswith("https://")):
                self._add_error(path, "Invalid URL format")

        # Custom validators
        for validator in field_schema.validators:
            err = validator(value)
            if err:
                self._add_error(path, str(err))

    def _validate_string(self, value: str, fs: FieldSchema, path: str):
        if fs.min_length is not None and len(value) < fs.min_length:
            self._add_error(path, f"Must be at least {fs.min_length} characters")
        if fs.max_length is not None and len(value) > fs.max_length:
            self._add_error(path, f"Must not exceed {fs.max_length} characters")
        if fs.pattern:
            import re
            if not re.match(fs.pattern, value):
                self._add_error(path, f"Does not match pattern: {fs.pattern}")

    def _validate_number(self, value: float, fs: FieldSchema, path: str):
        if fs.min_value is not None and value < fs.min_value:
            self._add_error(path, f"Must be >= {fs.min_value}")
        if fs.max_value is not None and value > fs.max_value:
            self._add_error(path, f"Must be <= {fs.max_value}")

    def _validate_list(self, value: list, fs: FieldSchema, path: str):
        if fs.min_length is not None and len(value) < fs.min_length:
            self._add_error(path, f"Must have at least {fs.min_length} items")
        if fs.max_length is not None and len(value) > fs.max_length:
            self._add_error(path, f"Must not exceed {fs.max_length} items")
        if fs.item_schema:
            for i, item in enumerate(value):
                self._validate_field(item, fs.item_schema, f"{path}[{i}]")

    def _add_error(self, path: str, message: str, value: Any = None):
        self.errors.append(ValidationError(path=path, message=message, value=value))

    def _add_warning(self, path: str, message: str, value: Any = None):
        self.warnings.append(ValidationError(
            path=path, message=message, severity=ErrorSeverity.WARNING, value=value
        ))

    def error_count(self) -> int: return len(self.errors)
    def warning_count(self) -> int: return len(self.warnings)

    def stats(self) -> dict:
        return {
            "schema": self.schema.name,
            "version": self.schema.version,
            "fields": len(self.schema.fields),
            "errors": self.error_count(),
            "warnings": self.warning_count(),
            "validated": self.validated_count,
        }


# ============================================================================
# Report
# ============================================================================

def format_validation_report(validator: SchemaValidator, data: dict) -> str:
    results = validator.validate(data)
    s = validator.stats()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR SCHEMA VALIDATION REPORT")
    lines.append("=" * 50)
    lines.append(f"  Schema:   {s['schema']} v{s['version']}")
    lines.append(f"  Fields:   {s['fields']}")
    lines.append(f"  Errors:   {s['errors']}")
    lines.append(f"  Warnings: {s['warnings']}")
    lines.append("")
    if not results:
        lines.append("  ✅ Data is valid!")
    else:
        for r in results:
            lines.append(f"  {r}")
    grade = "🟢 Valid" if s["errors"] == 0 else "🔴 Invalid"
    if s["errors"] == 0 and s["warnings"] > 0:
        grade = "🟡 Valid with warnings"
    lines.append(f"\n  Result: {grade}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Basic schema
    schema = ObjectSchema(name="User", version="1.0")
    schema.string("name", required=True, min_length=2, max_length=50)
    schema.integer("age", required=True, min_value=0, max_value=150)
    schema.string("email", required=True)
    schema.boolean("active", required=False, default=True)
    schema.enum_field("role", values=["admin", "user", "viewer"])

    v = SchemaValidator(schema)

    # Valid data
    assert v.is_valid({"name": "Alice", "age": 30, "email": "a@b.com", "role": "admin"})

    # Missing required
    errs = v.validate({"age": 25})
    assert any("name" in e.path for e in v.errors)

    # Wrong type
    v.validate({"name": 123, "age": 25, "email": "test@test.com", "role": "user"})
    assert v.error_count() > 0

    # Range violation
    v.validate({"name": "Bob", "age": -5, "email": "b@c.com", "role": "user"})
    assert any("age" in e.path for e in v.errors)

    # Enum violation
    v.validate({"name": "Eve", "age": 20, "email": "e@f.com", "role": "superadmin"})
    assert v.error_count() > 0

    # Min length
    v.validate({"name": "A", "age": 20, "email": "a@b.com", "role": "user"})
    assert any("2 characters" in e.message for e in v.errors)

    # Nested schema
    address_schema = ObjectSchema(name="Address")
    address_schema.string("street", required=True)
    address_schema.string("city", required=True)
    address_schema.string("zip", required=True, pattern=r"^\d{5}$")

    user_schema = ObjectSchema(name="UserFull")
    user_schema.string("name", required=True)
    user_schema.dict_field("address", nested=address_schema)

    v2 = SchemaValidator(user_schema)
    assert v2.is_valid({"name": "Alice", "address": {"street": "123 Main", "city": "NYC", "zip": "10001"}})

    v2.validate({"name": "Bob", "address": {"street": "456 Oak"}})
    assert v2.error_count() > 0  # missing city, zip

    # Pattern validation
    v2.validate({"name": "Eve", "address": {"street": "x", "city": "y", "zip": "abc"}})
    assert any("pattern" in e.message for e in v2.errors)

    # List validation
    list_schema = ObjectSchema(name="Tags")
    list_schema.list_field("tags", min_length=1, max_length=5,
                           item_schema=FieldSchema(name="tag", schema_type=SchemaType.STRING))

    v3 = SchemaValidator(list_schema)
    assert v3.is_valid({"tags": ["a", "b"]})
    v3.validate({"tags": []})
    assert v3.error_count() > 0

    v3.validate({"tags": [1, 2]})
    assert v3.error_count() > 0

    # Nullable
    null_schema = ObjectSchema(name="Nullable")
    null_schema.string("bio", required=True, nullable=True)
    v4 = SchemaValidator(null_schema)
    assert v4.is_valid({"bio": None})

    non_null_schema = ObjectSchema(name="NonNull")
    non_null_schema.string("bio", required=True, nullable=False)
    v5 = SchemaValidator(non_null_schema)
    v5.validate({"bio": None})
    assert v5.error_count() > 0

    # Custom validator
    custom_schema = ObjectSchema(name="Custom")
    custom_schema.integer("score", required=True)
    custom_schema.fields["score"].add_validator(lambda v: "Must be even" if v % 2 != 0 else None)
    v6 = SchemaValidator(custom_schema)
    assert v6.is_valid({"score": 4})
    v6.validate({"score": 3})
    assert v6.error_count() > 0

    # Strict mode
    strict = ObjectSchema(name="Strict", allow_unknown=False)
    strict.string("name")
    v7 = SchemaValidator(strict)
    v7.validate({"name": "ok", "extra": "bad"})
    assert v7.warning_count() > 0

    # Report
    report = format_validation_report(v, {"name": "Test", "age": 25, "email": "t@t.com", "role": "user"})
    assert "SCHEMA VALIDATION" in report

    # Stats
    s = v.stats()
    assert s["validated"] > 0

    print("All Python schema validator tests passed!")


if __name__ == "__main__":
    _run_tests()
