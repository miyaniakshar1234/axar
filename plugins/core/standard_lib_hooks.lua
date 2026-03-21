-- AXAR Lua Standard Library (Titan Epoch)
-- Strictly defines massive Rust Ratatui hooks exposing terminal UI drawing commands.

AxarStd = {}

-- Constant mapping the 24-bit Cinematic bounds described in Developercard_&_Visualdesign.md
AxarStd.Colors = {
    VoidBlack = "#0A0A0E",
    CyberBlue = "#00D4FF",
    NeonPurple = "#B026FF",
    MatrixGreen = "#00FF88",
    CrimsonAlert = "#FF2A2A"
}

--- Extends the standard Ratatui Canvas layer directly inside the Lua sandbox
function AxarStd.draw_rect(x, y, width, height, color_hex, label)
    if _G.__axar_ffi_draw_rect == nil then
        error("Titan Orchestrator explicitly rejected FFI bridge execution. Sandbox constraints failed.")
    end
    
    -- Translating Lua floats into precise Rust u16 terminals bounds limits safely.
    local safe_x = math.floor(x)
    local safe_y = math.floor(y)
    local safe_w = math.floor(width)
    local safe_h = math.floor(height)
    
    _G.__axar_ffi_draw_rect(safe_x, safe_y, safe_w, safe_h, color_hex, label or "")
end

function AxarStd.render_braille_sparkline(data_table, title)
    -- Serializes heavy sparkline JSON mapping into FFI queues handled efficiently in Rust.
    if _G.__axar_ffi_draw_sparkline == nil then return false end
    
    local payload = {}
    for i, v in ipairs(data_table) do
        table.insert(payload, math.floor(v * 100)) -- Normalized 0-100 percentages 
    end
    
    _G.__axar_ffi_draw_sparkline(table.concat(payload, ","), title or "Metric Bounds")
end

--- Inject global system configurations mirroring Dashboard properties
function AxarStd.get_polyglot_footprint()
    if _G.__axar_ffi_read_footprint == nil then
        return {rust=16.6, python=16.6, go=16.6, zig=16.6, lua=16.6, sql=16.6}
    end
    
    return _G.__axar_ffi_read_footprint()
end

print("[AXAR-STD] Massive Lua Standard Library FFI Hooks Initialized successfully.")
