-- AXAR Lua Query Builder — Programmatic SQL query construction
-- From PRD.md: "Safe query generation for database operations"

local QueryBuilder = {}
QueryBuilder.__index = QueryBuilder

-- Query Types
local QueryType = {
    SELECT = "SELECT", INSERT = "INSERT", UPDATE = "UPDATE",
    DELETE = "DELETE", CREATE = "CREATE", ALTER = "ALTER",
}

-- Join Types
local JoinType = {
    INNER = "INNER JOIN", LEFT = "LEFT JOIN",
    RIGHT = "RIGHT JOIN", FULL = "FULL OUTER JOIN",
    CROSS = "CROSS JOIN",
}

QueryBuilder.QueryType = QueryType
QueryBuilder.JoinType = JoinType

-- Condition
local Condition = {}
Condition.__index = Condition

function Condition.new(field, op, value)
    return setmetatable({
        field = field, op = op or "=", value = value,
        logic = nil, children = {},
    }, Condition)
end

function Condition:toSQL()
    if #self.children > 0 then
        local parts = {}
        for _, child in ipairs(self.children) do
            table.insert(parts, child:toSQL())
        end
        return "(" .. table.concat(parts, " " .. (self.logic or "AND") .. " ") .. ")"
    end

    if self.value == nil and self.op == "IS" then
        return self.field .. " IS NULL"
    elseif self.value == nil and self.op == "IS NOT" then
        return self.field .. " IS NOT NULL"
    elseif type(self.value) == "string" then
        return self.field .. " " .. self.op .. " '" .. self.value:gsub("'", "''") .. "'"
    elseif type(self.value) == "table" then
        local vals = {}
        for _, v in ipairs(self.value) do
            if type(v) == "string" then
                table.insert(vals, "'" .. v:gsub("'", "''") .. "'")
            else
                table.insert(vals, tostring(v))
            end
        end
        return self.field .. " " .. self.op .. " (" .. table.concat(vals, ", ") .. ")"
    else
        return self.field .. " " .. self.op .. " " .. tostring(self.value)
    end
end

function Condition.andGroup(conditions)
    local group = setmetatable({logic = "AND", children = conditions, field = "", op = "", value = nil}, Condition)
    return group
end

function Condition.orGroup(conditions)
    local group = setmetatable({logic = "OR", children = conditions, field = "", op = "", value = nil}, Condition)
    return group
end

-- Select Query
local SelectQuery = {}
SelectQuery.__index = SelectQuery

function SelectQuery.new(table_name)
    return setmetatable({
        table_name = table_name,
        columns = {"*"},
        conditions = {},
        joins = {},
        order_by = {},
        group_by = {},
        having = {},
        limit_val = nil,
        offset_val = nil,
        distinct_flag = false,
        aliases = {},
        subqueries = {},
        union_queries = {},
        cte_queries = {},
    }, SelectQuery)
end

function SelectQuery:select(...)
    self.columns = {...}
    return self
end

function SelectQuery:distinct()
    self.distinct_flag = true
    return self
end

function SelectQuery:where(field, op, value)
    table.insert(self.conditions, Condition.new(field, op, value))
    return self
end

function SelectQuery:whereIn(field, values)
    table.insert(self.conditions, Condition.new(field, "IN", values))
    return self
end

function SelectQuery:whereNotIn(field, values)
    table.insert(self.conditions, Condition.new(field, "NOT IN", values))
    return self
end

function SelectQuery:whereNull(field)
    table.insert(self.conditions, Condition.new(field, "IS", nil))
    return self
end

function SelectQuery:whereNotNull(field)
    table.insert(self.conditions, Condition.new(field, "IS NOT", nil))
    return self
end

function SelectQuery:whereBetween(field, low, high)
    table.insert(self.conditions, Condition.new(field, "BETWEEN", low .. " AND " .. high))
    return self
end

function SelectQuery:whereLike(field, pattern)
    table.insert(self.conditions, Condition.new(field, "LIKE", pattern))
    return self
end

function SelectQuery:whereGroup(logic, conditions)
    if logic == "AND" then
        table.insert(self.conditions, Condition.andGroup(conditions))
    else
        table.insert(self.conditions, Condition.orGroup(conditions))
    end
    return self
end

function SelectQuery:join(join_type, table_name, on_clause)
    table.insert(self.joins, {type = join_type, table_name = table_name, on_clause = on_clause})
    return self
end

function SelectQuery:innerJoin(t, on) return self:join(JoinType.INNER, t, on) end
function SelectQuery:leftJoin(t, on) return self:join(JoinType.LEFT, t, on) end
function SelectQuery:rightJoin(t, on) return self:join(JoinType.RIGHT, t, on) end

function SelectQuery:orderBy(column, direction)
    table.insert(self.order_by, {column = column, direction = direction or "ASC"})
    return self
end

function SelectQuery:groupBy(...)
    for _, col in ipairs({...}) do
        table.insert(self.group_by, col)
    end
    return self
end

function SelectQuery:havingCondition(field, op, value)
    table.insert(self.having, Condition.new(field, op, value))
    return self
end

function SelectQuery:limit(n) self.limit_val = n; return self end
function SelectQuery:offset(n) self.offset_val = n; return self end

function SelectQuery:alias(col, as_name)
    self.aliases[col] = as_name
    return self
end

function SelectQuery:build()
    local parts = {}

    -- CTEs
    if #self.cte_queries > 0 then
        local ctes = {}
        for _, cte in ipairs(self.cte_queries) do
            table.insert(ctes, cte.name .. " AS (" .. cte.query .. ")")
        end
        table.insert(parts, "WITH " .. table.concat(ctes, ", "))
    end

    -- SELECT
    local select_kw = self.distinct_flag and "SELECT DISTINCT" or "SELECT"
    local cols = {}
    for _, c in ipairs(self.columns) do
        if self.aliases[c] then
            table.insert(cols, c .. " AS " .. self.aliases[c])
        else
            table.insert(cols, c)
        end
    end
    table.insert(parts, select_kw .. " " .. table.concat(cols, ", "))

    -- FROM
    table.insert(parts, "FROM " .. self.table_name)

    -- JOINs
    for _, j in ipairs(self.joins) do
        table.insert(parts, j.type .. " " .. j.table_name .. " ON " .. j.on_clause)
    end

    -- WHERE
    if #self.conditions > 0 then
        local where_parts = {}
        for _, cond in ipairs(self.conditions) do
            table.insert(where_parts, cond:toSQL())
        end
        table.insert(parts, "WHERE " .. table.concat(where_parts, " AND "))
    end

    -- GROUP BY
    if #self.group_by > 0 then
        table.insert(parts, "GROUP BY " .. table.concat(self.group_by, ", "))
    end

    -- HAVING
    if #self.having > 0 then
        local having_parts = {}
        for _, h in ipairs(self.having) do
            table.insert(having_parts, h:toSQL())
        end
        table.insert(parts, "HAVING " .. table.concat(having_parts, " AND "))
    end

    -- ORDER BY
    if #self.order_by > 0 then
        local order_parts = {}
        for _, o in ipairs(self.order_by) do
            table.insert(order_parts, o.column .. " " .. o.direction)
        end
        table.insert(parts, "ORDER BY " .. table.concat(order_parts, ", "))
    end

    -- LIMIT / OFFSET
    if self.limit_val then table.insert(parts, "LIMIT " .. self.limit_val) end
    if self.offset_val then table.insert(parts, "OFFSET " .. self.offset_val) end

    -- UNION
    local result = table.concat(parts, "\n")
    for _, uq in ipairs(self.union_queries) do
        result = result .. "\nUNION " .. (uq.all and "ALL " or "") .. "\n" .. uq.query
    end

    return result
end

-- Insert Query
local InsertQuery = {}
InsertQuery.__index = InsertQuery

function InsertQuery.new(table_name)
    return setmetatable({
        table_name = table_name,
        columns = {},
        rows = {},
        on_conflict = nil,
        returning = nil,
    }, InsertQuery)
end

function InsertQuery:into(...)
    self.columns = {...}
    return self
end

function InsertQuery:values(...)
    table.insert(self.rows, {...})
    return self
end

function InsertQuery:onConflict(action)
    self.on_conflict = action
    return self
end

function InsertQuery:returningCol(col)
    self.returning = col
    return self
end

function InsertQuery:build()
    local parts = {"INSERT INTO " .. self.table_name}
    if #self.columns > 0 then
        parts[1] = parts[1] .. " (" .. table.concat(self.columns, ", ") .. ")"
    end

    local value_rows = {}
    for _, row in ipairs(self.rows) do
        local vals = {}
        for _, v in ipairs(row) do
            if type(v) == "string" then
                table.insert(vals, "'" .. v:gsub("'", "''") .. "'")
            elseif v == nil then
                table.insert(vals, "NULL")
            else
                table.insert(vals, tostring(v))
            end
        end
        table.insert(value_rows, "(" .. table.concat(vals, ", ") .. ")")
    end
    table.insert(parts, "VALUES " .. table.concat(value_rows, ", "))

    if self.on_conflict then
        table.insert(parts, "ON CONFLICT " .. self.on_conflict)
    end
    if self.returning then
        table.insert(parts, "RETURNING " .. self.returning)
    end
    return table.concat(parts, "\n")
end

-- Update Query
local UpdateQuery = {}
UpdateQuery.__index = UpdateQuery

function UpdateQuery.new(table_name)
    return setmetatable({
        table_name = table_name,
        sets = {},
        conditions = {},
    }, UpdateQuery)
end

function UpdateQuery:setField(field, value)
    if type(value) == "string" then
        table.insert(self.sets, field .. " = '" .. value:gsub("'", "''") .. "'")
    elseif value == nil then
        table.insert(self.sets, field .. " = NULL")
    else
        table.insert(self.sets, field .. " = " .. tostring(value))
    end
    return self
end

function UpdateQuery:where(field, op, value)
    table.insert(self.conditions, Condition.new(field, op, value))
    return self
end

function UpdateQuery:build()
    local parts = {"UPDATE " .. self.table_name}
    table.insert(parts, "SET " .. table.concat(self.sets, ", "))
    if #self.conditions > 0 then
        local where = {}
        for _, c in ipairs(self.conditions) do table.insert(where, c:toSQL()) end
        table.insert(parts, "WHERE " .. table.concat(where, " AND "))
    end
    return table.concat(parts, "\n")
end

-- Delete Query
local DeleteQuery = {}
DeleteQuery.__index = DeleteQuery

function DeleteQuery.new(table_name)
    return setmetatable({table_name = table_name, conditions = {}}, DeleteQuery)
end

function DeleteQuery:where(field, op, value)
    table.insert(self.conditions, Condition.new(field, op, value))
    return self
end

function DeleteQuery:build()
    local parts = {"DELETE FROM " .. self.table_name}
    if #self.conditions > 0 then
        local where = {}
        for _, c in ipairs(self.conditions) do table.insert(where, c:toSQL()) end
        table.insert(parts, "WHERE " .. table.concat(where, " AND "))
    end
    return table.concat(parts, "\n")
end

-- Factory
function QueryBuilder.selectFrom(table_name) return SelectQuery.new(table_name) end
function QueryBuilder.insertInto(table_name) return InsertQuery.new(table_name) end
function QueryBuilder.update(table_name) return UpdateQuery.new(table_name) end
function QueryBuilder.deleteFrom(table_name) return DeleteQuery.new(table_name) end

function QueryBuilder.condition(field, op, value) return Condition.new(field, op, value) end

-- Tests
local function run_tests()
    -- Simple SELECT
    local q = QueryBuilder.selectFrom("users"):select("id", "name", "email"):where("active", "=", 1):build()
    assert(q:find("SELECT id, name, email"))
    assert(q:find("FROM users"))
    assert(q:find("WHERE active = 1"))

    -- SELECT with joins
    local q2 = QueryBuilder.selectFrom("orders")
        :select("orders.id", "users.name")
        :innerJoin("users", "users.id = orders.user_id")
        :where("orders.total", ">", 100)
        :orderBy("orders.total", "DESC")
        :limit(10)
        :build()
    assert(q2:find("INNER JOIN users"))
    assert(q2:find("LIMIT 10"))
    assert(q2:find("ORDER BY orders.total DESC"))

    -- WHERE IN
    local q3 = QueryBuilder.selectFrom("products")
        :whereIn("category", {"electronics", "books"})
        :build()
    assert(q3:find("IN"))
    assert(q3:find("electronics"))

    -- WHERE NULL
    local q4 = QueryBuilder.selectFrom("tasks")
        :whereNull("completed_at")
        :build()
    assert(q4:find("IS NULL"))

    -- WHERE LIKE
    local q5 = QueryBuilder.selectFrom("users")
        :whereLike("name", "%john%")
        :build()
    assert(q5:find("LIKE"))

    -- DISTINCT
    local q6 = QueryBuilder.selectFrom("logs")
        :select("category"):distinct():build()
    assert(q6:find("SELECT DISTINCT"))

    -- GROUP BY + HAVING
    local q7 = QueryBuilder.selectFrom("orders")
        :select("user_id", "COUNT(*)")
        :groupBy("user_id")
        :havingCondition("COUNT(*)", ">", 5)
        :build()
    assert(q7:find("GROUP BY user_id"))
    assert(q7:find("HAVING"))

    -- INSERT
    local qi = QueryBuilder.insertInto("users")
        :into("name", "email")
        :values("Alice", "alice@test.com")
        :values("Bob", "bob@test.com")
        :build()
    assert(qi:find("INSERT INTO users"))
    assert(qi:find("VALUES"))
    assert(qi:find("Alice"))

    -- UPDATE
    local qu = QueryBuilder.update("users")
        :setField("name", "Updated")
        :setField("active", 0)
        :where("id", "=", 1)
        :build()
    assert(qu:find("UPDATE users"))
    assert(qu:find("SET"))
    assert(qu:find("WHERE id = 1"))

    -- DELETE
    local qd = QueryBuilder.deleteFrom("sessions")
        :where("expired", "=", 1)
        :build()
    assert(qd:find("DELETE FROM sessions"))
    assert(qd:find("WHERE expired = 1"))

    -- OR group
    local qg = QueryBuilder.selectFrom("items")
        :whereGroup("OR", {
            Condition.new("status", "=", "active"),
            Condition.new("featured", "=", 1),
        })
        :build()
    assert(qg:find("OR"))

    -- Alias
    local qa = QueryBuilder.selectFrom("orders")
        :select("COUNT(*)")
        :alias("COUNT(*)", "total_orders")
        :build()
    assert(qa:find("AS total_orders"))

    -- SQL injection protection
    local qs = QueryBuilder.selectFrom("users")
        :where("name", "=", "O'Reilly")
        :build()
    assert(qs:find("O''Reilly")) -- escaped

    print("All Lua query builder tests passed!")
end

run_tests()
return QueryBuilder
