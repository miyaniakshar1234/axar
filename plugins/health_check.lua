-- ==============================================================================
-- AXAR LUA SANDBOX: Health Check & System Monitor (Parallelengine.md Bounds)
-- ==============================================================================
-- Monitors Rust and Python backend engines actively through Lua, demonstrating
-- dynamic polyglot boundaries natively injecting into Ratatui frames.

local HealthCheck = {}
HealthCheck.__index = HealthCheck

function HealthCheck:new(rust_context)
    local obj = {
        ctx = rust_context,
        services = {
            { name = "Core Rust DAG", status = "Pending", pid = nil },
            { name = "Python AI Daemon", status = "Pending", pid = nil },
            { name = "Go Telemetry Sync", status = "Pending", port = 8080 },
            { name = "Zig AST Extractor", status = "Pending", active = false }
        },
        uptime = 0,
        health_score = 100
    }
    setmetatable(obj, self)
    return obj
end

function HealthCheck:refresh_states()
    -- Rust passes a complex state table down into Lua securely
    local sys_state = self.ctx:pull_system_state()
    
    self.services[1].status = sys_state.rust_dag_running and "ONLINE" or "OFFLINE"
    self.services[1].pid = sys_state.master_pid
    
    self.services[2].status = sys_state.python_daemon_connected and "ONLINE" or "OFFLINE"
    self.services[2].pid = sys_state.python_pid
    
    self.services[3].status = sys_state.go_telemetry_healthy and "ONLINE" or "OFFLINE"
    
    self.services[4].status = sys_state.zig_ffi_loaded and "ONLINE" or "OFFLINE"
    self.services[4].active = sys_state.zig_ffi_crawling
    
    self.uptime = sys_state.uptime_seconds
    
    -- Calculate generic health metrics
    local score = 100
    for _, s in ipairs(self.services) do
        if s.status == "OFFLINE" then score = score - 25 end
    end
    self.health_score = score
end

-- Renders the bottom-left health metric matrix for the `axar` TUI payload
function HealthCheck:render_health_box(width, height)
    self:refresh_states()
    
    local lines = {}
    local status_color = self.health_score == 100 and "green" or (self.health_score > 50 and "yellow" or "red")
    
    -- Push ANSI styled payload to Rust
    table.insert(lines, self.ctx:style_text(
        string.format("SYSTEM HEALTH: %d%% [UPTIME: %ds]", self.health_score, self.uptime),
        status_color, nil, "bold"
    ))
    
    for i, s in ipairs(self.services) do
        if i >= height then break end
        
        local color = s.status == "ONLINE" and "green" or "red"
        local symbol = s.status == "ONLINE" and "✔" or "✖"
        
        local line_text = string.format(" %s %-18s [%s]", symbol, s.name, s.status)
        table.insert(lines, self.ctx:style_text(line_text, color, nil, nil))
    end
    
    return lines
end

function InitHealthCheck(rust_ctx)
    local plugin = HealthCheck:new(rust_ctx)
    rust_ctx:register_hook("renderer_dashboard_health", function(w, h) return plugin:render_health_box(w, h) end)
    return "HealthCheck Loaded Successfully"
end

return InitHealthCheck
