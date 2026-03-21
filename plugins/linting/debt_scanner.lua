-- ==============================================================================
-- AXAR LUA SANDBOX: Technical Debt Scanner (ProjectBrief.md Bounds)
-- ==============================================================================
-- Asynchronous Python execution bridging parsing logic directly through Lua
-- without statically linking python libraries in the core.

local DebtScanner = {}
DebtScanner.__index = DebtScanner

function DebtScanner:new(rust_context)
    local obj = {
        ctx = rust_context,
        debt_threshold = 10,  -- Threshold to flag file in UI
        ruleset = {
            todo = { weight = 1.0, pattern = "TODO:(.*)" },
            fixme = { weight = 2.0, pattern = "FIXME:(.*)" },
            hack = { weight = 3.0, pattern = "HACK:(.*)" },
            deprecated = { weight = 1.5, pattern = "@deprecated" }
        },
        scan_results = {}
    }
    setmetatable(obj, self)
    return obj
end

-- Hook fired every time the DAG completes an I/O path collection phase
function DebtScanner:on_dag_phase_complete(paths_array)
    for _, path in ipairs(paths_array) do
        -- Dispatch non-blocking Lua threads mapped to Tokio 
        self.ctx:dispatch_async(function()
            self:analyze_file(path)
        end)
    end
end

function DebtScanner:analyze_file(filepath)
    -- Ask Rust to securely read limits without overflowing Lua memory
    local content = self.ctx:fs_read_safe(filepath, 1024 * 1024) -- 1MB Limit
    if not content then return end
    
    local score = 0
    local hits = {}
    
    local line_num = 1
    for line in string.gmatch(content, "[^\r\n]+") do
        for rule_name, rule in pairs(self.ruleset) do
            local capture = string.match(line, rule.pattern)
            if capture then
                score = score + rule.weight
                table.insert(hits, {
                    line = line_num,
                    type = rule_name,
                    msg = capture,
                    weight = rule.weight
                })
            end
        end
        line_num = line_num + 1
    end
    
    if score > 0 then
        self.scan_results[filepath] = {
            total_debt = score,
            markers = hits
        }
    end
    
    -- If score is critically high, trigger a Rust Notification UI Flash
    if score >= self.debt_threshold then
        self.ctx:ui_flash(
            "CRITICAL WARNING", 
            "File " .. filepath .. " exceeds technical debt limits (" .. score .. " points)",
            "red"
        )
    end
end

-- Expose UI Component logic to be drawn natively by Rust
function DebtScanner:render_dashboard_widget(rect_width, rect_height)
    local lines = { "--- TECHNICAL DEBT WATCHLIST ---" }
    
    -- Sort files by debt highest to lowest
    local sorted = {}
    for path, data in pairs(self.scan_results) do
        table.insert(sorted, {path = path, debt = data.total_debt})
    end
    table.sort(sorted, function(a, b) return a.debt > b.debt end)
    
    for i = 1, math.min(#sorted, rect_height - 1) do
        local entry = sorted[i]
        local display = string.format("[%.1f] %s", entry.debt, entry.path)
        -- Truncate to fit widget width
        if #display > rect_width then
            display = string.sub(display, 1, rect_width - 3) .. "..."
        end
        table.insert(lines, display)
    end
    
    return lines
end

-- Global export bounded to Rust initialization
function InitDebtScanner(rust_ctx)
    local plugin = DebtScanner:new(rust_ctx)
    
    rust_ctx:register_hook("dag_phase_complete", function(paths) plugin:on_dag_phase_complete(paths) end)
    rust_ctx:register_hook("render_widget_debt", function(w, h) return plugin:render_dashboard_widget(w, h) end)
    
    return "DebtScanner Loaded Successfully"
end

return InitDebtScanner
