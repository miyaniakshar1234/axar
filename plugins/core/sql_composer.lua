-- AXAR Lua SQL Composer — Dynamic SQL query construction with chaining API
-- From PRD.md: "Dynamic query generation for plugin data access"

local SQLComposer = {}
SQLComposer.__index = SQLComposer

-- Statement Types
local StmtType = {
    SELECT = "SELECT",
    INSERT = "INSERT",
    UPDATE = "UPDATE",
    DELETE = "DELETE",
    COUNT = "COUNT",
}

-- SQL Clause
local Clause = {}
Clause.__index = Clause

function Clause.new(field, operator, value)
    return setmetatable({
        field = field,
        operator = operator or "=",
        value = value,
        connector = "AND",
    }, Clause)
end

function Clause:render()
    if self.value == nil then
        if self.operator == "IS NULL" then return self.field .. " IS NULL"
        elseif self.operator == "IS NOT NULL" then return self.field .. " IS NOT NULL" end
    end
    if self.operator == "IN" and type(self.value) == "table" then
        local vals = {}
        for _, v in ipairs(self.value) do table.insert(vals, self:esc(v)) end
        return self.field .. " IN (" .. table.concat(vals, ", ") .. ")"
    end
    if self.operator == "BETWEEN" and type(self.value) == "table" then
        return self.field .. " BETWEEN " .. self:esc(self.value[1]) .. " AND " .. self:esc(self.value[2])
    end
    if self.operator == "LIKE" then
        return self.field .. " LIKE " .. self:esc(self.value)
    end
    return self.field .. " " .. self.operator .. " " .. self:esc(self.value)
end

function Clause:esc(v)
    if type(v) == "number" then return tostring(v) end
    if type(v) == "boolean" then return v and "1" or "0" end
    return "'" .. tostring(v):gsub("'", "''") .. "'"
end

-- SQL Join
local SQLJoin = {}
SQLJoin.__index = SQLJoin

function SQLJoin.new(jtype, tbl, on_expr)
    return setmetatable({ jtype = jtype, tbl = tbl, on_expr = on_expr }, SQLJoin)
end

function SQLJoin:render()
    return self.jtype .. " JOIN " .. self.tbl .. " ON " .. self.on_expr
end

-- Sort Spec
local SortSpec = {}
SortSpec.__index = SortSpec

function SortSpec.new(field, dir)
    return setmetatable({ field = field, dir = dir or "ASC" }, SortSpec)
end

function SortSpec:render()
    return self.field .. " " .. self.dir
end

-- Composer
function SQLComposer.new()
    return setmetatable({
        stmt_type = StmtType.SELECT,
        tbl = "",
        cols = {"*"},
        clauses = {},
        joins_list = {},
        sorts = {},
        groups = {},
        having_expr = nil,
        limit_n = nil,
        offset_n = nil,
        is_distinct = false,
        ins_data = {},
        upd_data = {},
        tbl_alias = nil,
        total_composed = 0,
    }, SQLComposer)
end

function SQLComposer:pick(...)
    self.stmt_type = StmtType.SELECT
    local c = {...}
    if #c > 0 then self.cols = c end
    return self
end

function SQLComposer:source(tbl, al)
    self.tbl = tbl
    self.tbl_alias = al
    return self
end

function SQLComposer:filter(field, op, val)
    if val == nil then val = op; op = "=" end
    local cl = Clause.new(field, op, val)
    cl.connector = "AND"
    table.insert(self.clauses, cl)
    return self
end

function SQLComposer:altFilter(field, op, val)
    if val == nil then val = op; op = "=" end
    local cl = Clause.new(field, op, val)
    cl.connector = "OR"
    table.insert(self.clauses, cl)
    return self
end

function SQLComposer:filterNull(field)
    table.insert(self.clauses, Clause.new(field, "IS NULL"))
    return self
end

function SQLComposer:filterNotNull(field)
    table.insert(self.clauses, Clause.new(field, "IS NOT NULL"))
    return self
end

function SQLComposer:filterIn(field, vals)
    table.insert(self.clauses, Clause.new(field, "IN", vals))
    return self
end

function SQLComposer:filterBetween(field, lo, hi)
    table.insert(self.clauses, Clause.new(field, "BETWEEN", {lo, hi}))
    return self
end

function SQLComposer:filterLike(field, pat)
    table.insert(self.clauses, Clause.new(field, "LIKE", pat))
    return self
end

function SQLComposer:innerJoin(tbl, on) table.insert(self.joins_list, SQLJoin.new("INNER", tbl, on)); return self end
function SQLComposer:leftJoin(tbl, on) table.insert(self.joins_list, SQLJoin.new("LEFT", tbl, on)); return self end
function SQLComposer:rightJoin(tbl, on) table.insert(self.joins_list, SQLJoin.new("RIGHT", tbl, on)); return self end

function SQLComposer:sortBy(field, dir)
    table.insert(self.sorts, SortSpec.new(field, dir or "ASC"))
    return self
end

function SQLComposer:groupBy(...)
    for _, c in ipairs({...}) do table.insert(self.groups, c) end
    return self
end

function SQLComposer:having(expr) self.having_expr = expr; return self end
function SQLComposer:take(n) self.limit_n = n; return self end
function SQLComposer:skip(n) self.offset_n = n; return self end
function SQLComposer:unique(val) self.is_distinct = val ~= false; return self end

function SQLComposer:addTo(tbl, data)
    self.stmt_type = StmtType.INSERT; self.tbl = tbl; self.ins_data = data or {}; return self
end

function SQLComposer:modify(tbl, data)
    self.stmt_type = StmtType.UPDATE; self.tbl = tbl; self.upd_data = data or {}; return self
end

function SQLComposer:removeFrom(tbl)
    self.stmt_type = StmtType.DELETE; self.tbl = tbl; return self
end

function SQLComposer:countOf(field)
    self.stmt_type = StmtType.COUNT; self.cols = {field or "*"}; return self
end

function SQLComposer:compose()
    self.total_composed = self.total_composed + 1
    if self.stmt_type == StmtType.SELECT then return self:_composeSelect()
    elseif self.stmt_type == StmtType.INSERT then return self:_composeInsert()
    elseif self.stmt_type == StmtType.UPDATE then return self:_composeUpdate()
    elseif self.stmt_type == StmtType.DELETE then return self:_composeDelete()
    elseif self.stmt_type == StmtType.COUNT then return self:_composeCount()
    end
    return ""
end

function SQLComposer:_composeSelect()
    local p = {}
    local sel = "SELECT"
    if self.is_distinct then sel = sel .. " DISTINCT" end
    table.insert(p, sel .. " " .. table.concat(self.cols, ", "))
    table.insert(p, "FROM " .. self.tbl .. (self.tbl_alias and (" " .. self.tbl_alias) or ""))
    for _, j in ipairs(self.joins_list) do table.insert(p, j:render()) end
    if #self.clauses > 0 then table.insert(p, "WHERE " .. self:_renderClauses()) end
    if #self.groups > 0 then table.insert(p, "GROUP BY " .. table.concat(self.groups, ", ")) end
    if self.having_expr then table.insert(p, "HAVING " .. self.having_expr) end
    if #self.sorts > 0 then
        local ss = {}
        for _, s in ipairs(self.sorts) do table.insert(ss, s:render()) end
        table.insert(p, "ORDER BY " .. table.concat(ss, ", "))
    end
    if self.limit_n then table.insert(p, "LIMIT " .. self.limit_n) end
    if self.offset_n then table.insert(p, "OFFSET " .. self.offset_n) end
    return table.concat(p, "\n")
end

function SQLComposer:_composeInsert()
    local cs, vs = {}, {}
    local cl = Clause.new("", "=", "")
    for k, v in pairs(self.ins_data) do
        table.insert(cs, k); table.insert(vs, cl:esc(v))
    end
    return "INSERT INTO " .. self.tbl .. " (" .. table.concat(cs, ", ") .. ")\nVALUES (" .. table.concat(vs, ", ") .. ")"
end

function SQLComposer:_composeUpdate()
    local ss = {}
    local cl = Clause.new("", "=", "")
    for k, v in pairs(self.upd_data) do table.insert(ss, k .. " = " .. cl:esc(v)) end
    local sql = "UPDATE " .. self.tbl .. "\nSET " .. table.concat(ss, ", ")
    if #self.clauses > 0 then sql = sql .. "\nWHERE " .. self:_renderClauses() end
    return sql
end

function SQLComposer:_composeDelete()
    local sql = "DELETE FROM " .. self.tbl
    if #self.clauses > 0 then sql = sql .. "\nWHERE " .. self:_renderClauses() end
    return sql
end

function SQLComposer:_composeCount()
    local c = self.cols[1] or "*"
    local sql = "SELECT COUNT(" .. c .. ") FROM " .. self.tbl
    if #self.clauses > 0 then sql = sql .. "\nWHERE " .. self:_renderClauses() end
    return sql
end

function SQLComposer:_renderClauses()
    local p = {}
    for i, cl in ipairs(self.clauses) do
        if i > 1 then table.insert(p, cl.connector) end
        table.insert(p, cl:render())
    end
    return table.concat(p, " ")
end

function SQLComposer:clear()
    self.stmt_type = StmtType.SELECT; self.tbl = ""; self.cols = {"*"}
    self.clauses = {}; self.joins_list = {}; self.sorts = {}; self.groups = {}
    self.having_expr = nil; self.limit_n = nil; self.offset_n = nil
    self.is_distinct = false; self.ins_data = {}; self.upd_data = {}; self.tbl_alias = nil
    return self
end

-- Tests
local function run_tests()
    local q = SQLComposer.new()

    local s1 = q:pick("id", "name"):source("users"):compose()
    assert(s1:find("SELECT id, name")); assert(s1:find("FROM users"))

    q:clear()
    local s2 = q:pick():source("users"):filter("age", ">", 18):compose()
    assert(s2:find("WHERE")); assert(s2:find("age > 18"))

    q:clear()
    local s3 = q:pick():source("users"):filter("status", "active"):altFilter("role", "admin"):compose()
    assert(s3:find("OR"))

    q:clear()
    local s4 = q:pick():source("users"):filterNull("deleted_at"):compose()
    assert(s4:find("IS NULL"))

    q:clear()
    local s5 = q:pick():source("users"):filterIn("role", {"admin", "mod"}):compose()
    assert(s5:find("IN"))

    q:clear()
    local s6 = q:pick():source("orders"):filterBetween("total", 100, 500):compose()
    assert(s6:find("BETWEEN"))

    q:clear()
    local s7 = q:pick():source("users"):filterLike("name", "%john%"):compose()
    assert(s7:find("LIKE"))

    q:clear()
    local s8 = q:pick("u.name"):source("users", "u"):innerJoin("orders o", "u.id = o.user_id"):compose()
    assert(s8:find("INNER JOIN"))

    q:clear()
    local s9 = q:pick():source("users"):leftJoin("profiles p", "u.id = p.user_id"):compose()
    assert(s9:find("LEFT JOIN"))

    q:clear()
    local s10 = q:pick():source("users"):sortBy("name", "DESC"):compose()
    assert(s10:find("ORDER BY")); assert(s10:find("DESC"))

    q:clear()
    local s11 = q:pick("role", "COUNT(*)"):source("users"):groupBy("role"):having("COUNT(*) > 5"):compose()
    assert(s11:find("GROUP BY")); assert(s11:find("HAVING"))

    q:clear()
    local s12 = q:pick():source("users"):take(10):skip(20):compose()
    assert(s12:find("LIMIT 10")); assert(s12:find("OFFSET 20"))

    q:clear()
    local s13 = q:pick("role"):source("users"):unique():compose()
    assert(s13:find("DISTINCT"))

    q:clear()
    local s14 = q:addTo("users", {name = "John", age = 30}):compose()
    assert(s14:find("INSERT INTO")); assert(s14:find("VALUES"))

    q:clear()
    local s15 = q:modify("users", {name = "Jane"}):filter("id", 1):compose()
    assert(s15:find("UPDATE")); assert(s15:find("SET"))

    q:clear()
    local s16 = q:removeFrom("users"):filter("id", 1):compose()
    assert(s16:find("DELETE FROM"))

    q:clear()
    local s17 = q:source("users"):countOf("id"):compose()
    assert(s17:find("COUNT"))

    q:clear()
    local s18 = q:pick():source("users"):filter("name", "O'Brien"):compose()
    assert(s18:find("O''Brien"))

    print("All Lua SQL composer tests passed!")
end

run_tests()
return SQLComposer
