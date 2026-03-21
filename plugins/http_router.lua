-- AXAR Lua HTTP Router — URL routing and middleware chain
-- From PRD.md: "Extensible request handling for plugin APIs"

local Router = {}
Router.__index = Router

-- HTTP methods
local METHODS = {
    GET = true, POST = true, PUT = true, PATCH = true,
    DELETE = true, HEAD = true, OPTIONS = true,
}

-- Route Entry
local Route = {}
Route.__index = Route

function Route.new(method, path, handler, opts)
    opts = opts or {}
    -- Parse path params (e.g., /users/:id)
    local pattern, params = Route.compilePath(path)
    return setmetatable({
        method = method:upper(),
        path = path,
        pattern = pattern,
        param_names = params,
        handler = handler,
        middleware = opts.middleware or {},
        name = opts.name or "",
        tags = opts.tags or {},
        hit_count = 0,
        created_at = os.clock(),
    }, Route)
end

function Route.compilePath(path)
    local params = {}
    local segments = {}
    for segment in path:gmatch("[^/]+") do
        if segment:sub(1, 1) == ":" then
            table.insert(params, segment:sub(2))
            table.insert(segments, "([^/]+)")
        elseif segment == "*" then
            table.insert(segments, "(.*)")
            table.insert(params, "wildcard")
        else
            table.insert(segments, segment)
        end
    end
    local pattern = "^/" .. table.concat(segments, "/") .. "$"
    return pattern, params
end

function Route:match(method, path)
    if self.method ~= method:upper() and self.method ~= "ANY" then
        return nil
    end
    local captures = {path:match(self.pattern)}
    if #captures == 0 then return nil end

    local params = {}
    for i, name in ipairs(self.param_names) do
        params[name] = captures[i]
    end
    return params
end

function Route:execute(req, res)
    self.hit_count = self.hit_count + 1
    -- Run middleware chain
    for _, mw in ipairs(self.middleware) do
        local stop = mw(req, res)
        if stop then return res end
    end
    return self.handler(req, res)
end

-- Request Object
local Request = {}
Request.__index = Request

function Request.new(method, path, opts)
    opts = opts or {}
    return setmetatable({
        method = method:upper(),
        path = path,
        params = {},
        query = opts.query or {},
        headers = opts.headers or {},
        body = opts.body,
        content_type = opts.content_type or "application/json",
        ip = opts.ip or "127.0.0.1",
        timestamp = os.clock(),
    }, Request)
end

function Request:getParam(name, default) return self.params[name] or default end
function Request:getQuery(name, default) return self.query[name] or default end
function Request:getHeader(name) return self.headers[name:lower()] end

-- Response Object
local Response = {}
Response.__index = Response

function Response.new()
    return setmetatable({
        status = 200,
        headers = {["content-type"] = "application/json"},
        body = nil,
        sent = false,
    }, Response)
end

function Response:setStatus(code)
    self.status = code; return self
end

function Response:setHeader(name, value)
    self.headers[name:lower()] = value; return self
end

function Response:json(data)
    self.body = data
    self.headers["content-type"] = "application/json"
    self.sent = true
    return self
end

function Response:text(data)
    self.body = data
    self.headers["content-type"] = "text/plain"
    self.sent = true
    return self
end

function Response:redirect(url, code)
    self.status = code or 302
    self.headers["location"] = url
    self.sent = true
    return self
end

function Response:notFound(message)
    self.status = 404
    self.body = {error = message or "Not Found"}
    self.sent = true
    return self
end

function Response:serverError(message)
    self.status = 500
    self.body = {error = message or "Internal Server Error"}
    self.sent = true
    return self
end

-- Router
function Router.new(opts)
    opts = opts or {}
    return setmetatable({
        routes = {},
        global_middleware = {},
        not_found_handler = nil,
        error_handler = nil,
        prefix = opts.prefix or "",
        total_requests = 0,
        total_errors = 0,
        route_groups = {},
    }, Router)
end

function Router:use(middleware)
    table.insert(self.global_middleware, middleware)
    return self
end

function Router:add(method, path, handler, opts)
    local full_path = self.prefix .. path
    local route = Route.new(method, full_path, handler, opts)
    table.insert(self.routes, route)
    return self
end

function Router:get(path, handler, opts) return self:add("GET", path, handler, opts) end
function Router:post(path, handler, opts) return self:add("POST", path, handler, opts) end
function Router:put(path, handler, opts) return self:add("PUT", path, handler, opts) end
function Router:patch(path, handler, opts) return self:add("PATCH", path, handler, opts) end
function Router:delete(path, handler, opts) return self:add("DELETE", path, handler, opts) end

function Router:group(prefix, fn)
    local sub = Router.new({prefix = self.prefix .. prefix})
    sub.global_middleware = {table.unpack(self.global_middleware)}
    fn(sub)
    for _, route in ipairs(sub.routes) do
        table.insert(self.routes, route)
    end
    return self
end

function Router:handle(req)
    self.total_requests = self.total_requests + 1
    local res = Response.new()

    -- Global middleware
    for _, mw in ipairs(self.global_middleware) do
        local stop = mw(req, res)
        if stop or res.sent then return res end
    end

    -- Find matching route
    for _, route in ipairs(self.routes) do
        local params = route:match(req.method, req.path)
        if params then
            req.params = params
            local ok, err = pcall(function() route:execute(req, res) end)
            if not ok then
                self.total_errors = self.total_errors + 1
                if self.error_handler then
                    self.error_handler(err, req, res)
                else
                    res:serverError(tostring(err))
                end
            end
            return res
        end
    end

    -- Not found
    if self.not_found_handler then
        self.not_found_handler(req, res)
    else
        res:notFound("Route not found: " .. req.method .. " " .. req.path)
    end
    return res
end

function Router:getStats()
    local route_stats = {}
    for _, r in ipairs(self.routes) do
        table.insert(route_stats, {
            method = r.method, path = r.path,
            hits = r.hit_count, name = r.name,
        })
    end
    return {
        routes = #self.routes,
        requests = self.total_requests,
        errors = self.total_errors,
        middleware = #self.global_middleware,
        route_details = route_stats,
    }
end

function Router:formatReport()
    local st = self:getStats()
    local lines = {}
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, "       AXAR HTTP ROUTER REPORT")
    table.insert(lines, string.rep("=", 50))
    table.insert(lines, string.format("  Routes:     %d", st.routes))
    table.insert(lines, string.format("  Requests:   %d", st.requests))
    table.insert(lines, string.format("  Errors:     %d", st.errors))
    table.insert(lines, string.format("  Middleware:  %d\n", st.middleware))
    for _, r in ipairs(st.route_details) do
        table.insert(lines, string.format("  %-7s %-20s  hits=%d", r.method, r.path, r.hits))
    end
    table.insert(lines, string.rep("=", 50))
    return table.concat(lines, "\n")
end

-- Built-in Middleware
Router.Middleware = {}

function Router.Middleware.logger()
    return function(req, res)
        req._start = os.clock()
        return false
    end
end

function Router.Middleware.cors(opts)
    opts = opts or {}
    local origin = opts.origin or "*"
    return function(req, res)
        res:setHeader("Access-Control-Allow-Origin", origin)
        res:setHeader("Access-Control-Allow-Methods", "GET,POST,PUT,DELETE,OPTIONS")
        res:setHeader("Access-Control-Allow-Headers", "Content-Type,Authorization")
        if req.method == "OPTIONS" then
            res:setStatus(204)
            res.sent = true
            return true
        end
        return false
    end
end

function Router.Middleware.auth(validate_fn)
    return function(req, res)
        local token = req:getHeader("authorization")
        if not token then
            res:setStatus(401):json({error = "Unauthorized"})
            return true
        end
        local ok = validate_fn(token)
        if not ok then
            res:setStatus(403):json({error = "Forbidden"})
            return true
        end
        return false
    end
end

-- Tests
local function run_tests()
    local r = Router.new()

    -- Simple route
    r:get("/hello", function(req, res) res:json({msg = "hello"}) end)
    local req1 = Request.new("GET", "/hello")
    local res1 = r:handle(req1)
    assert(res1.status == 200)
    assert(res1.body.msg == "hello")

    -- Path params
    r:get("/users/:id", function(req, res)
        res:json({id = req:getParam("id")})
    end)
    local req2 = Request.new("GET", "/users/42")
    local res2 = r:handle(req2)
    assert(res2.body.id == "42")

    -- Not found
    local req3 = Request.new("GET", "/missing")
    local res3 = r:handle(req3)
    assert(res3.status == 404)

    -- POST
    r:post("/items", function(req, res) res:setStatus(201):json({created = true}) end)
    local req4 = Request.new("POST", "/items")
    local res4 = r:handle(req4)
    assert(res4.status == 201)

    -- Middleware
    r:use(Router.Middleware.logger())
    local req5 = Request.new("GET", "/hello")
    r:handle(req5)
    assert(req5._start ~= nil)

    -- CORS
    local r2 = Router.new()
    r2:use(Router.Middleware.cors())
    r2:get("/test", function(req, res) res:json({ok = true}) end)
    local req6 = Request.new("OPTIONS", "/test")
    local res6 = r2:handle(req6)
    assert(res6.status == 204)

    -- Group
    local r3 = Router.new()
    r3:group("/api", function(api)
        api:get("/users", function(req, res) res:json({users = {}}) end)
        api:get("/items", function(req, res) res:json({items = {}}) end)
    end)
    local req7 = Request.new("GET", "/api/users")
    local res7 = r3:handle(req7)
    assert(res7.status == 200)

    -- Stats
    local st = r:getStats()
    assert(st.routes > 0)
    assert(st.requests > 0)

    -- Report
    local report = r:formatReport()
    assert(report:find("ROUTER"))

    -- Response helpers
    local res = Response.new()
    res:redirect("https://example.com")
    assert(res.status == 302)

    print("All Lua HTTP router tests passed!")
end

run_tests()
return Router
