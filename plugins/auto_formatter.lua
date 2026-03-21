-- ==============================================================================
-- AXAR LUA SANDBOX: Auto Formatting Hooks (CommandDesign.md Bounds)
-- ==============================================================================
-- Wires auto-formatter pipelines automatically before Git commits,
-- bypassing complex Rust system calls and abstracting logic into highly
-- mutable Lua layers.

local AutoFormatter = {}
AutoFormatter.__index = AutoFormatter

function AutoFormatter:new(rust_context)
    local obj = {
        ctx = rust_context,
        formatters = {
            rust = "rustfmt --edition 2021 %s",
            python = "black %s",
            go = "gofmt -w %s",
            zig = "zig fmt %s",
            lua = "stylua %s"
        }
    }
    setmetatable(obj, self)
    return obj
end

-- Intercepts file save bound events
function AutoFormatter:on_pre_save(filepath, ext)
    local cmd = self.formatters[ext]
    if cmd then
        local full_cmd = string.format(cmd, filepath)
        
        -- Blocks the main Rust UI thread securely waiting for format completion
        local exit_code, stdout = self.ctx:spawn_sync("sh", {"-c", full_cmd})
        
        if exit_code ~= 0 then
            self.ctx:ui_flash("Formatting Error", string.sub(stdout, 1, 100), "red")
            return false -- Block save
        end
    end
    return true -- Allow save
end

function InitAutoFormatter(rust_ctx)
    local plugin = AutoFormatter:new(rust_ctx)
    rust_ctx:register_hook("on_pre_save", function(p, e) return plugin:on_pre_save(p, e) end)
    return "AutoFormatter Loaded Successfully"
end

return InitAutoFormatter
