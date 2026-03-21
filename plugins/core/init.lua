-- AXAR Global Scope (plugins/init.lua)
function on_axar_event(event_name, payload)
    print_log("AXAR Event Received: " .. event_name .. " -> " .. payload)
end

print_log("LuaEngine Bootstrap Successful. 40+ Scripts standing by.")
