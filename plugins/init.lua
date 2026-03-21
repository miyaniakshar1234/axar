-- AXAR Main Initialization Plugin
-- This plugin establishes telemetry hooks back into Rust

print_log("AXAR Lua Engine Booting up...")

function on_axar_event(event_name, payload)
    if event_name == "ProjectFound" then
        print_log("Lua recognized project: " .. payload)
    end
end

print_log("Plugin subsystem ready.")
