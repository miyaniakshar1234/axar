-- AXAR Lua Permission System — Role-based access control for plugins
-- From PRD.md: "Secure plugin access with granular permissions"

local PermissionSystem = {}
PermissionSystem.__index = PermissionSystem

-- Permission Levels
local PermLevel = {
    NONE = 0, READ = 1, WRITE = 2, EXECUTE = 3, ADMIN = 4,
}

-- Resource Types
local ResourceType = {
    FILE = "file", CONFIG = "config", PLUGIN = "plugin",
    API = "api", DATABASE = "database", SYSTEM = "system",
}

PermissionSystem.PermLevel = PermLevel
PermissionSystem.ResourceType = ResourceType

-- Permission Entry
local Permission = {}
Permission.__index = Permission

function Permission.new(resource, resource_type, level, opts)
    opts = opts or {}
    return setmetatable({
        resource = resource,
        resource_type = resource_type,
        level = level,
        granted_by = opts.granted_by or "system",
        granted_at = os.clock(),
        expires_at = opts.expires_at,
        conditions = opts.conditions or {},
        is_deny = opts.is_deny or false,
    }, Permission)
end

function Permission:isExpired()
    if not self.expires_at then return false end
    return os.clock() > self.expires_at
end

function Permission:matches(resource, resource_type)
    if self:isExpired() then return false end
    if self.resource_type ~= resource_type then return false end
    -- Exact match or wildcard
    if self.resource == "*" then return true end
    if self.resource == resource then return true end
    -- Prefix match (e.g., "/api/*" matches "/api/users")
    if self.resource:sub(-1) == "*" then
        local prefix = self.resource:sub(1, -2)
        return resource:sub(1, #prefix) == prefix
    end
    return false
end

function Permission:toTable()
    return {
        resource = self.resource, type = self.resource_type,
        level = self.level, deny = self.is_deny,
        granted_by = self.granted_by,
    }
end

-- Role
local Role = {}
Role.__index = Role

function Role.new(name, opts)
    opts = opts or {}
    return setmetatable({
        name = name,
        description = opts.description or "",
        permissions = {},
        parent_roles = {},
        is_system = opts.is_system or false,
        priority = opts.priority or 0,
        created_at = os.clock(),
    }, Role)
end

function Role:grant(resource, resource_type, level, opts)
    table.insert(self.permissions, Permission.new(resource, resource_type, level, opts))
    return self
end

function Role:deny(resource, resource_type, opts)
    opts = opts or {}
    opts.is_deny = true
    table.insert(self.permissions, Permission.new(resource, resource_type, PermLevel.NONE, opts))
    return self
end

function Role:inherit(parent_role)
    table.insert(self.parent_roles, parent_role)
    return self
end

function Role:check(resource, resource_type, required_level)
    -- Check deny rules first (explicit deny overrides)
    for _, perm in ipairs(self.permissions) do
        if perm.is_deny and perm:matches(resource, resource_type) then
            return false, "Denied by rule"
        end
    end
    -- Check grants
    for _, perm in ipairs(self.permissions) do
        if not perm.is_deny and perm:matches(resource, resource_type) and perm.level >= required_level then
            return true, "Granted"
        end
    end
    -- Check parent roles
    for _, parent in ipairs(self.parent_roles) do
        local ok, msg = parent:check(resource, resource_type, required_level)
        if ok then return true, "Inherited from " .. parent.name end
    end
    return false, "No matching permission"
end

function Role:allPermissions()
    local all = {}
    for _, p in ipairs(self.permissions) do table.insert(all, p) end
    for _, parent in ipairs(self.parent_roles) do
        for _, p in ipairs(parent:allPermissions()) do table.insert(all, p) end
    end
    return all
end

-- Subject (User or Plugin)
local Subject = {}
Subject.__index = Subject

function Subject.new(id, name, opts)
    opts = opts or {}
    return setmetatable({
        id = id, name = name,
        roles = {}, direct_permissions = {},
        is_active = true, is_locked = false,
        created_at = os.clock(),
        last_check = 0, check_count = 0,
        deny_count = 0, allow_count = 0,
    }, Subject)
end

function Subject:assignRole(role)
    for _, r in ipairs(self.roles) do
        if r.name == role.name then return self end
    end
    table.insert(self.roles, role)
    return self
end

function Subject:revokeRole(role_name)
    for i, r in ipairs(self.roles) do
        if r.name == role_name then
            table.remove(self.roles, i)
            return true
        end
    end
    return false
end

function Subject:grantDirect(resource, resource_type, level, opts)
    table.insert(self.direct_permissions, Permission.new(resource, resource_type, level, opts))
    return self
end

function Subject:can(resource, resource_type, required_level)
    self.check_count = self.check_count + 1
    self.last_check = os.clock()

    if not self.is_active or self.is_locked then
        self.deny_count = self.deny_count + 1
        return false, "Subject is inactive or locked"
    end

    -- Check direct permissions first (deny then grant)
    for _, perm in ipairs(self.direct_permissions) do
        if perm.is_deny and perm:matches(resource, resource_type) then
            self.deny_count = self.deny_count + 1
            return false, "Direct deny"
        end
    end
    for _, perm in ipairs(self.direct_permissions) do
        if not perm.is_deny and perm:matches(resource, resource_type) and perm.level >= required_level then
            self.allow_count = self.allow_count + 1
            return true, "Direct grant"
        end
    end

    -- Check roles
    for _, role in ipairs(self.roles) do
        local ok, msg = role:check(resource, resource_type, required_level)
        if ok then
            self.allow_count = self.allow_count + 1
            return true, msg .. " (via " .. role.name .. ")"
        end
    end

    self.deny_count = self.deny_count + 1
    return false, "No matching permission"
end

function Subject:hasRole(name)
    for _, r in ipairs(self.roles) do
        if r.name == name then return true end
    end
    return false
end

function Subject:getStats()
    return {
        id = self.id, name = self.name,
        roles = #self.roles, direct = #self.direct_permissions,
        checks = self.check_count, allows = self.allow_count, denies = self.deny_count,
        active = self.is_active, locked = self.is_locked,
    }
end

-- Permission Manager
local PermManager = {}
PermManager.__index = PermManager

function PermManager.new()
    return setmetatable({
        roles = {}, subjects = {},
        audit_log = {}, max_audit = 200,
    }, PermManager)
end

function PermManager:addRole(role)
    self.roles[role.name] = role
    return self
end

function PermManager:getRole(name) return self.roles[name] end

function PermManager:addSubject(subject)
    self.subjects[subject.id] = subject
    return self
end

function PermManager:getSubject(id) return self.subjects[id] end

function PermManager:check(subject_id, resource, resource_type, level)
    local subject = self.subjects[subject_id]
    if not subject then return false, "Subject not found" end
    local ok, msg = subject:can(resource, resource_type, level)
    self:_audit(subject_id, resource, resource_type, level, ok, msg)
    return ok, msg
end

function PermManager:_audit(subject, resource, rtype, level, allowed, msg)
    if #self.audit_log >= self.max_audit then table.remove(self.audit_log, 1) end
    table.insert(self.audit_log, {
        time = os.clock(), subject = subject,
        resource = resource, type = rtype, level = level,
        allowed = allowed, message = msg,
    })
end

function PermManager:getStats()
    local total_checks, total_allows, total_denies = 0, 0, 0
    for _, s in pairs(self.subjects) do
        local st = s:getStats()
        total_checks = total_checks + st.checks
        total_allows = total_allows + st.allows
        total_denies = total_denies + st.denies
    end
    return {
        roles = 0, subjects = 0,
        total_checks = total_checks, total_allows = total_allows,
        total_denies = total_denies, audit_entries = #self.audit_log,
    }
end

function PermManager:formatReport()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR PERMISSION SYSTEM REPORT")
    table.insert(lines, string.rep("=", 50))
    local st = self:getStats()
    table.insert(lines, string.format("  Checks: %d  Allows: %d  Denies: %d",
        st.total_checks, st.total_allows, st.total_denies))
    for _, role in pairs(self.roles) do
        table.insert(lines, string.format("  Role: %-12s perms=%d parents=%d",
            role.name, #role.permissions, #role.parent_roles))
    end
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Tests
local function run_tests()
    local viewer = Role.new("viewer", {description = "Read only"})
    viewer:grant("*", "file", PermLevel.READ)
    viewer:grant("*", "config", PermLevel.READ)

    local editor = Role.new("editor", {description = "Read/Write"})
    editor:inherit(viewer)
    editor:grant("*", "file", PermLevel.WRITE)

    local admin = Role.new("admin", {description = "Full access"})
    admin:inherit(editor)
    admin:grant("*", "system", PermLevel.ADMIN)

    -- Role checks
    local ok = viewer:check("data.txt", "file", PermLevel.READ)
    assert(ok)
    ok = viewer:check("data.txt", "file", PermLevel.WRITE)
    assert(not ok)
    ok = editor:check("data.txt", "file", PermLevel.WRITE)
    assert(ok)
    ok = editor:check("data.txt", "file", PermLevel.READ)
    assert(ok) -- inherited
    ok = admin:check("server", "system", PermLevel.ADMIN)
    assert(ok)

    -- Deny override
    local restricted = Role.new("restricted")
    restricted:grant("*", "file", PermLevel.WRITE)
    restricted:deny("secret.txt", "file")
    ok = restricted:check("readme.md", "file", PermLevel.WRITE)
    assert(ok)
    ok = restricted:check("secret.txt", "file", PermLevel.READ)
    assert(not ok)

    -- Subject
    local user = Subject.new("u1", "alice")
    user:assignRole(editor)
    ok = user:can("test.txt", "file", PermLevel.WRITE)
    assert(ok)
    ok = user:can("server", "system", PermLevel.ADMIN)
    assert(not ok)

    -- Direct permission
    user:grantDirect("/api/special", "api", PermLevel.EXECUTE)
    ok = user:can("/api/special", "api", PermLevel.EXECUTE)
    assert(ok)

    -- Lock
    user.is_locked = true
    ok = user:can("test.txt", "file", PermLevel.READ)
    assert(not ok)
    user.is_locked = false

    -- Stats
    local stats = user:getStats()
    assert(stats.checks > 0)

    -- Manager
    local mgr = PermManager.new()
    mgr:addRole(viewer):addRole(editor):addRole(admin)
    mgr:addSubject(user)
    ok = mgr:check("u1", "test.txt", "file", PermLevel.WRITE)
    assert(ok)

    -- Report
    local report = mgr:formatReport()
    assert(report:find("PERMISSION"))

    -- Wildcard prefix
    local api_role = Role.new("api_user")
    api_role:grant("/api/*", "api", PermLevel.READ)
    ok = api_role:check("/api/users", "api", PermLevel.READ)
    assert(ok)
    ok = api_role:check("/admin/users", "api", PermLevel.READ)
    assert(not ok)

    print("All Lua permission system tests passed!")
end

run_tests()
return PermissionSystem
