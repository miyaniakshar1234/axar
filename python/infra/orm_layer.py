"""
AXAR Python ORM — Object-Relational Mapping with query building and migrations
From PRD.md: "Type-safe database abstraction for application data"
the character of your code. the character of you.
"""

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional, Type
import time


# ============================================================================
# Column Types
# ============================================================================

class ColumnType(Enum):
    TEXT = "TEXT"
    INTEGER = "INTEGER"
    FLOAT = "REAL"
    BOOLEAN = "BOOLEAN"
    DATETIME = "DATETIME"
    JSON = "JSON"
    BLOB = "BLOB"
    UUID = "UUID"

    @property
    def python_type(self):
        mapping = {
            "TEXT": str, "INTEGER": int, "REAL": float,
            "BOOLEAN": bool, "DATETIME": str, "JSON": dict,
        }
        return mapping.get(self.value, str)


# ============================================================================
# Column Definition
# ============================================================================

@dataclass
class Column:
    name: str
    col_type: ColumnType
    primary_key: bool = False
    auto_increment: bool = False
    nullable: bool = True
    unique: bool = False
    default: Any = None
    index: bool = False
    foreign_key: str = ""
    max_length: int = 0
    check: str = ""
    on_update: str = ""
    on_delete: str = ""

    def ddl(self) -> str:
        parts = [self.name, self.col_type.value]
        if self.primary_key:
            parts.append("PRIMARY KEY")
        if self.auto_increment:
            parts.append("AUTOINCREMENT")
        if not self.nullable and not self.primary_key:
            parts.append("NOT NULL")
        if self.unique:
            parts.append("UNIQUE")
        if self.default is not None:
            if isinstance(self.default, str):
                parts.append(f"DEFAULT '{self.default}'")
            elif callable(self.default):
                parts.append(f"DEFAULT ({self.default.__name__})")
            else:
                parts.append(f"DEFAULT {self.default}")
        if self.check:
            parts.append(f"CHECK ({self.check})")
        return " ".join(parts)


# ============================================================================
# Model Meta
# ============================================================================

@dataclass
class ModelMeta:
    table_name: str
    columns: dict = field(default_factory=dict)
    indexes: list = field(default_factory=list)
    constraints: list = field(default_factory=list)
    timestamps: bool = True

    def add_column(self, col: Column) -> 'ModelMeta':
        self.columns[col.name] = col
        return self

    def add_index(self, name: str, columns: list, unique: bool = False):
        self.indexes.append({"name": name, "columns": columns, "unique": unique})
        return self

    def create_table_sql(self) -> str:
        lines = []
        for col in self.columns.values():
            lines.append(f"    {col.ddl()}")
        # Foreign keys
        for col in self.columns.values():
            if col.foreign_key:
                fk = f"    FOREIGN KEY ({col.name}) REFERENCES {col.foreign_key}"
                if col.on_delete: fk += f" ON DELETE {col.on_delete}"
                if col.on_update: fk += f" ON UPDATE {col.on_update}"
                lines.append(fk)
        body = ",\n".join(lines)
        sql = f"CREATE TABLE IF NOT EXISTS {self.table_name} (\n{body}\n);"
        # Indexes
        for idx in self.indexes:
            unique = "UNIQUE " if idx["unique"] else ""
            cols = ", ".join(idx["columns"])
            sql += f"\nCREATE {unique}INDEX IF NOT EXISTS {idx['name']} ON {self.table_name}({cols});"
        return sql


# ============================================================================
# Query Expression
# ============================================================================

class Expr:
    def __init__(self, field: str):
        self.field = field

    def eq(self, value) -> tuple:
        return (self.field, "=", value)

    def ne(self, value) -> tuple:
        return (self.field, "!=", value)

    def gt(self, value) -> tuple:
        return (self.field, ">", value)

    def lt(self, value) -> tuple:
        return (self.field, "<", value)

    def gte(self, value) -> tuple:
        return (self.field, ">=", value)

    def lte(self, value) -> tuple:
        return (self.field, "<=", value)

    def like(self, value) -> tuple:
        return (self.field, "LIKE", value)

    def is_in(self, values) -> tuple:
        return (self.field, "IN", values)

    def is_null(self) -> tuple:
        return (self.field, "IS", None)

    def is_not_null(self) -> tuple:
        return (self.field, "IS NOT", None)

    def between(self, low, high) -> tuple:
        return (self.field, "BETWEEN", (low, high))


# ============================================================================
# Query Builder (ORM-style)
# ============================================================================

class Query:
    def __init__(self, meta: ModelMeta):
        self.meta = meta
        self.table = meta.table_name
        self._select = ["*"]
        self._where = []
        self._order_by = []
        self._limit = None
        self._offset = None
        self._joins = []
        self._group_by = []
        self._having = []

    def select(self, *cols) -> 'Query':
        self._select = list(cols)
        return self

    def where(self, *conditions) -> 'Query':
        for cond in conditions:
            self._where.append(cond)
        return self

    def order_by(self, col: str, direction: str = "ASC") -> 'Query':
        self._order_by.append(f"{col} {direction}")
        return self

    def limit(self, n: int) -> 'Query':
        self._limit = n
        return self

    def offset(self, n: int) -> 'Query':
        self._offset = n
        return self

    def join(self, table: str, on: str, join_type: str = "INNER") -> 'Query':
        self._joins.append(f"{join_type} JOIN {table} ON {on}")
        return self

    def group_by(self, *cols) -> 'Query':
        self._group_by.extend(cols)
        return self

    def _format_value(self, value) -> str:
        if value is None: return "NULL"
        if isinstance(value, str): return f"'{value}'"
        if isinstance(value, bool): return "1" if value else "0"
        if isinstance(value, (list, tuple)):
            vals = ", ".join(self._format_value(v) for v in value)
            return f"({vals})"
        return str(value)

    def _format_condition(self, cond: tuple) -> str:
        field, op, value = cond
        if op == "BETWEEN":
            low, high = value
            return f"{field} BETWEEN {self._format_value(low)} AND {self._format_value(high)}"
        if value is None:
            return f"{field} {op} NULL"
        return f"{field} {op} {self._format_value(value)}"

    def build(self) -> str:
        parts = [f"SELECT {', '.join(self._select)}", f"FROM {self.table}"]
        for j in self._joins: parts.append(j)
        if self._where:
            conds = " AND ".join(self._format_condition(c) for c in self._where)
            parts.append(f"WHERE {conds}")
        if self._group_by: parts.append(f"GROUP BY {', '.join(self._group_by)}")
        if self._order_by: parts.append(f"ORDER BY {', '.join(self._order_by)}")
        if self._limit: parts.append(f"LIMIT {self._limit}")
        if self._offset: parts.append(f"OFFSET {self._offset}")
        return "\n".join(parts)


# ============================================================================
# Migration
# ============================================================================

@dataclass
class Migration:
    version: str
    description: str
    up_sql: str = ""
    down_sql: str = ""
    applied: bool = False
    applied_at: str = ""

    def to_dict(self) -> dict:
        return {
            "version": self.version,
            "description": self.description,
            "applied": self.applied,
            "applied_at": self.applied_at,
        }


class MigrationManager:
    def __init__(self):
        self.migrations: list = []

    def add(self, version: str, description: str, up: str, down: str = "") -> 'MigrationManager':
        self.migrations.append(Migration(version=version, description=description, up_sql=up, down_sql=down))
        return self

    def pending(self) -> list:
        return [m for m in self.migrations if not m.applied]

    def applied(self) -> list:
        return [m for m in self.migrations if m.applied]

    def apply(self, version: str) -> bool:
        for m in self.migrations:
            if m.version == version:
                m.applied = True
                m.applied_at = time.strftime("%Y-%m-%d %H:%M:%S")
                return True
        return False

    def rollback(self, version: str) -> Optional[str]:
        for m in self.migrations:
            if m.version == version and m.applied:
                m.applied = False
                m.applied_at = ""
                return m.down_sql
        return None

    def status(self) -> dict:
        return {
            "total": len(self.migrations),
            "applied": len(self.applied()),
            "pending": len(self.pending()),
        }


# ============================================================================
# Record (row wrapper)
# ============================================================================

class Record:
    def __init__(self, meta: ModelMeta, data: dict = None):
        self._meta = meta
        self._data = data or {}
        self._dirty = set()
        self._is_new = data is None

    def __getattr__(self, name: str):
        if name.startswith("_"): raise AttributeError(name)
        if name in self._data: return self._data[name]
        raise AttributeError(f"No field '{name}'")

    def __setattr__(self, name: str, value):
        if name.startswith("_"):
            super().__setattr__(name, value)
        else:
            self._data[name] = value
            self._dirty.add(name)

    def is_dirty(self) -> bool: return len(self._dirty) > 0
    def is_new(self) -> bool: return self._is_new

    def to_dict(self) -> dict: return dict(self._data)

    def insert_sql(self) -> str:
        cols = list(self._data.keys())
        vals = []
        for c in cols:
            v = self._data[c]
            if isinstance(v, str): vals.append(f"'{v}'")
            elif v is None: vals.append("NULL")
            else: vals.append(str(v))
        return f"INSERT INTO {self._meta.table_name} ({', '.join(cols)}) VALUES ({', '.join(vals)})"

    def update_sql(self, pk_field: str = "id") -> str:
        sets = []
        for f in self._dirty:
            v = self._data[f]
            if isinstance(v, str): sets.append(f"{f} = '{v}'")
            elif v is None: sets.append(f"{f} = NULL")
            else: sets.append(f"{f} = {v}")
        pk_val = self._data.get(pk_field)
        return f"UPDATE {self._meta.table_name} SET {', '.join(sets)} WHERE {pk_field} = {pk_val}"


# ============================================================================
# Report
# ============================================================================

def format_orm_report(meta: ModelMeta, mgr: MigrationManager) -> str:
    ms = mgr.status()
    lines = []
    lines.append("=" * 50)
    lines.append("       AXAR ORM REPORT")
    lines.append("=" * 50)
    lines.append(f"  Table:      {meta.table_name}")
    lines.append(f"  Columns:    {len(meta.columns)}")
    lines.append(f"  Indexes:    {len(meta.indexes)}")
    lines.append(f"  Migrations: {ms['applied']}/{ms['total']} applied")
    lines.append("")
    for col in meta.columns.values():
        pk = " [PK]" if col.primary_key else ""
        fk = f" -> {col.foreign_key}" if col.foreign_key else ""
        lines.append(f"    {col.name:20s} {col.col_type.value:10s}{pk}{fk}")
    lines.append("=" * 50)
    return "\n".join(lines)


# ============================================================================
# Tests
# ============================================================================

def _run_tests():
    # Column
    c = Column(name="id", col_type=ColumnType.INTEGER, primary_key=True, auto_increment=True)
    ddl = c.ddl()
    assert "PRIMARY KEY" in ddl
    assert "AUTOINCREMENT" in ddl

    # ModelMeta
    meta = ModelMeta(table_name="users")
    meta.add_column(Column("id", ColumnType.INTEGER, primary_key=True, auto_increment=True))
    meta.add_column(Column("name", ColumnType.TEXT, nullable=False))
    meta.add_column(Column("email", ColumnType.TEXT, unique=True))
    meta.add_column(Column("age", ColumnType.INTEGER, check="age >= 0"))
    meta.add_column(Column("role_id", ColumnType.INTEGER, foreign_key="roles(id)", on_delete="CASCADE"))
    meta.add_index("idx_users_email", ["email"], unique=True)

    sql = meta.create_table_sql()
    assert "CREATE TABLE IF NOT EXISTS users" in sql
    assert "FOREIGN KEY" in sql
    assert "CREATE UNIQUE INDEX" in sql

    # Expr
    e = Expr("age")
    assert e.gt(18) == ("age", ">", 18)
    assert e.eq(25) == ("age", "=", 25)
    assert e.is_in([1,2,3]) == ("age", "IN", [1,2,3])
    assert e.is_null() == ("age", "IS", None)

    # Query
    q = Query(meta)
    sql = q.select("id", "name").where(Expr("age").gt(18)).order_by("name").limit(10).build()
    assert "SELECT id, name" in sql
    assert "WHERE age > 18" in sql
    assert "ORDER BY name ASC" in sql
    assert "LIMIT 10" in sql

    # Query with join
    q2 = Query(meta)
    sql2 = q2.select("users.name", "roles.name").join("roles", "roles.id = users.role_id").build()
    assert "INNER JOIN roles" in sql2

    # Query with group by
    q3 = Query(meta)
    sql3 = q3.select("role_id", "COUNT(*)").group_by("role_id").build()
    assert "GROUP BY role_id" in sql3

    # Query with BETWEEN
    q4 = Query(meta)
    sql4 = q4.where(Expr("age").between(18, 65)).build()
    assert "BETWEEN 18 AND 65" in sql4

    # Record insert
    rec = Record(meta)
    rec.name = "Alice"
    rec.email = "alice@test.com"
    rec.age = 30
    assert rec.is_new()
    assert rec.is_dirty()
    ins = rec.insert_sql()
    assert "INSERT INTO users" in ins
    assert "Alice" in ins

    # Record update
    rec2 = Record(meta, {"id": 1, "name": "Bob", "email": "bob@test.com", "age": 25})
    rec2.name = "Robert"
    upd = rec2.update_sql()
    assert "UPDATE users SET" in upd
    assert "Robert" in upd
    assert "WHERE id = 1" in upd

    # to_dict
    d = rec2.to_dict()
    assert d["name"] == "Robert"

    # Migration
    mgr = MigrationManager()
    mgr.add("001", "Create users", "CREATE TABLE users ...")
    mgr.add("002", "Add index", "CREATE INDEX ...")
    assert len(mgr.pending()) == 2

    mgr.apply("001")
    assert len(mgr.applied()) == 1
    assert len(mgr.pending()) == 1

    # Rollback
    mgr.add("003", "Add column", "ALTER TABLE ...", down="ALTER TABLE ...")
    mgr.apply("003")
    down = mgr.rollback("003")
    assert down is not None

    # Status
    s = mgr.status()
    assert s["total"] == 3

    # Report
    report = format_orm_report(meta, mgr)
    assert "ORM REPORT" in report

    print("All Python ORM tests passed!")


if __name__ == "__main__":
    _run_tests()
