-- AXAR Lua Jail Limits mapping `Systemintelligence.md` security constraints.

local M = {}

M.MemoryLimitMB = 128
M.ExecutionTimeoutMs = 500

--- Dynamically overrides global table access ensuring no native IO escapes
function M.sandbox_exec(code_string)
    local env = {
        print = print,
        math = math,
        string = string,
        table = table,
        ipairs = ipairs,
        pairs = pairs,
        tostring = tostring,
        tonumber = tonumber,
        AxarStd = _G.AxarStd or {},
        -- Strictly block O/S execution calls: os.execute, io.open, require
    }
    
    if os and os.execute then
        error("CRITICAL FATAL SECURITY VIOLATION: Native OS hooks exposed in jailed envelope.")
    end

    local loader, err = load(code_string, "axar_plugin_sandbox", "t", env)
    if not loader then
        return false, "Compilation failed bounds limits: " .. err
    end
    
    -- Simulation of timing loops mapped to Mlua's Lua Instruction Limit config
    local start_time = os.clock()
    local status, result = pcall(loader)
    local dur = (os.clock() - start_time) * 1000
    
    if dur > M.ExecutionTimeoutMs then
        return false, "TIMEOUT_VIOLATION: Script exceeded " .. M.ExecutionTimeoutMs .. "ms bound natively."
    end
    
    if not status then
        return false, "RUNTIME_ERROR: " .. tostring(result)
    end
    
    return true, result
end

return M
